// Страница водителя опта (opt.html, 0083): маршрут дня по магазинам, заявки магазинов, оплаты по накладным и деньги
// водителя за день. Вход - код водителя или собственника (те же, что у журнала развоза); код помнится на этом телефоне
// до «Выйти». Собственник видит то же самое и сверху - заявки сверх лимита долга, которые ждут его решения.
// Сервер - действие шлюза 'opt': op home, prices, order_save, order_cancel, pay, debt, buyer_add, approve
// (договорённость - миграция 0083). Чистые функции - js/opt/util.js, проверка: node tools/opt-unit.mjs.
// ?mock=1 - пробный режим: выдуманные ответы из js/opt/mock.js, на сервер ничего не уходит; без ?mock=1 тот модуль
// не загружается вовсе.
import { el, uid as newUid } from "../office/ui.js?v=46";
import * as U from "./util.js?v=46";

// Без config.js (не загрузился): на GitHub Pages - тестовая база Supabase, на любом другом адресе - сервер на том же адресе.
const API = window.TANDEM_API_URL || (/\.github\.io$/.test(location.hostname) ? "https://qeehxcnnuzuwskznhdyg.supabase.co/functions/v1/uchet" : location.origin + "/");
const $ = (id) => document.getElementById(id);
const BUILD = new URL(import.meta.url).searchParams.get("v") || "";
const TIMEOUT = 20000, POLL = 120000, STALE = 60000;
const MOCK_ON = new URLSearchParams(location.search).get("mock") === "1";
const PIN_KEY = MOCK_ON ? "tandem_opt_pin_mock" : "tandem_opt_pin";
const TABS = { route: "Маршрут", orders: "Заявки", money: "Деньги" };
let MOCK = null;
// home - последний ответ op 'home'; sig - его отпечаток без часов: опрос раз в 2 минуты не перерисовывает экран, если
// ничего не изменилось; stale - последнее обновление не удалось (на экране прежние данные); busy - идёт действие из
// списка, кнопки списка выключены; restOpen - «Остальные магазины» раскрыты.
const S = { pin: "", home: null, tab: "route", loading: false, err: "", stale: false, loadedAt: 0, seq: 0, sig: "", restOpen: false, busy: false, poll: null };
const store = {
  get(k, d) { try { const v = localStorage.getItem(k); return v === null ? d : JSON.parse(v); } catch { return d; } },
  set(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); } catch { /* приватный режим - без запоминания */ } },
  del(k) { try { localStorage.removeItem(k); } catch { /* нет хранилища - нечего стирать */ } },
};
const isOwner = () => !!S.home && S.home.who === "собственник";
const buyerById = (id) => ((S.home && S.home.buyers) || []).find((b) => b.id === id) || null;
const chip = (info) => el("span", { class: "pill" + (info.kind ? " " + info.kind : "") }, info.text);
const cap = (t) => (t ? t[0].toUpperCase() + t.slice(1) : t);
const noDot = (t) => String(t || "").replace(/[.\s]+$/, "");

// Сообщение внизу экрана: длинное держится дольше, нажатие убирает.
let sayTimer = null;
function say(text, kind = "ok") {
  const t = $("toast");
  t.textContent = text; t.className = "toast" + (kind === "bad" ? " bad" : ""); t.hidden = false;
  clearTimeout(sayTimer);
  sayTimer = setTimeout(() => { t.hidden = true; }, Math.min(9000, 2500 + String(text).length * 40));
  if (kind === "bad" && window.TandemFeedback && window.TandemFeedback.noteError) window.TandemFeedback.noteError(text);
}

// ---------------------------------------------------------------- сервер
// Отказ сервера (ok:false) - ответ как есть; обрыв связи, таймаут, ошибка 5xx и ответ не в JSON - исключение.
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
function call(op, data) {
  if (MOCK) return MOCK.handle(op, data || {}, S.pin);
  return post({ action: "opt", payload: { pin: S.pin, op, data: data || {} } });
}
// Ответ всегда объект: обрыв связи - {ok:false, net:true, message} (дошёл ли запрос до базы, неизвестно).
async function ask(op, data) {
  try {
    const r = await call(op, data);
    return r && typeof r === "object" ? r : { ok: false, message: "Сервер прислал пустой ответ" };
  } catch (e) { return { ok: false, net: true, message: (e && e.message) || "Нет связи с сервером" }; }
}

// ---------------------------------------------------------------- окна
// Окна (заявка, оплата, магазин, причина) - поверх страницы. Кнопка «Назад» телефона закрывает верхнее окно, а не
// уводит со страницы с несохранённой заявкой: при открытии окна в историю кладётся шаг, при закрытии кнопкой он
// снимается. pushed - сколько наших шагов в истории; popSkip - сколько шагов назад сделали мы сами (их popstate не
// закрывает окно); wantPush - окно открыли, пока наш шаг назад ещё не отработал: его шаг кладётся после.
const dlgs = [];
let pushed = 0, popSkip = 0, wantPush = 0;
function pushStep() {
  if (popSkip > 0) { wantPush++; return; }
  try { history.pushState({ optDlg: true }, ""); pushed++; } catch { /* без истории окно закрывают его кнопки */ }
}
function openDlg(ov, onBack) {
  dlgs.push({ ov, onBack });
  document.body.append(ov);
  document.body.classList.add("noscroll");
  pushStep();
}
function dropDlg(ov) {
  const i = dlgs.findIndex((d) => d.ov === ov);
  if (i < 0) return false;
  dlgs.splice(i, 1);
  ov.remove();
  if (!dlgs.length) document.body.classList.remove("noscroll");
  return true;
}
function closeDlg(ov) {
  if (!dropDlg(ov)) return;
  if (wantPush > 0) { wantPush--; return; }
  if (pushed > 0) { pushed--; popSkip++; history.back(); }
}
function closeAllDlgs() {
  while (dlgs.length) dropDlg(dlgs[dlgs.length - 1].ov);
  wantPush = 0;
  if (pushed > 0) { popSkip++; history.go(-pushed); pushed = 0; }
}
window.addEventListener("popstate", () => {
  if (popSkip > 0) {
    popSkip--;
    if (!popSkip) while (wantPush > 0) { wantPush--; try { history.pushState({ optDlg: true }, ""); pushed++; } catch { break; } }
    return;
  }
  if (pushed > 0) pushed--;
  const top = dlgs[dlgs.length - 1];
  if (!top) return;
  // «Назад» телефона: окно само решает, можно ли закрыться (несохранённое - спрашивает); нельзя - шаг кладётся обратно.
  if (top.onBack && top.onBack() === false) { pushStep(); return; }
  dropDlg(top.ov);
});
document.addEventListener("keydown", (e) => {
  if (e.key !== "Escape" || !dlgs.length) return;
  const top = dlgs[dlgs.length - 1];
  if (top.onBack && top.onBack() === false) return;
  closeDlg(top.ov);
});
// Большое окно (на телефоне - во весь экран): шапка с «×», прокручиваемое тело, низ с итогом и кнопками.
function sheet(title, onX) {
  const body = el("div", { class: "sbody" }), foot = el("div", { class: "sfoot" });
  const box = el("div", { class: "sheet", role: "dialog", "aria-modal": "true", "aria-label": title },
    el("div", { class: "shead" }, el("h3", {}, title), el("button", { type: "button", class: "x", "aria-label": "Закрыть", onclick: onX }, "×")), body, foot);
  return { ov: el("div", { class: "odlg" }, box), box, body, foot };
}
// Маленькое окно по центру: оплата, причина, сообщение.
function card(title, ...kids) {
  const box = el("div", { class: "card", role: "dialog", "aria-modal": "true", "aria-label": title }, el("h3", {}, title), ...kids);
  return { ov: el("div", { class: "overlay" }, box), box };
}
// Окно с полем: причина отмены или отказа. Частые ответы - кнопками (вписываются в поле, текст можно поправить).
function askText({ title, hint = "", quick = [], ok = "Готово", text = "" }) {
  return new Promise((done) => {
    let settled = false;
    const end = (v) => { if (!settled) { settled = true; done(v); } };
    const inp = el("input", { class: "asktext", autocomplete: "off", maxlength: "300", placeholder: hint, "aria-label": hint || title });
    const c = card(title, text ? el("p", {}, text) : null,
      quick.length ? el("div", { class: "quick" }, ...quick.map((q) => el("button", { type: "button", class: "ghost", onclick: () => { inp.value = q; inp.focus(); } }, q))) : null,
      inp,
      el("div", { class: "actions" },
        el("button", { type: "button", class: "ghost", onclick: () => { closeDlg(c.ov); end(null); } }, "Назад"),
        el("button", { type: "button", class: "primary", onclick: () => go() }, ok)));
    function go() { const v = inp.value.trim(); if (!v) { inp.focus(); return; } closeDlg(c.ov); end(v); }
    inp.addEventListener("keydown", (e) => { if (e.key === "Enter" && !e.isComposing) { e.preventDefault(); go(); } });
    openDlg(c.ov, () => { end(null); return true; });
    inp.focus();   // сразу, в обработчике нажатия: иначе на телефоне не откроется клавиатура
  });
}
function infoBox(title, lines) {
  const c = card(title, ...lines.filter(Boolean).map((t) => el("p", {}, t)),
    el("button", { type: "button", class: "primary", onclick: () => closeDlg(c.ov) }, "Понятно"));
  openDlg(c.ov, () => true);
}

