// Instagram Енешки -> акции и цены для бота (Андрей 11.12.2026: «бот сам узнаёт про акции, цены, информацию»).
// Посты читаются через Business Discovery Graph API токеном бизнес-аккаунта (IG_TOKEN, IG_VIA_ID). Сторис отдаёт
// только сам аккаунт: они читаются, когда IG_VIA_ID - это Instagram Енешки; иначе запрос сторис молча пропускается.
// Новый пост -> модель выделяет то, что нужно знать помощнику (акция, сет, цена не как в меню, срок брони)
// -> в Telegram-группу «Включить в ответы бота?». Клиентам бот говорит только о включённом человеком:
// в рекламе и у продавца цены уже расходились (сет то 21 000, то 25 500), молча верить посту нельзя.
import type { Fetch } from "./types.ts";
import type { Store } from "./store.ts";
import type { Block, ModelClient } from "./dialog.ts";

export interface IgMedia {
  id: string; caption?: string; timestamp: string; permalink?: string; media_type: string; media_url?: string;
  children?: { data: { media_url?: string; media_type: string }[] };
}
/** Включённое в ответы бота: text - факты для помощника, until - последний день (YYYY-MM-DD) или null. */
export interface Promo { id: string; text: string; until: string | null; posted: string; link: string; story?: boolean; by?: string }
type Found = { text: string; until: string | null };

export interface IgDeps {
  fetch: Fetch; token: string; via: string; username: string;
  model: ModelClient; modelName: string; store: Store; now(): Date;
  /** Что бот уже знает (правила, частые вопросы, меню) текстом: модель берёт из поста только новое. */
  menuText(): Promise<string>;
  /** Сообщение в группу с кнопками. */
  ask(text: string, keyboard: unknown): Promise<void>;
}

const GRAPH = "https://graph.facebook.com/v26.0";
const LOOK_BACK_DAYS = 14;   // первый запуск и пропущенное: посты не старше двух недель
const NO_DATE_DAYS = 30;     // срок в посте не назван - бот говорит об этом 30 дней с публикации
const MAX_IMAGES = 4;
const day = 86400e3;
export const localDay = (d: Date) => new Date(d.getTime() + 5 * 3600e3).toISOString().slice(0, 10);
const dm = (iso: string) => `${iso.slice(8, 10)}.${iso.slice(5, 7)}`;

/** Включённое и ещё действующее на сегодня (по Темиртау). */
export function activePromos(all: Promo[] | null, now: Date): Promo[] {
  const today = localDay(now);
  return (all ?? []).filter((p) => (p.until ? p.until >= today : Date.parse(p.posted) + NO_DATE_DAYS * day >= now.getTime()));
}

/** Раздел системной части бота. Пусто - раздела нет. */
export function promosText(list: Promo[]): string {
  if (!list.length) return "";
  return "Это подтвердила Енешка: можно рассказывать клиенту и называть эти цены. Позиции, которой нет в меню, в корзину не добавить - " +
    "если клиент хочет её заказать, запиши, что он хочет, и вызови handoff.\n" +
    list.map((p) => `• ${p.text.replace(/\n+/g, "; ")}${p.until ? ` (действует до ${dm(p.until)})` : ""}`).join("\n");
}

const PROMPT = (today: string, menu: string, active: string) => `Ты читаешь публикацию в Instagram пекарни «Енешка» (Темиртау).
Выдели только то, что должен знать ИИ-помощник, который принимает заказы в WhatsApp:
- акция, скидка, подарок, сет и его состав с ценой, праздничное предложение и срок брони, новая позиция;
- цена, которая отличается от меню ниже (назови обе), новые условия доставки, оплаты, адрес.
Обычная реклама позиции по цене как в меню, атмосферный текст, призывы, хештеги, адреса магазинов-партнёров - не нужны.
То, что бот уже знает (правила, частые вопросы и меню ниже) или что уже включено, повторно не нужно.
Если в публикации нет ничего сверх этого - useful: false.
Сегодня ${today}. Ответ - только JSON без пояснений:
{"useful": true|false, "text": "1-4 короткие строки фактов для помощника, цены как в публикации", "until": "YYYY-MM-DD - последний день, если в публикации сказан срок, иначе null"}

# Что бот уже знает
${menu}

# Уже включено
${active || "ничего"}`;

export class Instagram {
  constructor(private d: IgDeps) {}

  private async get(path: string, fields: string): Promise<Record<string, unknown>> {
    const url = `${GRAPH}/${path}?fields=${encodeURIComponent(fields)}&access_token=${encodeURIComponent(this.d.token)}`;
    const r = await this.d.fetch(url);
    const j = await r.json().catch(() => ({}));
    // текст ошибки Graph токена не содержит; адрес запроса (с токеном) в ошибку не кладём
    if (!r.ok || j.error) throw new Error(`Instagram ${r.status}: ${j.error?.message ?? "нет ответа"}`);
    return j;
  }

  async posts(): Promise<IgMedia[]> {
    const j = await this.get(this.d.via, `business_discovery.username(${this.d.username})` +
      "{media.limit(12){id,caption,timestamp,permalink,media_type,media_url,children{media_url,media_type}}}");
    const bd = j.business_discovery as { media?: { data?: IgMedia[] } } | undefined;
    return bd?.media?.data ?? [];
  }
  /** Сторис - только когда IG_VIA_ID и есть аккаунт Енешки. Чужому аккаунту Graph их не отдаёт: тогда пусто. */
  async stories(): Promise<IgMedia[]> {
    try { return ((await this.get(`${this.d.via}/stories`, "id,caption,timestamp,permalink,media_type,media_url")).data as IgMedia[]) ?? []; }
    catch { return []; }
  }

