// Обращения клиентов (заявки) и разбор переписки моделью - для рекламы (решение Андрея 13.11.2026).
// Бот в тихом режиме не отвечает, а слушает: клиент написал - обращение (эпизод разговора), оператор ответил -
// тот же эпизод. Каждое изменение сразу уходит в учёт (tandem.wa_leads): СММщики видят новые заявки сразу.
// Источник - история диалога в «Узле», а не сами оповещения: на каждое событие диалога бот сверяет историю и
// учитывает то, чего ещё не учитывал, а раз в 30 минут обходит все диалоги. Так заявки не теряются, когда
// оповещения опоздали или продавец уже ответил (16.11.2026 из-за этого сводка показывала нули).
// Когда разговор затих, модель читает всю переписку эпизода и говорит, был ли заказ, что заказали, на какую
// дату и почему не заказали. Сумму по меню считает программа, а не модель; названную оператором - берёт как есть.
import { humanFlags } from "./human.ts";
import type { Lead, Menu } from "./types.ts";
import type { Store } from "./store.ts";
import type { Block, ModelClient } from "./dialog.ts";
import type { UzelDialog, UzelMessage } from "./uzel.ts";
import { detectLang, maskPhonesIn, nowText, phoneOf } from "./menu.ts";
import { clientFiles, type MediaDeps, voiceText } from "./media.ts";

export const EPISODE_GAP_H = 24;   // тишина дольше суток - следующее сообщение клиента уже новое обращение
const PRELUDE_H = 6;               // сообщения продавца перед обращением - в разбор, если не старше 6 часов
export const QUIET_MIN = 40;       // столько минут без новых сообщений - разговор затих, пора разбирать
const LOOKBACK_D = 7;              // старше недели не разбираем: история в «Узле» дальше не нужна
const PER_TICK = 5;                // разборов за один проход: не забить модель после простоя

export interface LeadDeps {
  store: Store;
  uchet: { menu(): Promise<Menu>; leadUpsert(p: Record<string, unknown>): Promise<{ ok: boolean; error?: string; message?: string }> };
  uzelApi: {
    messages(id: string, limit?: number): Promise<UzelMessage[]>;
    channels?(): Promise<{ id: string }[]>;
    dialogs?(channelId: string): Promise<UzelDialog[]>;
  };
  model: ModelClient | null;       // нет ключа Anthropic - обращения считаются, разбора нет
  /** Вложения для разбора (src/media.ts): скачать из «Узла», распознать голос. Нет - разбор видит только пометки. */
  media?: Omit<MediaDeps, "store">;
  modelName: string;
  now(): Date;
}

export type Outcome = "order" | "no_order" | "unclear" | "internal" | "followup";
// Стадия - так считает воронку СММ (письмо СММщицы 13.11.2026): в работе, игнор, итог ясен.
export type Stage = "in_work" | "ignored" | "done";
export interface Analysis {
  outcome: Outcome; stage: Stage; city: string | null; other_city: boolean;
  items: { item_code: string | null; title: string; qty: number; unit: string; price: number | null; sum: number | null }[];
  total: number | null; total_menu: number | null; kind: "delivery" | "pickup" | null; for_date: string | null;
  reason: string | null; summary: string; model: string;
}

const iso = (t: number) => new Date(t).toISOString();
const atOf = (m: UzelMessage) => Date.parse(m.occurredAt ?? m.createdAt ?? "") || 0;
// В обращении считаются сообщения клиента и ответы людей (из окна «Узла» или с телефона). Ответ бота и автоответ
// WhatsApp Business - нет (src/human.ts).
function countable(msgs: UzelMessage[]): UzelMessage[] {
  const sorted = msgs.slice().sort((a, b) => atOf(a) - atOf(b)), human = humanFlags(sorted);
  return sorted.filter((m, i) => m.direction === "in" || human[i]);
}

export class Leads {
  constructor(private d: LeadDeps) {}

