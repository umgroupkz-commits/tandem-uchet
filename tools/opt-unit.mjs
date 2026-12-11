// Проверка страницы водителя опта (opt.html, 0083) без браузера и сети: чистые функции js/opt/util.js (даты и отсечка,
// деньги, количества, статусы, маршрут дня, заявки по дням, прайс и корзина, деньги водителя) и пробный сервер
// js/opt/mock.js (?mock=1): его ответы - в форме договорённости по действию 'opt', с теми же правилами.
// Запуск: node tools/opt-unit.mjs
import * as U from "../js/opt/util.js";
import { createMock } from "../js/opt/mock.js";
let pass = 0, fail = 0;
const ok = (t, c, x) => { c ? pass++ : fail++; console.log((c ? "ok   " : "FAIL ") + t + (c || x === undefined ? "" : " - " + JSON.stringify(x))); };
const NB = " ";
const T = "2026-12-11";   // пятница

// ---------------------------------------------------------------- даты и отсечка
ok("сегодня по Казахстану: 23:59 ещё 11-е, 00:00 уже 12-е", U.kzToday(Date.UTC(2026, 11, 11, 18, 59)) === T && U.kzToday(Date.UTC(2026, 11, 11, 19, 0)) === "2026-12-12");
ok("время по Казахстану", U.kzTime(Date.UTC(2026, 11, 11, 10, 5)) === "15:05");
ok("время записи из ISO: Z и +05:00 дают одно и то же", U.kzHm("2026-12-11T10:05:00Z") === "15:05" && U.kzHm("2026-12-11T15:05:00+05:00") === "15:05" && U.kzHm("") === "" && U.kzHm("мусор") === "");
ok("день недели как у сервера: пт 5, вс 7, пн 1", U.isoWeekday(T) === 5 && U.isoWeekday("2026-12-13") === 7 && U.isoWeekday("2026-12-14") === 1);
ok("заголовок дня: сегодня, завтра, вчера, дальше - с днём недели",
  U.dayHead(T, T) === "Сегодня, 11 декабря" && U.dayHead("2026-12-12", T) === "Завтра, 12 декабря" && U.dayHead("2026-12-10", T) === "Вчера, 10 декабря"
  && U.dayHead("2026-12-14", T) === "14 декабря, понедельник" && U.dayHead("", T) === "Без даты", [U.dayHead("2026-12-14", T)]);
ok("шапка: «Пятница, 11 декабря»", U.longDate(T) === "Пятница, 11 декабря", U.longDate(T));
ok("сдвиг дня через год", U.addDays("2026-12-31", 1) === "2027-01-01" && U.addDays("2027-01-01", -1) === "2026-12-31");
ok("время в минуты и обратно", U.minutesOf("16:00") === 960 && U.minutesOf("9:05") === 545 && U.minutesOf("16:00:00") === 960 && U.minutesOf("24:00") === null && U.minutesOf("") === null && U.hmOf(545) === "09:05");
const t0 = Date.UTC(2026, 11, 11, 10, 50);
ok("часы сервера идут: 15:50 + 12 минут = 16:02; за полночь не уходят", U.serverNow("15:50", t0, t0 + 12 * 60000) === "16:02" && U.serverNow("23:58", t0, t0 + 10 * 60000) === "23:59" && U.serverNow("", t0) === null);
ok("отсечка 16:00: 15:59 можно, 16:00 и позже нельзя, непонятное время - решит сервер",
  U.tomorrowOpen("15:59", "16:00") && !U.tomorrowOpen("16:00", "16:00") && !U.tomorrowOpen("18:30", "16:00") && U.tomorrowOpen(null, "16:00") && U.tomorrowOpen("15:00", ""));