  /** Модель: что из публикации нужно помощнику. null - ничего. Картинки не загрузились у API - повтор по одной подписи. */
  async extract(m: IgMedia, active: Promo[]): Promise<Found | null> {
    const images = (m.children?.data ?? [m]).filter((x) => x.media_type === "IMAGE" && x.media_url).slice(0, MAX_IMAGES)
      .map((x) => ({ type: "image", source: { type: "url", url: x.media_url } }));
    const text = `Публикация от ${localDay(new Date(m.timestamp))}${m.media_type === "VIDEO" ? " (видео, читай подпись)" : ""}.\nПодпись:\n${m.caption?.trim() || "(без подписи)"}`;
    const system = PROMPT(localDay(this.d.now()), await this.d.menuText(), active.map((p) => "• " + p.text).join("\n"));
    const ask = (withImages: boolean) => this.d.model.create({ model: this.d.modelName, max_tokens: 1200, system,
      messages: [{ role: "user", content: [...(withImages ? images : []), { type: "text", text }] }] });
    let r;
    try { r = await ask(images.length > 0); }
    catch (e) { if (!images.length) throw e; r = await ask(false); }
    const out = r.content.filter((b: Block) => b.type === "text").map((b: Block) => String(b.text)).join("").trim();
    const json = out.slice(out.indexOf("{"), out.lastIndexOf("}") + 1);
    let v: { useful?: boolean; text?: string; until?: string | null };
    try { v = JSON.parse(json); } catch { throw new Error("модель вернула не JSON: " + out.slice(0, 120)); }
    if (!v.useful || !v.text?.trim()) return null;
    const until = typeof v.until === "string" && /^\d{4}-\d{2}-\d{2}$/.test(v.until) ? v.until : null;
    return { text: v.text.trim(), until };
  }

  /** Раз в час: новые посты и сторис -> вопрос в группу. Сколько вопросов задано. */
  async poll(): Promise<number> {
    const now = this.d.now();
    const media = [...(await this.posts()), ...(await this.stories()).map((s) => ({ ...s, story: true }))]
      .sort((a, b) => Date.parse(a.timestamp) - Date.parse(b.timestamp));
    const seen = new Set((await this.d.store.getState<string[]>("ig_seen")) ?? []);
    const remember = () => this.d.store.setState("ig_seen", [...seen].slice(-300));
    let asked = 0;
    for (const m of media) {
      if (seen.has(m.id)) continue;
      if (Date.parse(m.timestamp) < now.getTime() - LOOK_BACK_DAYS * day) { seen.add(m.id); continue; }
      const active = activePromos(await this.d.store.getState<Promo[]>("ig_promos"), now);
      const f = await this.extract(m, active);   // сбой - пост не отмечен, повтор через час
      if (f) {
        const story = "story" in m;
        const p: Promo = { id: m.id, text: f.text, until: f.until, posted: m.timestamp, link: m.permalink ?? "", ...(story ? { story } : {}) };
        await this.d.store.setState(`ig_pending:${m.id}`, p);
        await this.d.ask(askText(p), { inline_keyboard: [[{ text: "Включить", callback_data: `ig:y:${m.id}` }, { text: "Не надо", callback_data: `ig:n:${m.id}` }]] });
        asked++;
      }
      seen.add(m.id);
      await remember();
    }
    await remember();
    return asked;
  }

  /** Кнопка в группе. yes - включить в ответы бота, иначе забыть. Ответ - строка под сообщением. */
  async decide(id: string, yes: boolean, by: string): Promise<string> {
    const p = await this.d.store.getState<Promo>(`ig_pending:${id}`);
    if (!p) return "Уже решено раньше";
    await this.d.store.setState(`ig_pending:${id}`, null);
    if (!yes) return `Не включено (${by})`;
    const now = this.d.now();
    const list = activePromos(await this.d.store.getState<Promo[]>("ig_promos"), now).filter((x) => x.id !== id);
    list.push({ ...p, by });
    await this.d.store.setState("ig_promos", list);
    return `Включено в ответы бота (${by})`;
  }

  /** Убрать включённое (команда /akcii, кнопка «Убрать»). */
  async remove(id: string, by: string): Promise<string> {
    const all = (await this.d.store.getState<Promo[]>("ig_promos")) ?? [];
    if (!all.some((x) => x.id === id)) return "Уже убрано";
    await this.d.store.setState("ig_promos", all.filter((x) => x.id !== id));
    return `Убрано из ответов бота (${by})`;
  }

  /** Что бот сейчас знает из Instagram: текст и кнопки «Убрать». */
  async list(): Promise<{ text: string; keyboard: unknown }> {
    const act = activePromos(await this.d.store.getState<Promo[]>("ig_promos"), this.d.now());
    if (!act.length) return { text: "Из Instagram бот сейчас ничего не рассказывает.", keyboard: { inline_keyboard: [] } };
    return {
      text: "Бот рассказывает клиентам:\n\n" + act.map((p, i) => `${i + 1}. ${p.text}${p.until ? ` (до ${dm(p.until)})` : ""}`).join("\n\n"),
      keyboard: { inline_keyboard: act.map((p, i) => [{ text: `Убрать ${i + 1}`, callback_data: `ig:x:${p.id}` }]) },
    };
  }
}

export function askText(p: Promo): string {
  return [`Instagram Енешки, ${p.story ? "сторис" : "пост"} от ${dm(localDay(new Date(p.posted)))}:`, "", p.text, "",
    p.until ? `Действует до ${dm(p.until)}.` : `Срок в публикации не назван: бот будет говорить об этом ${NO_DATE_DAYS} дней.`,
    p.link, "", "Включить в ответы бота?"].filter((x) => x !== undefined).join("\n");
}