  /** Сверить обращения диалога с его историей в «Узле»: учесть сообщения клиента и ответы людей, которых ещё не
   *  учитывали (метка leadhw:<диалог> - время последнего учтённого). Ответ человека без обращения клиента (продавец
   *  написал первым) - не заявка. Старше недели не берём. Возвращает, сколько обращений изменилось. */
  async sync(dlg: { id: string; phone: string | null; name: string | null }, msgs: UzelMessage[]): Promise<number> {
    const hwKey = `leadhw:${dlg.id}`;
    const hw = Math.max((await this.d.store.getState<number>(hwKey)) ?? 0, this.d.now().getTime() - LOOKBACK_D * 86400e3);
    const fresh = countable(msgs).filter((m) => atOf(m) > hw);
    if (!fresh.length) return 0;
    let cur = await this.d.store.latestLead(dlg.id);
    const touched = new Map<string, Lead>();
    for (const m of fresh) {
      const t = atOf(m), when = iso(t);
      const gap = !cur || t - Date.parse(cur.last_at) > EPISODE_GAP_H * 3600e3;
      if (m.direction === "in") {
        const txt = maskPhonesIn((m.text ?? "").trim() || (m.attachment ? `[${KIND[m.attachment.kind] ?? "вложение"}]` : ""));
        if (gap) {
          cur = { dialog_id: dlg.id, episode_start: when, phone: dlg.phone, name: dlg.name, lang: "ru", first_text: "",
            last_at: when, msgs_in: 0, msgs_out: 0, first_reply_at: null, analyzed_at: null };
        }
        const l = cur!;
        l.msgs_in++;
        l.phone = dlg.phone ?? l.phone; l.name = dlg.name ?? l.name;
        l.lang = detectLang(m.text ?? "") ?? l.lang;
        // первое обращение - всё, что клиент написал до первого ответа продавца
        if (!l.first_reply_at && txt) l.first_text = (l.first_text ? l.first_text + " | " + txt : txt).slice(0, 1000);
        l.last_at = iso(Math.max(Date.parse(l.last_at), t));
        touched.set(l.episode_start, l);
      } else {
        if (gap) continue;
        const l = cur!;
        l.msgs_out++;
        l.first_reply_at = l.first_reply_at ?? when;
        l.last_at = iso(Math.max(Date.parse(l.last_at), t));
        touched.set(l.episode_start, l);
      }
    }
    for (const l of touched.values()) { await this.d.store.saveLead(l); await this.push(l); }
    await this.d.store.setState(hwKey, atOf(fresh[fresh.length - 1]));
    return touched.size;
  }

  /** Обход всех диалогов «Узла» (до 100 на канал): страховка от потерянных оповещений и досчёт после простоя. */
  async sweep(): Promise<number> {
    const api = this.d.uzelApi;
    if (!api.channels || !api.dialogs) return 0;
    let n = 0;
    for (const ch of await api.channels()) {
      for (const dlg of await api.dialogs(ch.id)) {
        try { n += await this.sync({ id: dlg.id, phone: phoneOf(dlg), name: dlg.contactName ?? null }, await api.messages(dlg.id, 100)); }
        catch (e) { await this.d.store.journal("error", dlg.id, maskPhonesIn("обход диалогов: " + String(e))); }
      }
    }
    return n;
  }

  /** Разобрать затихшие разговоры. Возвращает, сколько разобрано. */
  async analyzeDue(): Promise<number> {
    if (!this.d.model) return 0;
    const now = this.d.now().getTime();
    const due = await this.d.store.leadsDue(new Date(now - QUIET_MIN * 60e3), new Date(now - LOOKBACK_D * 86400e3), PER_TICK);
    let n = 0;
    for (const l of due) {
      try { if (await this.analyze(l)) n++; }
      catch (e) { await this.d.store.journal("error", l.dialog_id, maskPhonesIn("разбор: " + String(e))); }
    }
    return n;
  }

