// Проверка чистых функций модуля заказов клиентов (js/kassa/orders-util.js, предзаказы 0081) без браузера и сети:
// сетка календаря, телефон, форма нового заказа и правки, кнопки статусов ручного заказа и заказа бота, лист печати.
// Запуск: node tools/predzakazy-unit.mjs
import * as U from "../js/kassa/orders-util.js";
let pass = 0, fail = 0;
const ok = (t, c, x) => { c ? pass++ : fail++; console.log((c ? "ok   " : "FAIL ") + t + (c || x === undefined ? "" : " - " + JSON.stringify(x))); };
const moves = (o, opt) => U.nextMoves(o, opt).map(([to]) => to).join(",");

// ---------------------------------------------------------------- календарь
const dec = U.monthGrid("2026-12");
ok("декабрь 2026: 5 недель с понедельника 30.11", dec.length === 5 && dec[0][0].date === "2026-11-30" && !dec[0][0].inMonth && dec[0][1].date === "2026-12-01" && dec[0][1].inMonth, dec[0]);
ok("декабрь 2026: последняя клетка 03.01.2027 - чужой месяц", dec[4][6].date === "2027-01-03" && !dec[4][6].inMonth, dec[4][6]);
ok("в каждой неделе 7 дней", dec.every((w) => w.length === 7));
const feb = U.monthGrid("2021-02");
ok("февраль 2021 (с понедельника, 28 дней): ровно 4 недели", feb.length === 4 && feb[0][0].date === "2021-02-01" && feb[3][6].date === "2021-02-28", feb.length);
ok("месяц вперёд через год", U.addMonth("2026-12", 1) === "2027-01" && U.addMonth("2027-01", -1) === "2026-12" && U.addMonth("2026-05", 12) === "2027-05");
ok("день словами: 30 декабря 2026 - среда", U.dayTitle("2026-12-30") === "30 декабря, среда", U.dayTitle("2026-12-30"));
ok("месяц словами", U.monthTitle("2026-12") === "Декабрь 2026", U.monthTitle("2026-12"));
ok("сдвиг дня через месяц", U.addDays("2026-12-31", 1) === "2027-01-01" && U.addDays("2026-03-01", -1) === "2026-02-28");
const cells = U.calCells("2026-12", [{ date: "2026-12-30", n: 3, sum: 75000, new: 1, wait: 2 }], "2026-12-11", "2026-12-30").flat();
const c30 = cells.find((c) => c.date === "2026-12-30"), c11 = cells.find((c) => c.date === "2026-12-11"), c10 = cells.find((c) => c.date === "2026-12-10");
ok("клетка дня: число заказов, сумма, отметки", c30.n === 3 && c30.sum === 75000 && c30.new === 1 && c30.wait === 2 && c30.sel && !c30.today, c30);
ok("клетка дня: сегодня и прошедшие", c11.today && !c11.past && c10.past && c10.n === 0, [c11, c10]);
ok("заказ/заказа/заказов", ["1 заказ", "3 заказа", "5 заказов", "11 заказов", "21 заказ", "22 заказа", "0 заказов"].join() === [1, 3, 5, 11, 21, 22, 0].map(U.ordersWord).join(), [1, 3, 5, 11, 21, 22, 0].map(U.ordersWord));

// ---------------------------------------------------------------- телефон, количество, деньги
ok("телефон «8 701 …» -> 7701…", U.phoneDigits("8 701 123 45 67") === "77011234567", U.phoneDigits("8 701 123 45 67"));
ok("телефон из 10 цифр -> 7…", U.phoneDigits("701 123 45 67") === "77011234567");
ok("телефон «+7 (701) 123-45-67» остаётся", U.phoneDigits("+7 (701) 123-45-67") === "77011234567");
ok("короткий телефон не принимается", !U.phoneOk("12345") && !U.phoneOk("") && U.phoneOk("87011234567"));
ok("телефон для глаз", U.phoneView("77011234567") === "+7 701 123 45 67" && U.phoneView("") === "" && U.telHref("77011234567") === "tel:+77011234567", U.phoneView("77011234567"));
ok("количество: запятая, точка, мусор", U.qtyOf("1,5") === 1.5 && U.qtyOf(" 2 ") === 2 && Number.isNaN(U.qtyOf("2abc")) && Number.isNaN(U.qtyOf("")));
ok("сумма строки как в базе: 1,5 × 4500 = 6750; 0,355 × 1601 = 568,36", U.lineSum(1.5, 4500) === 6750 && U.lineSum(0.355, 1601) === 568.36, [U.lineSum(1.5, 4500), U.lineSum(0.355, 1601)]);
ok("итог формы - без пустых строк", U.linesTotal([{ qty: "2", price: 25500 }, { qty: "", price: 100 }, { qty: "1,5", price: 4500 }]) === 57750);

