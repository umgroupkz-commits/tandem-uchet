// Вкладка «Заказы» кассы (0050) и страница «Заказы клиентов» (zakazy.html, 0081): заказы из WhatsApp-бота и записанные
// вручную (по телефону, в магазине) - в одной таблице. «Лента» - новые и незакрытые заказы; «Календарь» (0081) - месяц,
// заказы выбранного дня и «Что приготовить» (сеты разложены по техкарте). Новый заказ бота продавец подтверждает здесь
// или в Telegram - кто первым; ручной заказ сразу «подтверждён» (или «ждёт предоплаты», «оплачен») и выдаётся в одно
// касание. «Выдан»/«Доставлен» у точки с кассой пробивает чек на сервере (uid заказа), очередь чеков планшета не участвует.
// ctx: call(action, payload) - запрос от имени точки (обрыв связи - исключение); seller() - кто работает; onCount(n) -
// число новых заказов; onCheck(uid, to) - касса пробивает чек выданного заказа; noIssue - на странице заказов у точки
// с кассой «Выдан» и «Доставлен» не показываются (чек - на кассе); page - 'zakazy' для страницы заказов; pointName().
import { el, fmt, toast, uid as newUid } from "../office/ui.js?v=44";
import { printHtml } from "./receipt.js?v=44";
import * as U from "./orders-util.js?v=44";

const POLL = 20000;
const PAY = { cash: "Наличные", kaspi_qr: "Kaspi", card: "Народный" };   // 0075: по банкам, как на кассе
const MENU_TTL = 5 * 60000;
// 0066 (ревизия): authFail - сервер не принял код точки (его сменили): опрос остановлен, иначе каждые 20 секунд
// «неверный код» держал бы общий замок входа собственника и водителя; lastOk/lastFail - когда список обновился и с
// какого времени нет связи; busy - идёт смена статуса или правка, кнопки выключены; recheck - статус «Выдан»/«Доставлен»
// ушёл, а ответ потерялся: после обновления списка выданный заказ отдаёт свой чек кассе на пробитие; pickup - точка
// выдачи заказов (кнопки «Стоп-лист», «+ Заказ», «Календарь»); bar - полоса «смена за ДД.ММ не закрыта» над вкладками кассы.
let R = null, C = null, timer = null, known = new Set(), first = true, sess = 0;
let authFail = false, lastOk = null, lastFail = null, busy = false, recheck = null, pickup = true, bar = null;
// 0081: view - «Лента» (feed) или «Календарь» (cal), помнится на устройстве; month/day - открытые месяц и день; cal -
// ответы corder_month и corder_day с месяцем и днём, на которые их спрашивали; orders - лента (corder_list); sig -
// отпечаток нарисованного: опрос раз в 20 секунд не перерисовывает экран, если ничего не изменилось (не сбивает
// прокрутку и нажатие); menu - меню заказов для формы (запоминается на 5 минут); opening - форма открывается.
let view = "feed", month = null, day = null, cal = null, orders = [], sig = "", menu = null, calSeq = 0, opening = false;

const ls = {
  get(k, d) { try { const v = localStorage.getItem(k); return v === null ? d : JSON.parse(v); } catch { return d; } },
  set(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); } catch { /* приватный режим - без запоминания */ } },
};
const viewKey = () => "tandem_orders_view:" + ((C && C.page) || "kassa");

export function mountOrders(root, ctx) {
  R = root; C = ctx; first = true; known = new Set(); sess++;
  authFail = false; lastOk = null; lastFail = null; busy = false; recheck = null; pickup = true;
  view = ls.get(viewKey(), "feed") === "cal" ? "cal" : "feed";
  day = U.kzToday(); month = U.monthOf(day); cal = null; orders = []; sig = ""; menu = null; opening = false;
  clearInterval(timer); timer = setInterval(load, POLL);
  load();
}
export function stopOrders() {
  sess++; clearInterval(timer); timer = null;
  if (R) R.innerHTML = "";
  if (C && C.onCount) C.onCount(0);
  shiftBar(null);
}

function beep() {
  try { const a = new (window.AudioContext || window.webkitAudioContext)(); const o = a.createOscillator(); o.frequency.value = 880;
    o.connect(a.destination); o.start(); setTimeout(() => { o.stop(); a.close(); }, 350); } catch {}
}
const hm = (d) => d.toLocaleTimeString("ru-RU", { hour: "2-digit", minute: "2-digit" });
const noAccess = (r) => !!r && r.ok === false && r.error === "Нет доступа";
// Запрос не бросает дальше: обрыв связи (исключение или ответ offline) - null.
async function ask(action, payload) {
  try { const r = await C.call(action, payload); return r && r.offline ? null : r; } catch { return null; }
}