  async analyze(l: Lead): Promise<boolean> {
    const msgs = episodeSlice((await this.d.uzelApi.messages(l.dialog_id, 100)).slice().sort((a, b) => atOf(a) - atOf(b)),
      Date.parse(l.episode_start));
    const media: MediaDeps = { store: this.d.store, stt: null, ...this.d.media };
    const files = await clientFiles(msgs, media);
    const lines: string[] = [];
    for (const m of msgs) {
      const voice = await voiceText(m, media);
      const line = transcriptLine(m, voice !== null ? { voice } : { file: files.get(m.id)?.label });
      if (line) lines.push(line);
    }
    const now = this.d.now();
    if (!lines.some((s) => s.includes("] Клиент:"))) {   // переписки нет (стёрта, не дошла) - разбирать нечего
      await this.d.store.saveLead({ ...l, analyzed_at: now.toISOString() });
      return false;
    }
    // Служебный контакт (точка, цех, курьер) виден не в каждом разговоре: заявка точки выглядит как обычный заказ.
    // Если другой разговор этого контакта уже показал, что это не покупатель, - разбор узнаёт об этом.
    const internalKey = `contact_internal:${l.dialog_id}`;
    const knownInternal = await this.d.store.getState<string>(internalKey);
    // Чем кончились прошлые обращения клиента за неделю: оплата или уточнение прошлого заказа - не новый заказ
    // (20.11.2026: чек на 19 000 ₸ 16.11 за сет, заказанный 14.11, считался второй продажей).
    const past: string[] = [];
    for (const p of await this.d.store.dialogLeads(l.dialog_id)) {
      if (Date.parse(p.episode_start) >= Date.parse(l.episode_start)) continue;
      const dg = await this.d.store.getState<Digest>(digestKey(p.dialog_id, p.episode_start));
      if (dg) past.push(`- ${dayText(p.episode_start)}: ${OUTCOME_RU[dg.outcome] ?? dg.outcome}${dg.total ? `, ${dg.total} ₸` : ""}` +
        `${dg.for_date ? `, на ${dg.for_date}` : ""}. ${dg.summary}`);
    }
    const hint = (knownInternal ? `\n\n# Справка о контакте\nДругой разговор с этим контактом уже показал, что это не покупатель: ${knownInternal}` : "") +
      (past.length ? `\n\n# Прошлые обращения этого клиента (итог разбора)\n${past.join("\n")}` : "");
    const menu = await this.d.uchet.menu();
    const r = await this.d.model!.create({
      model: this.d.modelName, max_tokens: 8000,
      system: [{ type: "text", text: `${ANALYZE_RULES}\n\n# Меню\n${menuForAnalysis(menu)}`, cache_control: { type: "ephemeral" } }],
      messages: [{ role: "user", content: [
        { type: "text", text: `Сейчас ${nowText(now)} (Темиртау).${hint}\n\n# Переписка\n${lines.join("\n")}` },
        ...[...files.values()].flatMap((f) => [{ type: "text", text: `Вложение клиента: ${f.label}` }, f.block]),
      ] }],
      output_config: { effort: "high", format: { type: "json_schema", schema: ANALYSIS_SCHEMA } },
      betas: ["server-side-fallback-2026-07-01"], fallbacks: "default",
    });
    if (r.stop_reason === "refusal" || r.stop_reason === "max_tokens") throw new Error("модель не дала разбор: " + r.stop_reason);
    const text = r.content.filter((b: Block) => b.type === "text").map((b) => String(b.text ?? "")).pop() ?? "";
    const raw = JSON.parse(text) as RawAnalysis;
    const a = priceAnalysis(menu, raw, this.d.modelName);
    await this.d.store.journal("analysis", l.dialog_id,
      `${a.outcome}${a.total ? ` ${a.total} ₸` : ""}; токены вход ${r.usage?.input_tokens ?? "?"}, кэш ${r.usage?.cache_read_input_tokens ?? 0}, выход ${r.usage?.output_tokens ?? "?"}`);
    const done: Lead = { ...l, analyzed_at: now.toISOString() };
    await this.push(done, a);
    await this.d.store.saveLead(done);
    await this.d.store.setState(digestKey(l.dialog_id, l.episode_start),
      { outcome: a.outcome, total: a.total, for_date: a.for_date, summary: a.summary.slice(0, 300), analysis: a } satisfies Digest);
    // Продолжение назвало окончательную сумму прошлого заказа (клиентка убрала часть позиций, «к оплате 26900») -
    // сумма исправляется в самом заказе, а не остаётся первоначальной (20.11.2026: 47 500 вместо 26 900).
    const finalSum = Math.round(Number(raw.total_stated));
    if (a.outcome === "followup" && finalSum > 0) {
      const earlier = (await this.d.store.dialogLeads(l.dialog_id)).filter((p) => Date.parse(p.episode_start) < Date.parse(l.episode_start));
      for (const p of earlier.reverse()) {
        const dg = await this.d.store.getState<Digest>(digestKey(p.dialog_id, p.episode_start));
        if (dg?.outcome !== "order" || !dg.analysis) continue;
        if (dg.total !== finalSum) {
          const fixed: Analysis = { ...dg.analysis, total: finalSum };
          await this.push(p, fixed);
          await this.d.store.setState(digestKey(p.dialog_id, p.episode_start), { ...dg, total: finalSum, analysis: fixed });
          await this.d.store.journal("analysis", p.dialog_id, `сумма заказа исправлена продолжением: ${dg.total ?? "-"} -> ${finalSum} ₸`);
        }
        break;
      }
    }
    // Контакт впервые оказался служебным - его прошлые разговоры (за неделю) разбираются заново со справкой.
    // Только в первый раз: иначе разговоры одного контакта перезапускали бы друг друга бесконечно.
    if (a.outcome === "internal" && !knownInternal) {
      await this.d.store.setState(internalKey, a.summary.slice(0, 300) || "служебный контакт");
      await this.d.store.reanalyzeOthers(l.dialog_id, l.episode_start);
    }
    return true;
  }

