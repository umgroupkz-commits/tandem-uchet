// Пробный режим страницы водителя опта (opt.html?mock=1): выдуманные магазины, прайс, заявки и деньги вместо сервера -
// чтобы посмотреть все экраны без базы. Загружается только с ?mock=1 (js/opt/app.js) и никуда ничего не отправляет;
// после перезагрузки страницы всё как в начале. Ответы - в форме договорённости по действию шлюза 'opt' (0083).
// Коды: 1111 - водитель, 2222 - собственник, остальные - «Нет доступа».
// Пробные сбои: магазин «Пробная ошибка» - прайс не грузится; комментарий заявки со словом «ошибка» - отказ сервера;
// комментарий со словом «связь» и оплата на 13 ₸ - сервер записал, а ответ потерялся (повтор с тем же uid безопасен).
import * as U from "./util.js?v=45";

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const clone = (x) => (x === undefined ? undefined : JSON.parse(JSON.stringify(x)));
const err = (error, message) => ({ ok: false, error, message });
const CUTOFF = "16:00", STORE = "Кухня Темиртау";
// Розничные цены выдуманы - это не прайс Енешки.
const ITEMS = [
  ["m01", "Пельмени с говядиной, пачка 0,7 кг", "Пельмени", 0.7, 2600, 14],
  ["m02", "Пельмени с курицей, пачка 0,7 кг", "Пельмени", 0.7, 2200, 0],
  ["m03", "Пельмени домашние, пачка 1 кг", "Пельмени", 1, 3400, 6],
  ["m04", "Вареники с картофелем, пачка 0,7 кг", "Вареники", 0.7, 1500, 20],
  ["m05", "Вареники с творогом, пачка 0,7 кг", "Вареники", 0.7, 1900, 3],
  ["m06", "Манты с говядиной, пачка 1 кг", "Манты", 1, 3800, 8],
  ["m07", "Манты с тыквой, пачка 1 кг", "Манты", 1, 2600, 0],
  ["m08", "Блины с курицей, пачка 0,7 кг", "Блины", 0.7, 2300, 11],
  ["m09", "Блины с творогом, пачка 0,7 кг", "Блины", 0.7, 2100, 5],
  ["m10", "Котлеты домашние, пачка 0,6 кг", "Котлеты", 0.6, 2700, 9],
  ["m11", "Голубцы, пачка 1 кг", "Фаршированное", 1, 3100, 4],
  ["m12", "Перец фаршированный, пачка 1 кг", "Фаршированное", 1, 3300, 0],
  ["m13", "Сырники, пачка 0,4 кг", "Сырники", 0.4, 1600, 12],
  ["m14", "Тефтели, пачка 0,6 кг", "Тефтели и фрикадельки", 0.6, 2500, 7],
  ["m15", "Хинкали, пачка 0,7 кг", "Хинкали, чебуреки, равиоли", 0.7, 2900, 2],
  ["m16", "Курник, пачка 0,6 кг", "Выпечка", 0.6, 2400, 0],
  ["m17", "Самса с говядиной, пачка 0,6 кг", "Выпечка", 0.6, 2800, 6],
].map(([item_code, title, grp, pack_kg, retail, stock], k) => ({ item_code, title, name: title.split(",")[0], grp, pack_kg, retail, stock, sort_order: k + 1 }));

