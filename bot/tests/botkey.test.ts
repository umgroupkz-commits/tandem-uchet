// Отметка «это бот» на ключе «Узла»: без неё бот молчит (11.12.2026, «Узел» - пауза от человека и handoff требуют отметки).
import { assert, assertEquals } from "@std/assert";
import { BotKeyCheck } from "../src/botkey.ts";
import { UzelClient } from "../src/uzel.ts";
import { MemStore } from "../src/store.ts";

const fetchOf = (status: number, body: unknown) => (() => Promise.resolve(new Response(JSON.stringify(body), { status }))) as unknown as typeof fetch;

Deno.test("uzel: isBotKey - из GET /v1/webhook; нет вебхука или не 200 - не узнать", async () => {
  assertEquals(await new UzelClient("https://u", "k", fetchOf(200, { data: { url: "x", isBot: true } })).isBotKey(), true);
  assertEquals(await new UzelClient("https://u", "k", fetchOf(200, { data: { url: "x", isBot: false } })).isBotKey(), false);
  assertEquals(await new UzelClient("https://u", "k", fetchOf(200, { data: null })).isBotKey(), null);
  assertEquals(await new UzelClient("https://u", "k", fetchOf(401, { error: "нет" })).isBotKey(), null);
});

Deno.test("отметка ключа: до проверки и без отметки - молчать; строка в журнале только при смене", async () => {
  const store = new MemStore();
  let v: boolean | null = false;
  const c = new BotKeyCheck({ uzel: { isBotKey: () => Promise.resolve(v) }, store });
  assertEquals(c.isBot, false, "до первой проверки - молчать");
  await c.refresh(); await c.refresh();
  assertEquals(c.isBot, false);
  assertEquals(store.log.filter((l) => l.includes("НЕ отмечен")).length, 1);
  v = true; await c.refresh();
  assertEquals(c.isBot, true);
  v = null; await c.refresh();
  assertEquals(c.isBot, true, "«Узел» не ответил - прежнее значение");
  v = false; await c.refresh();
  assertEquals(c.isBot, false, "сняли отметку - бот замолкает сам");
  assertEquals(store.log.filter((l) => l.includes("НЕ отмечен")).length, 2);
});

Deno.test("отметка ключа: сбой запроса - не падает, не меняет", async () => {
  const c = new BotKeyCheck({ uzel: { isBotKey: () => Promise.reject(new Error("сеть")) }, store: new MemStore() });
  assertEquals(await c.refresh(), false);
  assert(!c.isBot);
});