ok("день по умолчанию: до отсечки завтра, после - послезавтра", U.defaultDate(T, "15:00", "16:00") === "2026-12-12" && U.defaultDate(T, "16:30", "16:00") === "2026-12-13");
ok("ближайший день доставки: в субботу для пн/чт - понедельник; свой день - он же; без дней - тот же",
  U.nextDeliveryDate([1, 4], "2026-12-12") === "2026-12-14" && U.nextDeliveryDate([6], "2026-12-12") === "2026-12-12" && U.nextDeliveryDate([], "2026-12-12") === "2026-12-12" && U.nextDeliveryDate(undefined, "2026-12-12") === "2026-12-12");
ok("день заявки: сегодня можно, завтра до отсечки можно", U.dateError(T, T, "17:00", "16:00") === null && U.dateError("2026-12-12", T, "15:00", "16:00") === null);
ok("день заявки: завтра после отсечки - нельзя, текст с отсечкой", /до 16:00/.test(U.dateError("2026-12-12", T, "16:05", "16:00") || ""), U.dateError("2026-12-12", T, "16:05", "16:00"));
ok("день заявки: прошлый день и дальше 30 дней - нельзя, +30 можно",
  /прошёл/.test(U.dateError("2026-12-10", T, "10:00", "16:00") || "") && /30 дней/.test(U.dateError(U.addDays(T, 31), T, "10:00", "16:00") || "") && U.dateError(U.addDays(T, 30), T, "10:00", "16:00") === null);
ok("день заявки: пусто и мусор", U.dateError("", T, "10:00", "16:00") === "Выберите день" && U.dateError("12.12.2026", T, "10:00", "16:00") === "Выберите день");
ok("подсказки под днём", U.dateHint(T, T, "16:00") === "Сегодня - только из того, что есть на складе" && U.dateHint("2026-12-12", T, "16:00") === "Заявки на завтра - до 16:00" && U.dateHint("2026-12-14", T, "16:00") === "");

// ---------------------------------------------------------------- числа и деньги
ok("число из поля: пробелы, запятая, мусор", U.num("1 000") === 1000 && U.num("1" + NB + "000,5") === 1000.5 && Number.isNaN(U.num("abc")) && Number.isNaN(U.num("")) && Number.isNaN(U.num("1,5,5")) && U.num(" 12 ") === 12);
ok("пачки - только целые от нуля, пусто = 0", U.qtyInt("10") === 10 && U.qtyInt("") === 0 && U.qtyInt(" 3 ") === 3 && Number.isNaN(U.qtyInt("1,5")) && Number.isNaN(U.qtyInt("-1")) && Number.isNaN(U.qtyInt("2abc")));
ok("сумма оплаты: больше нуля и не больше копеек", U.amountOf("25 000") === 25000 && U.amountOf("10,50") === 10.5 && U.amountOf("1.15") === 1.15 && Number.isNaN(U.amountOf("0")) && Number.isNaN(U.amountOf("-5")) && Number.isNaN(U.amountOf("10,505")) && Number.isNaN(U.amountOf("")));
ok("тысячи через неразрывный пробел, копейки - только если есть",
  U.grouped(1234567) === "1" + NB + "234" + NB + "567" && U.grouped(0) === "0" && U.grouped(-25000) === "-25" + NB + "000" && U.grouped(1234.5) === "1" + NB + "234,50" && U.grouped(999.999) === "1" + NB + "000", [U.grouped(1234.5)]);
ok("деньги со знаком тенге", U.money(25000) === "25" + NB + "000" + NB + "₸" && U.money(0) === "0" + NB + "₸" && U.money(null) === "" && U.money("") === "");
ok("пачка/пачки/пачек", [1, 2, 5, 11, 21, 22, 0, 111].map((n) => U.count(n, U.PACK_FORMS)).join("|") === "1 пачка|2 пачки|5 пачек|11 пачек|21 пачка|22 пачки|0 пачек|111 пачек", [1, 2, 5, 11, 21, 22, 0, 111].map((n) => U.count(n, U.PACK_FORMS)));
ok("заявка/заявки, день/дня", U.count(3, U.ORDER_FORMS) === "3 заявки" && U.count(9, U.DAY_FORMS) === "9 дней" && U.count(1, U.DAY_FORMS) === "1 день");
ok("вес пачки", U.packLabel(0.7) === "пачка 0,7 кг" && U.packLabel(1) === "пачка 1 кг" && U.packLabel(null) === "пачка");
ok("сумма строки до копеек", U.lineSum(3, 1950) === 5850 && U.lineSum(0.355, 1601) === 568.36);