async function load() {
  if (!R || authFail) return;
  const s = sess;
  let r;
  try { r = await C.call("corder_list", {}); }
  catch { if (s === sess) { lastFail = lastFail || new Date(); drawStatus(); } return; }   // нет связи - следующий опрос
  if (s !== sess) return;                                          // вышли или перешли к другой точке
  if (noAccess(r)) { stopAuth(); return; }
  if (!r || !r.ok) { lastFail = lastFail || new Date(); drawStatus(); return; }
  lastOk = new Date(); lastFail = null; pickup = r.pickup !== false;
  if (C.page !== "zakazy") shiftBar(r.open_shift || null);        // смена кассы - забота кассы, не страницы заказов
  const fresh = r.orders.filter((o) => o.status === "new" && !known.has(o.id));
  if (!first && fresh.length) { beep(); toast(`Новый заказ: №${fresh.map((o) => o.no).join(", №")}`); }
  for (const o of r.orders) known.add(o.id);
  first = false;
  if (C.onCount) C.onCount(r.orders.filter((o) => o.status === "new").length);
  // Статус ушёл, а ответ потерялся: если заказ уже выдан, его чек (uid заказа) кассе нужно пробить в налоговой.
  if (recheck) {
    const x = r.orders.find((o) => o.id === recheck.id);
    if (x && x.status === recheck.to && C.onCheck) C.onCheck(recheck.uid, recheck.to);
    recheck = null;
  }
  orders = r.orders;
  if (view === "cal" && pickup) { await loadCal(s); return; }
  render();
}

// Месяц и день календаря. Ответ на устаревший запрос (уже открыли другой день) не рисуется.
async function loadCal(s = sess) {
  const n = ++calSeq, m = month, d = day;
  const [a, b] = await Promise.all([ask("corder_month", { month: m }), d ? ask("corder_day", { date: d }) : Promise.resolve({ ok: true, none: true })]);
  if (s !== sess || n !== calSeq) return;
  if (noAccess(a) || noAccess(b)) { stopAuth(); return; }
  if (!a || !b) { lastFail = lastFail || new Date(); if (!cal || cal.month !== m || cal.day !== d) cal = { month: m, day: d, offline: true }; render(); return; }
  cal = { month: m, day: d, m: a, d: b };
  render();
}
function openCal(m, d) {
  month = m; day = d; render(); loadCal();
}
function setView(v) {
  if (busy) return;
  view = v; ls.set(viewKey(), v);
  render();
  if (v === "cal") loadCal(); else load();
}

// Код точки не принят: опрос останавливается, продавец видит, что делать (как досылка чеков в js/kassa/app.js).
function stopAuth() {
  authFail = true; clearInterval(timer); timer = null;
  if (C && C.onCount) C.onCount(0);
  shiftBar(null);
  toast(C && C.page === "zakazy" ? "Сервер не принял код точки: выйдите и войдите заново" : "Сервер не принял код точки: заказы не обновляются. Выйдите и войдите в кассу заново", "bad");
  if (!R) return;
  R.innerHTML = ""; sig = "";
  R.append(el("div", { class: "note" }, "Сервер не принял код точки - его могли сменить. Заказы больше не обновляются: выйдите и войдите заново с новым кодом."));
}

// Когда список обновлялся: без этого продавец не знает, что новых заказов не видно из-за связи.
function statusText() {
  if (lastFail) return "Нет связи с " + hm(lastFail) + (lastOk ? ": список от " + hm(lastOk) + ", новые заказы могут не показываться" : "");
  return lastOk ? "Обновлено в " + hm(lastOk) : "";
}
function drawStatus() {
  const s = R && R.querySelector(".ordstatus");
  if (s) { s.textContent = statusText(); s.className = "ordstatus " + (lastFail ? "pill bad" : "dim"); }
}

// Полоса «смена за ДД.ММ не закрыта» (0066): над всеми вкладками кассы, под полосой закрытой смены.
function shiftBar(d) {
  if (!d) { if (bar) bar.remove(); bar = null; return; }
  if (!bar || !bar.isConnected) {
    bar = el("div", { class: "closedbar", role: "alert" });
    const anchor = document.getElementById("closedbar");
    if (anchor) anchor.after(bar); else if (R && R.parentNode) R.parentNode.insertBefore(bar, R);
  }
  const t = String(d).split("-").reverse().join(".");
  bar.textContent = "";
  bar.append(el("span", {}, `Смена за ${t} не закрыта. Закройте её: «Смена» → «Закрыть смену», в отчёте выберите дату ${t}.`));
}

