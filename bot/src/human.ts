// Кто ответил клиенту: человек или автоответ WhatsApp Business. Автоответ уходит с телефона (phone_echo) сам, через
// 3-5 секунд после первого сообщения клиента (Енешка, 12-13.12.2026), и «Узел» не отличает его от ответа продавца.
import type { UzelMessage } from "./uzel.ts";

const AUTHORS = new Set(["operator", "phone_echo"]);
/** Чат, в котором человек отвечал не раньше этого срока, ведёт человек: бот в него сам не вступает. */
export const HUMAN_HOLD_MS = 12 * 3600e3;
// За 7 секунд человек не успеет открыть новый чат и набрать 15 знаков
const AUTO_MAX_MS = 7_000, AUTO_MIN_LEN = 15;
export const msgTime = (m: UzelMessage) => Date.parse(m.occurredAt ?? m.createdAt ?? "") || 0;

/** По каждому сообщению: ответ ли это человека. История - от старых к новым. */
export function humanFlags(msgs: UzelMessage[]): boolean[] {
  let lastHuman = -Infinity;
  return msgs.map((m, i) => {
    if (m.direction !== "out" || !AUTHORS.has(m.author ?? "")) return false;
    const prev = msgs[i - 1], t = msgTime(m);
    const auto = m.author === "phone_echo" && m.type === "text" && !m.attachment && (m.text ?? "").trim().length >= AUTO_MIN_LEN &&
      prev?.direction === "in" && t - msgTime(prev) <= AUTO_MAX_MS && t - lastHuman > HUMAN_HOLD_MS;
    if (!auto) lastHuman = t;
    return !auto;
  });
}
