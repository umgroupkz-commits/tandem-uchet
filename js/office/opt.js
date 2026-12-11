// Раздел «Опт» (0083): оптовые заявки магазинов на полуфабрикаты в пачках. Вкладки: «Заявки» - календарь по дню
// доставки, решения по долгу, приём, частично, перенос, отгрузка расходной накладной со склада отгрузки, печать
// накладной, оплата и «в долг»; «Покупатели» - адрес, дни доставки, лимит долга, скидка и акция, ЭСФ; «Прайс» - цена
// кассы Енешки минус общая скидка, своя цена позиции, настройки опта; «Деньги» - что собрал водитель и что сдал;
// «Отчёт» - неделя: заказано, отгружено, вовремя, маржа по позициям и группам, кг по дням; «ЭСФ» - отметки бухгалтера.
// Права - раздел opt: сервер проверяет сам, здесь лишь не показываем кнопок, которые он отклонит. Кухня видит опт в плане
// «Склад → Заявки» (kitchenBlock ниже). Страница водителя - opt.html, отдельно.
// office.html?mock=1 - выдуманные ответы вместо сервера (opt-mock.js; в обычном режиме этот файл не грузится).
import { api, can, LONG_MS } from "./api.js?v=45";
import { el, toast, errText, modal, today, isoDate, uid, confirmDlg, debounce, saveFailed } from "./ui.js?v=45";
import { fmtDateTime, itemPicker } from "./inputs.js?v=45";
import { printHtml } from "../kassa/receipt.js?v=45";
import * as U from "../kassa/orders-util.js?v=45";
import * as O from "./opt-util.js?v=45";

export const MOCK = typeof location !== "undefined" && /[?&]mock=1(&|$)/.test(String(location.search || ""));
let mockP = null;
// Все запросы раздела - через call(): в режиме ?mock=1 на них отвечает opt-mock.js, остальное уходит на сервер как обычно.
// Заглушка одна на страницу: первые запросы идут параллельно, поэтому храним обещание, а не готовый объект.
export async function call(action, payload, opts) {
  if (MOCK) {
    mockP = mockP || import("./opt-mock.js?v=45").then((m) => m.createMock(today()));
    const r = await (await mockP)(action, payload || {});
    if (r) return r;
  }
  return api(action, payload, opts);
}

const TABS = [["orders", "Заявки"], ["buyers", "Покупатели"], ["prices", "Прайс"], ["cash", "Деньги"], ["report", "Отчёт"], ["esf", "ЭСФ"]];
let root = null, tabsBar = null, body = null, tab = "orders", seq = 0, home = null;
// Открытый месяц и день календаря, поиск и фильтры вкладок, периоды «Денег», «Отчёта» и «ЭСФ» (ставятся при первом открытии).
const st = { month: U.monthOf(today()), day: today(), bq: "", pq: "", pgrp: "", cash: null, rep: null, esf: null, esfOpen: false };
const T = () => (home && home.today) || today();
const S = () => (home && home.settings) || {};
// Права - из opt_home_get.can: сервер знает роль (бухгалтеру раздел даёт opt:edit, но вести опт он не может - только ЭСФ).
// Пока ответа нет - по правам сессии.
const canDo = (k) => !!(home && home.can && home.can[k]);
const hasCan = (k) => !!(home && home.can && typeof home.can[k] === "boolean");
const canEdit = () => (hasCan("edit") ? canDo("edit") : MOCK || can("opt", "edit"));
const canShip = () => (hasCan("ship") ? canDo("ship") : canEdit());
const rights = () => ({ edit: canEdit(), approve: canDo("approve"), ship: canShip() });
const ru = (a, b) => String(a || "").localeCompare(String(b || ""), "ru");

// ---------- мелкие помощники экрана
const card = (...c) => el("div", { class: "card", style: "padding:0;overflow:auto" }, ...c);
const head = (...cols) => el("tr", {}, ...cols.map((c) => (Array.isArray(c) ? el("th", { class: c[1] }, c[0]) : el("th", {}, c))));
const num = (v) => el("td", { class: "num" }, v);
const tag = (text, cls = "", title) => el("span", { class: ("tag " + cls).trim(), title, style: "margin-left:4px" }, text);
// Кнопка в строке таблицы: нажатие не открывает карточку строки.
const small = (title, fn, cls = "small") => el("button", { class: cls, onclick: (e) => { e.stopPropagation(); fn(e); } }, title);
const failBox = (r) => el("div", {}, el("div", { class: "err" }, errText(r)), el("button", { class: "ghost small", onclick: () => draw() }, "Повторить"));
const statusTag = (o) => tag(o.status_name || O.STATUS_NAME[o.status] || o.status, O.STATUS_CLASS[o.status] || "");
function payTag(o) {
  if (o.status !== "shipped") return null;
  if (!o.pay_status) return tag("оплата не отмечена", "warn", "Водитель ещё не записал ни оплату, ни «в долг»");
  return tag(o.pay_status_name || O.PAY_NAME[o.pay_status], O.PAY_CLASS[o.pay_status] || "");
}
const orderLine = (o) => `${o.buyer_name || "-"}, на ${O.dmy(o.plan_date)}, ${O.money(O.orderSum(o))}`;
const hhmm = (iso) => { const d = new Date(iso); return Number.isNaN(d.getTime()) ? "" : d.toLocaleTimeString("ru-RU", { hour: "2-digit", minute: "2-digit" }); };
// День по часам компьютера из времени сервера (created_at): по Гринвичу ночная запись попала бы во вчера.
const dayOf = (ts) => { const d = new Date(ts); return Number.isNaN(d.getTime()) ? O.dmy(ts) : O.dmy(isoDate(d)); };
const wide = (m) => { m.root.classList.add("opt-wide"); return m; };

// ---------- вкладки
function markTabs() {
  if (tabsBar) for (const b of tabsBar.children) b.classList.toggle("ghost", b.dataset.id !== tab);
}
export function setTab(name) {
  if (!TABS.some(([id]) => id === name)) return;
  tab = name; markTabs();
  if (body) draw();
}
export async function mount(r) {
  root = r;
  tabsBar = el("div", { class: "tabs" }, ...TABS.map(([id, title]) => el("button", { "data-id": id, class: tab === id ? "" : "ghost", onclick: () => setTab(id) }, title)));
  body = el("div");
  if (MOCK) root.append(el("div", { class: "warnbox", style: "margin:0 0 10px" }, "Проверка экранов: ответы раздела выдуманные (адрес с ?mock=1), в базу ничего не пишется."));
  root.append(tabsBar, body);
  await draw();
}

const gridRange = () => { const g = U.monthGrid(st.month); return { date_from: g[0][0].date, date_to: g[g.length - 1][6].date }; };
const TABDEF = {
  orders: { load: () => call("opt_orders_list", gridRange()), extra: holdsOf, build: buildOrders },
  buyers: { load: () => call("opt_buyers_list", {}), build: buildBuyers },
  prices: { load: () => call("opt_prices_list", {}), build: buildPrices },
  cash: { load: () => { st.cash = st.cash || { from: U.addDays(T(), -6), to: T() }; return call("opt_cash_list", { date_from: st.cash.from, date_to: st.cash.to }); }, build: buildCash },
  report: { load: () => { st.rep = st.rep || O.lastWeek(T()); return call("opt_report", { date_from: st.rep.from, date_to: st.rep.to }, { timeout: LONG_MS }); }, build: buildReport },
  esf: { load: () => { st.esf = st.esf || { from: O.monthStart(T()), to: T() }; return call("opt_esf_list", { date_from: st.esf.from, date_to: st.esf.to }); }, build: buildEsf },
};
// quiet - перерисовать на месте (после действия), без «Загрузка…» и прыжка страницы вверх.
async function draw(quiet) {
  const n = ++seq, t = TABDEF[tab];
  if (!quiet) body.replaceChildren(el("div", { class: "dim" }, "Загрузка…"));
  const [h, d] = await Promise.all([call("opt_home_get", {}), t.load()]);
  if (n !== seq) return;
  if (!h.ok) { body.replaceChildren(failBox(h)); return; }
  home = h;
  const x = t.extra && d.ok ? await t.extra(h, d) : null;
  if (n !== seq) return;
  let nodes;
  try { nodes = t.build(d, x); } catch (e) { nodes = [el("div", { class: "err" }, "Экран не открылся: " + ((e && e.message) || e))]; }
  body.replaceChildren(...[nodes].flat(3).filter((v) => v !== null && v !== undefined && v !== false));
}
const refresh = () => draw(true);

// Период «с - по» и быстрые кнопки; меняет состояние вкладки и перерисовывает её.
function periodTools(p, presets, extra = []) {
  const from = el("input", { type: "date", value: p.from, onchange: (e) => { if (e.target.value) { p.from = e.target.value; if (p.to < p.from) p.to = p.from; draw(); } } });
  const to = el("input", { type: "date", value: p.to, onchange: (e) => { if (e.target.value) { p.to = e.target.value; if (p.from > p.to) p.from = p.to; draw(); } } });
  return el("div", { class: "tools" }, el("span", {}, "С"), from, el("span", {}, "по"), to,
    ...presets.map(([t, fn]) => el("button", { class: "ghost", onclick: () => { Object.assign(p, fn()); draw(); } }, t)), ...extra);
}

// Окно с одним обязательным полем (причина, номер ЭСФ): run(значение) - запрос; при успехе окно закрывается.
function askDlg({ title, info, label, placeholder, button, need = "Заполните поле", run, done }) {
  const m = modal(title, { keep: true });
  const inp = el("input", { maxlength: 300, placeholder: placeholder || "" });
  const err = el("div", { class: "err" });
  const go = el("button", { onclick: async () => {
    const v = inp.value.trim();
    if (!v) { err.textContent = need; inp.focus(); return; }
    go.disabled = true; err.textContent = "";
    const r = await run(v);
    go.disabled = false;
    if (!r.ok) { err.textContent = errText(r); return; }
    m.close(); toast(typeof done === "function" ? done(r, v) : done); refresh();
  } }, button);
  m.root.append(...(info ? [el("div", { class: "dim" }, info)] : []), el("label", {}, label, inp), err,
    el("div", { class: "actions" }, el("button", { class: "ghost", onclick: () => m.cancel() }, "Назад"), go));
  inp.focus();
  return m;
}

// ================================================================ «Заявки»
// Заявки «ждёт решения по долгу» - все, и вне открытого месяца: opt_orders_list отдаёт их в holds. Старый ответ без holds -
// берём из месяца и дозапрашиваем ближайшие два месяца, если opt_home_get насчитал больше.
async function holdsOf(h, d) {
  if (Array.isArray(d.holds)) return d.holds;
  if (Array.isArray(h.holds)) return h.holds;
  const seen = (d.orders || []).filter((o) => o.status === "hold");
  if (!h.holds_count || seen.length >= h.holds_count) return seen;
  const r = await call("opt_orders_list", { date_from: U.addDays(T(), -31), date_to: U.addDays(T(), 31) });
  if (!r.ok) return seen;
  const all = new Map(seen.map((o) => [String(o.id), o]));
  for (const o of r.orders || []) if (o.status === "hold") all.set(String(o.id), o);
  return [...all.values()];
}