// ---------------------------------------------------------------- вход
function showLogin(msg) {
  stopPoll(); closeAllDlgs(); setBusy(false);
  S.seq++; S.home = null; S.sig = ""; S.err = ""; S.stale = false; S.loading = false;
  $("shell").hidden = true; $("login").hidden = false;
  $("lerr").textContent = msg || "";
  $("lpin").value = "";
  $("lbtn").disabled = false; $("lbtn").textContent = "Войти";
  document.title = "Тандем KZ - опт, заявки магазинов";
}
async function doLogin() {
  const pin = $("lpin").value.trim(), e = $("lerr");
  e.textContent = "";
  if (!pin) { e.textContent = "Введите код"; $("lpin").focus(); return; }
  $("lbtn").disabled = true; $("lbtn").textContent = "Проверяю…";
  S.pin = pin;
  const seq = ++S.seq;
  const r = await ask("home", {});
  if (seq !== S.seq) return;
  $("lbtn").disabled = false; $("lbtn").textContent = "Войти";
  if (r.ok) { store.set(PIN_KEY, pin); $("lpin").value = ""; openShell(r); return; }
  S.pin = "";
  if (U.noAccess(r)) e.textContent = "Неверный код";
  else if (r.net) e.textContent = r.message + ". Проверьте интернет и нажмите «Войти» ещё раз.";
  else e.textContent = U.errText(r);   // в том числе «Слишком много неверных кодов…»
}
function openShell(home) {
  $("login").hidden = true; $("shell").hidden = false;
  S.tab = "route"; S.restOpen = false; drawTabs();
  if (home) setHome(home, true);
  else { S.home = null; drawHeader(); load(false); }
  startPoll();
}
// Сервер не принял сохранённый код (его сменили): код стирается, вход заново.
function authLost() {
  store.del(PIN_KEY); S.pin = "";
  showLogin("Код не подошёл - его могли сменить. Введите код ещё раз.");
}
function logout() {
  if (dlgs.length) return;
  if (!window.confirm("Выйти? Код придётся ввести заново.")) return;
  store.del(PIN_KEY); S.pin = "";
  showLogin("");
}

// ---------------------------------------------------------------- загрузка
function startPoll() {
  stopPoll();
  S.poll = setInterval(() => { if (!document.hidden && !dlgs.length && !S.busy && S.pin) load(true); }, POLL);
}
function stopPoll() { clearInterval(S.poll); S.poll = null; }
document.addEventListener("visibilitychange", () => {
  if (!document.hidden && S.pin && S.home && !dlgs.length && Date.now() - S.loadedAt > STALE) load(true);
});
function refreshBtn(on) { const b = $("refresh"); b.disabled = on; b.textContent = on ? "Обновляю…" : "Обновить"; }
// quiet - после действия и по опросу: при ошибке без всплывающего сообщения, экран перерисовывается, только если данные
// изменились.
async function load(quiet) {
  if (!S.pin) return;
  const seq = ++S.seq;
  S.loading = true; refreshBtn(true);
  if (!S.home) render();
  const r = await ask("home", {});
  if (seq !== S.seq) return;
  S.loading = false; refreshBtn(false);
  if (U.noAccess(r)) { authLost(); return; }
  if (!r.ok) {
    S.err = noDot(r.net ? r.message : U.errText(r));
    if (S.home) { S.stale = true; if (!quiet) say("Не обновилось: " + S.err, "bad"); }
    render();
    return;
  }
  setHome(r, !quiet);
}
function setHome(r, force) {
  const wasStale = S.stale;
  S.home = r; S.err = ""; S.stale = false; S.loadedAt = Date.now();
  drawHeader();
  const { now: _now, ...rest } = r;
  const sig = JSON.stringify(rest);
  if (!force && !wasStale && sig === S.sig) return;
  S.sig = sig;
  render();
}
function drawHeader() {
  const h = S.home;
  $("brand").textContent = !h ? "Опт" : isOwner() ? "Опт · собственник" : "Опт · водитель";
  $("hdate").textContent = h ? U.longDate(h.today) + (h.now ? " · данные на " + h.now : "") : "";
  const n = h && Array.isArray(h.holds) ? h.holds.length : 0;
  document.title = (n ? "(" + n + ") " : "") + "Опт · " + (!h ? "Тандем KZ" : isOwner() ? "собственник" : "водитель");
}
function drawTabs() { for (const t of Object.keys(TABS)) $("tab-" + t).setAttribute("aria-selected", String(S.tab === t)); }
function setTab(t) {
  if (S.tab !== t) { S.tab = t; drawTabs(); render(); }
  window.scrollTo(0, 0);
}
function setBusy(on) { S.busy = on; document.body.classList.toggle("obusy", on); }
// Ответ действия сразу ложится на экран (заявка, долг магазина, новый магазин), не дожидаясь перечитывания: иначе на
// медленной связи несколько секунд видна прежняя кнопка «Оплачено» у уже оплаченной заявки. Следом home всё равно
// перечитывается; S.sig сбрасывается, чтобы ответ сервера лёг на экран, даже если совпал с прежним.
function applyOrder(o) {
  const h = S.home;
  if (!h || !o || o.id == null) return;
  const os = Array.isArray(h.orders) ? h.orders : (h.orders = []);
  const i = os.findIndex((x) => x.id === o.id);
  if (i >= 0) os[i] = o; else os.unshift(o);
  if (!Array.isArray(h.holds)) return;
  const j = h.holds.findIndex((x) => x.id === o.id);
  if (o.status !== "hold") { if (j >= 0) h.holds.splice(j, 1); }
  else if (j >= 0) h.holds[j] = o;
  else if (isOwner()) h.holds.push(o);
}
function applyDebt(buyerId, debt) {
  const b = buyerById(buyerId);
  if (b && typeof debt === "number") b.debt = debt;
}
function applyBuyer(b) {
  const h = S.home;
  if (!h || !b || b.id == null) return;
  const bs = Array.isArray(h.buyers) ? h.buyers : (h.buyers = []);
  const i = bs.findIndex((x) => x.id === b.id);
  if (i >= 0) bs[i] = b; else bs.push(b);
}
function patched() { S.sig = ""; drawHeader(); render(); }