// ---------------------------------------------------------------- отрисовка
function render() {
  if (!R || authFail) return;
  const key = JSON.stringify([view, pickup, !!C.noIssue, view === "cal" && pickup ? [month, day, cal] : orders]);
  if (key === sig) { drawStatus(); return; }
  sig = key;
  const top = R.scrollTop;
  R.innerHTML = "";
  R.append(el("div", { class: "tools" },
    pickup ? el("div", { class: "seg", role: "group", "aria-label": "Вид" },
      el("button", { "aria-pressed": String(view === "feed"), disabled: busy, onclick: () => setView("feed") }, "Лента"),
      el("button", { "aria-pressed": String(view === "cal"), disabled: busy, onclick: () => setView("cal") }, "Календарь")) : null,
    pickup ? el("button", { class: "primary", disabled: busy, onclick: () => orderForm(null) }, "+ Заказ") : null,
    pickup ? el("button", { class: "ghost", onclick: stopList, disabled: busy }, "Стоп-лист") : null,
    el("button", { class: "ghost", onclick: () => { sig = ""; load(); }, disabled: busy }, "Обновить"),
    el("span", { class: "ordstatus dim", style: "align-self:center" }, statusText())));
  if (view === "cal" && pickup) drawCal(); else drawFeed();
  drawStatus();
  R.scrollTop = top;
}

function drawFeed() {
  const groups = [["Новые", (o) => o.status === "new"], ["В работе", (o) => U.OPEN.has(o.status) && o.status !== "new"],
                  ["Закрытые", (o) => !U.OPEN.has(o.status)]];
  for (const [title, f] of groups) {
    const list = orders.filter(f);
    if (!list.length) continue;
    R.append(el("h3", {}, `${title} (${list.length})`), ...list.map(card));
  }
  if (!orders.length) R.append(el("div", { class: "dim" }, "Заказов нет"));
}

function drawCal() {
  const today = U.kzToday();
  const mOk = !!(cal && cal.month === month && cal.m && cal.m.ok);
  R.append(el("div", { class: "calnav" },
    el("button", { class: "ghost", "aria-label": "Прошлый месяц", onclick: () => openCal(U.addMonth(month, -1), null) }, "‹"),
    el("b", {}, U.monthTitle(month)),
    el("button", { class: "ghost", "aria-label": "Следующий месяц", onclick: () => openCal(U.addMonth(month, 1), null) }, "›"),
    el("button", { class: "ghost", onclick: () => openCal(U.monthOf(today), today) }, "Сегодня")));
  const g = el("div", { class: "calgrid" }, ...U.WD_SHORT.map((w) => el("div", { class: "wd" }, w)));
  for (const c of U.calCells(month, mOk ? cal.m.days : [], today, day).flat()) {
    g.append(el("button", { class: "cd" + (c.inMonth ? "" : " out") + (c.today ? " today" : "") + (c.sel ? " sel" : "") + (c.past ? " past" : ""),
      "aria-pressed": String(c.sel), "aria-label": U.dayTitle(c.date) + (c.n ? ": " + U.ordersWord(c.n) + " на " + U.money(c.sum) : ""),
      title: c.n ? U.ordersWord(c.n) + " на " + U.money(c.sum) : "", onclick: () => openCal(U.monthOf(c.date), c.date) },
      el("span", { class: "dn" }, String(c.day)),
      c.n ? el("span", { class: "cn" }, c.n + " зак.") : null,
      c.n ? el("span", { class: "cs" }, U.money(c.sum)) : null,
      c.new ? el("span", { class: "mk bad" }, "новый") : c.wait ? el("span", { class: "mk warn" }, "ждёт оплаты") : null));
  }
  R.append(g);
  if (cal && cal.month === month && cal.m && !cal.m.ok) R.append(el("div", { class: "note" }, cal.m.message || cal.m.error || "Календарь не загрузился"));
  else if (cal && cal.month === month && cal.day === day && cal.offline) R.append(el("div", { class: "note" }, "Нет связи - календарь не загрузился. Нажмите «Обновить»."));
  if (!day) { R.append(el("div", { class: "dim", style: "margin-top:10px" }, "Нажмите на число - ниже появятся заказы этого дня.")); return; }
  const dd = cal && cal.month === month && cal.day === day && cal.d && cal.d.ok && !cal.d.none ? cal.d : null;
  const list = dd ? dd.orders || [] : [];
  const s = U.daySum(list);
  R.append(el("div", { class: "dayhead" },
    el("h3", {}, U.dayTitle(day)),
    dd ? el("span", { class: "dim" }, s.n ? `${U.ordersWord(s.n)} на ${U.money(s.sum)}` : "заказов нет") : null,
    el("span", { class: "grow" }),
    day >= today ? el("button", { disabled: busy, onclick: () => orderForm(null, day) }, "+ Заказ на этот день") : null,
    dd && list.length ? el("button", { class: "ghost", onclick: () => printDay(dd) }, "Печать") : null));
  if (cal && cal.day === day && cal.month === month && cal.d && !cal.d.ok) { R.append(el("div", { class: "note" }, cal.d.message || cal.d.error || "Заказы дня не загрузились")); return; }
  if (!dd) { if (!(cal && cal.offline)) R.append(el("div", { class: "dim" }, "Загружаю…")); return; }
  for (const o of list) R.append(card(o));
  R.append(prepBlock(dd.prep, day));
}