function holdsBox(holds) {
  const canA = canDo("approve");
  return el("div", { class: "card opt-holds" },
    el("h3", {}, `Ждут решения по долгу: ${holds.length}`),
    ...holds.map((o) => el("div", { class: "opt-hold" },
      el("div", {},
        el("button", { class: "link", onclick: () => openOrder(o) }, `№${o.no}`), " ", el("b", {}, o.buyer_name || "-"),
        ` · на ${O.dmy(o.plan_date)} · ${O.money(o.total)}`,
        el("div", { class: "bad" }, o.hold_reason || "долг больше лимита"),
        el("div", { class: "dim" }, O.linesText(o.lines))),
      canA ? el("div", { class: "opt-acts" }, small("Разрешить", (e) => doMove(o, "approve", e)), small("Отказать", (e) => doMove(o, "reject", e), "ghost small"))
        : el("div", { class: "dim" }, "Решает собственник: на телефоне в /opt по своему коду или здесь, в бэк-офисе"))));
}

function buildOrders(r, holds) {
  const out = [];
  if (holds && holds.length) out.push(holdsBox(holds));
  const go = (month, day) => { st.month = month; st.day = day; draw(); };
  out.push(el("div", { class: "ocal-nav" },
    el("button", { class: "ghost", "aria-label": "Прошлый месяц", onclick: () => go(U.addMonth(st.month, -1), null) }, "‹"),
    el("b", {}, U.monthTitle(st.month)),
    el("button", { class: "ghost", "aria-label": "Следующий месяц", onclick: () => go(U.addMonth(st.month, 1), null) }, "›"),
    el("button", { class: "ghost", onclick: () => go(U.monthOf(T()), T()) }, "Сегодня"),
    el("button", { class: "ghost", onclick: () => { const d = U.addDays(T(), 1); go(U.monthOf(d), d); } }, "Завтра"),
    canEdit() ? el("button", { onclick: () => orderForm(null, st.day && st.day >= T() ? st.day : null) }, "+ Заявка") : null));
  if (!r.ok) return [...out, failBox(r)];
  const orders = r.orders || [];
  const byDay = new Map((r.days || []).map((x) => [x.date, x]));
  const marks = new Map();
  for (const o of orders) {
    const m = marks.get(o.plan_date) || { hold: 0, fresh: 0 };
    if (o.status === "hold") m.hold++;
    if (o.status === "new") m.fresh++;
    marks.set(o.plan_date, m);
  }
  const g = el("div", { class: "ocal" }, ...U.WD_SHORT.map((w) => el("div", { class: "wd" }, w)));
  for (const c of U.monthGrid(st.month).flat()) {
    const x = byDay.get(c.date) || {}, m = marks.get(c.date) || {}, n = Number(x.count) || 0;
    g.append(el("button", { class: [c.inMonth ? "" : "out", c.date === T() ? "today" : "", c.date === st.day ? "sel" : ""].filter(Boolean).join(" "),
      title: n ? `${O.zayavki(n)} на ${O.money(x.total)}` : "", onclick: () => go(U.monthOf(c.date), c.date) },
      el("span", { class: "dn" }, String(c.day)),
      n ? el("span", { class: "cn" }, O.zayavki(n)) : null,
      n ? el("span", { class: "cs" }, O.money(x.total)) : null,
      m.hold ? el("span", { class: "mk warn" }, "ждёт решения") : m.fresh ? el("span", { class: "mk" }, "новые") : null));
  }
  out.push(g);
  if (!st.day) { out.push(el("div", { class: "dim", style: "margin-top:10px" }, "Нажмите на число - ниже появятся заявки этого дня.")); return out; }
  const list = orders.filter((o) => o.plan_date === st.day).sort((a, b) => (a.status === "cancelled") - (b.status === "cancelled"));
  const live = list.filter((o) => o.status !== "cancelled"), shipped = list.filter((o) => o.status === "shipped" && o.invoice_number);
  const sum = live.reduce((s, o) => s + O.orderSum(o), 0);
  out.push(el("div", { class: "tools", style: "margin-top:16px" },
    el("b", { style: "font-size:16px;color:var(--accent)" }, U.dayTitle(st.day)),
    el("span", { class: "dim" }, live.length ? `${O.zayavki(live.length)} на ${O.money(sum)}` : "заявок нет"),
    canEdit() ? el("button", { class: "ghost", onclick: () => orderForm(null, st.day) }, "+ Заявка на этот день") : null,
    shipped.length ? el("button", { class: "ghost", onclick: () => printInvoices(shipped) }, `Печать накладных дня (${shipped.length})`) : null));
  const t = el("table", {}, head("№", "Покупатель", "Что везём, уп.", ["Сумма", "num"], "Статус", "Оплата", ""));
  const p = rights();
  for (const o of list) {
    t.append(el("tr", { class: "row" + (o.status === "cancelled" ? " off" : ""), onclick: () => openOrder(o) },
      el("td", {}, String(o.no)),
      el("td", {}, o.buyer_name || "-", el("div", { class: "dim" }, [o.buyer_address, O.phoneText(o.buyer_phone)].filter(Boolean).join(", "))),
      el("td", {}, O.linesText(o.lines), o.note ? el("div", { class: "dim" }, o.note) : null),
      num(O.money(O.orderSum(o))),
      el("td", {}, statusTag(o),
        o.moved ? el("div", { class: "dim" }, "перенос, заказывали на " + O.dmy(o.want_date)) : null,
        o.status_note ? el("div", { class: "dim" }, o.status_note) : null),
      el("td", {}, payTag(o)),
      el("td", { class: "opt-acts" }, ...O.inlineMoves(o, p).map((x) => small(O.MOVE_TITLE[x], (e) => doMove(o, x, e), x === "print" || x === "pay" ? "ghost small" : "small")))));
  }
  if (!list.length) t.append(el("tr", {}, el("td", { colspan: 7, class: "dim" }, "На этот день заявок нет")));
  out.push(card(t),
    el("div", { class: "dim", style: "margin-top:6px" }, "Нажмите на заявку - откроется карточка: что заказали, кто и когда менял, все действия. Заявки на завтра водитель записывает до " + (S().cutoff || "16:00") + "."));
  return out;
}

// Карточка заявки: строки, суммы, накладная, ЭСФ, кто и когда менял, все действия по статусу. minus - сразу после
// отгрузки: что ушло в минус на складе отгрузки (накладная проведена, остатки поправит приход или производство).
function openOrder(o, minus) {
  const m = wide(modal(`Заявка №${o.no}: ${o.buyer_name || "-"}`));
  const shipped = o.status === "shipped", decided = ["accepted", "partial", "shipped"].includes(o.status);
  const lt = el("table", { class: "opt-lines" }, head("Позиция", ["Заказано", "num"], ["Принято", "num"], ["Отгружено", "num"], ["Цена", "num"], ["Сумма", "num"]));
  for (const l of o.lines || []) lt.append(el("tr", {},
    el("td", {}, l.title, el("div", { class: "dim" }, [l.grp, l.pack_kg ? O.kg(l.pack_kg) + " в пачке" : ""].filter(Boolean).join(", "))),
    num(U.qtyStr(l.qty)), num(decided ? U.qtyStr(l.accepted_qty ?? l.qty) : "-"), num(shipped ? U.qtyStr(l.shipped_qty ?? 0) : "-"),
    num(O.money(l.price)), num(O.money(U.lineSum(O.lineQty(l), l.price)))));
  const who = [o.created_by ? `Записал: ${o.created_by}` + (o.created_at ? ", " + fmtDateTime(o.created_at) : "") : "",
    o.approved_by ? "Разрешил по долгу: " + o.approved_by : "",
    o.status_by && o.status_at ? `Последнее изменение: ${o.status_by}, ${fmtDateTime(o.status_at)}` : ""].filter(Boolean).join(". ");
  const sumTitle = shipped ? "Отгружено на" : decided ? "Принято на" : o.status === "cancelled" ? "Было на" : "Заказано на";
  const parts = [
    minus ? el("div", { class: "warnbox" }, `Накладная проведена, но на складе ${S().store_name ? "«" + S().store_name + "»" : "отгрузки"} ушло в минус: ${minus}. `
      + "Проверьте, проведены ли за этот день производство и приход сырья.") : null,
    el("div", {}, statusTag(o), payTag(o), o.moved ? tag("перенос", "warn") : null),
    el("div", { style: "margin-top:6px" }, `Заказали на ${O.dmy(o.want_date)}` + (o.moved ? `, везём ${O.dmy(o.plan_date)}` : "") + ". "
      + [o.buyer_address, O.phoneText(o.buyer_phone)].filter(Boolean).join(", ")),
    o.status === "hold" ? el("div", { class: "warnbox" }, "Ждёт решения по долгу: " + (o.hold_reason || "долг больше лимита")) : null,
    o.status_note ? el("div", {}, "Пометка: " + o.status_note) : null,
    o.status === "cancelled" && o.cancel_reason && o.cancel_reason !== o.status_note ? el("div", {}, "Причина отмены: " + o.cancel_reason) : null,
    o.note ? el("div", {}, "Комментарий: " + o.note) : null,
    el("div", { style: "overflow:auto;margin-top:8px" }, lt),
    el("div", { class: "tot" }, el("span", {}, sumTitle), el("span", {}, O.money(O.orderSum(o)))),
    Number(o.total) !== O.orderSum(o) ? el("div", { class: "dim" }, "Заказывали на " + O.money(o.total)) : null,
    shipped ? el("div", { style: "margin-top:6px" }, `Накладная № ${o.invoice_number || "-"} от ${O.dmy(o.invoice_date)}, склад ${o.store_name || "-"}. Оплачено ${O.money(o.paid || 0)}.`) : null,
    o.esf ? el("div", {}, o.esf_done ? `ЭСФ выписана: № ${o.esf_number || "-"}` : "ЭСФ покупателю нужна" + (shipped ? ", ещё не выписана" : "")) : null,
    who ? el("div", { class: "dim", style: "margin-top:6px" }, who) : null,
  ].filter(Boolean);
  const moves = O.orderMoves(o, rights());
  m.root.append(...parts, el("div", { class: "actions" },
    ...moves.map((x) => el("button", { class: ["print", "edit", "cancel", "unship", "reject", "debt", "move", "partial"].includes(x) ? "ghost" : "",
      onclick: (e) => { if (x !== "print") m.close(); doMove(o, x, e); } }, O.MOVE_TITLE[x])),
    el("button", { class: "ghost", onclick: () => m.close() }, "Закрыть")));
}