  // В учёт - по возможности: сбой связи с учётом не должен ронять приём сообщений; повторит следующее изменение.
  private async push(l: Lead, a?: Analysis) {
    try {
      const r = await this.d.uchet.leadUpsert({ dialog_id: l.dialog_id, episode_start: l.episode_start, last_msg_at: l.last_at,
        phone: l.phone, name: l.name, lang: l.lang, first_text: l.first_text, msgs_in: l.msgs_in, msgs_out: l.msgs_out,
        first_reply_at: l.first_reply_at, ...(a ? { analysis: a } : {}) });
      if (!r.ok) await this.d.store.journal("error", l.dialog_id, `учёт не принял обращение: ${r.error ?? "?"} ${r.message ?? ""}`);
    } catch (e) {
      await this.d.store.journal("error", l.dialog_id, "учёт недоступен для обращения: " + String(e));
    }
  }
}

/** Сообщения одного обращения: от его начала до следующего (сообщение клиента после суток тишины), по тем же
 *  правилам, что sync. Без этой границы разбор прошлого обращения видел и следующее, и один заказ считался
 *  дважды - в обоих обращениях (20.11.2026: 26 900 ₸ у разговоров 14.11 и 17.11). Ответы продавца после суток
 *  тишины без нового сообщения клиента в обращение не входят - как в sync. */
export function episodeSlice(sorted: UzelMessage[], start: number): UzelMessage[] {
  const out: UzelMessage[] = [];
  // Перед обращением - сообщения продавца, на которые клиент отвечает (продавец написал первым: «Сколько стоит
  // доставка?» курьеру). Только до предыдущего сообщения клиента и не дальше 6 часов назад.
  const before: UzelMessage[] = [];
  for (const m of sorted.filter((x) => atOf(x) < start - 60e3).reverse()) {
    if (m.direction === "in" || start - atOf(m) > PRELUDE_H * 3600e3) break;
    before.unshift(m);
  }
  out.push(...before);
  const counted = new Set(countable(sorted));
  let last = start;
  for (const m of sorted) {
    const t = atOf(m);
    if (t < start - 60e3) continue;
    const gap = t - last > EPISODE_GAP_H * 3600e3;
    if (gap && m.direction === "in") break;
    if (gap) continue;
    out.push(m);
    if (counted.has(m)) last = Math.max(last, t);
  }
  return out;
}

interface Digest { outcome: Outcome; total: number | null; for_date: string | null; summary: string; analysis?: Analysis }
const digestKey = (dialogId: string, start: string) => `lead_digest:${dialogId}:${start}`;
const OUTCOME_RU: Record<string, string> = { order: "заказ", no_order: "не заказал", unclear: "непонятно", internal: "служебный",
  followup: "продолжение прошлого заказа" };
const dayText = (iso: string) => { const d = new Date(Date.parse(iso) + 5 * 3600e3).toISOString(); return `${d.slice(8, 10)}.${d.slice(5, 7)}`; };

const WHO: Record<string, string> = { client: "Клиент", operator: "Продавец", phone_echo: "Продавец", program: "Бот" };
const KIND: Record<string, string> = { image: "фото", video: "видео", audio: "аудио", voice: "голосовое", document: "документ", sticker: "стикер" };
/** Строка переписки для разбора. note - что известно о вложении: расшифровка голосового или подпись фото («фото №1»). */
export function transcriptLine(m: UzelMessage, note: { voice?: string; file?: string } = {}): string | null {
  const t = atOf(m);
  if (!t) return null;
  const local = new Date(t + 5 * 3600e3).toISOString();
  const when = `${local.slice(8, 10)}.${local.slice(5, 7)} ${local.slice(11, 16)}`;
  const who = m.direction === "in" ? "Клиент" : (WHO[m.author ?? ""] ?? "Продавец");
  const att = !m.attachment ? "" : note.file ? `[${note.file}] `
    : `[${KIND[m.attachment.kind] ?? "вложение"}] ` + (note.voice ? `расшифровка: «${note.voice}» ` : "");
  const text = (m.text ?? "").replaceAll("\u0000", "").trim();   // нулевой символ из WhatsApp ломал запись в базу
  if (!att && !text) return null;
  return `[${when}] ${who}: ${att}${text}`;
}