// ---------------------------------------------------------------- ответы сервера
ok("неверный код: «Нет доступа» и «Неверный код», остальное - нет",
  U.noAccess({ ok: false, error: "Нет доступа" }) && U.noAccess({ ok: false, error: "Неверный код" }) && !U.noAccess({ ok: false, error: "validation" }) && !U.noAccess(null) && !U.noAccess({ ok: true, error: "Нет доступа" }));
ok("текст отказа: message, иначе человеческий error, код - общий текст",
  U.errText({ message: "Сначала погасите долг" }) === "Сначала погасите долг" && U.errText({ error: "validation" }) === "Не получилось - повторите"
  && U.errText({ error: "Слишком много неверных кодов. Подождите 5 минут", code: "throttled" }) === "Слишком много неверных кодов. Подождите 5 минут" && U.errText(null) === "Не получилось - повторите");

// ---------------------------------------------------------------- телефон
ok("телефон: 8…, без кода, +7 (…) - к 7XXXXXXXXXX", U.phoneDigits("8 701 123 45 67") === "77011234567" && U.phoneDigits("701 123 45 67") === "77011234567" && U.phoneDigits("+7 (701) 123-45-67") === "77011234567");
ok("телефон: короткий не годится, для глаз и для звонка",
  !U.phoneOk("12345") && U.phoneOk("87011234567") && U.phoneView("77011234567") === "+7 701 123 45 67" && U.telHref("87011234567") === "tel:+77011234567" && U.telHref("123") === "" && U.phoneView("123") === "123");

// ---------------------------------------------------------------- статусы
ok("статус: подпись своя, а если пришла с сервера - серверная; цвет",
  U.statusInfo({ status: "hold" }).text === "ждёт решения по долгу" && U.statusInfo({ status: "hold" }).kind === "warn" && U.statusInfo({ status: "new", status_name: "новая (офис)" }).text === "новая (офис)" && U.statusInfo({ status: "cancelled" }).kind === "bad");
ok("оплата: значок только у отгруженной",
  U.payInfo({ status: "accepted" }) === null && U.payInfo({ status: "shipped", pay_status: null }).text === "не оплачено" && U.payInfo({ status: "shipped", pay_status: "part" }).kind === "warn"
  && U.payInfo({ status: "shipped", pay_status: "paid" }).kind === "ok" && U.payInfo({ status: "shipped", pay_status: "debt" }).text === "в долг");
const sh = (pay_status, extra = {}) => ({ status: "shipped", pay_status, total: 30000, accepted_total: 30000, shipped_total: 28000, paid: 0, ...extra });
ok("«Оплачено»: у отгруженной, пока не оплачена целиком (и у «в долг»)", U.canPay(sh(null)) && U.canPay(sh("debt")) && U.canPay(sh("part")) && !U.canPay(sh("paid")) && !U.canPay({ status: "accepted" }));
ok("«В долг»: только у отгруженной без оплаты", U.canDebt(sh(null)) && !U.canDebt(sh("part")) && !U.canDebt(sh("debt")) && !U.canDebt({ status: "new" }));
ok("править и отменять: только «ждёт решения» и «новая»", U.canEdit({ status: "hold" }) && U.canEdit({ status: "new" }) && !U.canEdit({ status: "accepted" }) && !U.canCancel({ status: "shipped" }) && !U.canEdit(null));
ok("сумма для глаз: отгружено, иначе принято, иначе заказано",
  U.orderSum(sh(null)) === 28000 && U.orderSum({ total: 30000, accepted_total: 25000, shipped_total: null }) === 25000 && U.orderSum({ total: 30000 }) === 30000 && U.orderSum(null) === 0);
