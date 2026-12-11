// «Узел» может не принять передачу продавцу: ключ без отметки «бот» (403 not_bot_key), сбой сети. Тогда пауза в «Узле»
// не встаёт, и на следующее сообщение бот ответил бы клиенту, которому только что написал «передаю продавцу».
// Своя пауза в bot.state держит бота молчащим в этом диалоге; отказ - в журнал.
import type { Store } from "./store.ts";

export const LOCAL_PAUSE_MS = 12 * 3600e3;
export const localPauseKey = (id: string) => `handoff_failed:${id}`;

export function guardHandoff<U extends { send(d: string, t: string): Promise<{ ok: boolean; code?: string }>; handoff(d: string, r: string): Promise<boolean> }>(
  uzel: U, store: Store, now: () => Date) {
  return {
    send: (d: string, t: string) => uzel.send(d, t),
    handoff: async (d: string, r: string) => {
      let ok = false;
      try { ok = await uzel.handoff(d, r); } catch { ok = false; }
      if (!ok) {
        await store.setState(localPauseKey(d), now().toISOString());
        await store.journal("error", d, "«Узел» не принял передачу продавцу (ключ без отметки «бот»?) - бот молчит в этом диалоге 12 ч");
      }
      return ok;
    },
  };
}

export async function locallyPaused(store: Store, id: string, now: () => Date): Promise<boolean> {
  const at = await store.getState<string>(localPauseKey(id));
  return !!at && now().getTime() - Date.parse(at) < LOCAL_PAUSE_MS;
}
