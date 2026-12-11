// Ключ бота в «Узле» должен быть отмечен владельцем «это бот»: без отметки «Узел» не ставит боту паузу, когда менеджер
// отвечает сам или берёт диалог, и не принимает handoff (403 not_bot_key) - бот писал бы поверх менеджера. Бот
// проверяет отметку при старте и раз в час (GET /v1/webhook, isBot) и без неё молчит. Не узнали - тоже молчит:
// первая проверка ещё не прошла или «Узел» не ответил - прежнее значение, а до первого ответа - «нет».
import type { Store } from "./store.ts";

export class BotKeyCheck {
  private ok = false;
  private said: boolean | null = null;   // что последним записано в журнал: строка только при смене
  constructor(private d: { uzel: { isBotKey(): Promise<boolean | null> }; store: Pick<Store, "journal">; notify?(t: string): Promise<void> }) {}
  get isBot() { return this.ok; }
  async refresh(): Promise<boolean> {
    let v: boolean | null = null;
    try { v = await this.d.uzel.isBotKey(); } catch { v = null; }
    if (v === null) return this.ok;   // не узнали - не меняем
    this.ok = v;
    if (this.said !== v) {
      this.said = v;
      const t = v ? "ключ «Узла» отмечен как бот - боту можно отвечать (если не велят молчать настройки)"
        : "ключ «Узла» НЕ отмечен как бот - бот молчит: «Узел» не остановит его, когда отвечает менеджер. Окно «Узла» → Настройки → Ключи для программ → «Отметить как бот»";
      await this.d.store.journal(v ? "start" : "error", null, t).catch(() => {});
    }
    return v;
  }
}
