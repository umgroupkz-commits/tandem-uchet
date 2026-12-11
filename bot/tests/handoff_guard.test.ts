// «Узел» не принял передачу (ключ без отметки «бот» - 403 not_bot_key): бот пишет в журнал и молчит в диалоге 12 ч.
import { assert, assertEquals } from "@std/assert";
import { guardHandoff, locallyPaused } from "../src/handoff.ts";
import { MemStore } from "../src/store.ts";

const T0 = new Date("2026-12-11T15:00:00Z");
const fake = (ok: boolean | "throw") => ({ send: () => Promise.resolve({ ok: true }),
  handoff: () => ok === "throw" ? Promise.reject(new Error("сеть")) : Promise.resolve(ok) });

Deno.test("передача не принята: своя пауза 12 ч и запись в журнал", async () => {
  for (const v of [false, "throw"] as const) {
    const store = new MemStore();
    const g = guardHandoff(fake(v), store, () => T0);
    assertEquals(await g.handoff("d1", "жалоба"), false);
    assert(await locallyPaused(store, "d1", () => T0));
    assert(await locallyPaused(store, "d1", () => new Date(T0.getTime() + 11 * 3600e3)));
    assert(!await locallyPaused(store, "d1", () => new Date(T0.getTime() + 13 * 3600e3)));
    assert(!await locallyPaused(store, "d2", () => T0), "другие диалоги не трогаются");
    assert(store.log.some((l) => l.startsWith("error d1") && l.includes("не принял передачу")), store.log.join("\n"));
  }
});

Deno.test("передача принята: своей паузы нет", async () => {
  const store = new MemStore();
  assertEquals(await guardHandoff(fake(true), store, () => T0).handoff("d1", "человек"), true);
  assert(!await locallyPaused(store, "d1", () => T0));
});