// «Что приготовить» на день: блюда всех заказов дня, кроме отказов и отмен; сеты разложены по техкарте.
function prepBlock(prep, d) {
  const rows = U.prepTableRows(prep), sets = (prep && prep.sets) || [];
  const box = el("div", { class: "card prep" }, el("h3", {}, "Что приготовить на " + U.dayTitle(d)));
  if (!rows.length) { box.append(el("div", { class: "dim" }, "Готовить нечего: заказов на этот день нет или все отменены.")); return box; }
  box.append(el("table", {},
    el("tr", {}, el("th", {}, "Позиция"), el("th", {}, "Ед."), el("th", { class: "num" }, "Всего"), el("th", { class: "num" }, "из них в сетах")),
    ...rows.map((r) => el("tr", {}, el("td", {}, r.name, r.no_chart ? el("div", { class: "pill warn" }, "сет без техкарты - уточните состав") : null),
      el("td", {}, r.unit), el("td", { class: "num" }, r.qty), el("td", { class: "num" }, r.in_sets)))));
  if (sets.length) box.append(el("div", { class: "dim", style: "margin-top:6px" },
    "Сеты в заказах: " + sets.map((x) => `${x.name} - ${U.qtyStr(x.qty)}` + (x.has_chart ? "" : " (нет техкарты)")).join("; ")));
  return box;
}
function printDay(dd) {
  printHtml(U.dayPrintHtml({ date: dd.date || day, point: C.pointName ? C.pointName() : "", orders: dd.orders || [], prep: dd.prep }));
}

const pillKind = (s) => (["new", "rejected", "cancelled", "not_collected"].includes(s) ? " bad" : s === "awaiting_prepay" ? " warn"
  : ["paid", "issued", "delivered"].includes(s) ? " ok" : "");
function card(o) {
  const manual = U.isManual(o), opt = { noIssue: !!C.noIssue };
  const btns = U.nextMoves(o, opt).map(([to, title]) => el("button", { class: U.REASON.has(to) ? "ghost" : "", disabled: busy, onclick: () => move(o, to) }, title));
  if (U.canEdit(o)) btns.push(el("button", { class: "link", disabled: busy, onclick: () => (manual ? orderForm(o) : editOrder(o)) }, "Править"));
  return el("div", { class: "card" + (o.status === "new" ? " hot" : "") + (U.ACTIVE(o) ? "" : " off") },
    el("div", { class: "ohead" },
      el("b", {}, `№${o.no} · ${U.ddmm(o.for_date)} к ${o.ready_by} · ${fmt(o.total)} ₸`),
      el("span", { class: "pill" + pillKind(o.status) }, o.status_name),
      manual ? null : el("span", { class: "pill" }, "WhatsApp")),
    el("div", {}, o.kind === "delivery" ? `Доставка: ${o.address || ""}` : "Самовывоз", " · ", o.client_name || "", " ",
      o.client_phone ? el("a", { href: U.telHref(o.client_phone) }, U.phoneView(o.client_phone)) : null),
    el("div", { class: "dim" }, U.linesText(o.lines)),
    o.comment ? el("div", { class: "ocomm" }, "Комментарий: " + o.comment) : null,
    o.prepay_suggested && o.status === "new" ? el("div", { class: "pill bad" }, "по правилу нужна предоплата") : null,
    o.confirmed_by ? el("div", { class: "dim" }, "Кто принял: " + o.confirmed_by) : null,
    o.courier ? el("div", { class: "dim" }, "Курьер: " + o.courier) : null,
    o.reason ? el("div", { class: "dim" }, "Причина: " + o.reason) : null,
    U.issueHidden(o, opt) ? el("div", { class: "dim" }, "Выдачу и оплату пробивайте на кассе") : null,
    btns.length ? el("div", { class: "actions" }, ...btns) : null);
}

// Пока идёт смена статуса или правка, кнопки заказов выключены: второе нажатие не уходит вторым запросом (0066).
function setBusy(on) {
  busy = on;
  if (R) for (const b of R.querySelectorAll(".actions button, .tools button, .dayhead button")) b.disabled = on;
}

// ---------------------------------------------------------------- статусы
const reasonTitle = (o, to) => `№${o.no}: ` + (to === "rejected" ? "почему отказываем?"
  : to === "not_collected" ? (o.kind === "delivery" ? "почему не доставлено?" : "почему не забрали?") : "почему отменяем?");