ok("к оплате: отгружено минус оплачено, не меньше нуля", U.payDefault(sh("part", { paid: 10000 })) === 18000 && U.payDefault(sh("part", { paid: 30000 })) === 0 && U.payDefault(null) === 0);
ok("перенос", U.movedText({ moved: true, plan_date: "2026-12-15" }) === "перенос на 15.12" && U.movedText({ moved: false, plan_date: "2026-12-15" }) === "");
ok("количество строки: заказано, а если приняли или отгрузили другое - стрелкой",
  U.lineQty({ qty: 10 }) === "10" && U.lineQty({ qty: 10, accepted_qty: 8 }) === "10 → 8" && U.lineQty({ qty: 10, accepted_qty: 8, shipped_qty: 7 }) === "10 → 7" && U.lineQty({ qty: 10, accepted_qty: 10 }) === "10");
const four = { lines: [{ title: "Пельмени", qty: 10 }, { title: "Манты", qty: 5 }, { title: "Блины", qty: 3 }, { title: "Сырники", qty: 2 }] };
ok("коротко о составе", U.orderSummary(four) === "Пельмени ×10, Манты ×5, Блины ×3 и ещё 1", U.orderSummary(four));
ok("сохранённая заявка отличается от отправленной",
  !U.linesDiffer([{ item_code: "m1", qty: 2 }], { lines: [{ item_code: "m1", qty: 2 }] }) && !U.linesDiffer([{ item_code: 101, qty: 2 }], { lines: [{ item_code: "101", qty: 2 }] })
  && U.linesDiffer([{ item_code: "m1", qty: 3 }], { lines: [{ item_code: "m1", qty: 2 }] }) && U.linesDiffer([{ item_code: "m1", qty: 2 }], { lines: [{ item_code: "m1", qty: 2 }, { item_code: "m2", qty: 1 }] }));

// ---------------------------------------------------------------- заявки по дням и маршрут
const O = (no, buyer_id, plan_date, status, total, extra = {}) => ({ id: no, no, buyer_id, plan_date, want_date: plan_date, status, total, accepted_total: null, shipped_total: null, pay_status: null, paid: 0, ...extra });
const orders = [O(1, "a", "2026-12-09", "shipped", 10000, { shipped_total: 9000 }), O(2, "a", "2026-12-10", "accepted", 5000), O(4, "b", T, "new", 7000), O(3, "b", T, "cancelled", 9999),
  O(5, "c", "2026-12-12", "hold", 3000), O(6, "a", "2026-12-14", "new", 2000), O(7, "a", T, "accepted", 4000), O(8, "a", "2026-12-08", "shipped", 6000, { shipped_total: 6000, pay_status: "paid", paid: 6000 })];
const days = U.groupByDay(orders, T);
ok("дни: сегодня и дальше по порядку, потом прошлые от вчера назад", days.map((d) => d.date).join() === [T, "2026-12-12", "2026-12-14", "2026-12-10", "2026-12-09", "2026-12-08"].join(), days.map((d) => d.date));
ok("внутри дня: по номеру, отменённая - в конце", days[0].orders.map((o) => o.no).join() === "4,7,3", days[0].orders.map((o) => o.no));
ok("сумма дня: без отменённых, по отгруженному", days[0].total === 11000 && days[4].total === 9000, [days[0].total, days[4].total]);
ok("заявки в карточке магазина: ближайшие и просроченные недоставленные, отгруженные без оплаты; оплаченные и чужие - нет",
  U.buyerOrders(orders, "a").map((o) => o.no).join() === "1,2,7,6", U.buyerOrders(orders, "a").map((o) => o.no));