// ---------------------------------------------------------------- форма
const good = { client_name: "Айгуль", client_phone: "8 701 123 45 67", for_date: "2026-12-30", ready_by: "12:00", kind: "pickup", address: "",
  comment: " внесла 10 000 Kaspi ", prepay: "paid", lines: [{ item_code: "3846", title: "Сет «Дастархан»", unit: "сет", qty: "2", price: 25500 }] };
ok("форма: верная - без ошибки", U.formError(good) === null, U.formError(good));
ok("форма: без имени", /имя/.test(U.formError({ ...good, client_name: " " })));
ok("форма: короткий телефон", /Телефон/.test(U.formError({ ...good, client_phone: "123" })));
ok("форма: без времени", /часу/.test(U.formError({ ...good, ready_by: "" })));
ok("форма: доставка без адреса", /адрес/.test(U.formError({ ...good, kind: "delivery", address: "" })));
ok("форма: без позиций", /позицию/.test(U.formError({ ...good, lines: [] })));
ok("форма: сет дробью", /целым/.test(U.formError({ ...good, lines: [{ ...good.lines[0], qty: "1,5" }] })));
ok("форма: килограммы дробью можно", U.formError({ ...good, lines: [{ item_code: "1", title: "Курник", unit: "кг", qty: "1,5", price: 4500 }] }) === null);
ok("форма: новый заказ без выбора предоплаты", /предоплат/.test(U.formError({ ...good, prepay: "" })));
ok("форма: при правке предоплату не спрашиваем", U.formError({ ...good, prepay: "" }, { isNew: false }) === null);
const p = U.newPayload(good, "u-1");
ok("новый заказ: телефон цифрами, количество числом, комментарий без пробелов", p.uid === "u-1" && p.client_phone === "77011234567" && p.lines[0].qty === 2
  && p.comment === "внесла 10 000 Kaspi" && p.address === "" && p.prepay === "paid" && p.kind === "pickup", p);
const o = { id: 7, no: 3, channel: "manual", client_name: "Айгуль", client_phone: "77011234567", for_date: "2026-12-30", ready_by: "12:00", kind: "pickup",
  address: null, comment: "внесла 10 000 Kaspi", status: "paid", lines: [{ item_code: "3846", title: "Сет «Дастархан»", unit: "сет", qty: 2, price: 25500 }] };
ok("правка: ничего не поменяли - пусто", JSON.stringify(U.editPayload(o, good)) === "{}", U.editPayload(o, good));
ok("правка: количество - весь состав", JSON.stringify(U.editPayload(o, { ...good, lines: [{ ...good.lines[0], qty: "3" }] })) === JSON.stringify({ lines: [{ item_code: "3846", qty: 3 }] }));
ok("правка: тот же телефон в другом виде - не правка", !("client_phone" in U.editPayload(o, { ...good, client_phone: "+7 701 123 45 67" })));
ok("правка: имя, телефон, дата, время", JSON.stringify(U.editPayload(o, { ...good, client_name: "Айгуль Б.", client_phone: "87017654321", for_date: "2026-12-31", ready_by: "10:30" }))
  === JSON.stringify({ for_date: "2026-12-31", ready_by: "10:30", client_name: "Айгуль Б.", client_phone: "77017654321" }));
ok("правка: самовывоз -> доставка с адресом", JSON.stringify(U.editPayload(o, { ...good, kind: "delivery", address: "ул. Мира 1" })) === JSON.stringify({ kind: "delivery", address: "ул. Мира 1" }));