function doMove(o, x, e) {
  const b = e && e.target;
  switch (x) {
    case "accept": return quick(o, { to: "accepted" }, "Заявка принята", b);
    case "approve": return quick(o, { to: "approved" }, "Разрешено: заявка пошла в работу", b);
    case "reject": return askDlg({ title: `Отказать: заявка №${o.no}`, info: orderLine(o), label: "Почему отказываем (увидит водитель)",
      placeholder: "например: сначала погасить долг", button: "Отказать", need: "Напишите причину",
      run: (note) => call("opt_order_status", { id: o.id, to: "rejected", note }), done: "Отказано, заявка отменена" });
    case "cancel": return askDlg({ title: `Отменить заявку №${o.no}`, info: orderLine(o), label: "Причина отмены",
      placeholder: "например: магазин отказался", button: "Отменить заявку", need: "Напишите причину",
      run: (note) => call("opt_order_status", { id: o.id, to: "cancelled", note }), done: "Заявка отменена" });
    case "partial": return partialDlg(o);
    case "move": return moveDlg(o);
    case "edit": return orderForm(o);
    case "ship": return shipDlg(o);
    case "print": return printInvoices([o]);
    case "pay": return payDlg(o, null);
    case "debt": return debtAct(o, b);
    case "unship": return askDlg({ title: `Отменить отгрузку: заявка №${o.no}`,
      info: `Накладная № ${o.invoice_number || "-"} будет отменена и удалена, запись «отвёз» в долге покупателя - тоже. Заявка снова станет «принята».`,
      label: "Причина", placeholder: "например: ошиблись в количестве", button: "Отменить отгрузку", need: "Напишите причину",
      run: (reason) => call("opt_unship", { id: o.id, reason }, { timeout: LONG_MS }), done: "Отгрузка отменена, заявка снова «принята»" });
    default: return null;
  }
}
async function quick(o, payload, ok, b) {
  if (b) b.disabled = true;
  const r = await call("opt_order_status", { id: o.id, ...payload });
  if (b) b.disabled = false;
  // Отказ чаще всего значит, что заявку уже поменяли с телефона или другого компьютера: показываем свежий список.
  if (!r.ok) { toast(errText(r), "bad"); refresh(); return; }
  toast(ok); refresh();
}

function partialDlg(o) {
  const m = wide(modal(`Принять частично: заявка №${o.no}`, { keep: true }));
  const inputs = [];
  const t = el("table", { class: "opt-lines" }, head("Позиция", ["Заказано", "num"], ["Даём, уп.", "num"]));
  for (const l of o.lines || []) {
    const inp = el("input", { inputmode: "decimal", value: U.qtyStr(l.accepted_qty ?? l.qty), "aria-label": "Даём: " + l.title });
    inputs.push([l.item_code, inp]);
    t.append(el("tr", {}, el("td", {}, l.title), num(U.qtyStr(l.qty)), num(inp)));
  }
  const note = el("input", { maxlength: 300, placeholder: "например: вареников с вишней нет, дали с творогом" });
  const err = el("div", { class: "err" });
  const go = el("button", { onclick: async () => {
    const c = O.partialCheck(o.lines, Object.fromEntries(inputs.map(([k, i]) => [k, i.value])), note.value);
    if (c.error) { err.textContent = c.error; return; }
    go.disabled = true; err.textContent = "";
    const r = await call("opt_order_status", { id: o.id, to: "partial", lines: c.lines, note: note.value.trim() });
    go.disabled = false;
    if (!r.ok) { err.textContent = errText(r); return; }
    m.close(); toast("Заявка принята частично"); refresh();
  } }, "Сохранить");
  m.root.append(el("div", { class: "dim" }, orderLine(o) + ". Впишите, сколько пачек даёте по каждой позиции; 0 - не даём совсем. Причину увидит водитель."),
    el("div", { style: "overflow:auto" }, t), el("label", {}, "Причина: что заменили или почему меньше", note), err,
    el("div", { class: "actions" }, el("button", { class: "ghost", onclick: () => m.cancel() }, "Назад"), go));
}

function moveDlg(o) {
  const m = modal(`Перенос: заявка №${o.no}`, { keep: true });
  const next = U.addDays(o.plan_date, 1);
  const date = el("input", { type: "date", value: next < T() ? T() : next, min: T(), max: U.addDays(T(), 60) });
  const note = el("input", { maxlength: 300, placeholder: "например: магазин просил на четверг" });
  const err = el("div", { class: "err" });
  const go = el("button", { onclick: async () => {
    if (!date.value) { err.textContent = "Выберите новый день"; return; }
    if (date.value === o.plan_date) { err.textContent = "Это тот же день - выберите другой"; return; }
    if (!note.value.trim()) { err.textContent = "Напишите причину переноса"; note.focus(); return; }
    go.disabled = true; err.textContent = "";
    const r = await call("opt_order_status", { id: o.id, to: "moved", plan_date: date.value, note: note.value.trim() });
    go.disabled = false;
    if (!r.ok) { err.textContent = errText(r); return; }
    m.close(); toast("Заявка перенесена на " + O.dmy(date.value)); refresh();
  } }, "Перенести");
  m.root.append(el("div", { class: "dim" }, orderLine(o) + ". Заказывали на " + O.dmy(o.want_date) + ": «вовремя» в отчёте считается от этого дня, перенос его не меняет."),
    el("div", { class: "grid2" }, el("label", {}, "Новый день доставки", date), el("label", {}, "Причина", note)), err,
    el("div", { class: "actions" }, el("button", { class: "ghost", onclick: () => m.cancel() }, "Назад"), go));
}

function shipDlg(o) {
  const m = wide(modal(`Отгрузка: заявка №${o.no}`, { keep: true }));
  const inputs = [], total = el("span");
  const vals = () => Object.fromEntries(inputs.map(([k, i]) => [k, i.value]));
  const recalc = () => { total.textContent = O.money(O.previewSum(o.lines, vals())); };
  const t = el("table", { class: "opt-lines" }, head("Позиция", ["Заказано", "num"], ["Принято", "num"], ["Отгружаем, уп.", "num"], ["Цена", "num"]));
  for (const l of o.lines || []) {
    const inp = el("input", { inputmode: "decimal", value: U.qtyStr(l.accepted_qty ?? l.qty), "aria-label": "Отгружаем: " + l.title, oninput: recalc });
    inputs.push([l.item_code, inp]);
    t.append(el("tr", {}, el("td", {}, l.title), num(U.qtyStr(l.qty)), num(U.qtyStr(l.accepted_qty ?? l.qty)), num(inp), num(O.money(l.price))));
  }
  const date = el("input", { type: "date", value: T(), min: U.addDays(T(), -30), max: T() });
  const err = el("div", { class: "err" });
  const go = el("button", { onclick: async () => {
    const c = O.shipCheck(o.lines, vals());
    if (c.error) { err.textContent = c.error; return; }
    if (!date.value) { err.textContent = "Укажите дату накладной"; return; }
    if (date.value > T() || date.value < U.addDays(T(), -30)) { err.textContent = "Дата накладной - сегодня или не раньше 30 дней назад"; return; }
    go.disabled = true; err.textContent = "";
    const r = await call("opt_ship", { id: o.id, lines: c.lines, ...(date.value !== T() ? { date: date.value } : {}) }, { timeout: LONG_MS });
    go.disabled = false;
    if (!r.ok) {
      err.textContent = errText(r) + (r.error === "network" ? ". Закройте окно и проверьте заявку: накладная могла создаться" : "");
      return;
    }
    m.close();
    const inv = r.invoice || {}, minus = O.warnText(r.warnings);
    toast(`Отгружено: накладная № ${inv.number || ""} на ${O.money(inv.total ?? O.orderSum(r.order || o))}` + (minus ? ". Склад в минусе" : ""), minus ? "bad" : "ok");
    refresh();
    if (r.order) openOrder(r.order, minus);
  } }, "Отгрузить и провести накладную");
  recalc();
  m.root.append(el("div", { class: "dim" }, `${o.buyer_name || "-"}. Склад отгрузки - ${S().store_name || "не выбран"}. Сразу стоит принятое: поправьте, если отдали другое количество.`),
    el("div", { style: "overflow:auto" }, t), el("div", { class: "tot" }, el("span", {}, "Сумма накладной"), total),
    el("label", {}, "Дата накладной", date),
    el("div", { class: "dim" }, "Программа сделает и проведёт расходную накладную, спишет склад и запишет покупателю «отвёз» на сумму накладной."), err,
    el("div", { class: "actions" }, el("button", { class: "ghost", onclick: () => m.cancel() }, "Назад"), go));
}

// БИН/ИИН покупателя в накладной: в ответе заявки его нет - берём из списка покупателей. Список не загрузился -
// печатаем без БИН, печать из-за этого не стоит.
async function withBin(list) {
  if (list.every((o) => o.buyer_bin)) return list;
  const r = await call("opt_buyers_list", {});
  const bins = new Map(((r && r.ok && r.buyers) || []).filter((b) => b.bin).map((b) => [b.id, b.bin]));
  return list.map((o) => (o.buyer_bin || !bins.has(o.buyer_id) ? o : { ...o, buyer_bin: bins.get(o.buyer_id) }));
}

async function printInvoices(list) {
  const ok = (list || []).filter((o) => o.status === "shipped" && o.invoice_number);
  if (!ok.length) { toast("Печатать нечего: накладная появляется после отгрузки", "bad"); return; }
  printHtml(O.invoiceHtml(await withBin(ok)));
}

