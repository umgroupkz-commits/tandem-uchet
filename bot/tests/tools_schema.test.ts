// Схемы инструментов: API с декабря 2026 отклоняет enum рядом со списком типов (["string", "null"]) - весь
// запрос падает с 400, и бот на любое сообщение отвечает «передаю продавцу». Такое поле пишется через anyOf.
import { assert } from "@std/assert";
import { TOOLS } from "../src/tools.ts";

function walk(node: unknown, path: string, bad: string[]) {
  if (!node || typeof node !== "object") return;
  const o = node as Record<string, unknown>;
  if (Array.isArray(o.type) && Array.isArray(o.enum)) bad.push(path);
  for (const [k, v] of Object.entries(o)) walk(v, `${path}.${k}`, bad);
}

Deno.test("схемы инструментов: нет enum рядом со списком типов", () => {
  const bad: string[] = [];
  for (const t of TOOLS) walk(t.input_schema, t.name, bad);
  assert(bad.length === 0, "enum при type-списке: " + bad.join(", "));
});
