// Первый этап запуска (11.12.2026): бот представляется ИИ-помощником, о каждой передаче разговора продавцу
// узнаёт Telegram-группа, карточки без /here идут в группу сводки СММ.
import { assert, assertEquals } from "@std/assert";
import { handleTurn } from "../src/dialog.ts";
import { Cards } from "../src/telegram.ts";
import { MemStore } from "../src/store.ts";
import { introText, sellerNote } from "../src/templates.ts";
import { deps, MENU, newDialog, ScriptModel, text, tool } from "./fakes.ts";

const INTRO = "Здравствуйте! Я ИИ-помощник Енешки.";
const withIntro = (d: ReturnType<typeof deps>, kz = "") =>
  d.uchetF.menuData = { ...MENU, settings: { ...MENU.settings, client_bot_intro_ru: INTRO, client_bot_intro_kz: kz } };

Deno.test("представление: первым сообщением разговора, второй ход - без него", async () => {
  const m = new ScriptModel([{ content: [text("Что желаете?")], stop_reason: "end_turn" }, { content: [text("Есть.")], stop_reason: "end_turn" }]);
  const d = deps(m); withIntro(d);
  const st = await handleTurn(d, newDialog(), "привет", false);
  await handleTurn(d, st, "манты есть?", false);
  assertEquals(d.uzelF.sent.map((x) => x.text), [INTRO, "Что желаете?", "Есть."]);
  const sys1 = JSON.stringify(m.requests[0]), sys2 = JSON.stringify((m.requests[1] as Record<string, unknown>).messages);
  assert(sys1.includes("Не здоровайся"), "модель знает, что приветствие ушло");
  assertEquals(sys2.split("Не здоровайся").length, 2, "во втором ходе новой подсказки нет");
});

Deno.test("представление: идёт и перед итогом из инструмента, а не после него", async () => {
  const m = new ScriptModel([
    { content: [tool("t1", "cart_set", { item_code: "M1", qty: 2 }), tool("t2", "order_details", { kind: "pickup", for_date: "2026-10-18", ready_by: "12:00", address: null, client_name: null, point_id: null })], stop_reason: "tool_use" },
    { content: [tool("t3", "order_summary", {})], stop_reason: "tool_use" },
  ]);
  const d = deps(m); withIntro(d);
  await handleTurn(d, newDialog(), "2 кг мант на завтра к 12, сама заберу", false);
  assertEquals(d.uzelF.sent[0].text, INTRO);
  assert(d.uzelF.sent[1].text.includes("проверьте заказ"), d.uzelF.sent[1]?.text);
  assertEquals(d.uzelF.sent.length, 2);
});

Deno.test("представление: без настройки молчит о себе; казахского нет - русский текст", () => {
  assertEquals(introText(MENU.settings, "ru"), "");
  assertEquals(introText({ client_bot_intro_ru: INTRO }, "kz"), INTRO);
  assertEquals(introText({ client_bot_intro_ru: INTRO, client_bot_intro_kz: "Сәлем!" }, "kz"), "Сәлем!");
});

Deno.test("передача продавцу: в группу уходит номер, wa.me и причина; жалоба помечена", async () => {
  const m = new ScriptModel([{ content: [tool("h", "handoff", { reason: "привезли холодное", kind: "complaint" })], stop_reason: "tool_use" }]);
  const d = deps(m); const said: string[] = [];
  d.notify = (t) => { said.push(t); return Promise.resolve(); };
  await handleTurn(d, newDialog(), "привезли холодное", false);
  assertEquals(said.length, 1);
  for (const s of ["Айгуль", "+77011234567", "wa.me/77011234567", "жалоба: привезли холодное"]) assert(said[0].includes(s), said[0]);
  assertEquals(d.uzelF.handoffs.length, 1);
});

Deno.test("передача продавцу: сбой модели - группа тоже знает; сбой Telegram не мешает передаче", async () => {
  const m = { create: () => Promise.reject(Object.assign(new Error("400"), { status: 400 })) };
  const d = deps(m); const said: string[] = [];
  d.notify = (t) => { said.push(t); return Promise.reject(new Error("telegram 429")); };
  await handleTurn(d, newDialog(), "привет", false);
  assertEquals(d.uzelF.handoffs.map((h) => h.reason), ["бот не справился"]);
  assert(said[0]?.includes("бот не справился"), said[0]);
});

Deno.test("оповещение: скрытый номер - без wa.me", () => {
  const t = sellerNote(null, null, "скрытый номер");
  assert(t.includes("номер скрыт") && !t.includes("wa.me"), t);
});

Deno.test("группа: без /here сообщения идут в группу сводки СММ, /here - важнее", async () => {
  const calls: Record<string, unknown>[] = [];
  const store = new MemStore();
  const cards = new Cards({ tg: { call: (_m: string, p: Record<string, unknown>) => { calls.push(p); return Promise.resolve({} as never); } }, uchet: {} as never, store, ownerId: 42 });
  await cards.say("раз");
  assertEquals(calls.length, 0);
  await store.setState("smm_chat", -555);
  await cards.say("два");
  await store.setState("tg_group", -777);
  await cards.say("три");
  assertEquals(calls.map((c) => c.chat_id), [-555, -777]);
});