// ---------------------------------------------------------------- экран
function render() {
  const m = $("main"), y = window.scrollY;
  m.innerHTML = "";
  if (!S.home) {
    if (S.err && !S.loading) m.append(el("div", { class: "ostate" }, el("p", { class: "err" }, S.err), el("button", { type: "button", class: "primary", onclick: () => load(false) }, "Повторить")));
    else m.append(el("div", { class: "ostate" }, "Загружаю…"));
    return;
  }
  if (S.stale) m.append(el("div", { class: "note bad" }, "Не обновилось: " + S.err + ". На экране - данные на " + (S.home.now || "прошлый раз") + "."));
  if (S.tab === "orders") drawOrders(m);
  else if (S.tab === "money") drawMoney(m);
  else drawRoute(m);
  if (y) window.scrollTo(0, y);
}

// ---------------------------------------------------------------- вкладка «Маршрут»
function drawRoute(m) {
  const h = S.home, buyers = h.buyers || [];
  if (isOwner()) drawHolds(m);
  m.append(el("div", { class: "obar" },
    el("button", { type: "button", class: "primary", onclick: () => orderForm({}) }, "+ Новая заявка"),
    el("button", { type: "button", onclick: () => buyerForm() }, "Новый магазин")));
  if (!buyers.length) {
    m.append(el("div", { class: "ostate" }, "Магазинов пока нет. Добавьте первый кнопкой «Новый магазин» - или попросите завести их в бэк-офисе."));
    return;
  }
  const r = U.routeSplit(buyers, h.today, h.orders);
  m.append(el("h2", { class: "osec" }, "Сегодня по маршруту", el("span", { class: "dim" }, "· " + r.today.length)));
  if (!r.today.length) m.append(el("div", { class: "dim pad" }, "Сегодня ни у одного магазина нет дня доставки и нет заявок на сегодня."));
  for (const b of r.today) m.append(buyerCard(b, r.extra.has(b.id)));
  if (r.rest.length) {
    const d = el("details", { class: "rest" }, el("summary", {}, "Остальные магазины · " + r.rest.length));
    d.open = S.restOpen;
    d.addEventListener("toggle", () => { S.restOpen = d.open; });
    for (const b of r.rest) d.append(buyerCard(b, false));
    m.append(d);
  }
}
function buyerCard(b, extra) {
  const list = U.buyerOrders(S.home.orders, b.id), tel = U.telHref(b.phone), kind = U.debtKind(b.debt, b.debt_limit), days = U.daysText(b.days);
  const c = el("div", { class: "ocard" },
    el("div", { class: "ohead" },
      el("div", { class: "oname" }, b.name, extra ? el("span", { class: "pill warn" }, "заявка на сегодня") : null),
      el("button", { type: "button", class: "primary sm", onclick: () => orderForm({ buyer: b }) }, "+ Заявка")),
    b.address ? el("div", { class: "oaddr" }, b.address) : null,
    tel || b.phone || b.contact || days ? el("div", { class: "ometa" },
      tel ? el("a", { class: "tel", href: tel }, U.phoneView(b.phone)) : b.phone ? el("span", {}, b.phone) : null,
      b.contact ? el("span", {}, b.contact) : null,
      days ? el("span", { class: "dim" }, "дни: " + days) : null) : null,
    el("div", { class: "odebt " + kind },
      el("span", {}, "Долг: ", el("b", {}, U.money(b.debt || 0))),
      el("span", { class: "dim" }, b.debt_limit == null ? "без лимита" : "лимит " + U.money(b.debt_limit)),
      kind === "bad" ? el("span", { class: "over" }, "больше лимита") : null,
      Number(b.debt) > 0 && b.debt_age_days ? el("span", { class: "dim" }, "висит " + U.count(b.debt_age_days, U.DAY_FORMS)) : null));
  for (const o of list) c.append(miniOrder(o));
  if (Number(b.debt) > 0) c.append(el("div", { class: "oact" }, el("button", { type: "button", onclick: () => payDialog({ buyer: b }) }, "Оплата долга")));
  return c;
}
// Заявка в карточке магазина: ближайшая или отгруженная без оплаты.
function miniOrder(o) {
  const when = o.status === "shipped" ? "отгружена " + U.ddmm(o.invoice_date || o.plan_date) : "на " + U.ddmm(o.plan_date);
  const pay = U.payInfo(o);
  return el("div", { class: "omini" },
    el("div", { class: "mrow" }, el("b", {}, "№" + o.no), el("span", {}, when), chip(U.statusInfo(o)), pay ? chip(pay) : null, el("span", { class: "osum" }, U.money(U.orderSum(o)))),
    o.moved ? el("div", { class: "oinfo" }, cap(U.movedText(o)) + (o.want_date ? " (заказывали на " + U.ddmm(o.want_date) + ")" : "")) : null,
    o.status === "hold" && o.hold_reason ? el("div", { class: "note" }, (isOwner() ? "Ждёт вашего решения: " : "Ждёт решения собственника: ") + o.hold_reason) : null,
    U.canPay(o) && Number(o.paid) > 0 ? el("div", { class: "oinfo" }, "Оплачено " + U.money(o.paid) + ", осталось " + U.money(U.payDefault(o))) : null,
    U.canPay(o) ? el("div", { class: "oact" },
      el("button", { type: "button", class: "ok", onclick: () => payDialog({ order: o }) }, "Оплачено"),
      U.canDebt(o) ? el("button", { type: "button", onclick: () => markDebt(o) }, "В долг") : null) : null);
}
// Собственник: заявки сверх лимита долга - разрешить или отказать.
function drawHolds(m) {
  const hs = S.home.holds || [];
  if (!hs.length) return;
  const box = el("section", { class: "holds" }, el("h2", { class: "osec" }, "Ждут вашего решения", el("span", { class: "dim" }, "· " + hs.length)));
  for (const o of hs) box.append(el("div", { class: "ocard hold" },
    el("div", { class: "ohead" }, el("div", { class: "oname" }, "№" + o.no + " · " + (o.buyer_name || "")), el("span", { class: "osum" }, U.money(o.total))),
    el("div", { class: "oinfo" }, "Заявка на " + U.ddmm(o.plan_date) + (o.created_by ? " · записал: " + o.created_by : "")),
    o.hold_reason ? el("div", { class: "note" }, cap(o.hold_reason)) : null,
    linesList(o),
    o.note ? el("div", { class: "ocomm" }, "Комментарий: " + o.note) : null,
    el("div", { class: "oact" },
      el("button", { type: "button", class: "ok", onclick: () => approve(o, true) }, "Разрешить"),
      el("button", { type: "button", class: "bad", onclick: () => approve(o, false) }, "Отказать"))));
  m.append(box);
}

