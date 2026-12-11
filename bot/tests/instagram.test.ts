import { assert, assertEquals } from "@std/assert";
import { activePromos, Instagram, type Promo, promosText } from "../src/instagram.ts";
import { MemStore } from "../src/store.ts";
import { Cards } from "../src/telegram.ts";
import { handleTurn } from "../src/dialog.ts";
import { FakeUchet, FakeUzel } from "./fakes.ts";
import type { DialogState } from "../src/types.ts";

const NOW = new Date("2026-12-11T10:00:00Z");
const post = (id: string, daysAgo: number, caption = "Сет №1 - 7 990 ₸", over: Record<string, unknown> = {}) =>
  ({ id, caption, timestamp: new Date(NOW.getTime() - daysAgo * 86400e3).toISOString(), permalink: `https://instagram.com/p/${id}`,
    media_type: "IMAGE", media_url: `https://cdn/${id}.jpg`, ...over });

function setup(opts: { posts?: unknown[]; stories?: unknown[] | "error"; answer?: string; failImages?: boolean } = {}) {
  const store = new MemStore(), asks: { text: string; kb: unknown }[] = [], urls: string[] = [], modelCalls: Record<string, unknown>[] = [];
  const fetch = (url: string) => {
    urls.push(url);
    if (url.includes("/stories")) return Promise.resolve(opts.stories === "error"
      ? new Response(JSON.stringify({ error: { message: "not owner" } }), { status: 400 })
      : Response.json({ data: opts.stories ?? [] }));
    return Promise.resolve(Response.json({ business_discovery: { media: { data: opts.posts ?? [] } } }));
  };
  const model = { create: (p: Record<string, unknown>) => {
    modelCalls.push(p);
    const msg = (p.messages as { content: { type: string }[] }[])[0].content;
    if (opts.failImages && msg.some((b) => b.type === "image")) return Promise.reject(new Error("image fetch failed"));
    return Promise.resolve({ content: [{ type: "text", text: opts.answer ?? '{"useful": true, "text": "Сет №1 за 7 990 ₸", "until": "2026-12-25"}' }], stop_reason: "end_turn" });
  } };
  const ig = new Instagram({ fetch, token: "TOKEN-SECRET", via: "111", username: "eneshka.tmr", model, modelName: "m", store, now: () => NOW,
    menuText: () => Promise.resolve("• [P1] Пирог — 4 550 ₸"), ask: (text, kb) => { asks.push({ text, kb }); return Promise.resolve(); } });
  return { ig, store, asks, urls, modelCalls };
}

Deno.test("instagram: новый пост -> вопрос в группу с кнопками, пост отмечен; второй опрос молчит", async () => {
  const s = setup({ posts: [post("A", 1)] });
  assertEquals(await s.ig.poll(), 1);
  assertEquals(s.asks.length, 1);
  assert(s.asks[0].text.includes("Сет №1 за 7 990 ₸") && s.asks[0].text.includes("до 25.12") && s.asks[0].text.includes("Включить в ответы бота?"));
  assert(JSON.stringify(s.asks[0].kb).includes("ig:y:A") && JSON.stringify(s.asks[0].kb).includes("ig:n:A"));
  assertEquals(await s.ig.poll(), 0);
  assertEquals(s.modelCalls.length, 1);
  assert(s.urls[0].includes("business_discovery.username(eneshka.tmr)"));
});

Deno.test("instagram: старые посты (больше 14 дней) не разбираются, а отмечаются", async () => {
  const s = setup({ posts: [post("OLD", 20)] });
  assertEquals(await s.ig.poll(), 0);
  assertEquals(s.modelCalls.length, 0);
  assert(((await s.store.getState<string[]>("ig_seen")) ?? []).includes("OLD"));
});

Deno.test("instagram: обычный пост (useful=false) - без вопроса", async () => {
  const s = setup({ posts: [post("B", 1)], answer: '{"useful": false, "text": "", "until": null}' });
  assertEquals(await s.ig.poll(), 0);
  assertEquals(s.asks.length, 0);
});

Deno.test("instagram: картинки не загрузились у API - повтор по одной подписи", async () => {
  const s = setup({ posts: [post("C", 1)], failImages: true });
  assertEquals(await s.ig.poll(), 1);
  assertEquals(s.modelCalls.length, 2);
});

Deno.test("instagram: сбой модели - пост не отмечен, повтор при следующем опросе", async () => {
  const s = setup({ posts: [post("D", 1, "x", { media_type: "VIDEO", media_url: undefined })], answer: "не json" });
  let err = "";
  try { await s.ig.poll(); } catch (e) { err = String(e); }
  assert(err.includes("не JSON"));
  assert(!((await s.store.getState<string[]>("ig_seen")) ?? []).includes("D"));
});