const buyers = [{ id: "a", name: "Магазин «Арай»", today: true }, { id: "b", name: "Береке", days: [1] }, { id: "c", name: "Вита", days: [5] }, { id: "d", name: "Достык", days: [2], today: false }, { id: "e", name: "Ақ жол", days: [] }];
const r = U.routeSplit(buyers, T, orders);
ok("маршрут: день доставки (флаг сервера или дни), заявка на сегодня тоже ведёт в маршрут", r.today.map((b) => b.id).sort().join() === "a,b,c" && r.extra.has("b") && !r.extra.has("a"), { today: r.today.map((b) => b.id), extra: [...r.extra] });
ok("маршрут: сверху - кому сегодня везём заявку (по алфавиту), дальше остальные дня доставки", r.today.map((b) => b.id).join() === "b,a,c", r.today.map((b) => b.id));
ok("остальные магазины - по алфавиту", r.rest.map((b) => b.id).join() === "e,d", r.rest.map((b) => b.id));
ok("дни словами", U.daysText([4, 1]) === "Пн, Чт" && U.daysText([]) === "" && U.daysText(null) === "");
ok("сверх лимита: долг + заявка больше лимита; ровно лимит - нет; без лимита - никогда",
  U.overLimit(30000, 25000, 50000) && !U.overLimit(30000, 20000, 50000) && !U.overLimit(900000, 1, null) && !U.overLimit(900000, 1, undefined));
ok("цвет долга", U.debtKind(0, 50000) === "ok" && U.debtKind(100, null) === "warn" && U.debtKind(60000, 50000) === "bad" && U.debtKind(50000, 50000) === "warn");
const shops = [{ id: 1, name: "Магазин «Береке»", address: "ул. Ленина, 5", phone: "77011234567" }, { id: 2, name: "ТД Шик", address: "Рынок", contact: "Алёна" }];
ok("поиск магазина: по названию без кавычек, адресу, контакту (ё = е), цифрам телефона",
  U.searchBuyers(shops, "береке").length === 1 && U.searchBuyers(shops, "ленина").length === 1 && U.searchBuyers(shops, "алена")[0].id === 2 && U.searchBuyers(shops, "123 45")[0]?.id === undefined
  && U.searchBuyers(shops, "1234")[0].id === 1 && U.searchBuyers(shops, " ").length === 2);
ok("новый магазин: название обязательно, телефон - целиком",
  /название/.test(U.buyerFormError({ name: " " })) && /телефон/i.test(U.buyerFormError({ name: "Береке", phone: "12345" })) && U.buyerFormError({ name: "Береке", phone: "" }) === null && U.buyerFormError({ name: "Береке", phone: "8 701 123 45 67" }) === null);

// ---------------------------------------------------------------- прайс и корзина
const items = [{ item_code: "m01", title: "Пельмени с говядиной, пачка 0,7 кг", grp: "Пельмени", price: 1950 }, { item_code: "m02", title: "Пельмени с курицей", grp: "Пельмени", price: 1650 },
  { item_code: "m09", title: "Блины с творогом", grp: "Блины", price: 1580 }, { item_code: "m10", title: "Котлеты домашние", name: "Котлета дом.", grp: "Котлеты", price: 2030 }];
ok("поиск по прайсу: слова в любом порядке, ё = е, группа, название в учёте",
  U.filterItems(items, "говяд пельм").length === 1 && U.filterItems(items, "", "Пельмени").length === 2 && U.filterItems(items, "творог").length === 1 && U.filterItems(items, "котлета").length === 1 && U.filterItems(items, "блины", "Пельмени").length === 0);