// ---------------------------------------------------------------- вкладка «Заявки»
function drawOrders(m) {
  const h = S.home;
  m.append(el("div", { class: "obar" }, el("button", { type: "button", class: "primary", onclick: () => orderForm({}) }, "+ Новая заявка")));
  const days = U.groupByDay(h.orders, h.today);
  if (!days.length) {
    m.append(el("div", { class: "ostate" }, "Заявок пока нет. Новую можно записать кнопкой выше или из карточки магазина на вкладке «Маршрут»."));
    return;
  }
  for (const d of days) {
    const live = d.orders.filter((o) => o.status !== "cancelled").length;
    m.append(el("h2", { class: "osec" }, U.dayHead(d.date, h.today), el("span", { class: "dim" }, "· " + U.count(live, U.ORDER_FORMS) + (d.total ? " · " + U.money(d.total) : ""))));
    for (const o of d.orders) m.append(orderCard(o));
  }
}
function orderCard(o) {
  const off = o.status === "cancelled", pay = U.payInfo(o);
  return el("div", { class: "ocard" + (off ? " off" : "") + (o.status === "hold" ? " hold" : "") },
    el("div", { class: "ohead" }, el("div", { class: "oname" }, "№" + o.no + " · " + (o.buyer_name || "")), el("span", { class: "osum" }, U.money(U.orderSum(o)))),
    el("div", { class: "ochiprow" }, chip(U.statusInfo(o)), pay ? chip(pay) : null, o.moved ? chip({ text: U.movedText(o), kind: "warn" }) : null),
    o.moved && o.want_date ? el("div", { class: "oinfo" }, "Заказывали на " + U.ddmm(o.want_date)) : null,
    o.status_note ? el("div", { class: "ocomm" }, o.status_note) : null,
    o.status === "hold" ? el("div", { class: "note" }, (isOwner() ? "Ждёт вашего решения" : "Ждёт решения собственника") + (o.hold_reason ? ": " + o.hold_reason : "")) : null,
    off && o.cancel_reason ? el("div", { class: "note bad" }, "Причина отмены: " + o.cancel_reason) : null,
    linesList(o),
    o.note ? el("div", { class: "ocomm" }, "Комментарий: " + o.note) : null,
    orderInfo(o),
    orderActions(o));
}
function linesList(o) {
  const ls = o.lines || [];
  if (!ls.length) return null;
  return el("ul", { class: "olist" }, ...ls.map((l) => el("li", {}, el("span", {}, l.title || l.item_code), el("span", { class: "q" }, "×" + U.lineQty(l)))));
}
function orderInfo(o) {
  const parts = [];
  if (o.invoice_number) parts.push("накладная " + o.invoice_number + (o.invoice_date ? " от " + U.ddmm(o.invoice_date) : ""));
  if (o.status === "shipped" && Number(o.paid) > 0 && o.pay_status !== "paid") parts.push("оплачено " + U.money(o.paid) + ", осталось " + U.money(U.payDefault(o)));
  if (o.status !== "shipped" && o.accepted_total != null && Number(o.accepted_total) !== Number(o.total)) parts.push("заказано на " + U.money(o.total));
  if (o.created_by) parts.push("записал: " + o.created_by);
  return parts.length ? el("div", { class: "oinfo" }, cap(parts.join(" · "))) : null;
}
function orderActions(o) {
  const btns = [];
  if (U.canEdit(o)) btns.push(el("button", { type: "button", onclick: () => orderForm({ order: o }) }, "Изменить"),
    el("button", { type: "button", class: "bad", onclick: () => cancelOrder(o) }, "Отменить"));
  if (U.canPay(o)) btns.push(el("button", { type: "button", class: "ok", onclick: () => payDialog({ order: o }) }, "Оплачено"));
  if (U.canDebt(o)) btns.push(el("button", { type: "button", onclick: () => markDebt(o) }, "В долг"));
  return btns.length ? el("div", { class: "oact" }, ...btns) : null;
}

// ---------------------------------------------------------------- вкладка «Деньги»
function drawMoney(m) {
  const h = S.home, c = h.cash || {}, s = U.cashSummary(c);
  const kpi = (t, v) => el("div", { class: "kpi" }, el("span", {}, t), el("b", {}, U.money(v)));
  m.append(el("h2", { class: "osec" }, "Собрано: " + U.dayHead(c.date || h.today, h.today).toLowerCase()),
    el("div", { class: "kpis" }, kpi("Наличные", s.cash), kpi("Kaspi", s.kaspi), kpi("Перевод", s.transfer)),
    el("div", { class: "cashrow2" }, el("span", {}, "Сдал наличными"), el("b", {}, U.money(s.handed))),
    el("div", { class: "cashrow2" + (s.toHand > 0 ? " due" : "") }, el("span", {}, "Нужно сдать"), el("b", {}, U.money(Math.max(0, s.toHand)))),
    el("div", { class: "dim pad" }, s.toHand < 0 ? "Сдано больше, чем собрано наличными за день, на " + U.money(-s.toHand) + "." : "Сдают только наличные: Kaspi и переводы приходят на счёт."));
  const pays = (c.payments || []).slice().sort((a, b) => String(b.at || "").localeCompare(String(a.at || "")));
  m.append(el("h2", { class: "osec" }, "Оплаты за день", el("span", { class: "dim" }, "· " + pays.filter((p) => !p.cancelled_at).length)));
  if (!pays.length) m.append(el("div", { class: "ostate" }, "Оплат пока нет. Оплату записывают кнопкой «Оплачено» у отгруженной заявки или «Оплата долга» в карточке магазина."));
  else m.append(el("div", { class: "plist" }, ...pays.map(payRow)));
  const hand = (c.handovers || []).slice().sort((a, b) => String(b.at || "").localeCompare(String(a.at || "")));
  if (hand.length) m.append(el("h2", { class: "osec" }, "Сдано"), el("div", { class: "plist" }, ...hand.map(handRow)));
}
function payRow(p) {
  const off = !!p.cancelled_at;
  return el("div", { class: "prow" + (off ? " off" : "") },
    el("span", { class: "t" }, U.kzHm(p.at)),
    el("span", { class: "n" }, (p.buyer_name || "") + (p.order_no ? " · №" + p.order_no : " · долг")),
    el("span", { class: "dim" }, U.methodName(p.method) + (p.by && p.by !== "водитель" ? " · " + p.by : "")),
    el("b", {}, U.money(p.amount)),
    off ? el("span", { class: "why" }, "Отменена" + (p.cancel_reason ? ": " + p.cancel_reason : "")) : null);
}
function handRow(x) {
  const off = !!x.cancelled_at;
  return el("div", { class: "prow" + (off ? " off" : "") },
    el("span", { class: "t" }, U.kzHm(x.at)),
    el("span", { class: "n" }, "Принял: " + (x.by || "-") + (x.note ? " · " + x.note : "")),
    el("b", {}, U.money(x.amount)),
    off ? el("span", { class: "why" }, "Отменено") : null);
}