async function move(o, to) {
  if (busy) return;
  const p = { id: o.id, to };
  if (U.REASON.has(to)) {
    const v = await askText({ title: reasonTitle(o, to), hint: U.isManual(o) ? "Причина" : "Причину увидит клиент", quick: U.quickReasons(o, to) });
    if (!v) return; p.reason = v;
  }
  if (to === "handed_to_courier") { const v = await askText({ title: `№${o.no}: кто везёт?`, hint: "Имя курьера", ok: "Передан курьеру" }); if (!v) return; p.courier = v; }
  if (U.PAYTO.has(to)) { const v = await payDialog(o); if (!v) return; p.pay_kind = v; }
  if (busy) return;
  setBusy(true);
  let r;
  try { r = await C.call("corder_status", { ...p, seller: C.seller() }); if (r && r.offline) throw new Error("offline"); }
  catch (e) {
    // Запрос мог дойти: статус и чек заказа уже могли записаться. Проверяем по списку (выданный - пробиваем его чек).
    setBusy(false);
    if (U.PAYTO.has(to)) recheck = { id: o.id, uid: o.uid, to };
    toast("Нет связи - неизвестно, изменился ли статус. Проверьте заказ в списке", "bad"); sig = ""; load(); return;
  }
  setBusy(false);
  if (noAccess(r)) { stopAuth(); return; }
  if (!r.ok) { toast(r.message || r.error || "Не получилось - повторите", "bad"); sig = ""; load(); return; }
  toast(`№${o.no}: ${r.order.status_name}`); sig = ""; load();
  // 0053: чек заказа (uid заказа) создал сервер - касса пробивает его в налоговой, как свой
  if (U.PAYTO.has(to) && C.onCheck) C.onCheck(o.uid, to);
}

function payDialog(o) {
  return new Promise((done) => {
    const ov = el("div", { class: "overlay" });
    const box = el("div", { class: "card" }, el("h3", {}, `№${o.no}: ${fmt(o.total)} ₸ - чем оплатили?`),
      o.status === "paid" ? el("div", { class: "dim" }, "Предоплата уже получена - выберите, чем платил клиент.") : null,
      ...Object.entries(PAY).map(([k, t]) => el("button", { onclick: () => { ov.remove(); done(k); } }, t)),
      el("button", { class: "ghost", onclick: () => { ov.remove(); done(null); } }, "Назад"));
    ov.append(box); document.body.append(ov);
  });
}

// Окно с полем: причина отмены, курьер. Частые ответы - кнопками (вписываются в поле, текст можно поправить).
function askText({ title, hint = "", quick = [], ok = "Готово" }) {
  return new Promise((done) => {
    const ov = el("div", { class: "overlay" });
    const inp = el("input", { class: "asktext", autocomplete: "off", maxlength: "300", placeholder: hint, "aria-label": hint || title });
    const finish = (v) => { ov.remove(); done(v); };
    const go = () => { const v = inp.value.trim(); if (!v) { inp.focus(); return; } finish(v); };
    inp.addEventListener("keydown", (e) => {
      if (e.key === "Enter" && !e.isComposing) { e.preventDefault(); go(); }
      if (e.key === "Escape") finish(null);
    });
    ov.append(el("div", { class: "card", role: "dialog", "aria-label": title }, el("h3", {}, title),
      quick.length ? el("div", { class: "quick" }, ...quick.map((q) => el("button", { type: "button", class: "ghost", onclick: () => { inp.value = q; inp.focus(); } }, q))) : null,
      inp,
      el("div", { class: "actions" }, el("button", { class: "ghost", onclick: () => finish(null) }, "Назад"), el("button", { class: "primary", onclick: go }, ok))));
    document.body.append(ov);
    inp.focus();   // сразу, в обработчике нажатия: иначе на телефоне не откроется клавиатура, а набранное уйдёт мимо поля
  });
}

// ---------------------------------------------------------------- правка заказа бота
// Что изменилось в окне правки (0066): на сервер уходят только изменённые поля - правка адреса не гоняет заказ через
// проверки нового заказа, а прежние строки сохраняют цену, по которой заказ приняли. Пустое или 0 - строку убрать;
// не число - ошибка (раньше такая строка молча пропадала из заказа).
export function editChanges(o, v) {
  const out = {}, lines = [];
  for (const l of o.lines) {
    const raw = String(v.qty[l.item_code] ?? "").replace(/\s/g, "").replace(",", ".");
    if (raw === "" || Number(raw) === 0) continue;
    if (!/^\d+(\.\d+)?$/.test(raw)) return { error: "Количество «" + l.title + "» - число" };
    lines.push({ item_code: l.item_code, qty: raw });
  }
  const was = new Map(o.lines.map((l) => [l.item_code, Number(l.qty)]));
  if (lines.length !== o.lines.length || lines.some((l) => Math.abs(Number(l.qty) - was.get(l.item_code)) > 1e-9)) out.lines = lines;
  if (v.date && v.date !== o.for_date) out.for_date = v.date;
  if (v.time && v.time !== o.ready_by) out.ready_by = v.time;
  if (o.kind === "delivery" && String(v.address || "").trim() !== String(o.address || "").trim()) out.address = String(v.address || "").trim();
  return out;
}

