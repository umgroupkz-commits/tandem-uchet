// Вызовы бэк-офиса: токен сессии в payload, хранение сессии в localStorage.
export const BUILD = 46;
// Без config.js (не загрузился): на GitHub Pages - тестовая база Supabase, на любом другом адресе - сервер на том же
// адресе (рабочий прокси и стенды отдают экраны и API вместе). Раньше запасным везде был Supabase, и рабочий экран
// без config.js молча писал бы в тестовую базу (ревизия 22.11.2026).
const API = (typeof window !== "undefined" && (window.TANDEM_API_URL || (/\.github\.io$/.test(location.hostname) ? "https://qeehxcnnuzuwskznhdyg.supabase.co/functions/v1/uchet" : location.origin + "/"))) || "https://qeehxcnnuzuwskznhdyg.supabase.co/functions/v1/uchet";   // адрес меняется в config.js
const KEY = "tandem_office";
const TIMEOUT_MS = 20000;
// Долгие действия (пересчёт продаж «готовым со склада», «Провести продажи за период», документы
// по плану) сервер может считать дольше 20 с: им вызывающий передаёт {timeout: LONG_MS}.
export const LONG_MS = 120000;
let S = null;

export function session() {
  if (S) return S;
  try { S = JSON.parse(localStorage.getItem(KEY) || "null"); } catch { S = null; }
  return S;
}
export function setSession(s) {
  S = s;
  try { s ? localStorage.setItem(KEY, JSON.stringify(s)) : localStorage.removeItem(KEY); } catch {}
}
export function can(section, action) {
  const s = session();
  return !!(s && s.permissions && s.permissions.includes(section + ":" + action));
}
// Сколько цифр нужно PIN роли: администратору, собственнику и бухгалтерам - от 6, остальным - от 4. Сервер проверяет
// так же (tandem.pin_min, 0084).
export const pinMin = (role) => (["admin", "owner", "accountant", "techbuh"].includes(role) ? 6 : 4);

// api() не бросает исключений: обрыв связи и таймаут (20 с, или opts.timeout мс у долгих действий)
// возвращаются ответом {ok:false, error:'network'} — его, как и любой отказ сервера, экраны
// показывают текстом. Раньше fetch падал исключением, кнопки молча ничего не делали, и было
// непонятно, сохранилось ли.
// Протухшая сессия (unauthorized) больше не перезагружает страницу: api() шлёт событие
// tandem:unauthorized, бэк-офис показывает поверх окно входа, а введённое в формах остаётся.
// Страницу открыли до выкладки, а раздел загрузился после неё - у раздела свой экземпляр этого модуля, и после повторного
// входа в нём остаётся прежняя сессия (окно входа появлялось снова и снова, до F5). Новую сессию того же человека в той же
// роли берём из localStorage и повторяем запрос; чужую - нет.
function renewed(used) {
  let f = null; try { f = JSON.parse(localStorage.getItem(KEY) || "null"); } catch {}
  if (!f || !f.token || f.token === used || !f.user || !S || !S.user || f.user.id !== S.user.id || f.user.role !== S.user.role) return false;
  S = f; return true;
}
// opts.quiet — фоновый запрос (счётчик новых замечаний раз в 10 минут): протухшая сессия не поднимает
// окно входа сама по себе, его покажет первое действие человека.
export async function api(action, payload, opts) {
  const body = { action: "office_" + action, payload: { ...(payload || {}) } };
  const s = session();
  if (s && s.token && !body.payload.token) body.payload.token = s.token;
  const ms = opts && Number(opts.timeout) > 0 ? Number(opts.timeout) : TIMEOUT_MS;
  const ctl = typeof AbortController !== "undefined" ? new AbortController() : null;
  const timer = ctl ? setTimeout(() => ctl.abort(), ms) : null;
  const network = { ok: false, error: "network", message: "Нет связи с сервером. Данные могли не сохраниться — проверьте и повторите" };
  let j;
  try {
    const r = await fetch(API, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body), signal: ctl ? ctl.signal : undefined });
    try { j = await r.json(); } catch { j = null; }
    // Таймаут посреди чтения ответа — тоже обрыв, а не «сервер ответил не JSON».
    if ((!j || typeof j !== "object") && !(ctl && ctl.signal.aborted)) j = { ok: false, error: "bad_json", message: "Сервер ответил не JSON" };
  } catch { j = null; }
  finally { clearTimeout(timer); }
  if (!j || typeof j !== "object") return network;
  if (!j.ok && j.error === "unauthorized" && action !== "login" && !(payload && payload.token) && renewed(body.payload.token)) return api(action, payload, opts);
  if (!j.ok && j.error === "unauthorized" && action !== "login" && !(opts && opts.quiet) && typeof window !== "undefined" && window.dispatchEvent) {
    window.dispatchEvent(new CustomEvent("tandem:unauthorized", { detail: { message: j.message } }));
  }
  return j;
}