// opts.now() - часы (миллисекунды) для проверок; opts.delay - задержка ответа, мс (по умолчанию 350: видно «Загружаю…»).
export function createMock(opts = {}) {
  const delay = opts.delay ?? 350;
  const ms = () => (opts.now ? opts.now() : Date.now());
  const today = () => U.kzToday(ms());
  const nowHm = () => U.kzTime(ms());
  const at = (d, h, m = 0) => new Date(Date.UTC(+d.slice(0, 4), +d.slice(5, 7) - 1, +d.slice(8, 10), h - 5, m)).toISOString();
  const T = today(), wd = U.isoWeekday(T), wdNext = (wd % 7) + 1, D = (n) => U.addDays(T, n);
  const lost = new Set();   // uid, у которых пробный «обрыв связи» уже был
  let seq = 100, pseq = 3, bseq = 7;

  const buyers = [
    { id: "b1", name: "Магазин «Береке»", address: "ул. Пробная, 1", contact: "Айгуль", phone: "77000000001", days: [wd, ((wd + 2) % 7) + 1], debt_limit: 100000, debt_age_days: 1 },
    { id: "b2", name: "Магазин «Достык»", address: "ул. Пробная, 2", contact: "Ерлан", phone: "77000000002", days: [wd], debt_limit: 50000, old_debt: 48000, debt_age_days: 9 },
    { id: "b3", name: "Минимаркет «Нур»", address: "мкр. Пробный, 3", contact: "", phone: "77000000003", days: [wdNext], debt_limit: 30000, debt_age_days: 2 },
    { id: "b4", name: "Магазин «Арай»", address: "пр. Пробный, 4", contact: "Сауле", phone: "", days: [wd], debt_limit: 80000, debt_age_days: 1 },
    { id: "b5", name: "Магазин «Самал»", address: "ул. Пробная, 5", contact: "Марина", phone: "77000000005", days: [3, 6], debt_limit: 60000, debt: 0, debt_age_days: null, promo_discount: 30, promo_until: D(3) },
    { id: "b6", name: "ТД «Пробный»", address: "", contact: "", phone: "", days: [], debt_limit: null, debt: 0, debt_age_days: null },
    { id: "b7", name: "Магазин «Пробная ошибка»", address: "Прайс этого магазина не грузится", contact: "", phone: "", days: [wd], debt_limit: 30000, debt: 0, debt_age_days: null },
  ].map((b) => ({ bin: "", esf: false, discount: null, promo_discount: 0, promo_until: null, note: "", active: true, last_order_date: null,
    counteragent_id: null, realization_client_id: null, ...b }));
  const buyer = (id) => buyers.find((b) => b.id === id);
  const buyerJson = (b) => ({ ...clone(b), today: Array.isArray(b.days) && b.days.includes(U.isoWeekday(today())) });

  const discountOf = (b, date) => (b.promo_discount && b.promo_until && date <= b.promo_until ? b.promo_discount : b.discount ?? 25);
  const priceOf = (b, it, date) => Math.round((it.retail * (1 - discountOf(b, date) / 100)) / 10) * 10;

  const orders = [];
  // lines: [код, заказано, принято (null - всё), отгружено (null - не отгружали)]
  function mk(b, want, plan, status, lines, extra = {}) {
    const o = { id: ++seq, no: seq, uid: "mock-" + seq, buyer_id: b.id, want_date: want, plan_date: plan, moved: want !== plan, status,
      status_note: "", status_by: "", status_at: null, hold_reason: "", approved_by: null, pay_status: null, paid: 0,
      invoice_id: null, invoice_number: null, invoice_date: null, store_name: STORE, created_by: "водитель", created_at: at(U.addDays(want, -1), 15, 10),
      cancel_reason: "", esf: false, esf_done: false, esf_number: null, on_time: null, note: "", ...extra };
    o.lines = lines.map(([code, qty, acc = null, sh = null]) => { const it = ITEMS.find((x) => x.item_code === code); return { item_code: code, title: it.title, grp: it.grp, pack_kg: it.pack_kg, qty, accepted_qty: acc, shipped_qty: sh, price: priceOf(b, it, want), sum: 0 }; });
    fill(o, b);
    orders.push(o);
    return o;
  }
  // Суммы, названия статусов и поля магазина - как их пересчитывал бы сервер.
  function fill(o, b) {
    let total = 0, acc = 0, sh = 0;
    for (const l of o.lines) {
      l.sum = U.lineSum(l.qty, l.price); total += l.sum;
      acc += U.lineSum(l.accepted_qty ?? l.qty, l.price);
      sh += U.lineSum(l.shipped_qty ?? 0, l.price);
    }
    o.total = Math.round(total * 100) / 100;
    o.accepted_total = ["accepted", "partial", "shipped"].includes(o.status) ? Math.round(acc * 100) / 100 : null;
    o.shipped_total = o.status === "shipped" ? Math.round(sh * 100) / 100 : null;
    o.status_name = U.STATUS_NAMES[o.status];
    o.pay_status_name = o.pay_status ? U.PAY_NAMES[o.pay_status] : null;
    Object.assign(o, { buyer_name: b.name, buyer_phone: b.phone, buyer_address: b.address });
    if (o.status === "shipped" && !o.invoice_number) Object.assign(o, { invoice_id: "inv-" + o.id, invoice_number: "ОП-" + String(o.id).padStart(6, "0"), invoice_date: o.plan_date, on_time: o.plan_date <= o.want_date });
  }
  const [b1, b2, b3, b4, b5, b6] = buyers;
  mk(b1, T, T, "accepted", [["m01", 10], ["m08", 6]], { status_by: "Заведующая", status_at: at(D(-1), 17, 0) });
  mk(b4, T, T, "partial", [["m06", 8, 5], ["m13", 10]], { status_note: "Мантов с говядиной только 5 пачек - остальное в пятницу", status_by: "Заведующая", status_at: at(D(-1), 17, 5) });
  mk(b1, D(-1), D(-1), "shipped", [["m04", 12, null, 12], ["m09", 6, null, 6]]);
  mk(b3, D(-2), D(-2), "shipped", [["m03", 6, null, 6], ["m10", 8, null, 8]], { pay_status: "debt" });
  mk(b4, D(-1), D(-1), "shipped", [["m14", 8, null, 8], ["m05", 4, null, 4]], { pay_status: "part", paid: 10000 });
  mk(b2, D(1), D(1), "hold", [["m01", 6], ["m06", 4]]);
  mk(b5, D(1), D(2), "accepted", [["m11", 5], ["m15", 4]], { status_note: "Перенесли: на завтра кухня не успевает", status_by: "Заведующая", status_at: at(T, 9, 30), note: "Привезти до обеда" });
  mk(b6, D(1), D(1), "new", [["m17", 6], ["m13", 4]], { created_by: "собственник" });
  mk(b1, D(1), D(1), "cancelled", [["m02", 10]], { cancel_reason: "Магазин закрыт на учёт" });
  mk(b3, D(-3), D(-3), "shipped", [["m08", 10, null, 10]], { pay_status: "paid", paid: 17300 });
  for (const o of orders) { fill(o, buyer(o.buyer_id)); if (o.pay_status === "paid") o.paid = o.shipped_total; }
  // Долг магазина - неоплаченные отгрузки плюс старый долг (у «Достыка» - чтобы новая заявка ушла на решение).
  for (const b of buyers) {
    b.debt = Math.round(orders.filter((o) => o.buyer_id === b.id && o.status === "shipped").reduce((s, o) => s + o.shipped_total - o.paid, b.old_debt || 0) * 100) / 100;
    delete b.old_debt;
    if (!b.debt) b.debt_age_days = null;
  }
  for (const o of orders.filter((x) => x.status === "hold")) { const b = buyer(o.buyer_id); o.hold_reason = `долг ${U.grouped(b.debt)} + заявка ${U.grouped(o.total)} больше лимита ${U.grouped(b.debt_limit)}`; }

  const cash = { date: T, collected: { cash: 10000, kaspi: 18000, transfer: 0 }, handed: 5000, to_hand: 5000,
    payments: [
      { id: "p1", at: at(T, 10, 40), buyer_name: b4.name, order_no: 105, amount: 10000, method: "cash", by: "водитель", cancelled_at: null, cancel_reason: null },
      { id: "p2", at: at(T, 11, 15), buyer_name: b3.name, order_no: null, amount: 18000, method: "kaspi", by: "водитель", cancelled_at: null, cancel_reason: null },
      { id: "p3", at: at(T, 11, 20), buyer_name: b3.name, order_no: null, amount: 5000, method: "cash", by: "водитель", cancelled_at: at(T, 12, 0), cancel_reason: "Записали дважды" },
    ],
    handovers: [{ id: "h1", amount: 5000, by: "Администратор", at: at(T, 13, 0), note: "", cancelled_at: null }] };
  const payUids = new Map();   // uid оплаты -> {order_id, buyer_id}

  function home(who) {
    const t = today();
    const list = orders.filter((o) => o.plan_date >= U.addDays(t, -7) || U.canPay(o))
      .sort((a, b) => (a.plan_date < b.plan_date ? 1 : a.plan_date > b.plan_date ? -1 : b.id - a.id));
    return { ok: true, who, today: t, now: nowHm(), cutoff: CUTOFF, tomorrow_open: U.tomorrowOpen(nowHm(), CUTOFF),
      default_date: U.defaultDate(t, nowHm(), CUTOFF), store_name: STORE,
      buyers: buyers.filter((b) => b.active).map(buyerJson), orders: clone(list), cash: clone(cash),
      holds: who === "собственник" ? clone(orders.filter((o) => o.status === "hold")) : [] };
  }
  function prices(d) {
    const b = buyer(d.buyer_id);
    if (!b) return err("not_found", "Магазин не найден");
    if (b.id === "b7") return err("validation", "Прайс этого магазина не загрузился (пробная ошибка). «Повторить» даст ту же ошибку - так и задумано");
    const date = d.date || today();
    return { ok: true, items: ITEMS.map((it) => ({ item_code: it.item_code, title: it.title, name: it.name, grp: it.grp, pack_kg: it.pack_kg, retail: it.retail,
      own_price: null, price: priceOf(b, it, date), active: true, has_chart: true, stock: it.stock, sort_order: it.sort_order })) };
  }
  function orderSave(d, who) {
    if (d.uid && !d.id) { const ex = orders.find((o) => o.uid === d.uid); if (ex) return { ok: true, order: clone(ex) }; }
    const b = buyer(d.buyer_id);
    if (!b) return err("validation", "Выберите магазин");
    const de = U.dateError(d.want_date, today(), nowHm(), CUTOFF);
    if (de) return err("validation", de);
    if (/ошибка/i.test(d.note || "")) return err("validation", "Пробная ошибка сервера: заявка не сохранена. Уберите слово «ошибка» из комментария");
    const lines = [];
    for (const l of d.lines || []) {
      const it = ITEMS.find((x) => x.item_code === String(l.item_code)), q = Number(l.qty);
      if (!it) return err("validation", "Позиции " + l.item_code + " нет в оптовом прайсе");
      if (!Number.isInteger(q) || q <= 0) return err("validation", "Количество - целым числом пачек");
      if (d.want_date === today() && q > it.stock) return err("validation", `Сегодня - только из того, что есть на складе: «${it.title}» - ${it.stock} пач.`);
      lines.push({ item_code: it.item_code, title: it.title, grp: it.grp, pack_kg: it.pack_kg, qty: q, accepted_qty: null, shipped_qty: null, price: priceOf(b, it, d.want_date), sum: 0 });
    }
    if (!lines.length) return err("validation", "Добавьте хотя бы одну позицию");
    let o;
    if (d.id) {
      o = orders.find((x) => x.id === Number(d.id));
      if (!o) return err("not_found", "Заявка не найдена");
      if (!U.canEdit(o)) return err("validation", "Заявку уже взяли в работу - правку делает заведующая");
    } else {
      o = { id: ++seq, no: seq, uid: d.uid || "mock-" + seq, created_by: who, created_at: new Date(ms()).toISOString(), status_by: "", status_at: null, status_note: "",
        approved_by: null, pay_status: null, paid: 0, invoice_id: null, invoice_number: null, invoice_date: null, store_name: STORE, cancel_reason: "",
        esf: b.esf, esf_done: false, esf_number: null, on_time: null };
      orders.push(o);
    }
    Object.assign(o, { buyer_id: b.id, want_date: d.want_date, plan_date: d.want_date, moved: false, note: String(d.note || ""), lines });
    fill(o, b);
    if (U.overLimit(b.debt, o.total, b.debt_limit)) { o.status = "hold"; o.hold_reason = `долг ${U.grouped(b.debt)} + заявка ${U.grouped(o.total)} больше лимита ${U.grouped(b.debt_limit)}`; }
    else { o.status = "new"; o.hold_reason = ""; }
    fill(o, b);
    b.last_order_date = d.want_date;
    if (/связь/i.test(d.note || "") && !lost.has(d.uid)) { lost.add(d.uid); throw new Error("Нет связи с сервером"); }
    return { ok: true, order: clone(o) };
  }
  function orderCancel(d) {
    const o = orders.find((x) => x.id === Number(d.id));
    if (!o) return err("not_found", "Заявка не найдена");
    if (!U.canCancel(o)) return err("validation", "Заявку уже взяли в работу - отменить её может заведующая");
    if (!String(d.reason || "").trim()) return err("validation", "Напишите причину отмены");
    Object.assign(o, { status: "cancelled", cancel_reason: String(d.reason).trim() });
    fill(o, buyer(o.buyer_id));
    return { ok: true, order: clone(o) };
  }
  function pay(d, who) {
    if (d.uid && payUids.has(d.uid)) { const p = payUids.get(d.uid), o = orders.find((x) => x.id === p.order_id); return { ok: true, order: clone(o), debt: buyer(p.buyer_id).debt }; }
    const b = buyer(d.buyer_id);
    if (!b) return err("validation", "Магазин не найден");
    const a = U.amountOf(d.amount);
    if (Number.isNaN(a)) return err("validation", "Сумма оплаты - число больше нуля");
    if (!["cash", "kaspi", "transfer"].includes(d.method)) return err("validation", "Способ оплаты: наличные, Kaspi или перевод");
    const o = d.order_id ? orders.find((x) => x.id === Number(d.order_id)) : null;
    if (d.order_id && !o) return err("not_found", "Заявка не найдена");
    if (o && o.status !== "shipped") return err("validation", "Оплату записывают по отгруженной заявке");
    if (o) { o.paid = Math.round((Number(o.paid) + a) * 100) / 100; o.pay_status = o.paid >= o.shipped_total ? "paid" : "part"; fill(o, b); }
    b.debt = Math.max(0, Math.round((b.debt - a) * 100) / 100);
    if (!b.debt) b.debt_age_days = null;
    cash.collected[d.method] = Math.round((cash.collected[d.method] + a) * 100) / 100;
    cash.to_hand = Math.round((cash.collected.cash - cash.handed) * 100) / 100;
    cash.payments.push({ id: "p" + ++pseq, at: new Date(ms()).toISOString(), buyer_name: b.name, order_no: o ? o.no : null, amount: a, method: d.method, by: who, cancelled_at: null, cancel_reason: null });
    if (d.uid) payUids.set(d.uid, { order_id: o ? o.id : null, buyer_id: b.id });
    if (a === 13 && !lost.has(d.uid)) { lost.add(d.uid); throw new Error("Нет связи с сервером"); }
    return { ok: true, order: clone(o || undefined), debt: b.debt };
  }
  function debt(d) {
    const o = orders.find((x) => x.id === Number(d.order_id));
    if (!o) return err("not_found", "Заявка не найдена");
    if (o.status !== "shipped" || o.pay_status) return err("validation", "«В долг» - только у отгруженной заявки без оплаты");
    o.pay_status = "debt"; fill(o, buyer(o.buyer_id));
    return { ok: true, order: clone(o) };
  }
  const added = new Map();   // uid -> id нового магазина
  function buyerAdd(d) {
    if (d.uid && added.has(d.uid)) return { ok: true, buyer: buyerJson(buyer(added.get(d.uid))) };
    const e = U.buyerFormError(d);
    if (e) return err("validation", e);
    if (buyers.some((b) => b.name.toLowerCase() === String(d.name).trim().toLowerCase())) return err("validation", "Магазин с таким названием уже есть");
    const b = { id: "b" + ++bseq, name: String(d.name).trim(), address: String(d.address || "").trim(), contact: String(d.contact || "").trim(), phone: String(d.phone || "").trim(),
      bin: "", days: (d.days || []).map(Number).filter((x) => x >= 1 && x <= 7), debt_limit: null, debt: 0, debt_age_days: null, esf: false, discount: null,
      promo_discount: 0, promo_until: null, note: "", active: true, last_order_date: null, counteragent_id: null, realization_client_id: null };
    buyers.push(b);
    if (d.uid) added.set(d.uid, b.id);
    return { ok: true, buyer: buyerJson(b) };
  }
  function approve(d, who) {
    const o = orders.find((x) => x.id === Number(d.id));
    if (!o) return err("not_found", "Заявка не найдена");
    if (o.status !== "hold") return err("validation", "Заявка уже не ждёт решения");
    if (d.ok) Object.assign(o, { status: "new", approved_by: who, status_note: d.note ? String(d.note) : "" });
    else Object.assign(o, { status: "cancelled", cancel_reason: String(d.note || "").trim() || "Отказано собственником" });
    fill(o, buyer(o.buyer_id));
    return { ok: true, order: clone(o) };
  }

  async function handle(op, data, pin) {
    if (delay) await sleep(delay);
    const who = pin === "2222" ? "собственник" : pin === "1111" ? "водитель" : null;
    if (!who) return { ok: false, error: "Нет доступа" };
    const d = data || {};
    switch (op) {
      case "home": return home(who);
      case "prices": return prices(d);
      case "order_save": return orderSave(d, who);
      case "order_cancel": return orderCancel(d);
      case "pay": return pay(d, who);
      case "debt": return debt(d);
      case "buyer_add": return buyerAdd(d);
      case "approve": return who === "собственник" ? approve(d, who) : err("forbidden", "Решение по заявке сверх лимита принимает собственник");
      default: return err("validation", "Неизвестное действие: " + op);
    }
  }
  return { handle };
}