async function editOrder(o) {
  if (busy) return;
  const ov = el("div", { class: "overlay" });
  const qty = new Map();
  const date = el("input", { type: "date", value: o.for_date });
  const time = el("input", { type: "time", value: o.ready_by });
  const addr = el("input", { value: o.address || "", placeholder: "Адрес" });
  const rows = o.lines.map((l) => { const i = el("input", { inputmode: "decimal", value: String(l.qty).replace(".", ","), style: "width:80px" }); qty.set(l.item_code, i);
    return el("div", {}, l.title, " ", i, " ", l.unit); });
  const save = el("button", { onclick: async () => {
    const ch = editChanges(o, { qty: Object.fromEntries([...qty].map(([k, i]) => [k, i.value])), date: date.value, time: time.value, address: addr.value });
    if (ch.error) { toast(ch.error, "bad"); return; }
    if (!Object.keys(ch).length) { ov.remove(); toast("Ничего не изменилось"); return; }
    save.disabled = true;
    const r = await ask("corder_edit", { id: o.id, seller: C.seller(), ...ch });
    save.disabled = false;
    if (!r) { toast("Нет связи - неизвестно, сохранилась ли правка. Проверьте заказ в списке", "bad"); sig = ""; load(); return; }
    if (noAccess(r)) { ov.remove(); stopAuth(); return; }
    if (!r.ok) { toast(r.message || r.error || "Не получилось - повторите", "bad"); return; }
    ov.remove(); toast(`№${o.no}: сумма ${fmt(r.order.total)} ₸`); sig = ""; load(); } }, "Сохранить");
  const box = el("div", { class: "card" }, el("h3", {}, `Правка №${o.no}`), ...rows, el("div", {}, "Дата ", date, " к ", time),
    o.kind === "delivery" ? addr : null,
    el("div", { class: "actions" }, el("button", { class: "ghost", onclick: () => ov.remove() }, "Отмена"), save));
  ov.append(box); document.body.append(ov);
}

// ---------------------------------------------------------------- новый заказ и правка ручного (0081)
async function menuRows() {
  if (menu && Date.now() - menu.at < MENU_TTL) return menu.rows;
  const r = await ask("cmenu_point_list", {});
  if (!r) { toast("Нет связи - меню заказов не загрузилось", "bad"); return null; }
  if (noAccess(r)) { stopAuth(); return null; }
  if (!r.ok) { toast(r.message || r.error || "Меню заказов не загрузилось", "bad"); return null; }
  menu = { at: Date.now(), rows: r.rows || [] };
  return menu.rows;
}
// Кнопки-переключатель (самовывоз/доставка, предоплата): выбранная - aria-pressed.
function seg(options, value, onChange, label) {
  const box = el("div", { class: "seg", role: "group", "aria-label": label || "" });
  for (const [k, t] of options) box.append(el("button", { type: "button", "aria-pressed": String(k === value), onclick: () => {
    for (const b of box.children) b.setAttribute("aria-pressed", String(b === btnOf(k)));
    onChange(k); } }, t));
  const btnOf = (k) => box.children[options.findIndex(([x]) => x === k)];
  return box;
}

