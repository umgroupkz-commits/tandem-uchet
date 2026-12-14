// Страница «Заказы клиентов» (zakazy.html, предзаказы 0081): для точки выдачи заказов, где касса ещё не включена
// (Енешка в декабре 2026 работает по дневному отчёту). Записать заказ по телефону или в магазине, календарь месяца,
// заказы дня, «Что приготовить», статусы до выдачи. Вход - как у заявки на кухню: точка, её код и имя того, кто
// работает (оно попадает в заказ - «кто принял»). Список, календарь и форма - модуль кассы js/kassa/orders.js.
import { el } from "../office/ui.js?v=46";
import { mountOrders, stopOrders } from "../kassa/orders.js?v=46";

// Без config.js (не загрузился): на GitHub Pages - тестовая база Supabase, на любом другом адресе - сервер на том же адресе.
const API = window.TANDEM_API_URL || (/\.github\.io$/.test(location.hostname) ? "https://qeehxcnnuzuwskznhdyg.supabase.co/functions/v1/uchet" : location.origin + "/");
const $ = (id) => document.getElementById(id);
const BUILD = new URL(import.meta.url).searchParams.get("v") || "";
const TIMEOUT = 20000;
const WHO = "tandem_zakazy_who", OUT = "tandem_zakazy_out";
const S = { point: null, pin: "", who: "" };
const store = {
  get(k, d) { try { const v = localStorage.getItem(k); return v === null ? d : JSON.parse(v); } catch { return d; } },
  set(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); } catch { /* приватный режим - без запоминания */ } },
};
// Отказ сервера (ok:false) - ответ как есть; обрыв связи, таймаут, ошибка 5xx и ответ не в JSON - исключение:
// так ждёт модуль заказов (дошёл ли запрос до базы, тогда неизвестно).
async function post(body) {
  const ac = new AbortController(), t = setTimeout(() => ac.abort(), TIMEOUT);
  try {
    let r;
    try { r = await fetch(API, { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body), signal: ac.signal }); }
    catch { throw new Error("Нет связи с сервером"); }
    if (r.status >= 500) throw new Error("Сервер не ответил");
    try { return await r.json(); } catch { throw new Error("Сервер ответил непонятно"); }
  } finally { clearTimeout(t); }
}
const call = (action, payload) => post({ action, payload: { pin: S.pin, point_id: S.point ? S.point.id : null, ...payload } });
const kzMonth = () => new Date(Date.now() + 5 * 3600e3).toISOString().slice(0, 7);
// Режим обучения (0066): учебные точки в списке - только в тестовой базе или когда в браузере есть учётки обучения.
const trainingMode = () => !!window.TANDEM_TEST_BASE || !!((store.get("tandem_training", null) || {}).creds);

async function initLogin(auto) {
  stopOrders();
  $("shell").hidden = true; $("login").hidden = false;
  const saved = store.get("tandem_login", null);
  // Имя: прошлый раз на этой странице, иначе продавец кассы или тот, кто подавал заявку на кухню.
  $("lwho").value = store.get(WHO, "") || store.get("tandem_kassa_seller", "") || store.get("tandem_order_who", "") || "";
  const sel = $("lpoint"); sel.innerHTML = "";
  let pts = null;
  try { pts = await post({ action: "points", payload: { training: trainingMode(), keep: (saved && saved.point_id) || "" } }); } catch { pts = null; }
  if (!Array.isArray(pts)) {
    sel.append(el("option", { value: "" }, "Нет связи"));
    $("lerr").textContent = "Нет связи с сервером. Проверьте интернет и обновите страницу.";
    return;
  }
  sel.append(el("option", { value: "" }, "Выберите точку"));
  for (const p of pts) sel.append(el("option", { value: p.id }, p.name));
  if (saved && pts.some((p) => p.id === saved.point_id)) { sel.value = saved.point_id; $("lpin").value = saved.pin || ""; }
  // Вход запомнен (точка, код, имя) - входим сразу; после «Выйти» - только кнопкой.
  if (auto && !store.get(OUT, false) && sel.value && $("lpin").value && $("lwho").value.trim()) doLogin();
}

