// Ответы-заглушки раздела «Опт» для проверки экранов без сервера: только office.html?mock=1 (opt.js грузит этот файл
// лишь в этом режиме). Данные выдуманные и живут до перезагрузки страницы; правила - упрощённо как в миграции 0083
// (tandem.office_opt) для собственника: решает по долгу сам, может всё. Неизвестное заглушке действие - null: такой
// запрос уходит на сервер как обычно.
import { addDays, lineSum } from "../kassa/orders-util.js?v=45";

const NAME = { hold: "ждёт решения по долгу", new: "новая", accepted: "принята", partial: "частично", shipped: "отгружена", cancelled: "отменена" };
const PAY = { paid: "оплачено", part: "оплачено частично", debt: "в долг" };
const METHODS = ["cash", "kaspi", "transfer"];
const r2 = (n) => Math.round(Number(n) * 100) / 100;
const fmt = (n) => r2(n).toLocaleString("ru-RU");
const err = (error, message) => ({ ok: false, error, message });
const copy = (x) => (x === undefined ? x : JSON.parse(JSON.stringify(x)));
const wd = (iso) => ((new Date(iso + "T12:00:00Z").getUTCDay() + 6) % 7) + 1;
const whole = (retail, d) => Math.round((Number(retail) * (100 - Number(d))) / 1000) * 10;