ok("группы - в порядке прайса, без повторов", U.groupsOf(items).join() === "Пельмени,Блины,Котлеты");
const cart = new Map([["m01", 2], ["m02", 0], ["zz", 5]]);
ok("итог корзины - по прайсу; нулевые и чужие позиции не считаются", U.cartTotal(cart, items) === 3900, U.cartTotal(cart, items));
ok("строки корзины и пачки", JSON.stringify(U.cartLines(cart)) === JSON.stringify([{ item_code: "m01", qty: 2 }, { item_code: "zz", qty: 5 }]) && U.cartCount(cart) === 7);
ok("позиции, которых нет в прайсе", U.cartMissing(cart, items).map((l) => l.item_code).join() === "zz");
ok("форма заявки: магазин, день, хоть одна позиция",
  U.formError({ buyer_id: "", date: T, cart }, T, "10:00", "16:00") === "Выберите магазин" && /прошёл/.test(U.formError({ buyer_id: "a", date: "2026-12-01", cart }, T, "10:00", "16:00"))
  && /позицию/.test(U.formError({ buyer_id: "a", date: T, cart: new Map([["m01", 0]]) }, T, "10:00", "16:00")) && U.formError({ buyer_id: "a", date: "2026-12-12", cart }, T, "10:00", "16:00") === null);

// ---------------------------------------------------------------- деньги водителя
const cs = U.cashSummary({ collected: { cash: 10000, kaspi: 18000, transfer: 0 }, handed: 5000, to_hand: 5000 });
ok("деньги дня: по способам, сдано, сдать", cs.cash === 10000 && cs.kaspi === 18000 && cs.handed === 5000 && cs.toHand === 5000 && cs.total === 28000);
ok("сдать - считается, если сервер не прислал", U.cashSummary({ collected: { cash: 7000 }, handed: 2000 }).toHand === 5000 && U.cashSummary(null).toHand === 0);
ok("способ оплаты словами, пустой = наличные (старые записи развоза)", U.methodName(null) === "наличные" && U.methodName("kaspi") === "Kaspi" && U.methodName("transfer") === "перевод");

// ---------------------------------------------------------------- пробный сервер (?mock=1): форма ответов по договорённости
const KEYS = {
  order: "id no uid buyer_id buyer_name buyer_phone buyer_address want_date plan_date moved status status_name status_note status_by status_at hold_reason approved_by total accepted_total shipped_total pay_status pay_status_name paid invoice_id invoice_number invoice_date store_name created_by created_at cancel_reason esf esf_done esf_number on_time lines".split(" "),
  line: "item_code title grp pack_kg qty accepted_qty shipped_qty price sum".split(" "),
  buyer: "id name address contact phone bin days debt_limit debt debt_age_days esf discount promo_discount promo_until note active today last_order_date counteragent_id realization_client_id".split(" "),
  price: "item_code title name grp pack_kg retail own_price price active has_chart stock sort_order".split(" "),
  home: "ok who today now cutoff tomorrow_open default_date store_name buyers orders cash holds".split(" "),
  cash: "date collected handed to_hand payments handovers".split(" "),
};
const missing = (o, keys) => keys.filter((k) => !(k in (o || {})));
const at14 = () => Date.UTC(2026, 11, 11, 9, 0);    // 14:00 по Казахстану, пятница
const at1630 = () => Date.UTC(2026, 11, 11, 11, 30); // 16:30
const M = createMock({ delay: 0, now: at14 });
const DRV = "1111", OWN = "2222";
const throws = async (p) => { try { await p; return false; } catch { return true; } };