// Оплата по заявке (o) или долга покупателя без заявки (b). Ключ повтора - на открытие окна: повторное «Записать» после
// обрыва связи не запишет оплату второй раз.
function payDlg(o, b) {
  const key = uid();
  const m = modal(o ? `Оплата: заявка №${o.no}` : `Оплата долга: ${b.name}`, { keep: true });
  const left = o ? O.toPay(o) : Math.max(0, Number(b.debt || 0));
  const amount = el("input", { inputmode: "decimal", value: left > 0 ? String(left) : "" });
  const method = el("select", {}, ...Object.entries(O.METHOD).map(([v, t]) => el("option", { value: v }, t)));
  const date = el("input", { type: "date", value: T(), min: U.addDays(T(), -60), max: T() });
  const err = el("div", { class: "err" });
  const go = el("button", { onclick: async () => {
    const a = O.numOf(amount.value);
    if (a === null || Number.isNaN(a) || a <= 0) { err.textContent = "Впишите сумму оплаты"; amount.focus(); return; }
    if (!date.value) { err.textContent = "Укажите дату оплаты"; return; }
    if (date.value > T() || date.value < U.addDays(T(), -60)) { err.textContent = "Дата оплаты - не позже сегодня и не раньше 60 дней назад"; return; }
    go.disabled = true; err.textContent = "";
    const r = await call("opt_pay", { uid: key, buyer_id: o ? o.buyer_id : b.id, ...(o ? { order_id: o.id } : {}), amount: a, method: method.value,
      ...(date.value !== T() ? { date: date.value } : {}) });
    go.disabled = false;
    if (!r.ok) { err.textContent = errText(r) + (r.error === "network" ? ". Нажмите «Записать оплату» ещё раз: вторая оплата не появится" : ""); return; }
    m.close(); toast(`Оплата ${O.money(a)} записана. Долг покупателя теперь ${O.money(r.debt || 0)}`); refresh();
  } }, "Записать оплату");
  m.root.append(el("div", { class: "dim" }, o ? `${o.buyer_name || "-"}: отгружено на ${O.money(O.orderSum(o))}, уже оплачено ${O.money(o.paid || 0)}.`
      : `Долг сейчас ${O.money(b.debt || 0)}` + (b.debt_age_days != null ? `, самая старая неоплаченная отгрузка - ${b.debt_age_days} дн. назад` : "") + "."),
    el("div", { class: "grid2" }, el("label", {}, "Сумма, ₸", amount), el("label", {}, "Как заплатили", method)),
    el("label", {}, "Дата оплаты", date), err,
    el("div", { class: "actions" }, el("button", { class: "ghost", onclick: () => m.cancel() }, "Назад"), go));
  amount.focus();
}

async function debtAct(o, b) {
  if (!confirmDlg(`Записать «в долг»? ${o.buyer_name || ""}: отгружено на ${O.money(O.orderSum(o))}, оплаты нет.`)) return;
  if (b) b.disabled = true;
  const r = await call("opt_pay_debt", { order_id: o.id });
  if (b) b.disabled = false;
  if (!r.ok) { toast(errText(r), "bad"); return; }
  toast("Записано: в долг"); refresh();
}

// Новая заявка из офиса (отсечкой не ограничена, день доставки - до 60 дней в обе стороны) или правка, пока заявка
// не отгружена. Цены строк - для выбранного покупателя на день доставки, как их посчитает сервер.
async function orderForm(o, day) {
  const m = wide(modal(o ? `Правка заявки №${o.no}` : "Новая оптовая заявка", { keep: true }));
  const wait = el("div", { class: "dim" }, "Загружаю покупателей и прайс…");
  m.root.append(wait);
  const [b, p] = await Promise.all([call("opt_buyers_list", {}), call("opt_prices_list", {})]);
  wait.remove();
  if (!b.ok || !p.ok) {
    m.root.append(el("div", { class: "err" }, errText(b.ok ? p : b)), el("div", { class: "actions" }, el("button", { class: "ghost", onclick: () => m.close() }, "Закрыть")));
    return;
  }
  const key = uid(), general = p.discount ?? S().discount;
  const buyers = (b.buyers || []).filter((x) => x.active || (o && String(x.id) === String(o.buyer_id))).sort((x, y) => ru(x.name, y.name));
  const bsel = el("select", { onchange: () => { prices(); sum(); } }, el("option", { value: "" }, "выберите покупателя"),
    ...buyers.map((x) => el("option", { value: String(x.id), selected: !!o && String(x.id) === String(o.buyer_id) },
      x.name + (x.active ? "" : " (выключен)") + (x.today ? " · сегодня день доставки" : ""))));
  const buyer = () => buyers.find((y) => String(y.id) === bsel.value);
  const dateEditable = !o || ["hold", "new"].includes(o.status);
  const date = el("input", { type: "date", value: o ? o.want_date : day || U.addDays(T(), 1), min: o ? null : U.addDays(T(), -60), max: o ? null : U.addDays(T(), 60),
    disabled: !dateEditable, onchange: () => { prices(); sum(); } });
  const note = el("input", { maxlength: 300, value: (o && o.note) || "", placeholder: "например: к 10 утра, позвонить перед приездом" });
  const qty = new Map((o ? o.lines : []).map((l) => [l.item_code, U.qtyStr(l.qty)]));
  const items = (p.items || []).filter((x) => x.active || qty.has(x.item_code));
  // Строки заявки, которых уже нет в прайсе, - по данным самой заявки (сервер их не примет: количество надо убрать).
  for (const l of o ? o.lines : []) if (!items.some((x) => x.item_code === l.item_code)) items.push({ item_code: l.item_code, title: l.title, grp: l.grp, price: l.price, active: false, gone: true });
  items.sort((x, y) => (y.active === true) - (x.active === true) || ru(x.grp, y.grp) || (Number(x.sort_order) || 0) - (Number(y.sort_order) || 0) || ru(x.title, y.title));
  // Цена строки: для выбранного покупателя - своя цена позиции, иначе цена кассы минус его скидка или акция на день
  // доставки (tandem.opt_price); покупатель не выбран - общий прайс.
  const priceOf = (x) => { const bx = buyer(); return bx && !x.gone ? O.priceFor(x, bx, date.value || T(), general) : x.price; };
  const totalEl = el("span"), binfo = el("div", { class: "dim", style: "margin-top:6px" });
  const rows = [];
  const t = el("table", { class: "opt-lines" }, head("Позиция", "Группа", ["Цена", "num"], ["Пачек", "num"]));
  for (const x of items) {
    const inp = el("input", { inputmode: "decimal", value: qty.get(x.item_code) || "", "aria-label": "Пачек: " + x.title, oninput: () => { qty.set(x.item_code, inp.value); sum(); } });
    const pc = num("");
    const tr = el("tr", { class: x.active ? "" : "off" },
      el("td", {}, x.title, x.active ? null : tag("не в опте", "", "Позиция выключена в прайсе: сервер её в заявку не примет"),
        x.stock != null && x.stock !== "" ? el("div", { class: "dim" }, "на складе " + U.qtyStr(x.stock)) : null),
      el("td", {}, x.grp || ""), pc, num(inp));
    rows.push([x, tr, pc]); t.append(tr);
  }
  const nothing = el("tr", { hidden: true }, el("td", { colspan: 4, class: "dim" }, items.length ? "Ничего не нашли" : "Прайс пуст: добавьте позиции во вкладке «Прайс»"));
  t.append(nothing);
  const q = el("input", { placeholder: "Найти: пельмени, блины…", "data-nodirty": "", oninput: () => filter() });
  const groups = [...new Set(items.map((x) => x.grp).filter(Boolean))].sort(ru);
  const g = el("select", { "data-nodirty": "", onchange: () => filter() }, el("option", { value: "" }, "все группы"), ...groups.map((x) => el("option", { value: x }, x)));
  const only = el("input", { type: "checkbox", "data-nodirty": "", onchange: () => filter() });
  function filter() {
    const w = U.norm(q.value).split(" ").filter(Boolean);
    let shown = 0;
    for (const [x, tr] of rows) {
      const hay = U.norm([x.title, x.name, x.grp].join(" "));
      tr.hidden = (!!g.value && x.grp !== g.value) || !w.every((y) => hay.includes(y)) || (only.checked && !(O.numOf(qty.get(x.item_code)) > 0));
      if (!tr.hidden) shown++;
    }
    nothing.hidden = shown > 0;
  }
  function prices() {
    for (const [x, , pc] of rows) { const v = priceOf(x); pc.textContent = v == null ? "нет цены" : O.money(v); }
  }
  function sum() {
    let n = 0, packs = 0, total = 0;
    for (const x of items) { const v = O.numOf(qty.get(x.item_code)); if (v > 0) { n++; packs += v; total += U.lineSum(v, priceOf(x) || 0); } }
    const bx = buyer();
    totalEl.textContent = n ? `${n} поз., ${U.qtyStr(packs)} уп., ${bx ? "около" : "по общему прайсу"} ${O.money(total)}` : "пока пусто";
    binfo.replaceChildren(...(bx ? buyerHint(bx, total, date.value || T()) : []));
  }
  const err = el("div", { class: "err" });
  const go = el("button", { onclick: async () => {
    const bx = buyer();
    if (!bx) { err.textContent = "Выберите покупателя"; return; }
    if (!date.value) { err.textContent = "Укажите день доставки"; return; }
    const c = O.orderLinesCheck(items, qty);
    if (c.error) { err.textContent = c.error; return; }
    go.disabled = true; err.textContent = "";
    const r = await call("opt_order_save", { ...(o ? { id: o.id } : { uid: key }), buyer_id: bx.id, want_date: date.value, note: note.value.trim(), lines: c.lines });
    go.disabled = false;
    if (!r.ok) { err.textContent = errText(r) + (r.error === "network" && !o ? ". Нажмите «Сохранить» ещё раз: вторая заявка не появится" : ""); return; }
    m.close();
    const x = r.order || {};
    toast(x.status === "hold" ? `Заявка №${x.no} записана и ждёт решения по долгу` : o ? "Заявка сохранена" : `Заявка №${x.no} записана`);
    if (x.plan_date) { st.day = x.plan_date; st.month = U.monthOf(x.plan_date); }
    refresh();
  } }, "Сохранить");
  m.root.append(
    el("div", { class: "grid2" }, el("label", {}, "Покупатель", bsel), el("label", {}, dateEditable ? "День доставки" : "День доставки (сменить - кнопкой «Перенос»)", date)),
    binfo,
    el("label", {}, "Комментарий", note),
    el("div", { class: "tools", style: "margin-top:12px" }, q, g, el("label", { class: "chk" }, only, "только в заявке")),
    el("div", { class: "opt-pick" }, t),
    el("div", { class: "tot" }, el("span", {}, "В заявке"), totalEl),
    el("div", { class: "dim" }, "Цена - для выбранного покупателя на день доставки: своя цена позиции, иначе цена кассы минус его скидка или акция. Точную сумму программа посчитает при сохранении."),
    err,
    el("div", { class: "actions" }, el("button", { class: "ghost", onclick: () => m.cancel() }, "Отмена"), go));
  prices(); sum(); filter();
  (o ? q : bsel).focus();
}
function buyerHint(x, total, d) {
  const parts = ["Дни доставки: " + O.daysText(x.days), x.debt_limit == null ? "без лимита долга" : "лимит долга " + O.money(x.debt_limit)];
  if (Number(x.debt) > 0) parts.push("долг " + O.money(x.debt) + (x.debt_age_days != null ? `, ${x.debt_age_days} дн.` : ""));
  const disc = O.discountText(x, d, S().discount);
  if (disc) parts.push(disc);
  const out = [el("div", {}, parts.join(" · "))];
  if (x.debt_limit != null && Number(x.debt || 0) + total > Number(x.debt_limit))
    out.push(el("div", { class: "warnbox" }, `Долг ${O.money(x.debt || 0)} и заявка ${O.money(total)} больше лимита ${O.money(x.debt_limit)}: `
      + (canDo("approve") ? "вы собственник или администратор - заявка запишется сразу, с вашим разрешением." : "заявка будет ждать решения собственника.")));
  return out;
}