// ---------------------------------------------------------------- действия из списка
async function act(op, data, okText) {
  if (S.busy) return null;
  setBusy(true);
  const r = await ask(op, data);
  setBusy(false);
  if (U.noAccess(r)) { authLost(); return null; }
  if (!r.ok) {
    say(r.net ? r.message + " - неизвестно, записалось ли. Нажмите «Обновить» и проверьте" : U.errText(r), "bad");
    load(true);
    return null;
  }
  if (r.order) { applyOrder(r.order); if (typeof r.debt === "number") applyDebt(r.order.buyer_id, r.debt); patched(); }
  say(typeof okText === "function" ? okText(r) : okText);
  load(true);
  return r;
}
async function cancelOrder(o) {
  if (S.busy) return;
  const reason = await askText({ title: `№${o.no} · ${o.buyer_name || ""}: почему отменяем?`, hint: "Причина отмены",
    quick: ["Магазин отказался", "Ошибка в заявке", "Магазин закрыт"], ok: "Отменить заявку" });
  if (!reason) return;
  await act("order_cancel", { id: o.id, reason }, `№${o.no}: заявка отменена`);
}
async function markDebt(o) {
  if (S.busy) return;
  if (!window.confirm(`№${o.no} · ${o.buyer_name || ""}: ${U.money(U.payDefault(o))} - записать «в долг»? Магазин заплатит позже.`)) return;
  await act("debt", { order_id: o.id }, `№${o.no}: записано «в долг»`);
}
async function approve(o, yes) {
  if (S.busy) return;
  let note = "";
  if (!yes) {
    note = await askText({ title: `№${o.no} · ${o.buyer_name || ""}: почему отказываем?`, hint: "Причину увидит водитель",
      quick: ["Сначала погасить долг", "Долг слишком большой", "Уменьшить заявку"], ok: "Отказать" });
    if (!note) return;
  } else if (!window.confirm(`№${o.no} · ${o.buyer_name || ""} на ${U.money(o.total)}: разрешить сверх лимита долга? Заявка уйдёт в работу.`)) return;
  await act("approve", { id: o.id, ok: yes, note }, yes ? `№${o.no}: разрешено - заявка ушла в работу` : `№${o.no}: отказано, заявка отменена`);
}

// ---------------------------------------------------------------- оплата
// По заявке (сумма - отгружено минус оплачено) или долга магазина (сумма - весь долг). Способ - три большие кнопки,
// нажатие и есть запись. uid оплаты один, пока не поменялись сумма и способ: потерялся ответ - повтор не запишет её
// дважды; поменяли сумму - это уже другая оплата.
function payDialog({ order: o = null, buyer = null }) {
  if (S.busy || (!o && !buyer)) return;
  const b = buyer || buyerById(o.buyer_id) || { id: o.buyer_id, name: o.buyer_name, debt: null };
  const def = o ? U.payDefault(o) : Math.max(0, Number(b.debt || 0));
  const amount = el("input", { id: "pay-amount", class: "amount", type: "text", inputmode: "decimal", autocomplete: "off", value: def > 0 ? String(def) : "" });
  const live = el("div", { class: "dim" }), perr = el("div", { class: "err", role: "alert" });
  const info = o ? (Number(o.paid) > 0 ? `Отгружено на ${U.money(U.orderSum(o))}, оплачено ${U.money(o.paid)} - осталось ${U.money(def)}` : `По накладной: ${U.money(def)}`)
    : `Долг магазина сейчас: ${U.money(b.debt || 0)}`;
  const btns = [["cash", "Наличные"], ["kaspi", "Kaspi"], ["transfer", "Перевод"]].map(([m, t]) => el("button", { type: "button", "data-m": m, onclick: () => send(m, t) }, t));
  let uidCur = null, key = "", sending = false, unsure = false;
  const c = card(o ? `Оплата: №${o.no} · ${o.buyer_name || b.name}` : `Оплата долга: ${b.name}`,
    el("p", {}, info), el("label", { class: "fl", for: "pay-amount" }, "Сколько заплатили, ₸"), amount, live,
    el("div", { class: "paybig" }, ...btns), perr,
    el("button", { type: "button", class: "ghost", onclick: () => { if (canClose()) closeDlg(c.ov); } }, "Назад"));
  function canClose() {
    if (sending) return false;
    if (!unsure) return true;
    if (!window.confirm("Оплата могла записаться. Закрыть окно? Прежде чем записывать её снова, проверьте вкладку «Деньги».")) return false;
    load(true);
    return true;
  }
  const upd = () => {
    const a = U.amountOf(amount.value);
    live.textContent = Number.isNaN(a) ? "" : def > 0 && a > def ? `Это больше, чем ${o ? "осталось по накладной" : "долг"}, на ${U.money(Math.round((a - def) * 100) / 100)}` : U.money(a);
  };
  amount.addEventListener("input", upd);
  upd();
  openDlg(c.ov, canClose);
  amount.focus();
  async function send(method, label) {
    if (sending) return;
    perr.textContent = "";
    const a = U.amountOf(amount.value);
    if (Number.isNaN(a)) { perr.textContent = "Введите сумму числом, например 25000"; amount.focus(); return; }
    const k = JSON.stringify([b.id, o ? o.id : null, a, method]);
    if (!uidCur || k !== key) { uidCur = newUid(); key = k; }
    const data = { uid: uidCur, buyer_id: b.id, amount: a, method };
    if (o) data.order_id = o.id;
    sending = true; btns.forEach((x) => { x.disabled = true; });
    const r = await ask("pay", data);
    sending = false; btns.forEach((x) => { x.disabled = false; });
    if (r.net) { unsure = true; perr.textContent = `${r.message} - неизвестно, записалась ли оплата. Нажмите «${label}» ещё раз, не меняя суммы: второй раз она не запишется.`; return; }
    if (U.noAccess(r)) { authLost(); return; }
    if (!r.ok) { perr.textContent = U.errText(r); return; }
    closeDlg(c.ov);
    if (r.order) applyOrder(r.order);
    applyDebt(b.id, r.debt);
    patched();
    say(`Оплата ${U.money(a)} (${U.methodName(method)}) записана` + (r.debt != null ? `. Долг магазина: ${U.money(r.debt)}` : ""));
    load(true);
  }
}

