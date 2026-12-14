import { assertEquals } from "@std/assert";
import { humanFlags } from "../src/human.ts";
import type { UzelMessage } from "../src/uzel.ts";

const AUTO = "КАРАГАНДА ДОСТАВКА -БЕСПЛАТНО ОТ 25000ТГ";
const m = (direction: "in" | "out", txt: string | null, at: string, author: string, type = "text"): UzelMessage =>
  ({ id: at, direction, type, text: txt, author, attachment: null, occurredAt: at });
const T = (hms: string) => `2026-12-13T${hms}Z`;

Deno.test("человек: автоответ через 3-5 секунд после первого сообщения - не человек", () => {
  assertEquals(humanFlags([m("in", "Здравствуйте", T("07:00:00"), "client"), m("out", AUTO, T("07:00:05"), "phone_echo")]), [false, false]);
});
Deno.test("человек: ответ через полминуты, из окна «Узла», коротко или голосом - человек", () => {
  const first = m("in", "Здравствуйте", T("07:00:00"), "client");
  assertEquals(humanFlags([first, m("out", AUTO, T("07:00:30"), "phone_echo")]), [false, true]);
  assertEquals(humanFlags([first, m("out", AUTO, T("07:00:03"), "operator")]), [false, true]);
  assertEquals(humanFlags([first, m("out", "Да, есть", T("07:00:04"), "phone_echo")]), [false, true]);
  assertEquals(humanFlags([first, m("out", null, T("07:00:04"), "phone_echo", "voice")]), [false, true]);
});
Deno.test("человек: в живом разговоре быстрый длинный ответ - человек", () => {
  assertEquals(humanFlags([m("in", "Здравствуйте", T("07:00:00"), "client"), m("out", "Здравствуйте, слушаю вас", T("07:01:00"), "phone_echo"),
    m("in", "есть манты?", T("07:02:00"), "client"), m("out", "Сегодня только с говядиной остались", T("07:02:03"), "phone_echo")]),
    [false, true, false, true]);
});
Deno.test("человек: продавец написал первым, бот (program) - не человек", () => {
  assertEquals(humanFlags([m("out", "Добрый день, заказ готов", T("07:00:00"), "phone_echo"), m("out", "Чем помочь?", T("07:00:02"), "program")]), [true, false]);
});