// ================================================================ «Покупатели»
function buildBuyers(r) {
  const out = [];
  const q = el("input", { placeholder: "Найти: название, адрес, телефон", value: st.bq, oninput: debounce((e) => { st.bq = e.target.value; apply(); }, 200) });
  out.push(el("div", { class: "tools" }, canEdit() ? el("button", { onclick: () => buyerForm(null) }, "+ Покупатель") : null, q));
  if (!r.ok) return [...out, failBox(r)];
  const list = [...(r.buyers || [])].sort((a, b) => (b.active === true) - (a.active === true) || ru(a.name, b.name));
  const t = el("table", {}, head("Покупатель", "Адрес", "Контакт", "Дни доставки", ["Лимит долга", "num"], ["Долг", "num"], "ЭСФ", "Скидка", ""));
  const rows = [];
  for (const b of list) {
    const debt = Number(b.debt) || 0;
    const tr = el("tr", { class: "row" + (b.active ? "" : " off"), onclick: () => buyerForm(b) },
      el("td", {}, b.name, b.active ? null : tag("выключен"), b.today ? tag("сегодня", "ok", "Сегодня день доставки") : null,
        b.note ? el("div", { class: "dim" }, b.note) : null),
      el("td", {}, b.address || ""),
      el("td", {}, b.contact || "", b.phone ? el("div", { class: "dim" }, O.phoneText(b.phone)) : null),
      el("td", {}, O.daysText(b.days)),
      num(b.debt_limit == null ? "без лимита" : O.money(b.debt_limit)),
      el("td", { class: "num" + (debt > 0 ? " bad" : "") }, debt > 0 ? O.money(debt) : "-",
        debt > 0 && b.debt_age_days != null ? el("div", { class: "dim" }, b.debt_age_days + " дн.") : null),
      el("td", {}, b.esf ? "нужна" : "", b.esf && !b.bin ? tag("нет БИН", "bad", "Для ЭСФ нужен БИН/ИИН покупателя") : null, b.bin ? el("div", { class: "dim" }, b.bin) : null),
      el("td", {}, O.discountText(b, T(), null) || "общая"),
      el("td", {}, canEdit() && debt > 0 ? small("Оплата долга", () => payDlg(null, b), "ghost small") : null));
    rows.push([b, tr]); t.append(tr);
  }
  const nothing = el("tr", { hidden: true }, el("td", { colspan: 9, class: "dim" }, "Никого не нашли"));
  if (list.length) t.append(nothing);
  else t.append(el("tr", {}, el("td", { colspan: 9, class: "dim" }, "Покупателей пока нет: добавьте первого кнопкой «+ Покупатель»")));
  function apply() {
    const w = U.norm(st.bq).split(" ").filter(Boolean);
    let shown = 0;
    for (const [b, tr] of rows) {
      tr.hidden = !w.every((x) => U.norm([b.name, b.address, b.contact, b.phone, b.note, b.bin].join(" ")).includes(x));
      if (!tr.hidden) shown++;
    }
    nothing.hidden = shown > 0 || !rows.length;
  }
  apply();
  const debtSum = list.reduce((s, b) => s + (Number(b.debt) || 0), 0);
  out.push(card(t), el("div", { class: "dim", style: "margin-top:6px" },
    `Всего ${list.length}, в работе ${list.filter((b) => b.active).length}. Долг всех покупателей - ${O.money(debtSum)}; «дн.» - сколько дней висит самая старая неоплаченная отгрузка. «сегодня» - сегодня день доставки.`));
  return out;
}

function buyerForm(b) {
  const edit = canEdit();
  const m = modal(b ? b.name : "Новый покупатель", { keep: edit });
  const f = {};
  const inp = (k, v, attrs = {}) => (f[k] = el("input", { value: v ?? "", disabled: !edit, ...attrs }));
  const days = O.DAYS.map((d, i) => {
    const c = el("input", { type: "checkbox", checked: !!b && (b.days || []).map(Number).includes(i + 1), disabled: !edit });
    return [i + 1, c, el("label", { class: "chk" }, c, d)];
  });
  f.esf = el("input", { type: "checkbox", checked: !!(b && b.esf), disabled: !edit });
  f.active = el("input", { type: "checkbox", checked: b ? !!b.active : true, disabled: !edit });
  const err = el("div", { class: "err" });
  const go = el("button", { onclick: async () => {
    const name = f.name.value.trim();
    if (!name) { err.textContent = "Впишите название"; f.name.focus(); return; }
    const nums = {};
    for (const [k, title, pct] of [["debt_limit", "Лимит долга"], ["discount", "Своя скидка", true], ["promo_discount", "Скидка акции", true]]) {
      const v = O.numOf(f[k].value);
      if (Number.isNaN(v) || (v !== null && v < 0)) { err.textContent = `Проверьте поле «${title}»: число от нуля или пусто`; f[k].focus(); return; }
      if (pct && v !== null && v >= 100) { err.textContent = `«${title}» - от 0 до 99%`; f[k].focus(); return; }
      nums[k] = v;
    }
    const payload = { ...(b ? { id: b.id } : {}), name, address: f.address.value.trim(), contact: f.contact.value.trim(), phone: f.phone.value.trim(),
      bin: f.bin.value.trim(), days: days.filter((x) => x[1].checked).map((x) => x[0]), ...nums, promo_until: f.promo_until.value || null,
      esf: f.esf.checked, note: f.note.value.trim(), active: f.active.checked };
    go.disabled = true; err.textContent = "";
    const r = await call("opt_buyer_save", payload);
    if (!r.ok) { saveFailed(r, !b, go, err); return; }
    go.disabled = false;
    m.close(); toast(b ? "Сохранено" : `Покупатель «${name}» добавлен`); refresh();
  } }, "Сохранить");
  m.root.append(
    el("label", {}, "Название", inp("name", b && b.name, { maxlength: 120 })),
    el("div", { class: "grid2" }, el("label", {}, "Адрес", inp("address", b && b.address, { maxlength: 200 })), el("label", {}, "БИН/ИИН", inp("bin", b && b.bin, { inputmode: "numeric", maxlength: 12 }))),
    el("div", { class: "grid2" }, el("label", {}, "Контактное лицо", inp("contact", b && b.contact, { maxlength: 120 })), el("label", {}, "Телефон", inp("phone", b && b.phone, { inputmode: "tel", maxlength: 30 }))),
    el("label", {}, "Дни доставки"), el("div", { class: "opt-days" }, ...days.map((x) => x[2])),
    el("div", { class: "grid2" },
      el("label", {}, "Лимит долга, ₸ (пусто - без лимита)", inp("debt_limit", b && b.debt_limit, { inputmode: "decimal" })),
      el("label", {}, `Своя скидка от цены кассы, % (пусто - общая ${O.pctShort(S().discount) || "25%"})`, inp("discount", b && b.discount, { inputmode: "decimal" }))),
    el("div", { class: "grid2" },
      el("label", {}, "Скидка акции от цены кассы, %", inp("promo_discount", b && b.promo_discount, { inputmode: "decimal" })),
      el("label", {}, "Акция до (включительно; пусто - без срока)", inp("promo_until", b && b.promo_until, { type: "date" }))),
    el("label", {}, "Заметка", inp("note", b && b.note, { maxlength: 300 })),
    el("label", {}, f.esf, "покупателю нужна ЭСФ"),
    el("label", {}, f.active, "работаем с покупателем (выключенного водитель не видит)"),
    ...(b ? [el("div", { class: "dim", style: "margin-top:8px" }, `Долг сейчас ${O.money(b.debt || 0)}` + (b.last_order_date ? `, последняя заявка на ${O.dmy(b.last_order_date)}` : ", заявок ещё не было") + ".")] : []),
    err,
    el("div", { class: "actions" }, el("button", { class: "ghost", onclick: () => m.cancel() }, edit ? "Отмена" : "Закрыть"), ...(edit ? [go] : [])));
}

// ================================================================ «Прайс»
function buildPrices(r) {
  const s = S(), out = [];
  out.push(el("div", { class: "card opt-set" },
    el("div", {}, el("b", {}, "Настройки опта. "),
      `Общая скидка от цены кассы Енешки - ${O.pctShort(s.discount) || "-"}; заявки на завтра - до ${s.cutoff || "-"}; склад отгрузки - ${s.store_name || "не выбран"}; `
      + `мощность цеха - ${s.capacity_kg != null ? O.kg(s.capacity_kg) + " в день" : "не задана"}; мелкая лепка - ${(s.small_groups || []).join(", ") || "-"}.`),
    canDo("settings") ? el("button", { class: "ghost small", style: "margin-top:8px", onclick: () => settingsForm() }, "Изменить") : null));
  if (!r.ok) return [...out, failBox(r)];
  const all = r.items || [];
  const groups = (r.groups && r.groups.length ? r.groups : [...new Set(all.map((x) => x.grp).filter(Boolean))]).slice().sort(ru);
  const gsel = el("select", { onchange: (e) => { st.pgrp = e.target.value; apply(); } }, el("option", { value: "" }, "все группы"),
    ...groups.map((g) => el("option", { value: g, selected: g === st.pgrp }, g)));
  const q = el("input", { placeholder: "Найти позицию", value: st.pq, oninput: debounce((e) => { st.pq = e.target.value; apply(); }, 200) });
  out.push(el("div", { class: "tools" }, canEdit() ? el("button", { onclick: () => addPrice(r) }, "+ Позиция") : null, gsel, q));
  const t = el("table", {}, head("Название для опта", "Группа", ["Кг в пачке", "num"], ["Цена кассы", "num"], ["Оптовая", "num"], ["Остаток", "num"], "В опте", ""));
  const items = [...all].sort((a, b) => (b.active === true) - (a.active === true) || ru(a.grp, b.grp) || (Number(a.sort_order) || 0) - (Number(b.sort_order) || 0) || ru(a.title, b.title));
  const rows = [];
  for (const x of items) {
    const tr = el("tr", { class: "row" + (x.active ? "" : " off"), onclick: () => priceForm(x, r) },
      el("td", {}, x.title || x.name, x.has_chart === false ? tag("нет техкарты", "bad", "Нет техкарты: отгрузка не спишет сырьё, маржа по позиции не посчитается") : null,
        x.name && x.name !== x.title ? el("div", { class: "dim" }, "в учёте: " + x.name) : null),
      el("td", {}, x.grp || ""),
      num(x.pack_kg != null && x.pack_kg !== "" ? U.qtyStr(x.pack_kg) : ""),
      num(x.retail != null ? O.money(x.retail) : "нет"),
      el("td", { class: "num" }, O.money(x.price), x.own_price != null && x.own_price !== "" ? el("div", {}, tag("своя", "", "Своя цена позиции: не по общей скидке")) : null),
      num(x.stock != null && x.stock !== "" ? U.qtyStr(x.stock) : ""),
      el("td", {}, x.active ? "да" : "нет"),
      el("td", {}, canEdit() ? el("button", { class: "link", onclick: (e) => { e.stopPropagation(); priceForm(x, r); } }, "править") : null));
    rows.push([x, tr]); t.append(tr);
  }
  const nothing = el("tr", { hidden: true }, el("td", { colspan: 8, class: "dim" }, "Ничего не нашли"));
  if (rows.length) t.append(nothing);
  else t.append(el("tr", {}, el("td", { colspan: 8, class: "dim" }, "Прайс пуст: добавьте позиции кнопкой «+ Позиция»")));
  function apply() {
    const w = U.norm(st.pq).split(" ").filter(Boolean);
    let shown = 0;
    for (const [x, tr] of rows) {
      tr.hidden = (!!st.pgrp && x.grp !== st.pgrp) || !w.every((y) => U.norm([x.title, x.name, x.grp, x.item_code].join(" ")).includes(y));
      if (!tr.hidden) shown++;
    }
    nothing.hidden = shown > 0 || !rows.length;
  }
  apply();
  out.push(card(t), el("div", { class: "dim", style: "margin-top:6px" },
    `В опте ${all.filter((x) => x.active).length} из ${all.length}. Оптовая цена = цена кассы Енешки минус ${O.pctShort(r.discount ?? s.discount) || "общая скидка"}, округлено до 10 ₸. `
    + "«своя» - своя цена позиции, она заменяет расчёт. Скидка или акция покупателя - во вкладке «Покупатели». Остаток - на складе отгрузки."));
  return out;
}