// ---------------------------------------------------------------- кнопки статусов
const man = (status, kind = "pickup") => ({ channel: "manual", status, kind });
const bot = (status, kind = "pickup") => ({ channel: "whatsapp", status, kind });
ok("ручной, ждёт предоплаты: оплата пришла / отменить", moves(man("awaiting_prepay")) === "paid,cancelled", moves(man("awaiting_prepay")));
ok("ручной самовывоз, подтверждён: выдан / отменить", moves(man("confirmed")) === "issued,cancelled", moves(man("confirmed")));
ok("ручной самовывоз, оплачен: выдан / отменить", moves(man("paid")) === "issued,cancelled");
ok("ручная доставка, подтверждена: курьеру / отменить", moves(man("confirmed", "delivery")) === "handed_to_courier,cancelled", moves(man("confirmed", "delivery")));
ok("ручная доставка у курьера: доставлен / не доставлено", moves(man("handed_to_courier", "delivery")) === "delivered,not_collected");
ok("ручной на странице заказов точки с кассой: без «Выдан»", moves(man("confirmed"), { noIssue: true }) === "cancelled" && U.issueHidden(man("confirmed"), { noIssue: true }));
ok("ручная доставка у курьера при кассе: только «Не доставлено»", moves(man("handed_to_courier", "delivery"), { noIssue: true }) === "not_collected");
ok("бот, подтверждён: прежняя цепочка", moves(bot("confirmed")) === "cooking,cancelled", moves(bot("confirmed")));
ok("бот, новый: подтвердить / с предоплатой / отказать", moves(bot("new")) === "confirmed,awaiting_prepay,rejected");
ok("бот, собран: самовывоз - ждёт клиента, доставка - курьеру", moves(bot("assembled")) === "awaiting_pickup,cancelled" && moves(bot("assembled", "delivery")) === "handed_to_courier,cancelled");
ok("бот, ждёт клиента при кассе: без «Выдан»", moves(bot("awaiting_pickup"), { noIssue: true }) === "not_collected" && !U.issueHidden(bot("confirmed"), { noIssue: true }));
ok("закрытый заказ: кнопок нет", moves(man("issued")) === "" && moves(bot("cancelled")) === "");
ok("править можно до готовки", U.canEdit(man("paid")) && U.canEdit(bot("new")) && !U.canEdit(man("cooking")));
ok("причины одним касанием: ручной - «Не забрал»", U.quickReasons(man("confirmed"), "cancelled").includes("Не забрал") && U.quickReasons(bot("new"), "rejected").length === 0);

// ---------------------------------------------------------------- день и печать
const orders = [{ ...o, total: 51000, status_name: "оплачен" }, { ...o, no: 4, client_name: "<b>Икс</b>", status: "cancelled", status_name: "отменён", total: 6000 },
  { ...o, no: 5, kind: "delivery", address: "ул. Мира 1", status: "confirmed", status_name: "подтверждён", total: 12000, comment: "" }];
const s = U.daySum(orders);
ok("итог дня без отменённых", s.n === 2 && s.sum === 63000, s);
const prep = { items: [{ item_code: "a", name: "Манты гов и кар 1кг", unit: "кг", qty: 3.6, in_sets: 3.6 }, { item_code: "b", name: "Сет Чайный", unit: "шт", qty: 1, in_sets: 0, no_chart: true }],
  sets: [{ item_code: "3846", name: "Сет Дастархан", qty: 2, has_chart: true }] };
const rows = U.prepTableRows(prep);
ok("сводка: количество с запятой, «из них в сетах» пусто, если 0", rows[0].qty === "3,6" && rows[0].in_sets === "3,6" && rows[1].in_sets === "" && rows[1].no_chart, rows);
const html = U.dayPrintHtml({ date: "2026-12-30", point: "Енешка-магазин", orders, prep });
ok("печать: заголовок, сводка, телефон, адрес доставки", html.includes("Заказы клиентов на 30 декабря, среда") && html.includes("Что приготовить") && html.includes("+7 701 123 45 67")
  && html.includes("Доставка: ул. Мира 1") && html.includes("2 заказа на"), html.slice(0, 400));
ok("печать: текст клиента экранирован", html.includes("&lt;b&gt;Икс&lt;/b&gt;") && !html.includes("<b>Икс</b>"));
ok("печать: сет без техкарты помечен, сеты перечислены", html.includes("сет без техкарты") && html.includes("Сеты в заказах: Сет Дастархан - 2"));
ok("печать: отменённый заказ зачёркнут", /<tr class="off">/.test(html));

// ---------------------------------------------------------------- поиск по меню
const menu = [{ item_code: "3375", title_ru: "Набор татарской выпечки из 6 видов", section: "Сеты", item_name: "Набор" },
  { item_code: "3846", title_ru: "Сет «Дастархан»", section: "Сеты", item_name: "Сет Дастархан" },
  { item_code: "1", title_ru: "Манты с говядиной", section: "Манты", item_name: "Манты гов" }];
ok("поиск: «сет» - сначала то, что начинается с «Сет», раздел тоже ищется", U.menuSearch(menu, "сет")[0].item_code === "3846" && U.menuSearch(menu, "сет").length === 2, U.menuSearch(menu, "сет"));
ok("поиск: «дастар» находит без кавычек и регистра", U.menuSearch(menu, "ДАСТАР").map((x) => x.item_code).join() === "3846");
ok("поиск: пустой запрос - всё меню", U.menuSearch(menu, " ").length === 3);

console.log(`\n${pass} ok, ${fail} FAIL`);
process.exit(fail ? 1 : 0);