// Меню для разбора: код, название, единица и цена. Пачки отдельными строками - так их и называют клиенты.
export function menuForAnalysis(menu: Menu): string {
  return menu.items.map((it) => `[${it.item_code}] ${it.title_ru} - ${it.price} ₸ за ${it.unit_label}`).join("\n");
}

export const ANALYZE_RULES = `Ты разбираешь переписку в WhatsApp между клиентом и продавцом «Енешки» (Темиртау: татарские пироги, выпечка, полуфабрикаты). Бот клиенту не отвечал, разговор вёл человек. Нужен итог для отчёта рекламщикам.
stage - где разговор сейчас: "done" - итог ясен (договорились о заказе или клиент отказался, или разговор не о заказе); "in_work" - не закончен: клиент думает, уточняют детали, ждут ответа продавца или клиента; "ignored" - продавец ответил, а клиент пропал, так и не сказав, берёт или нет.
city - город клиента, только если он сам его назвал или назвал адрес в нём; иначе пустая строка. other_city - true, если это не Темиртау и не Караганда (туда не возим); не назвал город - false.
outcome: "order" - договорились о заказе: понятно, что берут, и продавец его принял (подтвердил, назвал сумму или время). "no_order" - клиент спрашивал или собирался, но не заказал, или разговор вообще не о заказе. "unclear" - нельзя понять: договорились звонком, переписка оборвана, заказ под вопросом. "internal" - пишет не покупатель: свои сотрудники, курьер, цех; магазины и точки, куда Енешка сдаёт товар (Шик, Аян, Принцип, рынок 6 мкр и другие), их ежедневные заявки и сверки; поставщики; предложения рекламы и сотрудничества, рассылки. Такие разговоры в отчёт о заявках не идут, items для них - пустой. "followup" - клиент продолжает заказ из прошлого обращения (см. «Прошлые обращения этого клиента»): оплачивает его, присылает чек, уточняет время или адрес, спрашивает, где доставка, благодарит за полученное. Это не новый заказ; items пустой; total_stated - окончательная сумма к оплате прошлого заказа, если продавец назвал её здесь («к оплате 26900»), иначе 0. Если сверх прошлого заказа он заказывает что-то новое - это order только на новое.
order - только когда заказ принят: продавец подтвердил его или назвал итог, дату, время, и клиент не отказался. «Хочу заказать сет» и вопрос продавца «на какое число?», на который клиент не ответил, - это не order, а unclear (stage ignored).
Голосовые расшифрованы автоматически: «[голосовое] расшифровка: «…»». В расшифровке бывают ошибки в словах - бери смысл. Голосовое без расшифровки - содержание неизвестно. Фото и документы клиента приложены после переписки с теми же номерами, что в строках «[фото №1]», «[документ №1]» - смотри их: чек или квитанция об оплате (Kaspi, Halyk) - заказ оплачен; скрин рекламы или поста - видно, что хотят; фото прошлого заказа - что повторить.
items: позиции заказа (для no_order - что клиент хотел, если ясно; для unclear - что обсуждали). item_code - код из меню в квадратных скобках, только если позиция совпадает точно; нет в меню или не ясно какая - пустая строка. title - как назвали. qty - количество в единице меню (кг или шт); «пачка» и «0,7» - это позиции «пачка 0,7 кг» по 1 шт.
Чек об оплате от клиента (Kaspi, Halyk) - это заказ (order), даже если состав в переписке не назван (договорились раньше или звонком): total_stated = сумма чека, если продавец не называл другой итог. Исключение - чек за заказ, который уже договорён в этой же переписке: это тот же заказ, не второй.
total_stated - итоговая сумма заказа числом: которую назвал продавец (последний его «итог», «цена», «к оплате»; если клиент с ним согласился - ровно эта сумма, не досчитывай позиции, которых нет в расчёте продавца); если продавец не называл - которую назвал клиент (например, цена из рекламы или акции: «сет за 19000»), если продавец с ней не спорил; никто не называл - 0. Сам не считай.
kind - "delivery", "pickup" или "unknown". for_date - дата, на которую заказ, в виде ГГГГ-ММ-ДД (считай от дат сообщений); неизвестна - пустая строка.
reason - для no_order коротко почему: «спросил цену и пропал», «нет в наличии», «не устроила цена», «не устроила доставка», «долго не отвечали», «не о заказе» или своими словами; иначе пустая строка.
summary - одна-две фразы по-русски: что хотел клиент и чем кончилось. Без номеров телефонов.
Не выдумывай: чего нет в переписке, того нет.`;