function priceForm(x, r) {
  const edit = canEdit(), disc = r.discount ?? S().discount;
  const m = modal(x.title || x.name || "Позиция прайса", { keep: edit });
  const f = {
    title: el("input", { value: x.title || "", disabled: !edit, maxlength: 120 }),
    grp: el("input", { value: x.grp || "", disabled: !edit, list: "opt-groups", maxlength: 60 }),
    pack_kg: el("input", { value: x.pack_kg != null && x.pack_kg !== "" ? U.qtyStr(x.pack_kg) : "", inputmode: "decimal", disabled: !edit }),
    own_price: el("input", { value: x.own_price ?? "", inputmode: "decimal", disabled: !edit }),
    sort_order: el("input", { value: x.sort_order ?? "", inputmode: "numeric", disabled: !edit, placeholder: "100" }),
    active: el("input", { type: "checkbox", checked: x.active !== false, disabled: !edit }),
  };
  const formula = O.wholesale(x.retail, disc);
  const err = el("div", { class: "err" });
  const go = el("button", { onclick: async () => {
    const title = f.title.value.trim();
    if (!title) { err.textContent = "Впишите название для опта"; f.title.focus(); return; }
    const kgv = O.numOf(f.pack_kg.value), own = O.numOf(f.own_price.value), so = O.numOf(f.sort_order.value);
    if (Number.isNaN(kgv) || (kgv !== null && kgv <= 0)) { err.textContent = "Кг в пачке - число больше нуля, например 0,7"; return; }
    if (Number.isNaN(own) || (own !== null && own <= 0)) { err.textContent = "Своя цена - число больше нуля или пусто"; return; }
    if (Number.isNaN(so) || (so !== null && !Number.isInteger(so))) { err.textContent = "Порядок - целое число"; return; }
    go.disabled = true; err.textContent = "";
    const res = await call("opt_price_save", { item_code: x.item_code, title, grp: f.grp.value.trim(), pack_kg: kgv, active: f.active.checked, own_price: own,
      ...(so !== null ? { sort_order: so } : {}) });
    go.disabled = false;
    if (!res.ok) { err.textContent = errText(res); return; }
    m.close(); toast(x.isNew ? "Позиция добавлена в прайс" : "Сохранено"); refresh();
  } }, "Сохранить");
  m.root.append(
    el("div", { class: "dim" }, `В учёте: ${x.name || "-"} · код ${x.item_code}`),
    el("label", {}, "Название для опта и накладной", f.title),
    el("div", { class: "grid2" },
      el("label", {}, "Группа опта", f.grp, el("datalist", { id: "opt-groups" }, ...[...new Set([...O.GROUPS, ...(r.groups || [])])].sort(ru).map((g) => el("option", { value: g })))),
      el("label", {}, "Кг в пачке", f.pack_kg)),
    el("div", { class: "grid2" },
      el("label", {}, "Своя оптовая цена, ₸ (пусто - по формуле" + (formula != null ? ": " + O.money(formula) : "") + ")", f.own_price),
      el("label", {}, "Порядок в группе (меньше - выше)", f.sort_order)),
    el("label", {}, f.active, "продаём оптом"),
    el("div", { class: "dim", style: "margin-top:6px" }, x.isNew ? "Цена кассы Енешки подтянется после сохранения. Если у позиции нет цены в кассе Енешки, впишите свою оптовую цену."
      : `Цена кассы Енешки - ${x.retail != null ? O.money(x.retail) : "нет"}; общая скидка - ${O.pctShort(disc) || "-"}.` + (x.has_chart === false ? " Нет техкарты: отгрузка не спишет сырьё, маржа не посчитается." : "")),
    err,
    el("div", { class: "actions" }, el("button", { class: "ghost", onclick: () => m.cancel() }, edit ? "Отмена" : "Закрыть"), ...(edit ? [go] : [])));
}

// «+ Позиция»: поиск по учёту, как в документах склада; группу и кг в пачке подсказываем по названию.
function addPrice(r) {
  const m = modal("Позиция в оптовый прайс");
  const pick = itemPicker({ placeholder: "Позиция учёта: название или код (например «пачка 0,7»)", types: ["dish", "prepared"],
    onPick: (it) => {
      m.close();
      const have = (r.items || []).find((x) => x.item_code === it.code);
      if (have) { toast("Эта позиция уже в прайсе - открываю её"); priceForm(have, r); return; }
      priceForm({ item_code: it.code, name: it.name, title: it.name, grp: O.guessGroup(it.name, r.groups), pack_kg: O.packKgFromName(it.name),
        retail: null, own_price: null, price: null, active: true, sort_order: null, isNew: true }, r);
    } });
  m.root.append(el("div", { class: "dim" }, "Найдите позицию учёта - блюдо или полуфабрикат в пачке. Название для накладной, группу и кг в пачке поправите в следующем окне."),
    pick.root, el("div", { class: "actions" }, el("button", { class: "ghost", onclick: () => m.close() }, "Закрыть")));
  pick.focus();
}

async function settingsForm() {
  const s = S();
  const m = modal("Настройки опта", { keep: true });
  const wait = el("div", { class: "dim" }, "Загружаю склады…");
  m.root.append(wait);
  const sr = await call("stores_list", {});
  wait.remove();
  const list = sr.ok ? (sr.stores || []).filter((x) => (x.active && !x.training) || x.id === s.store_id).sort((a, b) => ru(a.name, b.name)) : [];
  const store = list.length
    ? el("select", {}, ...list.map((x) => el("option", { value: x.id, selected: x.id === s.store_id }, x.name + (x.point_name ? " · " + x.point_name : ""))))
    : el("input", { value: s.store_name || "", disabled: true });
  const f = {
    discount: el("input", { value: s.discount ?? "", inputmode: "decimal" }),
    cutoff: el("input", { value: s.cutoff || "", placeholder: "16:00" }),
    capacity_kg: el("input", { value: s.capacity_kg ?? "", inputmode: "decimal" }),
    small_groups: el("input", { value: (s.small_groups || []).join(", "), placeholder: "Пельмени, Вареники" }),
  };
  const err = el("div", { class: "err" });
  const go = el("button", { onclick: async () => {
    const d = O.numOf(f.discount.value), cap = O.numOf(f.capacity_kg.value), cut = f.cutoff.value.trim().replace(/^(\d)(?=[:.])/, "0$1").replace(".", ":");
    if (d === null || Number.isNaN(d) || d < 0 || d >= 100) { err.textContent = "Скидка - число от 0 до 99"; return; }
    if (!/^([01]\d|2[0-3]):[0-5]\d$/.test(cut)) { err.textContent = "Отсечка - время вида 16:00"; return; }
    if (cap === null || Number.isNaN(cap) || cap <= 0) { err.textContent = "Мощность цеха - кг в день, число больше нуля"; return; }
    if (!list.length && !s.store_id) { err.textContent = "Список складов не загрузился - повторите позже"; return; }
    go.disabled = true; err.textContent = "";
    const r = await call("opt_settings_save", { cutoff: cut, discount: d, store_id: list.length ? store.value : s.store_id, capacity_kg: cap,
      small_groups: f.small_groups.value.split(",").map((x) => x.trim()).filter(Boolean) });
    go.disabled = false;
    if (!r.ok) { err.textContent = errText(r); return; }
    m.close(); toast("Настройки опта сохранены"); refresh();
  } }, "Сохранить");
  m.root.append(
    el("div", { class: "grid2" }, el("label", {}, "Общая скидка от цены кассы Енешки, %", f.discount), el("label", {}, "Заявки на завтра принимаются до", f.cutoff)),
    el("label", {}, "Склад отгрузки (с него расходные накладные опта)", store),
    ...(sr.ok ? [] : [el("div", { class: "dim" }, "Список складов не загрузился: " + errText(sr))]),
    el("div", { class: "grid2" }, el("label", {}, "Мощность цеха, кг в день (опт, Енешка и буфеты вместе)", f.capacity_kg),
      el("label", {}, "Мелкая лепка - группы через запятую", f.small_groups)),
    el("div", { class: "dim", style: "margin-top:6px" }, "Общая скидка меняет оптовую цену всех позиций без своей цены. Мелкую лепку план кухни сравнивает с мощностью цеха."),
    err,
    el("div", { class: "actions" }, el("button", { class: "ghost", onclick: () => m.cancel() }, "Отмена"), go));
}