ok("пробный: чужой код - «Нет доступа»", U.noAccess(await M.handle("home", {}, "0000")));
const hd = await M.handle("home", {}, DRV);
ok("пробный: home водителя - все поля договорённости", hd.ok && !missing(hd, KEYS.home).length && hd.who === "водитель" && hd.today === T && hd.cutoff === "16:00" && hd.tomorrow_open === true && hd.default_date === "2026-12-12", missing(hd, KEYS.home));
ok("пробный: заявки - все поля, строки - все поля", hd.orders.every((o) => !missing(o, KEYS.order).length && o.lines.every((l) => !missing(l, KEYS.line).length)), hd.orders.map((o) => missing(o, KEYS.order)).flat());
ok("пробный: магазины - все поля, «сегодня» по дням доставки", hd.buyers.every((b) => !missing(b, KEYS.buyer).length) && hd.buyers.filter((b) => b.today).length === 4, hd.buyers.map((b) => [b.id, b.today]));
ok("пробный: деньги дня - все поля", !missing(hd.cash, KEYS.cash).length && hd.cash.to_hand === 5000);
const st = new Set(hd.orders.map((o) => o.status + (o.status === "shipped" ? ":" + o.pay_status : "")));
ok("пробный: есть все случаи - ждёт решения, новая, принята, частично, отгружена без оплаты, в долг, частично оплачена, отменена, перенесена",
  ["hold", "new", "accepted", "partial", "shipped:null", "shipped:debt", "shipped:part", "cancelled"].every((x) => st.has(x)) && hd.orders.some((o) => o.moved), [...st]);
ok("пробный: водителю holds пустой, собственнику - заявка сверх лимита", hd.holds.length === 0 && (await M.handle("home", {}, OWN)).holds.length === 1);
ok("пробный: заявка сверх лимита - с причиной", hd.orders.find((o) => o.status === "hold").hold_reason.includes("больше лимита"));
const pb1 = await M.handle("prices", { buyer_id: "b1", date: "2026-12-12" }, DRV);
ok("пробный: прайс - все поля, цена = розница -25% до 10 ₸", pb1.ok && pb1.items.every((p) => !missing(p, KEYS.price).length) && pb1.items.find((p) => p.item_code === "m01").price === 1950, pb1.items[0]);
ok("пробный: акция магазина (-30% до даты) меняет цену", (await M.handle("prices", { buyer_id: "b5", date: "2026-12-12" }, DRV)).items.find((p) => p.item_code === "m01").price === 1820);
const pe = await M.handle("prices", { buyer_id: "b7", date: "2026-12-12" }, DRV);
ok("пробный: прайс «Пробной ошибки» - отказ с текстом", pe.ok === false && /пробная ошибка/.test(pe.message), pe);
const s1 = await M.handle("order_save", { uid: "u-1", buyer_id: "b2", want_date: "2026-12-12", note: "", lines: [{ item_code: "m01", qty: 3 }] }, DRV);
ok("пробный: заявка магазину у лимита - «ждёт решения» с причиной", s1.ok && s1.order.status === "hold" && /больше лимита/.test(s1.order.hold_reason) && s1.order.total === 5850, s1.order && [s1.order.status, s1.order.total]);
const s1b = await M.handle("order_save", { uid: "u-1", buyer_id: "b2", want_date: "2026-12-12", note: "", lines: [{ item_code: "m01", qty: 3 }] }, DRV);
ok("пробный: повтор с тем же uid - та же заявка", s1b.ok && s1b.order.id === s1.order.id);
const s2 = await M.handle("order_save", { uid: "u-2", buyer_id: "b1", want_date: "2026-12-12", note: "", lines: [{ item_code: "m04", qty: 5 }] }, DRV);
ok("пробный: обычная заявка - «новая»", s2.ok && s2.order.status === "new" && s2.order.created_by === "водитель");
ok("пробный: правка своей новой заявки", (await M.handle("order_save", { uid: "u-2e", id: s2.order.id, buyer_id: "b1", want_date: "2026-12-12", note: "", lines: [{ item_code: "m04", qty: 7 }] }, DRV)).order.lines[0].qty === 7);
const lostOne = await throws(M.handle("order_save", { uid: "u-3", buyer_id: "b6", want_date: "2026-12-12", note: "проверка: связь", lines: [{ item_code: "m13", qty: 1 }] }, DRV));
const n1 = (await M.handle("home", {}, DRV)).orders.length;
const s3 = await M.handle("order_save", { uid: "u-3", buyer_id: "b6", want_date: "2026-12-12", note: "проверка: связь", lines: [{ item_code: "m13", qty: 1 }] }, DRV);
ok("пробный: «связь» - заявка записалась, ответ потерян; повтор uid - та же, второй нет", lostOne && s3.ok && (await M.handle("home", {}, DRV)).orders.length === n1);
ok("пробный: «ошибка» в комментарии - отказ с текстом", (await M.handle("order_save", { uid: "u-4", buyer_id: "b6", want_date: "2026-12-12", note: "ошибка", lines: [{ item_code: "m13", qty: 1 }] }, DRV)).message.includes("Пробная ошибка"));
ok("пробный: сегодня - не больше остатка", /на складе/.test((await M.handle("order_save", { uid: "u-5", buyer_id: "b6", want_date: T, note: "", lines: [{ item_code: "m02", qty: 1 }] }, DRV)).message || ""));
const late = createMock({ delay: 0, now: at1630 });
ok("пробный: после 16:00 на завтра - отказ", /до 16:00/.test((await late.handle("order_save", { uid: "u-6", buyer_id: "b6", want_date: "2026-12-12", note: "", lines: [{ item_code: "m13", qty: 1 }] }, DRV)).message || "")
  && (await late.handle("home", {}, DRV)).default_date === "2026-12-13");