export const ANALYSIS_SCHEMA = {
  type: "object", additionalProperties: false,
  // Порядок полей - порядок, в котором модель их пишет: сначала что было (summary), потом вывод (outcome).
  // Когда outcome шёл первым, модель решала до того, как описала разговор: «хочу сет» без ответа клиента
  // становилось заказом, а summary тут же говорило «клиент не ответил» (20.11.2026).
  required: ["summary", "items", "total_stated", "kind", "for_date", "city", "other_city", "outcome", "stage", "reason"],
  properties: {
    summary: { type: "string" },
    items: { type: "array", items: { type: "object", additionalProperties: false, required: ["item_code", "title", "qty"],
      properties: { item_code: { type: "string" }, title: { type: "string" }, qty: { type: "number" } } } },
    total_stated: { type: "number" },
    kind: { type: "string", enum: ["delivery", "pickup", "unknown"] },
    for_date: { type: "string" },
    city: { type: "string" },
    other_city: { type: "boolean" },
    outcome: { type: "string", enum: ["order", "no_order", "unclear", "internal", "followup"] },
    stage: { type: "string", enum: ["in_work", "ignored", "done"] },
    reason: { type: "string" },
  },
};

interface RawAnalysis {
  outcome: Outcome; stage: Stage; city: string; other_city: boolean; items: { item_code: string; title: string; qty: number }[]; total_stated: number;
  kind: "delivery" | "pickup" | "unknown"; for_date: string; reason: string; summary: string;
}

// Цены и суммы - из меню. Сумма заказа: названная в переписке (продавцом, иначе клиентом без возражений продавца;
// в ней доставка, скидки и акции), иначе по меню.
export function priceAnalysis(menu: Menu, raw: RawAnalysis, model: string): Analysis {
  const outcome: Outcome = ["order", "no_order", "unclear", "internal", "followup"].includes(raw.outcome) ? raw.outcome : "unclear";
  const items = (Array.isArray(raw.items) ? raw.items : []).filter((x) => x && Number(x.qty) > 0).map((x) => {
    const it = x.item_code ? menu.items.find((m) => m.item_code === x.item_code) ?? null : null;
    const qty = Math.round(Number(x.qty) * 1000) / 1000;
    return it
      ? { item_code: it.item_code, title: it.title_ru, qty, unit: it.unit_label, price: Number(it.price), sum: Math.round(Number(it.price) * qty) }
      : { item_code: null, title: String(x.title ?? "").slice(0, 200), qty, unit: "", price: null, sum: null };
  });
  const known = items.filter((x) => x.sum !== null);
  const totalMenu = known.length ? known.reduce((s, x) => s + (x.sum ?? 0), 0) : null;
  const stated = Number(raw.total_stated) > 0 ? Math.round(Number(raw.total_stated)) : null;
  // Заказ - всегда итог; «игнор» при заказе не бывает. Стадия не из списка - «в работе», а не «итог».
  const stage: Stage = outcome === "order" || outcome === "internal" || outcome === "followup" ? "done" : (["in_work", "ignored", "done"].includes(raw.stage) ? raw.stage : "in_work");
  const city = String(raw.city ?? "").trim().slice(0, 100) || null;
  return {
    outcome, items, stage, city, other_city: raw.other_city === true && !!city,
    total: outcome === "order" ? (stated ?? totalMenu) : null,
    total_menu: totalMenu,
    kind: raw.kind === "delivery" || raw.kind === "pickup" ? raw.kind : null,
    for_date: /^\d{4}-\d{2}-\d{2}$/.test(raw.for_date ?? "") ? raw.for_date : null,
    reason: outcome === "no_order" && raw.reason?.trim() ? raw.reason.trim().slice(0, 300) : null,
    summary: maskPhonesIn(String(raw.summary ?? "")).slice(0, 1000),
    model,
  };
}