// ---------------------------------------------------------------- заявка: новая и правка
// Магазин (из карточки - уже выбран), день, прайс магазина на этот день (поиск, группы, -/+ по пачкам), комментарий;
// внизу всегда видны итог, долг и лимит. uid заявки один до успешного сохранения: повтор после обрыва связи вернёт ту же
// заявку, а не заведёт вторую.
function orderForm({ buyer = null, order = null } = {}) {
  const h = S.home;
  if (!h || S.busy) return;
  const today = h.today, cutoff = h.cutoff || "16:00", t0 = S.loadedAt, isNew = !order;
  const nowFn = () => U.serverNow(h.now, t0) || h.now;
  let b = order ? buyerById(order.buyer_id) || { id: order.buyer_id, name: order.buyer_name, address: order.buyer_address, debt: 0, debt_limit: null, days: [] } : buyer;
  const cart = new Map(order ? (order.lines || []).map((l) => [String(l.item_code), Number(l.qty)]) : []);
  const titles = new Map(order ? (order.lines || []).map((l) => [String(l.item_code), l.title]) : []);
  const bad = new Set();   // поля количества с ошибкой ввода
  let date = order ? order.want_date : pickDate(b), dateTouched = !!order;
  let pr = { st: "idle", items: [], err: "" }, pseq = 0, q = "", grp = "", onlyCart = !!order;
  let uidCur = null, saving = false, unsure = false, dirty = false;
  let listEl = null, chipsEl = null, cartChip = null;

  // День по умолчанию: с сервера (до отсечки - завтра), а у магазина с днями доставки - его ближайший день доставки.
  function pickDate(x) {
    const now = nowFn();
    let d = h.default_date || U.defaultDate(today, now, cutoff);
    if (U.dateError(d, today, now, cutoff)) d = U.defaultDate(today, now, cutoff);
    if (x && Array.isArray(x.days) && x.days.length) { const nd = U.nextDeliveryDate(x.days, d); if (!U.dateError(nd, today, now, cutoff)) d = nd; }
    return d;
  }
  const s = sheet(isNew ? "Новая заявка" : `Заявка №${order.no}: правка`, () => tryClose());
  const shopBox = el("div", {}), priceBox = el("div", {}), missEl = el("div", {});
  const dateIn = el("input", { id: "of-date", type: "date", min: today, max: U.addDays(today, U.MAX_DAYS), value: date });
  const hint = el("div", { class: "fhint" });
  const note = el("textarea", { id: "of-note", rows: "2", maxlength: "500", placeholder: "Например: привезти до 11:00, позвонить заранее" });
  note.value = order ? order.note || "" : "";
  const totEl = el("b", {}), cntEl = el("span", { class: "dim" }), limEl = el("div", { class: "lim" }), warnEl = el("div", { class: "warnline", hidden: true });
  const ferr = el("div", { class: "err", role: "alert" });
  const saveBtn = el("button", { type: "button", class: "primary", onclick: () => doSave() }, "Сохранить");
  s.body.append(el("div", { class: "fl" }, "Магазин"), shopBox,
    el("label", { class: "fl", for: "of-date" }, "На какой день"), dateIn, hint,
    priceBox,
    el("label", { class: "fl", for: "of-note" }, "Комментарий"), note);
  s.foot.append(el("div", { class: "tot" }, el("span", {}, "Итого: ", totEl), cntEl), limEl, warnEl, ferr,
    el("div", { class: "btns" }, el("button", { type: "button", class: "ghost", onclick: () => tryClose() }, "Отмена"), saveBtn));
  note.addEventListener("input", () => { dirty = true; });
  dateIn.addEventListener("change", () => { date = dateIn.value; dateTouched = true; dirty = true; drawHint(); drawPrices(); drawFoot(); if (b) loadPrices(); });
  openDlg(s.ov, canClose);
  drawShop(); drawHint(); drawPrices(); drawFoot();
  if (b) loadPrices();

  function canClose() {
    if (saving) return false;
    if (unsure) {
      if (!window.confirm("Заявка могла сохраниться. Закрыть окно? Прежде чем записывать её снова, проверьте вкладку «Заявки».")) return false;
      load(true);
      return true;
    }
    return !dirty || window.confirm("Закрыть без сохранения? Введённое пропадёт.");
  }
  function tryClose() { if (canClose()) closeDlg(s.ov); }

  // ---- магазин
  function drawShop() {
    shopBox.innerHTML = "";
    if (b) {
      const sub = [b.address, U.daysText(b.days) ? "дни: " + U.daysText(b.days) : ""].filter(Boolean).join(" · ");
      shopBox.append(el("div", { class: "picked" },
        el("div", { class: "pk" }, el("b", {}, b.name), sub ? el("small", {}, sub) : null),
        isNew ? el("button", { type: "button", class: "link", onclick: () => { b = null; pseq++; pr = { st: "idle", items: [], err: "" }; drawShop(); drawHint(); drawPrices(); drawFoot(); } }, "Сменить") : null));
      return;
    }
    const all = S.home.buyers || [], r = U.routeSplit(all, today, S.home.orders), ordered = [...r.today, ...r.rest];
    const sq = el("input", { type: "search", autocomplete: "off", placeholder: "Название, адрес или телефон", "aria-label": "Найти магазин" });
    const list = el("div", { class: "blist" });
    const fill = () => {
      list.innerHTML = "";
      const found = U.searchBuyers(ordered, sq.value);
      for (const x of found) list.append(el("button", { type: "button", onclick: () => pick(x) },
        el("span", {}, x.name, r.today.includes(x) ? el("span", { class: "pill" }, "сегодня") : null),
        el("small", {}, [x.address, "долг " + U.money(x.debt || 0)].filter(Boolean).join(" · "))));
      if (!found.length) list.append(el("div", { class: "dim pad" }, all.length ? "Такого магазина нет. Новый магазин добавляют на вкладке «Маршрут» кнопкой «Новый магазин»." : "Магазинов пока нет - сначала добавьте магазин."));
    };
    sq.addEventListener("input", fill);
    shopBox.append(sq, list);
    fill();
  }
  function pick(x) {
    b = x; dirty = true;
    if (!dateTouched) { date = pickDate(b); dateIn.value = date; }
    drawShop(); drawHint(); drawPrices(); drawFoot(); loadPrices();
  }

  // ---- день
  function drawHint() {
    const e = U.dateError(date, today, nowFn(), cutoff), parts = [];
    if (/^\d{4}-\d{2}-\d{2}$/.test(String(date || "")) && date !== today) parts.push(U.dayHead(date, today));
    if (e) parts.push(e);
    else {
      const t = U.dateHint(date, today, cutoff);
      if (t) parts.push(t);
      if (b && Array.isArray(b.days) && b.days.length && !b.days.includes(U.isoWeekday(date))) parts.push("у магазина в этот день нет доставки (дни: " + U.daysText(b.days) + ")");
    }
    hint.textContent = parts.map(cap).join(". ");
    hint.className = "fhint" + (e ? " bad" : "");
  }

  // ---- прайс
  async function loadPrices() {
    if (!b) return;
    const my = ++pseq;
    pr = { st: "loading", items: pr.items, err: "" };
    drawPrices(); drawFoot();
    const r = await ask("prices", { buyer_id: b.id, date });
    if (my !== pseq || !dlgs.some((d) => d.ov === s.ov)) return;
    if (U.noAccess(r)) { authLost(); return; }
    pr = r.ok ? { st: "ok", items: Array.isArray(r.items) ? r.items : [], err: "" } : { st: "error", items: [], err: r.net ? r.message + ". Проверьте интернет" : U.errText(r) };
    for (const p of pr.items) titles.set(String(p.item_code), p.title);
    drawPrices(); drawFoot();
  }
  function drawPrices() {
    priceBox.innerHTML = ""; listEl = null; chipsEl = null; cartChip = null;
    if (!b) { priceBox.append(el("div", { class: "fhint" }, "Выберите магазин - появится его оптовый прайс.")); return; }
    priceBox.append(el("div", { class: "fl" }, "Что везём"), missEl);
    drawMissing();
    if (pr.st === "error") {
      priceBox.append(el("div", { class: "ostate" }, el("p", { class: "err" }, pr.err), el("button", { type: "button", onclick: () => loadPrices() }, "Повторить")));
      return;
    }
    if (pr.st !== "ok" && !pr.items.length) { priceBox.append(el("div", { class: "ostate" }, "Загружаю прайс…")); return; }
    if (pr.st === "ok" && !pr.items.length) { priceBox.append(el("div", { class: "ostate" }, "В оптовом прайсе пока нет позиций: их включают в бэк-офисе, раздел «Опт».")); return; }
    const search = el("input", { type: "search", autocomplete: "off", placeholder: "Найти: пельмени, манты, блины", "aria-label": "Найти позицию", value: q });
    search.addEventListener("input", () => { q = search.value; if (q.trim() && onlyCart) { onlyCart = false; drawChips(); } drawList(); });
    chipsEl = el("div", { class: "ochips", role: "group", "aria-label": "Группы" });
    listEl = el("div", {});
    priceBox.append(search, chipsEl,
      el("div", { class: "pnote" }, (pr.st === "loading" ? "Обновляю цены на этот день… " : "") + "Цена - за пачку" + (h.store_name ? "; остаток - на складе «" + h.store_name + "»" : "") + "."),
      listEl);
    drawChips(); drawList();
  }
  function drawChips() {
    if (!chipsEl) return;
    chipsEl.innerHTML = "";
    const mk = (label, pressed, on, cls) => el("button", { type: "button", "aria-pressed": String(pressed), onclick: on, ...(cls ? { class: cls } : {}) }, label);
    cartChip = mk("В заявке · " + U.cartLines(cart).length, onlyCart, () => { onlyCart = !onlyCart; drawChips(); drawList(); }, "cart");
    chipsEl.append(cartChip,
      mk("Все", !onlyCart && !grp, () => { onlyCart = false; grp = ""; drawChips(); drawList(); }),
      ...U.groupsOf(pr.items).map((g) => mk(g, !onlyCart && grp === g, () => { onlyCart = false; grp = g; drawChips(); drawList(); })));
  }
  function drawList() {
    if (!listEl) return;
    listEl.innerHTML = ""; bad.clear();
    const items = onlyCart ? U.filterItems(pr.items.filter((p) => (cart.get(String(p.item_code)) || 0) > 0), q, "") : U.filterItems(pr.items, q, grp);
    if (!items.length) {
      listEl.append(el("div", { class: "ostate" }, onlyCart ? "В заявке пока ничего нет: нажмите «Все» или группу и добавьте позиции кнопкой «+»."
        : grp && q.trim() ? "В группе «" + grp + "» такого нет - нажмите «Все»." : "Ничего не нашлось - проверьте название."));
      return;
    }
    for (const p of items) listEl.append(itemRow(p));
  }
  function setQty(code, v) {
    if (v > 0) cart.set(code, v); else cart.delete(code);
    dirty = true;
    if (cartChip) cartChip.textContent = "В заявке · " + U.cartLines(cart).length;
  }
  function itemRow(p) {
    const code = String(p.item_code), stock = Number(p.stock) || 0;
    const inp = el("input", { type: "text", inputmode: "numeric", autocomplete: "off", placeholder: "0", "aria-label": "Пачек: " + p.title, value: cart.get(code) ? String(cart.get(code)) : "" });
    const warn = el("div", { class: "iw" });
    const row = el("div", { class: "irow" },
      el("div", {}, el("div", { class: "in" }, p.title),
        el("div", { class: "ip" }, el("b", {}, U.money(p.price)), " за пачку", stock > 0 ? " · на складе " + U.grouped(stock) : "")),
      el("div", { class: "stepper" },
        el("button", { type: "button", "aria-label": "Меньше: " + p.title, onclick: () => step(-1) }, "−"),
        inp,
        el("button", { type: "button", "aria-label": "Больше: " + p.title, onclick: () => step(1) }, "+")),
      warn);
    function sync() {
      const v = cart.get(code) || 0;
      row.classList.toggle("on", v > 0);
      warn.textContent = v > 0 && date === today && v > stock ? (stock > 0 ? "На складе только " + U.grouped(stock) + " - сегодня больше не отгрузят" : "На складе нет - сегодня не отгрузят") : "";
    }
    function step(k) {
      const v = Math.max(0, Math.min(U.MAX_QTY, (cart.get(code) || 0) + k));
      setQty(code, v);
      inp.value = v ? String(v) : ""; inp.classList.remove("badq"); bad.delete(code);
      sync(); drawFoot();
    }
    inp.addEventListener("input", () => {
      const v = U.qtyInt(inp.value);
      if (Number.isNaN(v) || v > U.MAX_QTY) { bad.add(code); inp.classList.add("badq"); }
      else { bad.delete(code); inp.classList.remove("badq"); setQty(code, v); }
      sync(); drawFoot();
    });
    // Число выделяется при нажатии: набранное заменяет прежнее количество, а не дописывается к нему.
    inp.addEventListener("focus", () => setTimeout(() => { if (document.activeElement === inp) inp.select(); }, 0));
    sync();
    return row;
  }
  // Позиции заявки, которых нет в прайсе магазина на этот день (выключили из опта): их надо убрать перед сохранением.
  function drawMissing() {
    missEl.innerHTML = "";
    if (pr.st !== "ok") return;
    const miss = U.cartMissing(cart, pr.items);
    if (!miss.length) return;
    missEl.append(el("div", { class: "note bad" }, "Этих позиций нет в прайсе магазина на этот день - уберите их:",
      ...miss.map((l) => el("div", { class: "mrow" },
        el("span", {}, (titles.get(String(l.item_code)) || l.item_code) + " ×" + l.qty),
        el("button", { type: "button", class: "sm", onclick: () => { setQty(String(l.item_code), 0); drawMissing(); drawChips(); drawFoot(); } }, "Убрать")))));
  }

  // ---- низ: итог, долг, лимит
  function drawFoot() {
    const total = U.cartTotal(cart, pr.items), n = U.cartCount(cart);
    totEl.textContent = pr.st !== "ok" && cart.size ? (pr.st === "error" ? "нет цен" : "считаю…") : U.money(total);
    cntEl.textContent = n ? U.count(n, U.PACK_FORMS) : "пусто";
    if (b) {
      limEl.textContent = "Долг магазина " + U.money(b.debt || 0) + " · " + (b.debt_limit == null ? "без лимита" : "лимит " + U.money(b.debt_limit));
      const over = total > 0 && U.overLimit(b.debt, total, b.debt_limit);
      warnEl.hidden = !over;
      warnEl.textContent = !over ? "" : isOwner() ? "Долг с этой заявкой больше лимита: она встанет в «Ждут вашего решения»" : "Заявка уйдёт на решение собственнику: долг с ней больше лимита";
    } else { limEl.textContent = ""; warnEl.hidden = true; }
  }

  // ---- сохранение
  async function doSave() {
    if (saving) return;
    ferr.textContent = "";
    date = dateIn.value;
    if (bad.size) { ferr.textContent = "Количество - целым числом пачек: исправьте поля, выделенные красным"; return; }
    const e = U.formError({ buyer_id: b && b.id, date, cart }, today, nowFn(), cutoff);
    if (e) { ferr.textContent = e; return; }
    if (pr.st === "ok" && U.cartMissing(cart, pr.items).length) { ferr.textContent = "Уберите позиции, которых нет в прайсе (список выше, в красной рамке)"; return; }
    if (!uidCur) uidCur = newUid();
    const sent = { uid: uidCur, buyer_id: b.id, want_date: date, note: note.value.trim(), lines: U.cartLines(cart) };
    if (order) sent.id = order.id;
    saving = true; saveBtn.disabled = true; saveBtn.textContent = "Сохраняю…";
    const r = await ask("order_save", sent);
    saving = false; saveBtn.disabled = false; saveBtn.textContent = "Сохранить";
    if (r.net) { unsure = true; ferr.textContent = r.message + " - неизвестно, сохранилась ли заявка. Нажмите «Сохранить» ещё раз: вторая такая же не появится."; return; }
    if (U.noAccess(r)) { authLost(); return; }
    if (!r.ok) { ferr.textContent = U.errText(r); return; }
    closeDlg(s.ov);
    saved(r.order || {}, sent, isNew);
  }
}
// После сохранения: «ждёт решения» - окном с причиной (сообщение внизу исчезает быстро); иначе - коротким сообщением.
// Повтор uid вернул заявку, записанную раньше с другим составом, - говорим об этом прямо.
function saved(o, sent, isNew) {
  if (o.id != null) { applyOrder(o); patched(); }
  const differs = U.linesDiffer(sent.lines, o) || (!!o.want_date && o.want_date !== sent.want_date);
  const warnDiff = "Внимание: эта заявка уже была записана раньше, и её состав отличается от последней правки - проверьте её на вкладке «Заявки».";
  if (o.status === "hold") {
    infoBox(`Заявка №${o.no} записана и ждёт решения`, [
      "Почему: " + noDot(o.hold_reason || "долг магазина вместе с этой заявкой больше лимита") + ".",
      isOwner() ? "Она - в блоке «Ждут вашего решения» на вкладке «Маршрут»." : "Решает собственник: разрешит - заявка уйдёт в работу, откажет - заявка будет отменена. Статус виден на вкладке «Заявки».",
      differs ? warnDiff : ""]);
  } else if (differs) say(warnDiff, "bad");
  else say(`Заявка №${o.no} на ${U.ddmm(o.plan_date || sent.want_date)} ${isNew ? "записана" : "сохранена"}: ${U.money(o.total)} · ${U.statusInfo(o).text}`);
  load(true);
}