// ================================================================ «Деньги»
function buildCash(r) {
  const p = st.cash;
  const out = [periodTools(p, [["7 дней", () => ({ from: U.addDays(T(), -6), to: T() })], ["Сегодня", () => ({ from: T(), to: T() })]])];
  if (!r.ok) return [...out, failBox(r)];
  const days = [...(r.days || [])].sort((a, b) => String(b.date).localeCompare(String(a.date)));
  const t = el("table", {}, head("День", ["Наличные", "num"], ["Kaspi", "num"], ["Перевод", "num"], ["Сдал наличными", "num"], ["Не сдано", "num"], ""));
  const sum = { cash: 0, kaspi: 0, transfer: 0, handed: 0 };
  for (const d of days) {
    const c = d.collected || {}, handed = Number(d.handed) || 0, left = Number(d.to_hand ?? (Number(c.cash || 0) - handed)) || 0;
    sum.cash += Number(c.cash) || 0; sum.kaspi += Number(c.kaspi) || 0; sum.transfer += Number(c.transfer) || 0; sum.handed += handed;
    t.append(el("tr", {}, el("td", {}, U.dayTitle(d.date)), num(O.money(c.cash || 0)), num(O.money(c.kaspi || 0)), num(O.money(c.transfer || 0)), num(O.money(handed)),
      el("td", { class: "num" + (left > 0 ? " bad" : "") }, left ? O.money(left) : "-"),
      el("td", {}, canEdit() ? small("Принял от водителя", () => handDlg(d), "ghost small") : null)));
  }
  if (!days.length) t.append(el("tr", {}, el("td", { colspan: 7, class: "dim" }, "За эти дни денег от водителя не было")));
  else t.append(el("tr", { class: "opt-total" }, el("td", {}, "Итого"), num(O.money(sum.cash)), num(O.money(sum.kaspi)), num(O.money(sum.transfer)),
    num(O.money(sum.handed)), num(O.money(sum.cash - sum.handed)), el("td")));
  out.push(card(t));
  const logs = days.filter((d) => (d.payments || []).length || (d.handovers || []).length);
  if (logs.length) out.push(el("h3", { style: "margin:14px 0 6px" }, "Оплаты и сдача по дням"), ...logs.map(dayLog));
  out.push(el("div", { class: "dim", style: "margin-top:8px" },
    "Собрал - оплаты, которые записал водитель. Kaspi и перевод приходят на счёт; сдаёт водитель наличные. «Принял от водителя» - когда он отдал наличные, «Не сдано» - наличные минус сданное."));
  return out;
}
function dayLog(d) {
  const pays = d.payments || [], hands = d.handovers || [], approve = canDo("approve");
  const pt = el("table", {}, head("Время", "Покупатель", "Заявка", ["Сумма", "num"], "Способ", "Записал", ""));
  for (const x of pays) pt.append(el("tr", { class: x.cancelled_at ? "off" : "" },
    el("td", {}, hhmm(x.at)), el("td", {}, x.buyer_name || "-"), el("td", {}, x.order_no ? "№" + x.order_no : "долг"), num(O.money(x.amount)),
    el("td", {}, O.methodName(x.method)), el("td", {}, x.by || ""),
    el("td", {}, x.cancelled_at ? el("span", { class: "dim" }, "отменена" + (x.cancel_reason ? ": " + x.cancel_reason : ""))
      : approve ? small("Отменить", () => askDlg({ title: `Отменить оплату ${O.money(x.amount)}`, info: `${x.buyer_name || "-"}, ${O.methodName(x.method)}, записал ${x.by || "-"}. Долг покупателя вернётся.`,
        label: "Причина", placeholder: "например: записали дважды", button: "Отменить оплату", need: "Напишите причину",
        run: (reason) => call("opt_pay_cancel", { id: x.id, reason }), done: "Оплата отменена" }), "ghost small") : null)));
  const ht = el("table", {}, head("Время", ["Сдал", "num"], "Принял", "Заметка", ""));
  for (const h of hands) ht.append(el("tr", { class: h.cancelled_at ? "off" : "" },
    el("td", {}, hhmm(h.at)), num(O.money(h.amount)), el("td", {}, h.by || ""), el("td", {}, h.note || ""),
    el("td", {}, h.cancelled_at ? el("span", { class: "dim" }, "отменена" + (h.cancel_reason ? ": " + h.cancel_reason : ""))
      : approve ? small("Отменить", () => askDlg({ title: `Отменить сдачу ${O.money(h.amount)}`, info: `Принял ${h.by || "-"}, ${hhmm(h.at)}.`,
        label: "Причина", placeholder: "например: записали не тот день", button: "Отменить сдачу", need: "Напишите причину",
        run: (reason) => call("opt_cash_cancel", { id: h.id, reason }), done: "Сдача отменена" }), "ghost small") : null)));
  return el("details", { class: "card opt-log" }, el("summary", {}, `${U.dayTitle(d.date)}: оплат ${pays.length}, сдач ${hands.length}`),
    ...(pays.length ? [el("div", { style: "overflow:auto;margin-top:8px" }, pt)] : []),
    ...(hands.length ? [el("div", { style: "overflow:auto;margin-top:8px" }, ht)] : []));
}
function handDlg(d) {
  const key = uid();
  const c = d.collected || {}, left = Math.max(0, Number(d.to_hand ?? (Number(c.cash || 0) - Number(d.handed || 0))) || 0);
  const m = modal("Принял от водителя: " + U.dayTitle(d.date), { keep: true });
  const amount = el("input", { inputmode: "decimal", value: left > 0 ? String(left) : "" });
  const note = el("input", { maxlength: 200, placeholder: "например: 2 000 отдаст завтра" });
  const err = el("div", { class: "err" });
  const go = el("button", { onclick: async () => {
    const a = O.numOf(amount.value);
    if (a === null || Number.isNaN(a) || a <= 0) { err.textContent = "Впишите, сколько наличных принято"; amount.focus(); return; }
    go.disabled = true; err.textContent = "";
    const r = await call("opt_cash_save", { uid: key, date: d.date, amount: a, note: note.value.trim() });
    go.disabled = false;
    if (!r.ok) { err.textContent = errText(r) + (r.error === "network" ? ". Нажмите «Записать» ещё раз: второй записи не будет" : ""); return; }
    m.close(); toast("Записано: принято " + O.money(a)); refresh();
  } }, "Записать");
  m.root.append(el("div", { class: "dim" }, `Водитель собрал наличными ${O.money(c.cash || 0)}, уже сдал ${O.money(d.handed || 0)}, не сдано ${O.money(left)}.`),
    el("div", { class: "grid2" }, el("label", {}, "Принято наличными, ₸", amount), el("label", {}, "Заметка", note)), err,
    el("div", { class: "actions" }, el("button", { class: "ghost", onclick: () => m.cancel() }, "Назад"), go));
  amount.focus();
}

// ================================================================ «Отчёт»
const kpi = (k, v, d) => el("div", { class: "opt-kpi" }, el("span", { class: "k" }, k), el("span", { class: "v" }, v), d ? el("span", { class: "d" }, d) : null);
const h3 = (t) => el("h3", { style: "margin:16px 0 6px" }, t);
function buildReport(r) {
  const p = st.rep;
  const out = [periodTools(p, [["Прошлая неделя", () => O.lastWeek(T())], ["Эта неделя", () => O.weekOf(T())]],
    [el("button", { class: "ghost", onclick: () => window.print() }, "Печать")])];
  if (!r.ok) return [...out, failBox(r)];
  const t = r.totals || {}, c = t.collected || {}, ot = r.on_time || {};
  const cash = Number(c.cash) || 0, collected = cash + (Number(c.kaspi) || 0) + (Number(c.transfer) || 0), notHanded = cash - (Number(t.handed) || 0);
  out.push(el("h3", { style: "margin:4px 0 10px" }, "Опт за " + O.periodText(r.date_from || p.from, r.date_to || p.to)));
  if (!Number(t.orders)) out.push(el("div", { class: "dim", style: "margin-bottom:10px" }, "За эти дни оптовых заявок нет."));
  else {
    out.push(el("div", { class: "opt-kpis" },
      kpi("Заявок", String(t.orders), ot.cancelled ? `и ещё отменено ${ot.cancelled}` : ""),
      kpi("Заказано", O.money(t.ordered_sum || 0)),
      kpi("Отгружено", O.money(t.shipped_sum || 0), O.kg(t.kg_shipped)),
      kpi("Недогруз", O.money(t.shortfall_sum || 0), "заказали, но не отгрузили"),
      kpi("Вовремя", O.pct(t.on_time_pct) || "-", "полностью и не позже заказанного дня"),
      kpi("Маржа", O.money(t.margin || 0), [t.margin_pct != null ? O.pct(t.margin_pct) + " от отгрузки" : "", t.markup_pct != null ? "наценка " + O.pct(t.markup_pct) : ""].filter(Boolean).join(", ")),
      kpi("Собрал водитель", O.money(collected), `наличные ${O.money(cash)}, Kaspi ${O.money(c.kaspi || 0)}, перевод ${O.money(c.transfer || 0)}`),
      kpi("Сдал наличными", O.money(t.handed || 0), notHanded > 0 ? "не сдано " + O.money(notHanded) : ""),
      kpi("Долг покупателей", O.money(t.debt_total || 0), "на сегодня")));
    out.push(el("div", {}, `Заявок ${ot.total ?? t.orders}: вовремя ${ot.on_time ?? 0}, с опозданием ${ot.late ?? 0}, отгружены не полностью ${ot.partial ?? 0}, `
      + `не отгружены ${ot.not_shipped ?? 0}, отменены ${ot.cancelled ?? 0}.`));
    const bb = r.by_buyer || [];
    if (bb.length) out.push(h3("По магазинам"), card(el("table", {},
      head("Покупатель", ["Заявок", "num"], ["Заказано", "num"], ["Отгружено", "num"], ["Недогруз", "num"], ["Вовремя", "num"], ["Не вовремя", "num"], ["Не полностью", "num"],
        ["Не отгружено", "num"], ["Маржа", "num"], ["Долг", "num"]),
      ...bb.map((x) => el("tr", {}, el("td", {}, x.name || "-"), num(String(x.orders ?? 0)), num(O.money(x.ordered_sum || 0)), num(O.money(x.shipped_sum || 0)),
        num(Number(x.shortfall_sum) ? O.money(x.shortfall_sum) : ""), num(String(x.on_time ?? 0)), num(x.late ? String(x.late) : ""), num(x.partial ? String(x.partial) : ""),
        num(x.not_shipped ? String(x.not_shipped) : ""),
        num(O.money(x.margin || 0)),
        el("td", { class: "num" + (Number(x.debt) > 0 ? " bad" : "") }, Number(x.debt) > 0 ? O.money(x.debt) : "",
          Number(x.debt) > 0 && x.debt_age_days != null ? el("div", { class: "dim" }, x.debt_age_days + " дн.") : null))))));
    const bi = r.by_item || [];
    if (bi.length) out.push(h3("По позициям"), card(el("table", {},
      head("Позиция", "Группа", ["Заказано", "num"], ["Отгружено", "num"], ["Недогруз", "num"], ["Кг", "num"], ["Сумма", "num"], ["Сырьё", "num"], ["Маржа", "num"], ["Наценка", "num"]),
      ...bi.map((x) => el("tr", {}, el("td", {}, x.title || x.item_code, x.no_cost ? tag("нет цены сырья", "bad", "У части сырья нет цены: себестоимость занижена, маржа завышена") : null),
        el("td", {}, x.grp || ""), num(U.qtyStr(x.ordered_qty || 0)), num(U.qtyStr(x.shipped_qty || 0)), num(Number(x.shortfall_qty) ? U.qtyStr(x.shortfall_qty) : ""),
        num(O.kg(x.kg || 0)), num(O.money(x.sum || 0)), num(O.money(x.cost || 0)), num(O.money(x.margin || 0)), num(O.pct(x.markup_pct)))))));
    const bg = r.by_group || [];
    if (bg.length) out.push(h3("По группам"), card(el("table", {},
      head("Группа", ["Сумма", "num"], "Доля", ["Кг", "num"], ["Маржа", "num"]),
      ...bg.map((x) => el("tr", {}, el("td", {}, x.grp || "без группы"), num(O.money(x.sum || 0)),
        el("td", {}, O.pct(x.share_pct), el("div", { class: "opt-bar" }, el("i", { style: `width:${Math.max(0, Math.min(100, Number(x.share_pct) || 0))}%` }))),
        num(O.kg(x.kg || 0)), num(O.money(x.margin || 0)))))));
  }
  // Производство по дням: проведённые документы производства на складе опта по позициям прайса опта (лепка для опта и
  // для Енешки вместе) и отгрузка опта. Есть и в неделю без заявок, поэтому - вне блока заявок.
  const prod = r.production || [];
  if (prod.length) {
    const groups = [...new Set(prod.flatMap((x) => Object.keys(x.groups || {})))].sort(ru);
    out.push(h3("Производство и отгрузка опта по дням, кг"), card(el("table", {},
      head("День", ["Произведено", "num"], ...groups.map((g) => [g || "без группы", "num"]), ["Отгружено оптом", "num"]),
      ...prod.map((x) => el("tr", {}, el("td", {}, U.dayTitle(x.date)), num(Number(x.kg) ? O.kg(x.kg) : "-"),
        ...groups.map((g) => num(x.groups && Number(x.groups[g]) ? O.kg(x.groups[g]) : "")),
        num(x.shipped_kg != null ? (Number(x.shipped_kg) ? O.kg(x.shipped_kg) : "-") : ""))))),
      el("div", { class: "dim", style: "margin-top:4px" }, "Произведено - по проведённым документам производства на складе опта, только позиции прайса опта: "
        + "лепка для опта и для Енешки вместе. Кг - по «кг в пачке» из прайса."));
  }
  const dr = r.driver || [];
  if (dr.length) out.push(h3("Деньги водителя"), card(el("table", {},
    head("День", ["Наличные", "num"], ["Kaspi", "num"], ["Перевод", "num"], ["Сдал", "num"], ["Не сдано", "num"]),
    ...dr.map((x) => el("tr", {}, el("td", {}, U.dayTitle(x.date)), num(O.money(x.cash || 0)), num(O.money(x.kaspi || 0)), num(O.money(x.transfer || 0)),
      num(O.money(x.handed || 0)), el("td", { class: "num" + (Number(x.diff) > 0 ? " bad" : "") }, Number(x.diff) ? O.money(x.diff) : "-"))))));
  const nb = r.new_buyers || [], ib = r.idle_buyers || [];
  out.push(el("div", { class: "grid2", style: "margin-top:14px" },
    el("div", { class: "card" }, el("h2", {}, "Новые магазины"),
      ...(nb.length ? nb.map((x) => el("div", {}, x.name, el("span", { class: "dim" }, x.created_at ? " с " + dayOf(x.created_at) : ""))) : [el("div", { class: "dim" }, "нет")])),
    el("div", { class: "card" }, el("h2", {}, "Не заказывали 2 недели"),
      ...(ib.length ? ib.map((x) => el("div", {}, x.name, el("span", { class: "dim" }, x.last_order_date ? " - последняя заявка на " + O.dmy(x.last_order_date) : " - заявок не было"))) : [el("div", { class: "dim" }, "нет")]))));
  out.push(el("div", { class: "dim", style: "margin-top:8px" }, "Маржа - отгружено минус сырьё по техкартам (строки расхода накладной). Наценка - маржа к сырью. «нет цены сырья» - у части сырья нет цены: "
    + "себестоимость занижена. «Вовремя» - отгружено полностью и не позже дня, на который заказали; перенос этот день не меняет. "
    + "Недогруз и «не отгружено» - по заявкам, день которых уже наступил."));
  return out;
}