// Одна форма - новый заказ (o = null) и правка ручного заказа. uid нового заказа создаётся при открытии формы и
// живёт до успеха: «Сохранить» после обрыва связи вернёт тот же заказ, а не запишет второй.
async function orderForm(o, presetDate) {
  if (busy || opening) return;
  opening = true;
  const rows = await menuRows();
  opening = false;
  if (!rows) return;
  const isNew = !o, today = U.kzToday();
  const f = {
    client_name: o ? o.client_name || "" : "", client_phone: o ? U.phoneView(o.client_phone) : "",
    for_date: o ? o.for_date : presetDate || (view === "cal" && day && day >= today ? day : U.addDays(today, 1)),
    ready_by: o ? o.ready_by : "", kind: o ? o.kind : "pickup", address: o ? o.address || "" : "", comment: o ? o.comment || "" : "",
    prepay: "", lines: o ? o.lines.map((l) => ({ item_code: l.item_code, title: l.title, unit: l.unit, qty: U.qtyStr(l.qty), price: Number(l.price) })) : [] };
  const uid = isNew ? newUid() : null;
  let unsure = false, dirty = false, saving = false;
  const id = (k) => "of-" + k;
  const field = (k, title, input) => el("div", {}, el("label", { class: "fl", for: id(k) }, title), input);

  const name = el("input", { id: id("name"), value: f.client_name, autocomplete: "off", maxlength: "100" });
  const phone = el("input", { id: id("phone"), type: "tel", inputmode: "tel", value: f.client_phone, autocomplete: "off", placeholder: "8 701 123 45 67" });
  phone.addEventListener("blur", () => { if (U.phoneOk(phone.value)) phone.value = U.phoneView(U.phoneDigits(phone.value)); });
  const date = el("input", { id: id("date"), type: "date", value: f.for_date, min: today });
  const time = el("input", { id: id("time"), type: "time", value: f.ready_by, step: "900" });
  const addr = el("input", { id: id("addr"), value: f.address, autocomplete: "off", maxlength: "300", placeholder: "Улица, дом, квартира, ориентир" });
  const addrBox = el("div", { hidden: f.kind !== "delivery" }, field("addr", "Адрес доставки", addr));
  const kindSeg = seg([["pickup", "Самовывоз"], ["delivery", "Доставка"]], f.kind, (v) => { f.kind = v; addrBox.hidden = v !== "delivery"; dirty = true; }, "Получение");
  const search = el("input", { id: id("q"), class: "msearch", type: "search", autocomplete: "off", placeholder: "Начните вводить: сет, манты, курник" });
  const allBtn = el("button", { type: "button", class: "link", onclick: () => fill(true) }, "Всё меню");
  const sres = el("div", { class: "sres", hidden: true });
  const linesBox = el("div", { class: "olines" });
  const total = el("div", { class: "tot" });
  const prepaySeg = isNew ? seg(U.PREPAY, "", (v) => { f.prepay = v; dirty = true; }, "Предоплата") : null;
  if (prepaySeg) prepaySeg.classList.add("col");   // на телефоне три варианта - столбиком, в строку не помещаются
  const comment = el("textarea", { id: id("comm"), maxlength: "500", rows: "3", placeholder: "Сколько и чем внесли предоплату, пожелания, то, чего нет в меню" });
  comment.value = f.comment;
  const ferr = el("div", { class: "err", role: "alert" });
  const save = el("button", { class: "primary", onclick: doSave }, "Сохранить");
  const ov = el("div", { class: "overlay" });
  const box = el("div", { class: "card oform", role: "dialog", "aria-label": isNew ? "Новый заказ" : "Правка заказа" },
    el("h3", {}, isNew ? "Новый заказ" : `Правка заказа №${o.no}`),
    el("div", { class: "row2" }, field("name", "Имя клиента", name), field("phone", "Телефон", phone)),
    el("div", { class: "row2" }, field("date", "Дата", date), field("time", "К какому часу", time)),
    el("div", { class: "fl" }, "Получение"), kindSeg, addrBox,
    el("div", { class: "flrow" }, el("label", { class: "fl", for: id("q") }, "Что заказали"), allBtn), search, sres, linesBox, total,
    isNew ? el("div", { class: "fl" }, "Предоплата") : null, prepaySeg,
    field("comm", "Комментарий", comment),
    ferr,
    el("div", { class: "actions" }, el("button", { class: "ghost", onclick: tryClose }, "Отмена"), save));
  box.addEventListener("input", (e) => { if (e.target !== search) dirty = true; });
  ov.append(box); document.body.append(ov);
  const onKey = (e) => { if (e.key === "Escape" && document.body.contains(ov) && !document.querySelector(".overlay .asktext")) tryClose(); };
  document.addEventListener("keydown", onKey);

  const lineSumText = (l) => { const q = U.qtyOf(l.qty); return q > 0 ? U.money(U.lineSum(q, l.price)) : "-"; };
  const drawTotal = () => { total.textContent = f.lines.length ? "Итого: " + U.money(U.linesTotal(f.lines)) : ""; };
  function drawLines() {
    linesBox.innerHTML = "";
    f.lines.forEach((l, k) => {
      const q = el("input", { inputmode: "decimal", autocomplete: "off", value: l.qty, "aria-label": "Количество: " + l.title, "data-code": l.item_code });
      const sum = el("span", { class: "lsum" }, lineSumText(l));
      q.addEventListener("input", () => { l.qty = q.value; sum.textContent = lineSumText(l); drawTotal(); });
      q.addEventListener("focus", () => setTimeout(() => { if (document.activeElement === q) q.select(); }, 0));
      linesBox.append(el("div", { class: "ol" },
        el("div", { class: "n" }, l.title, el("i", {}, U.money(l.price) + " за " + l.unit)), q, el("span", { class: "u" }, l.unit), sum,
        el("button", { type: "button", class: "x", "aria-label": "Убрать " + l.title, onclick: () => { f.lines.splice(k, 1); dirty = true; drawLines(); } }, "×")));
    });
    if (!f.lines.length) linesBox.append(el("div", { class: "dim" }, "Позиций пока нет - найдите их поиском выше."));
    drawTotal();
  }
  function fill(all) {
    sres.innerHTML = "";
    const q = search.value;
    if (!all && !q.trim()) { sres.hidden = true; return; }
    const found = all ? rows : U.menuSearch(rows, q, 30);
    let sec = null;
    for (const r of found) {
      if (all && r.section !== sec) { sec = r.section; sres.append(el("div", { class: "sec" }, sec || "")); }
      const stop = r.stop_until && r.stop_until >= date.value;
      sres.append(el("button", { type: "button", onclick: () => add(r) },
        el("span", {}, r.title_ru, stop ? el("span", { class: "pill bad" }, "нет до " + U.ddmm(r.stop_until)) : null),
        el("span", { class: "dim" }, U.money(r.price) + " / " + r.unit_label)));
    }
    if (!found.length) sres.append(el("div", { class: "dim", style: "padding:8px" }, "В меню заказов такой позиции нет. Нет в меню - напишите в комментарий."));
    sres.hidden = false;
  }
  function add(r) {
    if (!f.lines.some((l) => l.item_code === r.item_code))
      f.lines.push({ item_code: r.item_code, title: r.title_ru, unit: r.unit_label, qty: U.qtyStr(Number(r.min_qty) || 1), price: Number(r.price) });
    dirty = true; search.value = ""; sres.innerHTML = ""; sres.hidden = true; drawLines();
    // Количество выделено сразу: набранная цифра заменяет минимальное количество, а не дописывается к нему.
    const inp = [...linesBox.querySelectorAll("input[data-code]")].find((i) => i.dataset.code === String(r.item_code));
    if (inp) { inp.focus(); inp.select(); }
  }
  search.addEventListener("input", () => fill(false));
  search.addEventListener("keydown", (e) => {
    if (e.key !== "Enter" || e.isComposing) return;
    e.preventDefault();
    const b = sres.querySelector("button"); if (b && !sres.hidden) b.click();
  });
  drawLines();
  setTimeout(() => (isNew ? name : search).focus(), 0);

  function close() { ov.remove(); document.removeEventListener("keydown", onKey); }
  function tryClose() {
    if (saving) return;
    if (unsure && !window.confirm("Заказ мог сохраниться. Закрыть окно? Прежде чем записывать его снова, проверьте календарь.")) return;
    if (!unsure && dirty && !window.confirm("Закрыть без сохранения? Введённое пропадёт.")) return;
    close();
  }
  async function doSave() {
    if (saving) return;
    Object.assign(f, { client_name: name.value, client_phone: phone.value, for_date: date.value, ready_by: time.value, address: addr.value, comment: comment.value });
    const e = U.formError(f, { isNew });
    if (e) { ferr.textContent = e; return; }
    let action, payload;
    if (isNew) { action = "corder_new"; payload = { ...U.newPayload(f, uid), seller: C.seller() }; }
    else {
      const ch = U.editPayload(o, f);
      if (!Object.keys(ch).length) { close(); toast("Ничего не изменилось"); return; }
      action = "corder_edit"; payload = { id: o.id, seller: C.seller(), ...ch };
    }
    saving = true; save.disabled = true; save.textContent = "Сохраняю…"; ferr.textContent = "";
    const r = await ask(action, payload);
    saving = false; save.disabled = false; save.textContent = "Сохранить";
    if (!r) {
      unsure = true;
      ferr.textContent = isNew ? "Не знаю, сохранился ли заказ - нажмите «Сохранить» ещё раз, второй заказ не появится."
        : "Нет связи - неизвестно, сохранилась ли правка. Нажмите «Сохранить» ещё раз.";
      return;
    }
    if (noAccess(r)) { close(); stopAuth(); return; }
    if (!r.ok) { ferr.textContent = r.message || r.error || "Не получилось - повторите"; return; }
    close();
    toast(isNew ? `Заказ №${r.order.no} на ${U.ddmm(r.order.for_date)} записан` + (r.repeat ? " (он уже был сохранён)" : "")
      : `№${o.no}: сохранено, сумма ${fmt(r.order.total)} ₸`);
    if (view === "cal") { month = U.monthOf(r.order.for_date); day = r.order.for_date; }
    sig = ""; load();
  }
}

// ---------------------------------------------------------------- стоп-лист бота
async function stopList() {
  const r = await ask("cmenu_point_list", {});
  if (!r) { toast("Нет связи", "bad"); return; }
  if (noAccess(r)) { stopAuth(); return; }
  if (!r.ok) { toast(r.message || "Не получилось - повторите", "bad"); return; }
  menu = { at: Date.now(), rows: r.rows || [] };
  const today = U.kzToday();
  const ov = el("div", { class: "overlay" });
  const box = el("div", { class: "card" }, el("h3", {}, "Сегодня нет (бот перестанет предлагать)"),
    ...r.rows.map((x) => el("label", {}, el("input", { type: "checkbox", checked: x.stopped, onchange: async (e) => {
      const s = await ask("cmenu_stop", { item_code: x.item_code, until: e.target.checked ? today : "" });
      menu = null;
      if (!s || !s.ok) { e.target.checked = !e.target.checked; toast((s && s.message) || (s ? "Не получилось - повторите" : "Нет связи"), "bad"); } } }), " ", x.title_ru)),
    el("button", { onclick: () => ov.remove() }, "Готово"));
  ov.append(box); document.body.append(ov);
}