// ---------------------------------------------------------------- новый магазин
// Лимит долга, БИН, ЭСФ и скидку ставят в бэк-офисе. Повтор после обрыва связи мог бы завести второй такой же магазин,
// поэтому после обрыва кнопка выключается, пока список не проверен (uid уходит серверу - если он его узнаёт, тем лучше).
function buyerForm() {
  if (!S.home || S.busy) return;
  const uidCur = newUid(), days = new Set();
  let dirty = false, saving = false, blocked = false;
  const name = el("input", { id: "bf-name", maxlength: "120", autocomplete: "off", placeholder: "Например: Магазин «Береке»" });
  const addr = el("input", { id: "bf-addr", maxlength: "300", autocomplete: "off", placeholder: "Улица, дом, ориентир" });
  const contact = el("input", { id: "bf-contact", maxlength: "120", autocomplete: "off", placeholder: "Кто принимает товар" });
  const phone = el("input", { id: "bf-phone", type: "tel", inputmode: "tel", autocomplete: "off", placeholder: "8 701 123 45 67" });
  const ferr = el("div", { class: "err", role: "alert" });
  const save = el("button", { type: "button", class: "primary", onclick: () => doSave() }, "Сохранить");
  const field = (id, label, input) => [el("label", { class: "fl", for: id }, label), input];
  const dayBtns = U.WD_SHORT.map((t, i) => {
    const btn = el("button", { type: "button", "aria-pressed": "false", onclick: () => {
      const d = i + 1;
      if (days.has(d)) days.delete(d); else days.add(d);
      btn.setAttribute("aria-pressed", String(days.has(d))); dirty = true;
    } }, t);
    return btn;
  });
  const s = sheet("Новый магазин", () => tryClose());
  s.body.append(...field("bf-name", "Название магазина", name), ...field("bf-addr", "Адрес", addr), ...field("bf-contact", "Контактное лицо", contact),
    ...field("bf-phone", "Телефон", phone),
    el("div", { class: "fl" }, "Дни доставки"), el("div", { class: "days", role: "group", "aria-label": "Дни доставки" }, ...dayBtns),
    el("p", { class: "fhint" }, "Лимит долга, БИН и скидку магазина ставят в бэк-офисе."));
  s.foot.append(ferr, el("div", { class: "btns" }, el("button", { type: "button", class: "ghost", onclick: () => tryClose() }, "Отмена"), save));
  s.body.addEventListener("input", () => { dirty = true; });
  phone.addEventListener("blur", () => { if (U.phoneOk(phone.value)) phone.value = U.phoneView(phone.value); });
  function canClose() {
    if (saving) return false;
    if (blocked) { load(true); return true; }
    return !dirty || window.confirm("Закрыть без сохранения? Введённое пропадёт.");
  }
  function tryClose() { if (canClose()) closeDlg(s.ov); }
  openDlg(s.ov, canClose);
  name.focus();
  async function doSave() {
    if (saving || blocked) return;
    const f = { name: name.value.trim(), address: addr.value.trim(), contact: contact.value.trim(), phone: phone.value.trim(), days: [...days].sort((a, b) => a - b) };
    const e = U.buyerFormError(f);
    if (e) { ferr.textContent = e; return; }
    if (f.phone) f.phone = U.phoneDigits(f.phone);
    saving = true; save.disabled = true; save.textContent = "Сохраняю…"; ferr.textContent = "";
    const r = await ask("buyer_add", { uid: uidCur, ...f });
    saving = false; save.textContent = "Сохранить";
    if (r.net) { blocked = true; ferr.textContent = r.message + " - магазин мог сохраниться. Закройте окно и проверьте список на вкладке «Маршрут», прежде чем заводить его снова."; return; }
    save.disabled = false;
    if (U.noAccess(r)) { authLost(); return; }
    if (!r.ok) { ferr.textContent = U.errText(r); return; }
    closeDlg(s.ov);
    if (r.buyer) { applyBuyer(r.buyer); patched(); }
    say("Добавлен: " + ((r.buyer && r.buyer.name) || f.name) + (f.days.length ? "" : ". Дней доставки нет - он в «Остальных магазинах»"));
    load(true);
  }
}