// ================================================================ «ЭСФ»
function buildEsf(r) {
  const p = st.esf;
  const only = el("input", { type: "checkbox", checked: st.esfOpen, onchange: (e) => { st.esfOpen = e.target.checked; refresh(); } });
  const out = [periodTools(p, [["Этот месяц", () => ({ from: O.monthStart(T()), to: T() })], ["Прошлый месяц", () => O.prevMonth(T())]],
    [el("label", { class: "chk" }, only, "только невыписанные")])];
  if (!r.ok) return [...out, failBox(r)];
  const all = r.rows || [];
  const rows = all.filter((x) => !st.esfOpen || !x.esf_done).sort((a, b) => (a.esf_done === true) - (b.esf_done === true) || String(a.date).localeCompare(String(b.date)));
  const t = el("table", {}, head("Дата отгрузки", "Заявка", "Покупатель", "БИН/ИИН", ["Сумма", "num"], "Накладная", "ЭСФ", ""));
  for (const x of rows) t.append(el("tr", { class: x.esf_done ? "off" : "" },
    el("td", {}, O.dmy(x.date)), el("td", {}, "№" + x.no), el("td", {}, x.buyer_name || "-"),
    el("td", {}, x.bin || tag("нет БИН", "bad", "Впишите БИН/ИИН в карточке покупателя")), num(O.money(x.total)), el("td", {}, x.invoice_number || ""),
    el("td", {}, x.esf_done ? [tag("выписана", "ok"), el("div", { class: "dim" }, "№ " + (x.esf_number || "-") + (x.esf_by ? ", " + x.esf_by : "") + (x.esf_at ? ", " + fmtDateTime(x.esf_at) : ""))]
      : tag("не выписана", "warn")),
    el("td", {}, canDo("esf") ? (x.esf_done ? small("Снять отметку", () => esfUndo(x), "ghost small") : small("ЭСФ выписана", () => esfDlg(x))) : null)));
  if (!rows.length) t.append(el("tr", {}, el("td", { colspan: 8, class: "dim" }, all.length ? "Все ЭСФ за эти дни выписаны"
    : "За эти дни отгрузок покупателям, которым нужна ЭСФ, нет. ЭСФ нужна тем, у кого стоит отметка во вкладке «Покупатели».")));
  const open = all.filter((x) => !x.esf_done);
  out.push(card(t), el("div", { class: "dim", style: "margin-top:6px" }, open.length
    ? `Не выписано: ${open.length} на ${O.money(open.reduce((s, x) => s + (Number(x.total) || 0), 0))}. Выписали в ИС ЭСФ - нажмите «ЭСФ выписана» и впишите номер.`
    : "Невыписанных нет."));
  return out;
}
function esfDlg(x) {
  askDlg({ title: `ЭСФ по заявке №${x.no}`, info: `${x.buyer_name || "-"}, накладная № ${x.invoice_number || "-"} от ${O.dmy(x.date)}, ${O.money(x.total)}`,
    label: "Номер ЭСФ", placeholder: "номер из ИС ЭСФ", button: "Отметить", need: "Впишите номер ЭСФ",
    run: (n) => call("opt_esf_save", { order_id: x.order_id, done: true, esf_number: n }), done: "Отмечено: ЭСФ выписана" });
}
async function esfUndo(x) {
  if (!confirmDlg(`Снять отметку «ЭСФ выписана» с заявки №${x.no}?`)) return;
  const r = await call("opt_esf_save", { order_id: x.order_id, done: false, esf_number: null });
  if (!r.ok) { toast(errText(r), "bad"); return; }
  toast("Отметка снята"); refresh();
}

// ================================================================ план кухни (Склад → Заявки)
// Блок «Опт на этот день» под планом выпечки: что лепить по оптовым заявкам дня и загрузка цеха мелкой лепкой.
// Свой запрос и свой блок: опт не загрузился - план выпечки работает как был.
export async function kitchenBlock(box, day) {
  const r = await call("opt_plan_get", { date: day });
  if (!r || !r.ok) {
    box.replaceChildren(el("div", { class: "dim", style: "margin-top:12px" }, "Опт на этот день не загрузился: " + errText(r) + ". План выпечки выше - без опта."));
    return;
  }
  const items = r.items || [];
  const out = [el("h3", { style: "margin:14px 0 6px" }, "Опт на этот день: что лепить")];
  if (!items.length) { box.replaceChildren(...out, el("div", { class: "dim" }, "Оптовых заявок на этот день нет.")); return; }
  const t = el("table", {}, head("Позиция", "Группа", ["Пачек", "num"], ["Кг", "num"]));
  for (const x of items) t.append(el("tr", {}, el("td", {}, x.title || x.item_code), el("td", {}, x.grp || ""), num(U.qtyStr(x.qty || 0)), num(O.kg(x.kg || 0))));
  const packs = items.reduce((s, x) => s + (Number(x.qty) || 0), 0), kgAll = r.total_kg ?? items.reduce((s, x) => s + (Number(x.kg) || 0), 0);
  t.append(el("tr", { class: "opt-total" }, el("td", {}, "Итого"), el("td"), num(U.qtyStr(packs)), num(O.kg(kgAll))));
  out.push(card(t));
  const groups = r.groups || [];
  if (groups.length) out.push(el("div", {}, "По группам: " + groups.map((g) => `${g.grp || "без группы"} - ${U.qtyStr(g.qty || 0)} уп., ${O.kg(g.kg || 0)}`).join("; ")));
  const over = O.overCapacity(r), noKg = r.no_kg || [];
  out.push(el("div", { class: "opt-cap" + (over ? " bad" : "") }, O.capacityText(r) + (over ? ". Один опт уже больше мощности цеха." : ".")));
  if (noKg.length) out.push(el("div", { class: "dim" }, `Нет «кг в пачке» в прайсе опта: ${noKg.join(", ")} - их килограммы не посчитаны.`));
  const os = r.orders || [];
  if (os.length) out.push(el("div", { class: "dim", style: "margin-top:6px" }, "Заявки:"),
    ...os.map((o) => el("div", { class: "dim" }, `№${o.no} ${o.buyer_name || "-"} (${o.status_name || o.status}${o.moved ? ", перенесена" : ""}): `
      + (o.lines || []).map((l) => `${l.title} - ${U.qtyStr(l.qty)}`).join(", "))));
  box.replaceChildren(...out);
}