async function doLogin() {
  const pid = $("lpoint").value, pin = $("lpin").value.trim(), who = $("lwho").value.trim(), err = $("lerr");
  err.textContent = "";
  if (!pid) { err.textContent = "Выберите точку"; return; }
  if (!pin) { err.textContent = "Введите код точки"; return; }
  if (!who) { err.textContent = "Напишите ваше имя - оно попадёт в заказ («кто принял»)"; return; }
  $("lbtn").disabled = true;
  S.pin = pin; S.point = { id: pid };
  try {
    const r = await call("login", {});
    if (!r.ok || r.role !== "point") { err.textContent = r.code === "throttled" ? r.error : "Код не подошёл. Проверьте точку и код."; S.point = null; return; }
    // Заказы клиентов принимает не каждая точка (настройка «Точки выдачи» в бэк-офисе): сразу говорим об этом.
    const m = await call("corder_month", { month: kzMonth() });
    if (m && m.ok === false && m.error === "forbidden") { err.textContent = "Эта точка заказы клиентов не принимает. Выберите точку, где выдают заказы."; S.point = null; return; }
    S.point = r.point; S.who = who;
    store.set("tandem_login", { point_id: pid, pin }); store.set(WHO, who); store.set(OUT, false);
    openShell();
  } catch { err.textContent = "Нет связи с сервером. Проверьте интернет и нажмите «Войти» ещё раз."; S.point = null; }
  finally { $("lbtn").disabled = false; }
}

function openShell() {
  $("login").hidden = true; $("shell").hidden = false;
  $("pname").textContent = "Заказы · " + S.point.name;
  $("whobtn").textContent = "Работает: " + S.who;
  mountOrders($("orders"), { call, seller: () => S.who, page: "zakazy",
    // Точка с кассой: «Выдан» и «Доставлен» пробивают чек - это делают на кассе, а здесь только ведут заказ.
    noIssue: S.point.mode === "checks",
    pointName: () => (S.point ? S.point.name : ""),
    onCount: (n) => { document.title = (n ? "(" + n + ") " : "") + document.title.replace(/^\(\d+\) /, ""); } });
}

$("lbtn").onclick = doLogin;
$("lpin").onkeydown = (e) => { if (e.key === "Enter") $("lwho").focus(); };
$("lwho").onkeydown = (e) => { if (e.key === "Enter" && !e.repeat) $("lbtn").click(); };   // одно нажатие - одна попытка
$("whobtn").onclick = () => {
  const v = window.prompt("Как вас зовут? Имя попадает в заказы («кто принял»).", S.who);
  if (v && v.trim()) { S.who = v.trim(); store.set(WHO, S.who); $("whobtn").textContent = "Работает: " + S.who; }
};
$("logout").onclick = () => { store.set(OUT, true); S.point = null; S.pin = ""; document.title = document.title.replace(/^\(\d+\) /, ""); initLogin(false); };

// Замечание: своя кнопка в шапке; уходит действием feedback с кодом и точкой этого входа (код в сведения не кладём).
if (window.TandemFeedback) {
  window.TandemFeedback.mount({
    source: "point", build: BUILD, attachTo: $("fbbtn"),
    screen: () => "Заказы клиентов" + (S.point && S.point.name ? " · " + S.point.name : ""),
    send: async (message, context) => {
      if (!S.point || !S.pin) return { ok: false, error: "Сначала войдите - замечание отправляется с кодом точки" };
      const r = await call("feedback", { source: "point", message, page: "zakazy.html", context: { ...context, who: S.who } });
      if (r && r.error === "Нет доступа") return { ok: false, error: "Сервер не принял код точки - выйдите и войдите заново" };
      return r;
    },
  });
}
initLogin(true);