export function createMock(today) {
  const T = today, now = () => new Date().toISOString(), WHO = "Офис (пример)";
  let seq = 500, orderSeq = 100, invSeq = 40;
  const rn = (n) => `РН-${T.slice(0, 4)}-${String(n).padStart(6, "0")}`;   // как tandem.next_doc_number
  const settings = { cutoff: "16:00", discount: 25, store_id: "mock-kitchen", store_name: "Кухня (пример)", capacity_kg: 45, small_groups: ["Пельмени", "Вареники"] };
  const stores = [{ id: "mock-kitchen", name: "Кухня (пример)", active: true }, { id: "mock-shop", name: "Склад магазина (пример)", active: true },
    { id: "mock-old", name: "Старый склад (пример)", active: false }];
  const P = (item_code, title, grp, retail, o = {}) => ({ item_code, title, name: title.replace(", пачка", " пачка") + " (в учёте)", grp, pack_kg: 0.7,
    retail, own_price: null, active: true, has_chart: true, stock: 10, sort_order: 0, ...o });
  const items = [
    P("m-pel1", "Пельмени говяжьи, пачка 0,7 кг", "Пельмени", 3000, { stock: 20 }),
    P("m-pel2", "Пельмени куриные, пачка 0,7 кг", "Пельмени", 2400, { stock: 8 }),
    P("m-var1", "Вареники с картофелем, пачка 0,7 кг", "Вареники", 1600, { stock: 15 }),
    P("m-var2", "Вареники с вишней, пачка 0,7 кг", "Вареники", 2900, { own_price: 2300, stock: 4 }),
    P("m-bli1", "Блины с курицей, пачка 0,7 кг", "Блины", 2200),
    P("m-man1", "Манты с говядиной, пачка 0,7 кг", "Манты", 2800, { has_chart: false, stock: 0 }),
    P("m-kot1", "Котлеты куриные, пачка 0,7 кг", "Котлеты", 2600, { stock: 6 }),
    P("m-syr1", "Сырники, пачка 0,6 кг", "Сырники", 1800, { pack_kg: 0.6, active: false, stock: 0 }),
  ];
  const B = (id, name, o = {}) => ({ id, name, address: "ул. Примерная, " + id, contact: "Контакт " + id, phone: "7700000000" + id, bin: "",
    days: [1, 3, 5], debt_limit: 100000, esf: false, discount: null, promo_discount: null, promo_until: null, note: "", active: true,
    counteragent_id: null, realization_client_id: null, created_at: addDays(T, -60) + "T09:00:00Z", ...o });
  const buyers = [
    B(1, "Магазин «Пример 1»"),
    B(2, "Кафе «Пример 2»", { days: [2, 4], debt_limit: 50000, note: "платят в конце недели" }),
    B(3, "ИП «Пример 3»", { days: [1, 2, 3, 4, 5], esf: true, bin: "000000000003", discount: 30 }),
    B(4, "Частные лица (пример)", { days: [], debt_limit: null, promo_discount: 35, promo_until: addDays(T, 5), created_at: addDays(T, -3) + "T09:00:00Z" }),
    B(5, "Магазин «Закрыт» (пример)", { active: false, days: [] }),
  ];
  const ledger = [];      // {id, uid, buyer_id, date, at, delivered, paid, method, kind: start|ship|pay|debt, order_id, by, cancelled_at, cancel_reason}
  const handovers = [];   // {id, uid, date, amount, by, at, note, cancelled_at, cancel_reason}
  const orders = [];
  const item = (code) => items.find((x) => x.item_code === code) || { item_code: code, title: code, grp: "", pack_kg: 0, has_chart: false };
  const buyer = (id) => buyers.find((x) => String(x.id) === String(id));
  const order = (id) => orders.find((x) => String(x.id) === String(id));
  // Цена покупателю, как tandem.opt_price: своя цена позиции - для всех; иначе цена кассы минус скидка покупателя на дату
  // (акция до promo_until включительно, без даты - без срока; иначе своя скидка; иначе общая).
  const discOf = (b, date) => (b && b.promo_discount != null && (!b.promo_until || date <= b.promo_until) ? b.promo_discount
    : b && b.discount != null ? b.discount : settings.discount);
  const priceOf = (it, b, date) => it.own_price ?? whole(it.retail, discOf(b, date));

  function debtOf(buyer_id) {
    const rows = ledger.filter((x) => String(x.buyer_id) === String(buyer_id) && !x.cancelled_at);
    const debt = r2(rows.reduce((s, x) => s + (x.delivered || 0) - (x.paid || 0), 0));
    let paid = rows.reduce((s, x) => s + (x.paid || 0), 0), age = null;
    for (const x of rows.filter((y) => y.delivered > 0).sort((a, b) => a.date.localeCompare(b.date))) {
      if (paid >= x.delivered) { paid -= x.delivered; continue; }
      age = Math.round((Date.parse(T) - Date.parse(x.date)) / 864e5); break;
    }
    return { debt, age: debt > 0 ? age : null };
  }
  function view(o) {
    const b = buyer(o.buyer_id) || {};
    const q = (l) => l.shipped_qty ?? l.accepted_qty ?? l.qty;
    const lines = o.lines.map((l) => { const it = item(l.item_code); return { item_code: l.item_code, title: it.title, grp: it.grp, pack_kg: it.pack_kg,
      qty: l.qty, accepted_qty: l.accepted_qty ?? null, shipped_qty: l.shipped_qty ?? null, price: l.price, sum: lineSum(q(l), l.price) }; });
    const sumBy = (k) => r2(o.lines.reduce((s, l) => s + lineSum(k(l) || 0, l.price), 0));
    const shipped = o.status === "shipped";
    const shipped_total = shipped ? sumBy((l) => l.shipped_qty) : null;
    const paid = r2(ledger.filter((x) => x.order_id === o.id && x.kind === "pay" && !x.cancelled_at).reduce((s, x) => s + x.paid, 0));
    const debtMark = ledger.some((x) => x.order_id === o.id && x.kind === "debt" && !x.cancelled_at);
    const pay_status = !shipped ? null : paid >= shipped_total ? "paid" : paid > 0 ? "part" : debtMark ? "debt" : null;
    const full = shipped && o.lines.every((l) => (l.shipped_qty || 0) >= l.qty);
    return { id: o.id, no: o.id, uid: o.uid || null, buyer_id: o.buyer_id, buyer_name: b.name, buyer_phone: b.phone, buyer_address: b.address,
      want_date: o.want_date, plan_date: o.plan_date, moved: o.plan_date !== o.want_date, status: o.status, status_name: NAME[o.status],
      status_note: o.status_note || null, status_by: o.status_by || null, status_at: o.status_at || null,
      hold_reason: o.status === "hold" ? o.hold_reason || null : null, approved_by: o.approved_by || null,
      total: sumBy((l) => l.qty), accepted_total: sumBy((l) => l.accepted_qty ?? l.qty),
      shipped_total, pay_status, pay_status_name: PAY[pay_status] || null, paid,
      invoice_id: o.invoice_id || null, invoice_number: o.invoice_number || null, invoice_date: o.invoice_date || null, store_name: o.invoice_id ? settings.store_name : null,
      created_by: o.created_by, created_at: o.created_at, cancel_reason: o.cancel_reason || null, note: o.note || "",
      esf: !!b.esf, esf_done: !!o.esf_done, esf_number: o.esf_number || null, on_time: shipped ? full && o.invoice_date <= o.want_date : null, lines };
  }
  function buyerView(b) {
    const d = debtOf(b.id);
    const last = orders.filter((o) => o.buyer_id === b.id && o.status !== "cancelled").map((o) => o.plan_date).sort().pop() || null;
    return { ...b, debt: d.debt, debt_age_days: d.age, today: b.days.includes(wd(T)), last_order_date: last };
  }
  const priceView = (it) => ({ ...it, price: it.own_price ?? whole(it.retail, settings.discount) });
  const holdReason = (b, total) => `долг ${fmt(debtOf(b.id).debt)} + заявка ${fmt(total)} больше лимита ${fmt(b.debt_limit)}`;

  // ---------- начальные данные
  const seed = (buyer_id, want, status, lines, extra = {}) => {
    const b = buyer(buyer_id);
    const o = { id: ++orderSeq, buyer_id, want_date: want, plan_date: want, status, created_by: "водитель", created_at: addDays(want, -1) + "T10:00:00Z",
      status_by: "водитель", status_at: addDays(want, -1) + "T10:00:00Z", note: "",
      lines: lines.map(([code, qty, acc, shp]) => ({ item_code: code, qty, accepted_qty: acc ?? null, shipped_qty: shp ?? null, price: priceOf(item(code), b, want) })), ...extra };
    orders.push(o);
    return o;
  };
  const shipSeed = (o, by = "Заведующая (пример)") => ledger.push({ id: ++seq, buyer_id: o.buyer_id, date: o.invoice_date, at: o.invoice_date + "T08:00:00Z",
    delivered: view(o).shipped_total, paid: 0, kind: "ship", order_id: o.id, by });
  ledger.push({ id: ++seq, buyer_id: 2, date: addDays(T, -9), at: addDays(T, -9) + "T08:00:00Z", delivered: 30000, paid: 0, kind: "start", order_id: null, by: "водитель" });
  seed(1, T, "accepted", [["m-pel1", 5], ["m-var1", 4], ["m-bli1", 3]]);
  const hold = seed(2, addDays(T, 1), "hold", [["m-pel1", 6], ["m-kot1", 4]]);
  hold.hold_reason = holdReason(buyer(2), view(hold).total);
  seed(3, addDays(T, 1), "new", [["m-pel2", 10], ["m-var2", 5], ["m-man1", 2]], { note: "к 10 утра" });
  const hold2 = seed(2, addDays(T, 3), "hold", [["m-pel1", 10]]);
  hold2.hold_reason = holdReason(buyer(2), view(hold2).total);
  const o4 = seed(1, addDays(T, -1), "shipped", [["m-pel1", 8, null, 8], ["m-var1", 6, 5, 5]],
    { invoice_id: "inv-o4", invoice_number: rn(38), invoice_date: addDays(T, -1), status_note: "вареников не хватило" });
  const o5 = seed(4, addDays(T, -2), "shipped", [["m-bli1", 4, null, 4]], { invoice_id: "inv-o5", invoice_number: rn(37), invoice_date: addDays(T, -2) });
  seed(3, addDays(T, 1), "cancelled", [["m-kot1", 3]], { cancel_reason: "магазин закрыт на учёт", status_note: "магазин закрыт на учёт" });
  seed(1, addDays(T, 1), "new", [["m-pel1", 4]], { plan_date: addDays(T, 2), status_note: "магазин просил позже" });
  const o8 = seed(3, addDays(T, -3), "shipped", [["m-pel1", 10, null, 10]], { invoice_id: "inv-o8", invoice_number: rn(36), invoice_date: addDays(T, -3) });
  for (const o of [o4, o5, o8]) shipSeed(o);
  ledger.push({ id: ++seq, buyer_id: 1, date: addDays(T, -1), at: addDays(T, -1) + "T12:30:00Z", delivered: 0, paid: 5000, method: "cash", kind: "pay", order_id: o4.id, by: "водитель" });
  ledger.push({ id: ++seq, buyer_id: 4, date: addDays(T, -2), at: addDays(T, -2) + "T13:00:00Z", delivered: 0, paid: 0, kind: "debt", order_id: o5.id, by: "водитель" });
  ledger.push({ id: ++seq, buyer_id: 3, date: addDays(T, -3), at: addDays(T, -3) + "T11:00:00Z", delivered: 0, paid: view(o8).shipped_total, method: "kaspi", kind: "pay", order_id: o8.id, by: "водитель" });
  handovers.push({ id: ++seq, date: addDays(T, -1), amount: 3000, by: "Заведующая (пример)", at: addDays(T, -1) + "T17:00:00Z", note: "остальное завтра", cancelled_at: null });

  // ---------- действия
  function orderSave(p) {
    const b = buyer(p.buyer_id);
    if (!b) return err("validation", "Выберите покупателя");
    if (!p.want_date || p.want_date < T) return err("validation", "Дата доставки - с сегодняшнего дня");
    if (p.uid && !p.id) { const same = orders.find((x) => x.uid === p.uid); if (same) return { ok: true, order: view(same) }; }
    let o = p.id ? order(p.id) : null;
    if (p.id && !o) return err("not_found", "Заявка не найдена");
    if (o && ["shipped", "cancelled"].includes(o.status)) return err("conflict", `Заявка уже «${NAME[o.status]}»: править нельзя`);
    const lines = [];
    for (const l of p.lines || []) {
      const it = items.find((x) => x.item_code === l.item_code), q = Number(l.qty);
      if (!it) return err("validation", "Нет такой позиции в прайсе: " + l.item_code);
      if (q > 0) lines.push({ item_code: it.item_code, qty: q, accepted_qty: null, shipped_qty: null, price: priceOf(it, b, p.want_date) });
    }
    if (!lines.length) return err("validation", "Заявка пустая");
    const total = r2(lines.reduce((s, l) => s + lineSum(l.qty, l.price), 0));
    const over = b.debt_limit != null && debtOf(b.id).debt + total > b.debt_limit;
    if (!o) { o = { id: ++orderSeq, uid: p.uid || null, created_by: WHO, created_at: now(), plan_date: p.want_date }; orders.push(o); }
    const fresh = !o.status || o.status === "hold" || o.status === "new";
    Object.assign(o, { buyer_id: b.id, want_date: p.want_date, plan_date: !o.want_date || o.plan_date === o.want_date ? p.want_date : o.plan_date,
      note: String(p.note || ""), lines, status: fresh ? "new" : "accepted", hold_reason: null, status_by: WHO, status_at: now() });
    if (over && !o.approved_by) o.approved_by = WHO;   // собственник решает сам
    return { ok: true, order: view(o) };
  }
  const ALLOW = { accepted: ["new"], partial: ["new", "accepted", "partial"], moved: ["hold", "new", "accepted", "partial"],
    cancelled: ["hold", "new", "accepted", "partial"], approved: ["hold"], rejected: ["hold"] };
  function orderStatus(p) {
    const o = order(p.id), note = String(p.note || "").trim();
    if (!o) return err("not_found", "Заявка не найдена");
    if (!ALLOW[p.to]) return err("validation", "Неизвестный шаг: " + p.to);
    if (!ALLOW[p.to].includes(o.status)) return err("conflict", `Заявка уже «${NAME[o.status]}» - обновите список`);
    if (["partial", "moved", "cancelled", "rejected"].includes(p.to) && !note) return err("validation", "Напишите причину");
    if (p.to === "accepted") { o.status = "accepted"; o.lines.forEach((l) => { l.accepted_qty = null; }); }
    if (p.to === "partial") {
      for (const x of p.lines || []) { const l = o.lines.find((y) => y.item_code === x.item_code); if (l) l.accepted_qty = Number(x.accepted_qty); }
      o.status = "partial"; o.status_note = note;
    }
    if (p.to === "moved") { if (!p.plan_date) return err("validation", "Укажите новую дату"); o.plan_date = p.plan_date; o.status_note = note; }
    if (p.to === "cancelled" || p.to === "rejected") { o.status = "cancelled"; o.cancel_reason = note; o.status_note = note; }
    if (p.to === "approved") { o.status = "new"; o.approved_by = WHO; o.hold_reason = null; }
    o.status_by = WHO; o.status_at = now();
    return { ok: true, order: view(o) };
  }
  function ship(p) {
    const o = order(p.id);
    if (!o) return err("not_found", "Заявка не найдена");
    if (!["accepted", "partial"].includes(o.status)) return err("conflict", "Отгрузить можно только принятую заявку");
    if (!(p.lines || []).some((x) => Number(x.qty) > 0)) return err("validation", "Нечего отгружать: все количества - ноль");
    const warnings = [];
    for (const l of o.lines) {
      const x = (p.lines || []).find((y) => y.item_code === l.item_code), it = item(l.item_code);
      l.shipped_qty = x ? Number(x.qty) : 0;
      it.stock = r2((it.stock || 0) - l.shipped_qty);
      if (l.shipped_qty > 0 && it.stock < 0) warnings.push({ name: it.title, store_name: settings.store_name, balance_after: it.stock });
    }
    o.status = "shipped"; o.invoice_id = "inv-" + o.id; o.invoice_number = rn(++invSeq); o.invoice_date = p.date || T; o.status_by = WHO; o.status_at = now();
    shipSeed(o, WHO);
    const v = view(o);
    return { ok: true, order: v, invoice: { id: o.invoice_id, number: o.invoice_number, date: o.invoice_date, total: v.shipped_total }, warnings };
  }
  function unship(p) {
    const o = order(p.id), reason = String(p.reason || "").trim();
    if (!o) return err("not_found", "Заявка не найдена");
    if (o.status !== "shipped") return err("conflict", "Заявка не отгружена");
    if (!reason) return err("validation", "Напишите причину");
    if (o.esf_done) return err("validation", "По отгрузке уже выписана ЭСФ - сначала снимите отметку во вкладке «ЭСФ»");
    for (const x of ledger) if (x.order_id === o.id && !x.cancelled_at && (x.kind === "ship" || x.kind === "debt")) { x.cancelled_at = now(); x.cancel_reason = reason; }
    o.lines.forEach((l) => { const it = item(l.item_code); it.stock = r2((it.stock || 0) + (l.shipped_qty || 0)); l.shipped_qty = null; });
    Object.assign(o, { status: o.lines.some((l) => l.accepted_qty != null) ? "partial" : "accepted", invoice_id: null, invoice_number: null, invoice_date: null,
      status_note: "Отгрузку отменили: " + reason, status_by: WHO, status_at: now() });
    return { ok: true, order: view(o) };
  }
  function pay(p) {
    if (p.uid) { const same = ledger.find((x) => x.uid === p.uid); if (same) return { ok: true, order: same.order_id ? view(order(same.order_id)) : undefined, debt: debtOf(same.buyer_id).debt }; }
    const b = buyer(p.buyer_id), a = Number(p.amount);
    if (!b) return err("validation", "Нет такого покупателя");
    if (!(a > 0)) return err("validation", "Сумма оплаты - больше нуля");
    if (!METHODS.includes(p.method)) return err("validation", "Способ оплаты: наличные, Kaspi или перевод");
    const o = p.order_id ? order(p.order_id) : null;
    ledger.push({ id: ++seq, uid: p.uid || null, buyer_id: b.id, date: p.date || T, at: now(), delivered: 0, paid: a, method: p.method, kind: "pay", order_id: o ? o.id : null, by: WHO });
    return { ok: true, order: o ? view(o) : undefined, debt: debtOf(b.id).debt };
  }
  function payDebt(p) {
    const o = order(p.order_id);
    if (!o || o.status !== "shipped") return err("conflict", "«В долг» - только у отгруженной заявки");
    ledger.push({ id: ++seq, buyer_id: o.buyer_id, date: T, at: now(), delivered: 0, paid: 0, kind: "debt", order_id: o.id, by: WHO });
    return { ok: true, order: view(o) };
  }
  function cancelRow(list, p, kind) {
    const x = list.find((y) => String(y.id) === String(p.id) && (!kind || y.kind === kind)), reason = String(p.reason || "").trim();
    if (!x) return err("not_found", "Запись не найдена");
    if (x.cancelled_at) return err("conflict", "Уже отменена");
    if (!reason) return err("validation", "Напишите причину");
    Object.assign(x, { cancelled_at: now(), cancel_reason: reason, cancelled_by: WHO });
    return { ok: true };
  }
  function cashDay(date) {
    const pays = ledger.filter((x) => x.kind === "pay" && x.date === date);
    const live = pays.filter((x) => !x.cancelled_at && x.by === "водитель");
    const by = (m) => r2(live.filter((x) => (x.method || "cash") === m).reduce((s, x) => s + x.paid, 0));
    const hs = handovers.filter((h) => h.date === date);
    const handed = r2(hs.filter((h) => !h.cancelled_at).reduce((s, h) => s + h.amount, 0)), cash = by("cash");
    return { date, collected: { cash, kaspi: by("kaspi"), transfer: by("transfer") }, handed, to_hand: r2(cash - handed),
      payments: pays.map((x) => ({ id: x.id, at: x.at, buyer_name: (buyer(x.buyer_id) || {}).name, order_no: x.order_id, amount: x.paid, method: x.method || null,
        by: x.by, cancelled_at: x.cancelled_at || null, cancel_reason: x.cancel_reason || null })),
      handovers: hs.map((h) => ({ id: h.id, amount: h.amount, by: h.by, at: h.at, note: h.note || "", cancelled_at: h.cancelled_at || null, cancel_reason: h.cancel_reason || null })) };
  }
  const daysOf = (from, to) => { const out = []; for (let d = from; d <= to && out.length < 93; d = addDays(d, 1)) out.push(d); return out; };
  function plan(date) {
    const list = orders.filter((o) => o.plan_date === date && o.status !== "cancelled");
    const by = new Map();
    for (const o of list) for (const l of o.lines) {
      const it = item(l.item_code), q = l.shipped_qty ?? l.accepted_qty ?? l.qty;
      if (!(q > 0)) continue;
      const x = by.get(l.item_code) || { item_code: l.item_code, title: it.title, grp: it.grp, qty: 0, kg: 0 };
      x.qty += q; x.kg = r2(x.kg + q * (it.pack_kg || 0)); by.set(l.item_code, x);
    }
    const rows = [...by.values()].sort((a, b) => String(a.grp).localeCompare(String(b.grp), "ru") || a.title.localeCompare(b.title, "ru"));
    const g = new Map();
    for (const x of rows) { const y = g.get(x.grp) || { grp: x.grp, qty: 0, kg: 0 }; y.qty += x.qty; y.kg = r2(y.kg + x.kg); g.set(x.grp, y); }
    const small = settings.small_groups.map((s) => s.toLowerCase());
    return { ok: true, date, items: rows, groups: [...g.values()], total_kg: r2(rows.reduce((s, x) => s + x.kg, 0)),
      small_kg: r2(rows.filter((x) => small.includes(String(x.grp).toLowerCase())).reduce((s, x) => s + x.kg, 0)),
      small_groups: [...settings.small_groups], capacity_kg: settings.capacity_kg,
      no_kg: [...new Set(list.flatMap((o) => o.lines).filter((l) => !item(l.item_code).pack_kg).map((l) => item(l.item_code).title))],
      orders: list.map(view).map((v) => ({ no: v.no, buyer_name: v.buyer_name, status: v.status, status_name: v.status_name, moved: v.moved,
        lines: v.lines.map((l) => ({ title: l.title, qty: l.shipped_qty ?? l.accepted_qty ?? l.qty })) })) };
  }
  function report(p) {
    const from = p.date_from, to = p.date_to;
    const all = orders.filter((o) => o.plan_date >= from && o.plan_date <= to).map(view);
    const live = all.filter((o) => o.status !== "cancelled"), shipped = live.filter((o) => o.status === "shipped");
    const costOf = (l) => (item(l.item_code).has_chart ? r2(lineSum(l.shipped_qty || 0, l.price) * 0.55) : 0);   // сырьё - выдуманная доля
    const bi = new Map();
    for (const o of live) for (const l of o.lines) {
      const it = item(l.item_code), x = bi.get(l.item_code) || { item_code: l.item_code, title: it.title, grp: it.grp, ordered_qty: 0, shipped_qty: 0, kg: 0, sum: 0, cost: 0, no_cost: false };
      x.ordered_qty += l.qty; x.shipped_qty += l.shipped_qty || 0; x.kg = r2(x.kg + (l.shipped_qty || 0) * (it.pack_kg || 0));
      x.sum = r2(x.sum + lineSum(l.shipped_qty || 0, l.price)); x.cost = r2(x.cost + costOf(l)); x.no_cost = x.no_cost || (!it.has_chart && (l.shipped_qty || 0) > 0);
      bi.set(l.item_code, x);
    }
    const by_item = [...bi.values()].map((x) => ({ ...x, shortfall_qty: r2(x.ordered_qty - x.shipped_qty), margin: r2(x.sum - x.cost), markup_pct: x.cost > 0 ? r2(((x.sum - x.cost) / x.cost) * 100) : null }))
      .sort((a, b) => b.sum - a.sum);
    const shipped_sum = r2(shipped.reduce((s, o) => s + o.shipped_total, 0)), ordered_sum = r2(live.reduce((s, o) => s + o.total, 0));
    const cost = r2(by_item.reduce((s, x) => s + x.cost, 0)), margin = r2(shipped_sum - cost);
    const bg = new Map();
    for (const x of by_item) { const y = bg.get(x.grp) || { grp: x.grp, sum: 0, kg: 0, margin: 0 }; y.sum = r2(y.sum + x.sum); y.kg = r2(y.kg + x.kg); y.margin = r2(y.margin + x.margin); bg.set(x.grp, y); }
    const by_group = [...bg.values()].map((y) => ({ ...y, share_pct: shipped_sum ? r2((y.sum / shipped_sum) * 100) : 0 })).sort((a, b) => b.sum - a.sum);
    const part = (o) => o.status === "shipped" && o.lines.some((l) => (l.shipped_qty || 0) < l.qty);
    const late = (o) => o.status === "shipped" && !part(o) && !o.on_time;          // полностью, но позже заказанного дня
    const ns = (o) => o.status !== "shipped" && o.plan_date <= T;                  // день наступил, а не отгружена
    const by_buyer = [...new Set(all.map((o) => o.buyer_id))].map((id) => {
      const os = live.filter((o) => o.buyer_id === id), b = buyerView(buyer(id));
      const sh = r2(os.reduce((s, o) => s + (o.shipped_total || 0), 0)), ord = r2(os.reduce((s, o) => s + o.total, 0));
      const mg = r2(os.filter((o) => o.status === "shipped").reduce((s, o) => s + o.shipped_total - o.lines.reduce((c, l) => c + costOf(l), 0), 0));
      return { buyer_id: id, name: b.name, orders: os.length, ordered_sum: ord, shipped_sum: sh, shortfall_sum: r2(os.filter((o) => o.status === "shipped").reduce((s, o) => s + o.total - o.shipped_total, 0)),
        on_time: os.filter((o) => o.on_time).length, late: os.filter((o) => o.status === "shipped" && !o.on_time).length, partial: os.filter(part).length,
        not_shipped: os.filter(ns).length, margin: mg, debt: b.debt, debt_age_days: b.debt_age_days };
    }).sort((a, b) => b.shipped_sum - a.shipped_sum);
    const on = shipped.filter((o) => o.on_time).length;
    const days = daysOf(from, to), cd = days.map(cashDay);
    const collected = { cash: r2(cd.reduce((s, d) => s + d.collected.cash, 0)), kaspi: r2(cd.reduce((s, d) => s + d.collected.kaspi, 0)), transfer: r2(cd.reduce((s, d) => s + d.collected.transfer, 0)) };
    // Производство - выдуманное: в полтора раза больше отгруженного опта (на сервере - проведённые документы производства).
    const production = days.map((d) => {
      const sh = shipped.filter((o) => o.invoice_date === d), by = new Map();
      for (const o of sh) for (const l of o.lines) { const it = item(l.item_code); by.set(it.grp, r2((by.get(it.grp) || 0) + (l.shipped_qty || 0) * (it.pack_kg || 0))); }
      const skg = r2([...by.values()].reduce((s, x) => s + x, 0));
      return { date: d, kg: r2(skg * 1.5), shipped_kg: skg, groups: Object.fromEntries([...by].map(([g, k]) => [g, r2(k * 1.5)])) };
    }).filter((x) => x.kg > 0 || x.shipped_kg > 0);
    return { ok: true, date_from: from, date_to: to,
      totals: { orders: live.length, ordered_sum, shipped_sum, shortfall_sum: r2(shipped.reduce((s, o) => s + o.total - o.shipped_total, 0)),
        on_time_pct: live.length ? r2((on / live.length) * 100) : null, margin, margin_pct: shipped_sum ? r2((margin / shipped_sum) * 100) : null,
        markup_pct: cost ? r2((margin / cost) * 100) : null, kg_shipped: r2(by_item.reduce((s, x) => s + x.kg, 0)), collected,
        handed: r2(cd.reduce((s, d) => s + d.handed, 0)), debt_total: r2(buyers.reduce((s, b) => s + debtOf(b.id).debt, 0)) },
      by_buyer, by_item, by_group,
      on_time: { total: live.length, on_time: on, late: live.filter(late).length, partial: live.filter(part).length, not_shipped: live.filter(ns).length, cancelled: all.length - live.length },
      production,
      driver: cd.filter((d) => d.collected.cash || d.collected.kaspi || d.collected.transfer || d.handed)
        .map((d) => ({ date: d.date, cash: d.collected.cash, kaspi: d.collected.kaspi, transfer: d.collected.transfer, handed: d.handed, diff: r2(d.collected.cash - d.handed) })),
      new_buyers: buyers.filter((b) => b.created_at.slice(0, 10) >= from && b.created_at.slice(0, 10) <= to).map((b) => ({ id: b.id, name: b.name, created_at: b.created_at })),
      idle_buyers: buyers.filter((b) => b.active).map(buyerView).filter((b) => !b.last_order_date || b.last_order_date < addDays(to, -14))
        .map((b) => ({ id: b.id, name: b.name, last_order_date: b.last_order_date })) };
  }
  function buyerSave(p) {
    const name = String(p.name || "").trim();
    if (!name) return err("validation", "Впишите название покупателя");
    let b = p.id ? buyer(p.id) : null;
    if (p.id && !b) return err("not_found", "Покупатель не найден");
    if (!b) { b = B(Math.max(...buyers.map((x) => x.id)) + 1, name, { created_at: now() }); buyers.push(b); }
    for (const k of ["name", "address", "contact", "phone", "bin", "days", "debt_limit", "esf", "discount", "promo_discount", "promo_until", "note", "active"]) if (k in p) b[k] = p[k];
    b.name = name; b.days = (b.days || []).map(Number);
    return { ok: true, buyer: buyerView(b) };
  }
  function priceSave(p) {
    if (!String(p.title || "").trim()) return err("validation", "Впишите название для опта");
    let it = items.find((x) => x.item_code === p.item_code);
    if (!it) { it = P(p.item_code, p.title, p.grp || "", 2500, { name: p.title + " (в учёте)", stock: 0 }); items.push(it); }
    for (const k of ["title", "grp", "pack_kg", "active", "own_price", "sort_order"]) if (k in p) it[k] = p[k];
    return { ok: true, item: priceView(it) };
  }
  function settingsSave(p) {
    const st = stores.find((x) => x.id === p.store_id);
    if (!st) return err("validation", "Выберите склад отгрузки");
    if (!/^\d{1,2}:\d{2}$/.test(String(p.cutoff || ""))) return err("validation", "Отсечка - время вида 16:00");
    Object.assign(settings, { cutoff: p.cutoff, discount: Number(p.discount), store_id: st.id, store_name: st.name,
      capacity_kg: p.capacity_kg == null ? null : Number(p.capacity_kg), small_groups: [...(p.small_groups || [])] });
    return { ok: true, settings: { ...settings } };
  }
  function esfList(p) {
    const rows = orders.filter((o) => o.status === "shipped" && o.invoice_date >= p.date_from && o.invoice_date <= p.date_to && (buyer(o.buyer_id) || {}).esf)
      .map((o) => { const v = view(o), b = buyer(o.buyer_id); return { order_id: o.id, no: o.id, date: o.invoice_date, buyer_name: b.name, bin: b.bin || null,
        total: v.shipped_total, invoice_number: o.invoice_number, esf_done: !!o.esf_done, esf_number: o.esf_number || null, esf_by: o.esf_by || null, esf_at: o.esf_at || null }; });
    return { ok: true, rows };
  }
  function esfSave(p) {
    const o = order(p.order_id);
    if (!o) return err("not_found", "Заявка не найдена");
    if (p.done && !String(p.esf_number || "").trim()) return err("validation", "Впишите номер ЭСФ");
    Object.assign(o, { esf_done: !!p.done, esf_number: p.done ? String(p.esf_number).trim() : null, esf_by: p.done ? WHO : null, esf_at: p.done ? now() : null });
    return { ok: true };
  }
  function cashSave(p) {
    if (p.uid) { const same = handovers.find((h) => h.uid === p.uid); if (same) return { ok: true, day: cashDay(same.date) }; }
    const a = Number(p.amount);
    if (!p.date) return err("validation", "Укажите день");
    if (!(a > 0)) return err("validation", "Сумма - больше нуля");
    handovers.push({ id: ++seq, uid: p.uid || null, date: p.date, amount: a, by: WHO, at: now(), note: String(p.note || ""), cancelled_at: null });
    return { ok: true, day: cashDay(p.date) };
  }

  const H = {
    opt_home_get: () => ({ ok: true, today: T, settings: { ...settings, small_groups: [...settings.small_groups] },
      can: { approve: true, esf: true, settings: true, edit: true, kitchen: true, ship: true }, holds_count: orders.filter((o) => o.status === "hold").length }),
    opt_orders_list: (p) => {
      const list = orders.filter((o) => o.plan_date >= p.date_from && o.plan_date <= p.date_to)
        .sort((a, b) => a.plan_date.localeCompare(b.plan_date) || (a.status === "cancelled") - (b.status === "cancelled") || a.id - b.id).map(view);
      const days = new Map();
      for (const o of list) if (o.status !== "cancelled") {
        const d = days.get(o.plan_date) || { date: o.plan_date, count: 0, total: 0, holds: 0 };
        d.count++; d.total = r2(d.total + o.total); if (o.status === "hold") d.holds++; days.set(o.plan_date, d);
      }
      const holds = orders.filter((o) => o.status === "hold").sort((a, b) => String(a.created_at).localeCompare(String(b.created_at))).map(view);
      return { ok: true, date_from: p.date_from, date_to: p.date_to, orders: list, days: [...days.values()], holds };
    },
    opt_order_get: (p) => { const o = order(p.id); return o ? { ok: true, order: view(o) } : err("not_found", "Заявка не найдена"); },
    opt_order_save: orderSave,
    opt_order_status: orderStatus,
    opt_ship: ship,
    opt_unship: unship,
    opt_pay: pay,
    opt_pay_debt: payDebt,
    opt_pay_cancel: (p) => cancelRow(ledger, p, "pay"),
    opt_buyers_list: () => ({ ok: true, buyers: buyers.map(buyerView) }),
    opt_buyer_save: buyerSave,
    opt_prices_list: () => ({ ok: true, discount: settings.discount, items: items.map(priceView),
      groups: [...new Set(items.map((x) => x.grp))].sort((a, b) => a.localeCompare(b, "ru")) }),
    opt_price_save: priceSave,
    opt_settings_save: settingsSave,
    opt_plan_get: (p) => plan(p.date),
    opt_cash_list: (p) => ({ ok: true, days: daysOf(p.date_from, p.date_to).map(cashDay) }),
    opt_cash_save: cashSave,
    opt_cash_cancel: (p) => cancelRow(handovers, p),
    opt_report: report,
    opt_esf_list: esfList,
    opt_esf_save: esfSave,
    stores_list: () => ({ ok: true, stores: stores.map((s) => ({ ...s })) }),
  };
  return async function call(action, payload) {
    const f = H[action];
    if (!f) return null;
    try { return copy(f(payload || {})); } catch (e) { return err("mock", "Заглушка не справилась: " + (e && e.message)); }
  };
}