// ---------------------------------------------------------------- замечание
// Своя кнопка в шапке; уходит действием feedback с кодом этого входа (код в сведения не кладём). В пробном режиме кнопки нет.
function mountFeedback() {
  if (!window.TandemFeedback || MOCK_ON) { $("fbbtn").hidden = true; return; }
  window.TandemFeedback.mount({
    source: "driver", build: BUILD, attachTo: $("fbbtn"),
    screen: () => "Опт · " + TABS[S.tab] + (S.home ? " · " + (isOwner() ? "собственник" : "водитель") : ""),
    send: async (message, context) => {
      if (!S.pin) return { ok: false, error: "Сначала войдите - замечание отправляется с вашим кодом" };
      const r = await post({ action: "feedback", payload: { pin: S.pin, source: isOwner() ? "owner" : "driver", message, page: "opt.html", context: { ...context, who: S.home ? S.home.who : "" } } });
      if (U.noAccess(r)) return { ok: false, error: "Сервер не принял код - выйдите и войдите заново" };
      return r;
    },
  });
}

// ---------------------------------------------------------------- запуск
async function start() {
  $("lbtn").addEventListener("click", doLogin);
  $("lpin").addEventListener("keydown", (e) => { if (e.key === "Enter" && !e.repeat) $("lbtn").click(); });   // одно нажатие - одна попытка
  $("refresh").addEventListener("click", () => load(false));
  $("logout").addEventListener("click", logout);
  for (const t of Object.keys(TABS)) $("tab-" + t).addEventListener("click", () => setTab(t));
  $("toast").addEventListener("click", () => { $("toast").hidden = true; });
  if (MOCK_ON) {
    $("mockbar").hidden = false;
    try { MOCK = (await import("./mock.js?v=46")).createMock(); }
    catch { $("mockbar").textContent = "Пробный режим не загрузился - обновите страницу"; return; }
  }
  mountFeedback();
  const kept = store.get(PIN_KEY, "");
  if (kept) { S.pin = String(kept); openShell(null); }
  else showLogin("");
}
start();