Deno.test("instagram: ошибка Graph не выдаёт токен", async () => {
  const store = new MemStore();
  const ig = new Instagram({ fetch: () => Promise.resolve(new Response(JSON.stringify({ error: { message: "Invalid OAuth" } }), { status: 400 })),
    token: "TOKEN-SECRET", via: "111", username: "eneshka.tmr", model: { create: () => Promise.reject(new Error("-")) }, modelName: "m", store,
    now: () => NOW, menuText: () => Promise.resolve(""), ask: () => Promise.resolve() });
  let err = "";
  try { await ig.poll(); } catch (e) { err = String(e); }
  assert(err.includes("Invalid OAuth") && !err.includes("TOKEN-SECRET"));
});

Deno.test("instagram: сторис чужого аккаунта (ошибка) не мешают постам", async () => {
  const s = setup({ posts: [post("E", 1)], stories: "error" });
  assertEquals(await s.ig.poll(), 1);
});

Deno.test("instagram: сторис своего аккаунта тоже разбираются и подписаны «сторис»", async () => {
  const s = setup({ stories: [post("S1", 0.2)] });
  assertEquals(await s.ig.poll(), 1);
  assert(s.asks[0].text.includes("сторис"));
});

Deno.test("instagram: «Включить» кладёт в ответы бота, «Не надо» - нет, повторное нажатие - «Уже решено»", async () => {
  const s = setup({ posts: [post("A", 1), post("B", 2)] });
  await s.ig.poll();
  assert((await s.ig.decide("A", true, "Андрей")).startsWith("Включено"));
  assert((await s.ig.decide("B", false, "Андрей")).startsWith("Не включено"));
  assertEquals(await s.ig.decide("A", true, "Андрей"), "Уже решено раньше");
  const list = await s.store.getState<Promo[]>("ig_promos");
  assertEquals(list?.map((p) => p.id), ["A"]);
  assert((await s.ig.remove("A", "Андрей")).startsWith("Убрано"));
  assertEquals((await s.store.getState<Promo[]>("ig_promos"))?.length, 0);
});

Deno.test("instagram: срок - по дате из поста, без даты - 30 дней с публикации", () => {
  const p = (id: string, until: string | null, daysAgo: number): Promo => ({ id, text: id, until, posted: new Date(NOW.getTime() - daysAgo * 86400e3).toISOString(), link: "" });
  const act = activePromos([p("ends-today", "2026-12-11", 5), p("ended", "2026-12-10", 5), p("no-date-fresh", null, 29), p("no-date-old", null, 31)], NOW);
  assertEquals(act.map((x) => x.id), ["ends-today", "no-date-fresh"]);
  assert(promosText(act).includes("действует до 11.12"));
  assertEquals(promosText([]), "");
});

Deno.test("telegram: кнопка Instagram - только команде, сообщение дополняется решением", async () => {
  const calls: { method: string; p: Record<string, unknown> }[] = [];
  const tg = { call: (method: string, p: Record<string, unknown>) => { calls.push({ method, p }); return Promise.resolve({ message_id: 1 } as never); } };
  const decided: unknown[] = [];
  const ig = { decide: (id: string, yes: boolean, by: string) => { decided.push([id, yes, by]); return Promise.resolve("Включено в ответы бота (Мария)"); },
    remove: () => Promise.resolve(""), list: () => Promise.resolve({ text: "", keyboard: {} }) };
  const store = new MemStore(); await store.setState("team", [{ id: 5, name: "Мария" }]);
  const cards = new Cards({ tg, uchet: {} as never, store, ownerId: 42, ig });
  const cb = (from: number) => ({ callback_query: { id: "q", from: { id: from, first_name: "Х" }, data: "ig:y:A1", message: { message_id: 9, chat: { id: -100 }, text: "Пост" } } });
  await cards.onUpdate(cb(999));
  assertEquals(decided.length, 0);
  await cards.onUpdate(cb(5));
  assertEquals(decided, [["A1", true, "Мария"]]);
  const edit = calls.find((c) => c.method === "editMessageText")!;
  assertEquals(edit.p.text, "Пост\n\nВключено в ответы бота (Мария)");
});

Deno.test("диалог: включённая акция попадает в системную часть бота", async () => {
  const store = new MemStore();
  await store.setState("ig_promos", [{ id: "A", text: "Сет №1 за 7 990 ₸", until: "2026-12-25", posted: NOW.toISOString(), link: "" }]);
  let system = "";
  const model = { create: (p: Record<string, unknown>) => { system = JSON.stringify(p.system); return Promise.resolve({ content: [{ type: "text", text: "Да" }], stop_reason: "end_turn" }); } };
  const st: DialogState = { dialog_id: "d", phone: "77010000000", name: null, lang: "ru", stage: "talk", cart: [], details: {}, convo: [],
    last_activity: NOW.toISOString() } as unknown as DialogState;
  await handleTurn({ uchet: new FakeUchet() as never, uzel: new FakeUzel(), store, model, modelName: "m", now: () => NOW, uuid: () => "u" }, st, "Есть акции?", false);
  assert(system.includes("Акции и предложения из Instagram Енешки") && system.includes("Сет №1 за 7 990 ₸"));
});