ok("пробный: отменить можно новую, нельзя принятую",
  (await M.handle("order_cancel", { id: s2.order.id, reason: "Ошибка в заявке" }, DRV)).order.status === "cancelled" && (await M.handle("order_cancel", { id: 101, reason: "x" }, DRV)).ok === false);
const shipped = hd.orders.find((o) => o.status === "shipped" && !o.pay_status);
const cash0 = (await M.handle("home", {}, DRV)).cash.collected.cash;
const lostPay = await throws(M.handle("pay", { uid: "p-1", buyer_id: shipped.buyer_id, order_id: shipped.id, amount: 13, method: "cash" }, DRV));
const p1 = await M.handle("pay", { uid: "p-1", buyer_id: shipped.buyer_id, order_id: shipped.id, amount: 13, method: "cash" }, DRV);
const cash1 = (await M.handle("home", {}, DRV)).cash.collected.cash;
ok("пробный: оплата 13 ₸ - записалась, ответ потерян; повтор uid не записал второй раз", lostPay && p1.ok && cash1 === cash0 + 13 && p1.order.pay_status === "part", [cash0, cash1]);
const p2 = await M.handle("pay", { uid: "p-2", buyer_id: shipped.buyer_id, order_id: shipped.id, amount: U.payDefault(p1.order), method: "kaspi" }, DRV);
ok("пробный: оплата остатка - «оплачено», долг магазина уменьшился", p2.ok && p2.order.pay_status === "paid" && typeof p2.debt === "number");
const deb = hd.orders.find((o) => o.status === "shipped" && o.pay_status === "debt");
ok("пробный: «в долг» - только без оплаты", (await M.handle("debt", { order_id: deb.id }, DRV)).ok === false);
ok("пробный: решение по заявке - только собственник",
  (await M.handle("approve", { id: s1.order.id, ok: true, note: "" }, DRV)).error === "forbidden" && (await M.handle("approve", { id: s1.order.id, ok: true, note: "" }, OWN)).order.status === "new");
const nb = await M.handle("buyer_add", { uid: "nb-1", name: "Магазин «Новый»", address: "", contact: "", phone: "87011234567", days: [1, 4] }, DRV);
ok("пробный: новый магазин; повтор uid - тот же", nb.ok && !missing(nb.buyer, KEYS.buyer).length && (await M.handle("buyer_add", { uid: "nb-1", name: "Магазин «Новый»", days: [1, 4] }, DRV)).buyer.id === nb.buyer.id);

console.log(`\n${pass} ok, ${fail} FAIL`);
process.exit(fail ? 1 : 0);
