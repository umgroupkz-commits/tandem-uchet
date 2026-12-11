// Проверка раздела «Опт» бэк-офиса (0083) без браузера и без сервера. Запуск: node tools/opt-office-unit.mjs
// 1) чистые функции js/office/opt-util.js: деньги, недели, дни доставки, формула цены, кнопки по статусу, формы, накладная;
// 2) заглушки js/office/opt-mock.js (office.html?mock=1): путь заявки «долг → разрешено → принята → отгружена → оплата»;
// 3) экраны js/office/opt.js на маленьком DOM: все шесть вкладок, окна действий, печать накладной, блок опта в плане кухни -
//    находим кнопки по надписи, нажимаем и смотрим, что вышло. Ловит то, чего не видит node --check: опечатки в именах,
//    null в тексте, кнопки, которые ничего не делают.
let pass = 0, fail = 0;
const ok = (t, c, x) => { c ? pass++ : fail++; console.log((c ? "ok   " : "FAIL ") + t + (c || x === undefined ? "" : " - " + JSON.stringify(x).slice(0, 400))); };

// ---------------------------------------------------------------- маленький DOM: ровно то, чем пользуются el(), modal(), toast()
class FNode {
  constructor() { this.childNodes = []; this.parentNode = null; }
  get children() { return this.childNodes.filter((c) => c instanceof FElement); }
  get firstChild() { return this.childNodes[0] || null; }
  get lastChild() { return this.childNodes[this.childNodes.length - 1] || null; }
  get nextSibling() { const p = this.parentNode; return p ? p.childNodes[p.childNodes.indexOf(this) + 1] || null : null; }
  adopt(x) { const n = x instanceof FNode ? x : new FText(String(x)); if (n.parentNode) n.remove(); n.parentNode = this; return n; }
  append(...xs) { for (const x of xs) this.childNodes.push(this.adopt(x)); }
  prepend(...xs) { this.childNodes.unshift(...xs.map((x) => this.adopt(x))); }
  after(...xs) { const p = this.parentNode; if (!p) return; const ns = xs.map((x) => p.adopt(x)); p.childNodes.splice(p.childNodes.indexOf(this) + 1, 0, ...ns); }
  replaceChildren(...xs) { for (const c of this.childNodes) c.parentNode = null; this.childNodes = []; this.append(...xs); }
  remove() { const p = this.parentNode; if (p) { p.childNodes = p.childNodes.filter((c) => c !== this); this.parentNode = null; } }
  get textContent() { return this.childNodes.map((c) => c.textContent).join(""); }
  set textContent(v) { this.replaceChildren(); if (v !== "" && v != null) this.append(String(v)); }
  get isConnected() { let p = this; while (p.parentNode) p = p.parentNode; return p === globalThis.document.body; }
}
class FText extends FNode { constructor(t) { super(); this.data = t; } get textContent() { return this.data; } set textContent(v) { this.data = String(v); } }
class FElement extends FNode {
  constructor(tag) {
    super(); this.tagName = tag.toUpperCase(); this.attrs = {}; this.listeners = {}; this.className = ""; this.dataset = {};
    this.hidden = false; this.v = ""; this.checked = false; this.disabled = false; this.selected = false; this.style = {};
  }
  setAttribute(k, v) {
    v = String(v); this.attrs[k] = v;
    if (k === "class") this.className = v;
    else if (k === "value") this.v = v;
    else if (k === "checked") this.checked = true;
    else if (k === "disabled") this.disabled = true;
    else if (k === "hidden") this.hidden = true;
    else if (k === "selected") this.selected = true;
    else if (k.startsWith("data-")) this.dataset[k.slice(5).replace(/-(\w)/g, (_, c) => c.toUpperCase())] = v;
  }
  getAttribute(k) { return k in this.attrs ? this.attrs[k] : null; }
  hasAttribute(k) { return k in this.attrs; }
  addEventListener(t, f) { (this.listeners[t] ||= []).push(f); }
  all() { const out = []; const walk = (n) => { for (const c of n.childNodes) if (c instanceof FElement) { out.push(c); walk(c); } }; walk(this); return out; }
  get options() { return this.all().filter((n) => n.tagName === "OPTION"); }
  get selectedIndex() { return this.options.findIndex((o) => o.selected); }
  get value() {
    if (this.tagName === "SELECT") { const s = this.options.find((o) => o.selected) || this.options[0]; return s ? s.value : ""; }
    if (this.tagName === "OPTION" && !("value" in this.attrs)) return this.textContent;
    return this.v;
  }
  set value(x) {
    if (this.tagName === "SELECT") { for (const o of this.options) o.selected = o.value === String(x); return; }
    this.v = String(x);
  }
  get innerHTML() { return this.textContent; }
  set innerHTML(v) { this.replaceChildren(); const t = String(v || "").replace(/<[^>]*>/g, ""); if (t) this.append(t); }
  get classList() {
    const self = this, list = () => self.className.split(/\s+/).filter(Boolean);
    return { contains: (c) => list().includes(c), add: (...cs) => { self.className = [...new Set([...list(), ...cs])].join(" "); },
      remove: (...cs) => { self.className = list().filter((x) => !cs.includes(x)).join(" "); },
      toggle: (c, on) => { const has = list().includes(c), want = on === undefined ? !has : !!on;
        self.className = (want ? [...new Set([...list(), c])] : list().filter((x) => x !== c)).join(" "); return want; } };
  }
  closest(sel) { const m = /^\[([\w-]+)\]$/.exec(sel); for (let n = this; n instanceof FElement; n = n.parentNode) if (m && n.hasAttribute(m[1])) return n; return null; }
  focus() {} blur() {} select() {} scrollIntoView() {}
  // Событие всплывает к родителям, как в браузере, пока его не остановят.
  dispatch(type) {
    const ev = { type, target: this, stopped: false, preventDefault() {}, stopPropagation() { this.stopped = true; } };
    for (let n = this; n && !ev.stopped; n = n.parentNode) { ev.currentTarget = n; for (const f of (n.listeners && n.listeners[type]) || []) f(ev); }
    return ev;
  }
}
const body = new FElement("body"), printed = [];
let printCalls = 0;
globalThis.Node = FNode;
globalThis.document = { body,
  createElement: (t) => { const e = new FElement(t); if (t === "iframe") e.contentWindow = { document: { open() {}, write: (h) => printed.push(h), close() {} }, focus() {}, print() {} }; return e; },
  createTextNode: (t) => new FText(String(t)),
  getElementById: (id) => body.all().find((n) => n.attrs.id === id) || null };
const mem = () => { const m = new Map(); return { getItem: (k) => (m.has(k) ? m.get(k) : null), setItem: (k, v) => m.set(k, String(v)), removeItem: (k) => m.delete(k) }; };
globalThis.localStorage = mem(); globalThis.sessionStorage = mem();
globalThis.location = { search: "?mock=1", hostname: "localhost", origin: "http://localhost", pathname: "/office.html", hash: "" };
globalThis.window = { dispatchEvent() {}, print: () => { printCalls++; }, confirm: () => true, scrollY: 0, scrollTo() {} };
globalThis.history = { replaceState() {} };
globalThis.CustomEvent = class { constructor(t, i) { this.type = t; this.detail = i && i.detail; } };
const toastEl = document.createElement("div"); toastEl.setAttribute("id", "toast"); body.append(toastEl);

const O = await import("../js/office/opt-util.js?v=44");
const U = await import("../js/kassa/orders-util.js?v=44");
const { createMock } = await import("../js/office/opt-mock.js?v=44");
const { today } = await import("../js/office/ui.js?v=44");
const opt = await import("../js/office/opt.js?v=44");

// ================================================================ 1. чистые функции
ok("деньги: целые без тиынов, с тиынами - два знака, пусто - пусто",
  O.money(25000).replace(/\s/g, " ") === "25 000 ₸" && O.money(12345.5).replace(/\s/g, " ") === "12 345,50 ₸" && O.money(null) === "" && O.money("x") === "", [O.money(25000), O.money(12345.5)]);
ok("кг и проценты", O.kg(8.4) === "8,4 кг" && O.kg(45) === "45 кг" && O.pct(87.46) === "87,5 %" && O.pct(null) === "" && O.pctShort(25) === "25%" && O.pctShort(22.5) === "22,5%");
ok("число из поля: «1 500,5», пусто, мусор", O.numOf("1 500,5") === 1500.5 && O.numOf("") === null && Number.isNaN(O.numOf("2a")) && O.numOf(" 7 ") === 7);
ok("заявка/заявки/заявок", [1, 2, 5, 11, 21, 24].map(O.zayavki).join() === "1 заявка,2 заявки,5 заявок,11 заявок,21 заявка,24 заявки");
ok("телефон для глаз", O.phoneText("87011234567") === "+7 701 123 45 67" && O.phoneText("нет") === "нет" && O.phoneText(null) === "");
ok("неделя: пятница 11.12.2026 - с 07.12 по 13.12", JSON.stringify(O.weekOf("2026-12-11")) === '{"from":"2026-12-07","to":"2026-12-13"}', O.weekOf("2026-12-11"));
ok("неделя: воскресенье - та же неделя, понедельник - начало", O.weekOf("2026-12-13").from === "2026-12-07" && O.weekOf("2026-12-07").from === "2026-12-07");
ok("прошлая неделя через месяц", JSON.stringify(O.lastWeek("2026-12-02")) === '{"from":"2026-11-23","to":"2026-11-29"}', O.lastWeek("2026-12-02"));
ok("прошлый месяц и начало месяца", JSON.stringify(O.prevMonth("2027-01-15")) === '{"from":"2026-12-01","to":"2026-12-31"}' && O.monthStart("2026-12-11") === "2026-12-01", O.prevMonth("2027-01-15"));
ok("период словами", O.periodText("2026-12-07", "2026-12-13") === "07.12 - 13.12.2026" && O.periodText("2026-12-28", "2027-01-03") === "28.12.2026 - 03.01.2027"
  && O.periodText("2026-12-07", "2026-12-07") === "07.12.2026", O.periodText("2026-12-07", "2026-12-13"));
ok("дни доставки словами", O.daysText([1, 2, 3, 4, 5]) === "пн-пт" && O.daysText([1, 3, 5]) === "пн, ср, пт" && O.daysText([6, 7]) === "сб, вс"
  && O.daysText([1, 2, 3, 5, 6, 7]) === "пн-ср, пт-вс" && O.daysText([1, 2, 3, 4, 5, 6, 7]) === "каждый день" && O.daysText([]) === "-" && O.daysText(["3", 3, 9]) === "ср",
  [O.daysText([1, 2, 3, 5, 6, 7]), O.daysText(["3", 3, 9])]);
ok("оптовая цена: 2 980 и 25% - 2 240 (как сервер: round(x/10)*10)", O.wholesale(2980, 25) === 2240 && O.wholesale(1200, 25) === 900 && O.wholesale(3185, 25) === 2390
  && O.wholesale(2980, 22.5) === 2310 && O.wholesale(null, 25) === null && O.wholesale(0, 25) === null, [O.wholesale(2980, 25), O.wholesale(3185, 25), O.wholesale(2980, 22.5)]);
const b0 = { discount: 30, promo_discount: 35, promo_until: "2026-12-20" };
ok("скидка покупателя: акция до конца, потом своя, иначе общая", O.discountText(b0, "2026-12-11", 25) === "акция 35% до 20.12.2026"
  && O.discountText(b0, "2026-12-21", 25) === "своя скидка 30%" && O.discountText({}, "2026-12-11", 25) === "общая скидка 25%" && O.discountText({}, "2026-12-11", null) === "",
  [O.discountText(b0, "2026-12-11", 25), O.discountText(b0, "2026-12-21", 25)]);
ok("акция без даты - без срока", O.discountText({ promo_discount: 10 }, "2027-05-01", 25) === "акция 10% без срока" && O.buyerDiscount({ promo_discount: 10 }, "2027-05-01", 25) === 10
  && O.buyerDiscount({ discount: 30, promo_discount: 35, promo_until: "2026-12-20" }, "2026-12-21", 25) === 30 && O.buyerDiscount(null, "2026-12-21", 25) === 25);
const it0 = { retail: 2980, own_price: null }, it1 = { retail: 2900, own_price: 2300 };
ok("цена покупателю как tandem.opt_price: своя цена позиции для всех, иначе касса минус его скидка", O.priceFor(it0, null, "2026-12-11", 25) === 2240
  && O.priceFor(it0, { discount: 30 }, "2026-12-11", 25) === 2090 && O.priceFor(it1, { discount: 30 }, "2026-12-11", 25) === 2300
  && O.priceFor(it0, b0, "2026-12-11", 25) === 1940 && O.priceFor({ retail: null, own_price: null }, null, "2026-12-11", 25) === null,
  [O.priceFor(it0, { discount: 30 }, "2026-12-11", 25), O.priceFor(it0, b0, "2026-12-11", 25)]);
ok("предупреждения склада словами", O.warnText([{ name: "Манты", balance_after: -2 }, "текст", { item_code: "x1" }]) === "Манты: -2; текст; x1" && O.warnText(null) === "");
ok("группы опта по умолчанию - 10, «Хинкали, чебуреки, равиоли» одной группой", O.GROUPS.length === 10 && O.GROUPS.includes("Хинкали, чебуреки, равиоли"));
const mv = (s, p, extra = {}) => O.orderMoves({ status: s, ...extra }, p).join(",");
const E = { edit: true, approve: false }, A = { edit: true, approve: true }, V = {};
ok("кнопки: долг - решает собственник, остальные правят и отменяют", mv("hold", A) === "approve,reject,edit,cancel" && mv("hold", E) === "edit,cancel" && mv("hold", V) === "", [mv("hold", A), mv("hold", E)]);
ok("кнопки: новая - принять, частично, перенос", mv("new", E) === "accept,partial,move,edit,cancel");
ok("кнопки: принята и частично - отгрузить", mv("accepted", E) === "ship,partial,move,edit,cancel" && mv("partial", E) === "ship,partial,move,edit,cancel");
ok("кнопки: отгружена без оплаты - печать, оплата, в долг, отмена отгрузки", mv("shipped", E) === "print,pay,debt,unship", mv("shipped", E));
ok("кнопки: оплачено частично - без «в долг»; оплачено - без оплаты", mv("shipped", E, { pay_status: "part" }) === "print,pay,unship" && mv("shipped", E, { pay_status: "paid" }) === "print,unship"
  && mv("shipped", E, { pay_status: "debt" }) === "print,pay,unship");
ok("кнопки: только смотреть - печать есть, действий нет; отменённая - пусто", mv("shipped", V) === "print" && mv("new", V) === "" && mv("cancelled", A) === "");
const NS = { edit: true, ship: false };
ok("кнопки: без права проводить накладные - ни «Отгрузить», ни «Отменить отгрузку»", mv("accepted", NS) === "partial,move,edit,cancel" && mv("shipped", NS) === "print,pay,debt",
  [mv("accepted", NS), mv("shipped", NS)]);
ok("кнопки в строке дня - следующий шаг", O.inlineMoves({ status: "new" }, E).join() === "accept" && O.inlineMoves({ status: "accepted" }, E).join() === "ship"
  && O.inlineMoves({ status: "shipped" }, E).join() === "print,pay" && O.inlineMoves({ status: "hold" }, A).join() === "");
const L = [{ item_code: "a", title: "Пельмени", qty: 5, accepted_qty: null, shipped_qty: null, price: 2240 }, { item_code: "b", title: "Блины", qty: 4, accepted_qty: 3, shipped_qty: null, price: 1650 }];
ok("строки словами: принятое и сколько заказывали", O.linesText(L) === "Пельмени - 5; Блины - 3 (заказано 4)", O.linesText(L));
ok("сумма заявки: отгружено, иначе принято, иначе заказано; к оплате", O.orderSum({ total: 100, accepted_total: 80, shipped_total: 70 }) === 70
  && O.orderSum({ total: 100, accepted_total: 80, shipped_total: null }) === 80 && O.orderSum({ total: 100 }) === 100
  && O.toPay({ total: 100, shipped_total: 70, paid: 50 }) === 20 && O.toPay({ total: 100, shipped_total: 70, paid: 90 }) === 0);
ok("частично: без причины - нельзя", /причину/.test(O.partialCheck(L, { a: "3", b: "3" }, " ").error || ""));
ok("частично: больше заказанного - нельзя", /Больше заказанного/.test(O.partialCheck(L, { a: "6", b: "3" }, "нет").error || ""));
ok("частично: мусор в количестве", /Проверьте количество: Пельмени/.test(O.partialCheck(L, { a: "2x", b: "3" }, "нет").error || ""));
ok("частично: ничего не изменилось / всё по нулям", /не изменилось/.test(O.partialCheck(L, { a: "5", b: "3" }, "нет").error || "")
  && /Отменить/.test(O.partialCheck(L, { a: "0", b: "0" }, "нет").error || ""));
ok("частично: верно - строки с принятым", JSON.stringify(O.partialCheck(L, new Map([["a", "4"], ["b", "3"]]), "вишни нет").lines) === '[{"item_code":"a","accepted_qty":4},{"item_code":"b","accepted_qty":3}]');
ok("отгрузка: везде 0 - нельзя, верно - строки", /нечего/.test(O.shipCheck(L, { a: "0", b: "0" }).error || "") && JSON.stringify(O.shipCheck(L, { a: "5", b: "2,5" }).lines) === '[{"item_code":"a","qty":5},{"item_code":"b","qty":2.5}]');
ok("новая заявка: пустые пропускаются, мусор и пусто - ошибка", JSON.stringify(O.orderLinesCheck(L, { a: "2", b: "" }).lines) === '[{"item_code":"a","qty":2}]'
  && /Блины/.test(O.orderLinesCheck(L, { a: "2", b: "-1" }).error || "") && /хотя бы/.test(O.orderLinesCheck(L, {}).error || ""));
ok("сумма по введённому, как в базе", O.previewSum(L, { a: "2", b: "1,5" }) === 2 * 2240 + 2475 && O.previewSum(L, { a: "x" }) === 0);
ok("кг в пачке из названия", O.packKgFromName("Блины с курицей, пачка 0,7 кг") === 0.7 && O.packKgFromName("Манты 0,7г джус фабрика") === 0.7 && O.packKgFromName("Пельмени 1кг") === 1
  && O.packKgFromName("Сырники 500 г") === 0.5 && O.packKgFromName("Котлеты 0,7 тефтели") === 0.7 && O.packKgFromName("Сет №1") === null,
  ["0,7г", "1кг", "500 г", "0,7 тефт", "Сет"].map((s, i) => O.packKgFromName(["Манты 0,7г джус", "Пельмени 1кг", "Сырники 500 г", "Котлеты 0,7 тефтели", "Сет №1"][i])));
ok("группа по названию: тефтели раньше котлет, хинкали - общая группа", O.guessGroup("Котлеты 0,7 тефтели") === "Тефтели и фрикадельки" && O.guessGroup("Котлеты куриные") === "Котлеты"
  && O.guessGroup("Чебуреки с мясом") === "Хинкали, чебуреки, равиоли" && O.guessGroup("Голубцы ленивые") === "Фаршированное" && O.guessGroup("Курник песочный") === "Выпечка"
  && O.guessGroup("Пельмени", ["пельмени"]) === "пельмени" && O.guessGroup("Сок") === "");
ok("группы словами", O.groupsPhrase(["Пельмени", "Вареники"]) === "Пельмени и вареники" && O.groupsPhrase(["Пельмени", "Вареники", "Хинкали"]) === "Пельмени, вареники и хинкали"
  && O.groupsPhrase(["Манты"]) === "Манты" && O.groupsPhrase([]) === "");
ok("строка загрузки цеха - как договорились", O.capacityText({ small_groups: ["Пельмени", "Вареники"], small_kg: 23.5, capacity_kg: 45 })
  === "Пельмени и вареники в опте: 23,5 кг. Мощность цеха - 45 кг в день на всё: опт, Енешку и буфеты", O.capacityText({ small_groups: ["Пельмени", "Вареники"], small_kg: 23.5, capacity_kg: 45 }));
ok("больше мощности", O.overCapacity({ small_kg: 46, capacity_kg: 45 }) && !O.overCapacity({ small_kg: 45, capacity_kg: 45 }) && !O.overCapacity({ small_kg: 99, capacity_kg: null }));
const inv = { no: 12, invoice_number: "РН-2026-000007", invoice_date: "2026-12-12", want_date: "2026-12-12", buyer_name: "Магазин <Тест> & Ко", buyer_bin: "123456789012", store_name: "Кухня",
  lines: [{ item_code: "a", title: "Пельмени, пачка 0,7 кг", qty: 5, shipped_qty: 5, price: 2240 }, { item_code: "b", title: "Блины", qty: 4, shipped_qty: 0, price: 1650 },
    { item_code: "c", title: "Вареники", qty: 2, shipped_qty: 1.5, price: 1001 }] };
const h1 = O.invoiceHtml(inv, { printedAt: new Date(2026, 11, 12, 9, 5) });
ok("накладная: шапка, покупатель с БИН, склад, «уп.», только отгруженные строки", h1.includes("Накладная № РН-2026-000007 от 12.12.2026") && h1.includes("Покупатель:")
  && h1.includes("БИН/ИИН 123456789012") && h1.includes("Склад:") && h1.includes(">уп.<") && !h1.includes("Блины") && (h1.match(/Пельмени, пачка 0,7 кг/g) || []).length === 2);
ok("накладная: сумма строки как в базе и итог", h1.includes("1 501,50".replace(" ", " ")) && h1.includes("12 701,50".replace(" ", " ") + " ₸"), h1.match(/Итого<\/td><td class="num">([^<]+)/));
ok("накладная: два экземпляра на листе, подписи, текст экранирован", (h1.match(/экземпляр покупателя/g) || []).length === 1 && (h1.match(/экземпляр поставщика/g) || []).length === 1
  && h1.includes('class="cut"') && !h1.includes('<div class="brk">') && (h1.match(/>Отпустил</g) || []).length === 2 && (h1.match(/>Получил</g) || []).length === 2
  && h1.includes("Магазин &lt;Тест&gt; &amp; Ко") && h1.includes("напечатано 12.12.2026 09:05"));
const many = { ...inv, lines: Array.from({ length: 12 }, (_, i) => ({ item_code: "x" + i, title: "Позиция " + i, qty: 1, shipped_qty: 1, price: 100 })) };
const h2 = O.invoiceHtml([inv, many]);
ok("накладная: длинная - второй экземпляр на новом листе; несколько заявок - каждая с нового листа", h2.includes('<div class="brk">') && h2.includes('class="sheet brk"')
  && h2.includes("<title>Накладные (2)</title>") && !/—|–/.test(h1 + h2));

// ================================================================ 2. заглушки: путь заявки
const T = today(), plus = (n) => U.addDays(T, n);
const M = createMock(T);
const h = await M("opt_home_get", {});
ok("заглушка: настройки по умолчанию и права", h.ok && h.settings.cutoff === "16:00" && h.settings.discount === 25 && h.settings.capacity_kg === 45 && h.can.approve && h.can.ship && h.holds_count === 2, h);
ok("заглушка: неизвестное действие - null (уйдёт на сервер)", (await M("items_search", {})) === null);
const bl = await M("opt_buyers_list", {});
const cafe = bl.buyers.find((b) => b.id === 2);
ok("покупатель: долг 30 000, возраст 9 дн., лимит 50 000", cafe.debt === 30000 && cafe.debt_age_days === 9 && cafe.debt_limit === 50000, cafe);
const ns = await M("opt_order_save", { uid: "u-1", buyer_id: 2, want_date: plus(1), note: "", lines: [{ item_code: "m-pel1", qty: 10 }] });
ok("заявка офиса сверх лимита у собственника - сразу новая, с его разрешением", ns.ok && ns.order.status === "new" && !!ns.order.approved_by && !ns.order.hold_reason, ns.order);
const again = await M("opt_order_save", { uid: "u-1", buyer_id: 2, want_date: plus(1), note: "", lines: [{ item_code: "m-pel1", qty: 10 }] });
ok("повтор с тем же uid - та же заявка", again.ok && again.order.id === ns.order.id);
const ol = await M("opt_orders_list", { date_from: plus(-3), date_to: plus(3) });
ok("список заявок: все «ждут решения» отдельно, по дням - число и сумма", ol.holds.length === 2 && ol.holds.every((o) => o.status === "hold" && /больше лимита 50/.test(o.hold_reason))
  && ol.days.some((d) => d.holds === 1), ol.holds.map((o) => o.hold_reason));
const id = ol.holds[1].id;
ok("из «ждёт решения» отгрузить и принять частично нельзя", (await M("opt_ship", { id, lines: [] })).error === "conflict"
  && (await M("opt_order_status", { id, to: "partial", lines: [], note: "нет" })).error === "conflict");
ok("разрешено - новая", (await M("opt_order_status", { id, to: "approved" })).order.status === "new");
ok("частично без причины - отказ сервера", (await M("opt_order_status", { id, to: "partial", lines: [], note: " " })).error === "validation");
ok("принята", (await M("opt_order_status", { id, to: "accepted" })).order.status === "accepted");
const sh = await M("opt_ship", { id, lines: [{ item_code: "m-pel1", qty: 9 }] });
ok("отгружена: накладная, отгружено 9 из 10, «вовремя» нет", sh.ok && sh.order.status === "shipped" && sh.invoice.number && sh.order.lines[0].shipped_qty === 9 && sh.order.on_time === false
  && sh.invoice.total === sh.order.shipped_total, sh.invoice);
const pay = await M("opt_pay", { uid: "p-1", buyer_id: 2, order_id: id, amount: 5000, method: "kaspi" });
ok("оплата частью: статус «оплачено частично», долг пересчитан", pay.ok && pay.order.pay_status === "part" && pay.debt === 30000 + sh.order.shipped_total - 5000, pay);
ok("оплата повтором uid - не вторая", (await M("opt_pay", { uid: "p-1", buyer_id: 2, order_id: id, amount: 5000, method: "kaspi" })).debt === pay.debt);
const un = await M("opt_unship", { id, reason: "ошиблись" });
ok("отмена отгрузки: снова принята, накладной нет", un.ok && un.order.status === "accepted" && !un.order.invoice_number && un.order.lines[0].shipped_qty === null);
const plan = await M("opt_plan_get", { date: plus(1) });
ok("план кухни: кг по позициям, мелкая лепка и мощность", plan.ok && plan.items.length > 0 && plan.capacity_kg === 45 && plan.small_kg > 0 && plan.small_groups.join() === "Пельмени,Вареники"
  && plan.orders.every((o) => o.status !== "cancelled"), plan.small_kg);
const rep = await M("opt_report", { date_from: plus(-7), date_to: plus(7) });
const share = rep.by_group.reduce((s, g) => s + g.share_pct, 0);
ok("отчёт: суммы сходятся, доли групп ~100%, наценка и «нет цены сырья» есть", rep.ok && Math.abs(rep.totals.shipped_sum - rep.by_item.reduce((s, x) => s + x.sum, 0)) < 0.01
  && Math.abs(share - 100) < 0.1 && rep.totals.markup_pct > 0 && Array.isArray(rep.production) && rep.idle_buyers && rep.new_buyers.length === 1, { share, totals: rep.totals });

// ================================================================ 3. экраны на маленьком DOM
const settle = async (n = 6) => { for (let i = 0; i < n; i++) await new Promise((r) => setTimeout(r, 0)); };
const btns = (root) => root.all().filter((n) => n.tagName === "BUTTON");
const btn = (root, label) => btns(root).find((n) => n.textContent.trim() === label);
const click = async (n) => { n.dispatch("click"); await settle(); };
const overlays = () => body.children.filter((n) => n.className === "overlay");
const top = () => overlays()[overlays().length - 1];
const toastText = () => toastEl.textContent;
const clean = (root) => !/\bnull\b|undefined|NaN|\[object/.test(root.textContent);
const main = document.createElement("div");
body.append(main);
await opt.mount(main);
await settle();
const tx = () => main.textContent;
ok("экран: режим проверки виден, шесть вкладок", /Проверка экранов/.test(tx()) && ["Заявки", "Покупатели", "Прайс", "Деньги", "Отчёт", "ЭСФ"].every((t) => btn(main, t)));
ok("заявки: блок «Ждут решения по долгу» с причиной", /Ждут решения по долгу: 2/.test(tx()) && /больше лимита/.test(tx()) && !!btn(main, "Разрешить") && !!btn(main, "Отказать"));
ok("заявки: календарь месяца и день сегодня", tx().includes(U.monthTitle(U.monthOf(T))) && tx().includes(U.dayTitle(T)) && /Магазин «Пример 1»/.test(tx()) && !!btn(main, "Отгрузить"));
ok("заявки: в тексте нет null/undefined/NaN", clean(main), tx().match(/.{30}(null|undefined|NaN).{30}/));
await click(btn(main, "Разрешить"));
ok("«Разрешить»: заявка пошла в работу, ждёт решения одна", /Разрешено/.test(toastText()) && /Ждут решения по долгу: 1/.test(tx()), toastText());
await click(btn(main, "Завтра"));
ok("«Завтра»: день завтра, отменённая заявка внизу и серая", tx().includes(U.dayTitle(plus(1))) && main.all().some((n) => n.tagName === "TR" && /off/.test(n.className) && /отменена/.test(n.textContent)));
const accBtn = btns(main).filter((n) => n.textContent === "Принять");
ok("завтра: две новые заявки с кнопкой «Принять»", accBtn.length === 2, accBtn.length);
await click(accBtn[0]);
ok("«Принять» в строке: заявка принята, карточка не открылась", /Заявка принята/.test(toastText()) && overlays().length === 0, toastText());
// карточка заявки ИП «Пример 3» (три строки, одна без техкарты)
const row3 = main.all().find((n) => n.tagName === "TR" && /row/.test(n.className) && /ИП «Пример 3»/.test(n.textContent) && !/off/.test(n.className));
await click(row3);
ok("карточка заявки: строки, кто записал, действия по статусу", !!top() && /Заявка №/.test(top().textContent) && /Записал/.test(top().textContent)
  && ["Частично", "Перенос", "Править", "Отменить", "Закрыть"].every((t) => btn(top(), t)) && clean(top()), top() && top().textContent.slice(0, 200));
const canShip = btn(top(), "Отгрузить");
if (!canShip) {   // заявка ещё новая (приняли другую) - принимаем из карточки
  await click(btn(top(), "Принять"));
  await click(main.all().find((n) => n.tagName === "TR" && /row/.test(n.className) && /ИП «Пример 3»/.test(n.textContent) && !/off/.test(n.className)));
}
await click(btn(top(), "Отгрузить"));
ok("окно отгрузки: принятое подставлено, сумма посчитана", /Отгрузка: заявка №/.test(top().textContent) && top().all().filter((n) => n.tagName === "INPUT" && /^Отгружаем/.test(n.attrs["aria-label"] || "")).length === 3
  && /Сумма накладной/.test(top().textContent) && / ₸/.test(top().textContent));
const shipInputs = top().all().filter((n) => n.tagName === "INPUT" && /^Отгружаем/.test(n.attrs["aria-label"] || ""));
for (const i of shipInputs) i.value = "0";
await click(btn(top(), "Отгрузить и провести накладную"));
ok("отгрузка по нулям - понятная ошибка, окно не закрылось", /Отгружать нечего/.test(top().textContent));
shipInputs[0].value = "8"; shipInputs[1].value = "5"; shipInputs[2].value = "2";
await click(btn(top(), "Отгрузить и провести накладную"));
ok("отгружено: накладная в сообщении, открылась карточка с «Печать накладной»", /Отгружено: накладная № РН-\d{4}-\d{6}/.test(toastText()) && /Накладная № РН-/.test(top().textContent) && !!btn(top(), "Печать накладной"), toastText());
ok("отгрузка в минус склада: предупреждение в сообщении и в карточке", /Склад в минусе/.test(toastText()) && /на складе «Кухня \(пример\)» ушло в минус: Вареники с вишней, пачка 0,7 кг: -1; Манты с говядиной, пачка 0,7 кг: -2\. Проверьте, проведены ли за этот день производство и приход сырья/.test(top().textContent),
  top().textContent.slice(0, 300));
await click(btn(top(), "Печать накладной"));
ok("печать накладной: два экземпляра, отгруженные строки, «уп.»", printed.length === 1 && /Накладная № РН-\d{4}-\d{6} от/.test(printed[0]) && /БИН\/ИИН 000000000003/.test(printed[0]) && (printed[0].match(/экземпляр/g) || []).length === 2
  && /Манты с говядиной/.test(printed[0]) && /уп\./.test(printed[0]));
await click(btn(top(), "Оплата"));
ok("окно оплаты: сумма к оплате подставлена", /Оплата: заявка №/.test(top().textContent) && top().all().some((n) => n.tagName === "INPUT" && Number(n.value) > 0));
await click(btn(top(), "Записать оплату"));
ok("оплата записана, долг в сообщении, окна закрыты", /Оплата .* записана\. Долг покупателя теперь/.test(toastText()) && overlays().length === 0, toastText());
// частично и перенос - у заявки «Кафе «Пример 2»» (разрешённой)
const rowCafe = () => main.all().find((n) => n.tagName === "TR" && /row/.test(n.className) && /Кафе «Пример 2»/.test(n.textContent));
await click(rowCafe());
await click(btn(top(), "Частично"));
const pin = top().all().filter((n) => n.tagName === "INPUT" && /^Даём/.test(n.attrs["aria-label"] || ""));
pin[0].value = "3";
await click(btn(top(), "Сохранить"));
ok("частично без причины - просит причину", /Напишите причину/.test(top().textContent));
top().all().find((n) => n.tagName === "INPUT" && !n.attrs["aria-label"]).value = "пельменей мало";
await click(btn(top(), "Сохранить"));
ok("частично сохранено", /принята частично/.test(toastText()) && overlays().length === 0, toastText());
await click(rowCafe());
await click(btn(top(), "Перенос"));
const mvNote = top().all().find((n) => n.tagName === "INPUT" && n.attrs.type !== "date");
await click(btn(top(), "Перенести"));
ok("перенос без причины - просит причину", /причину переноса/.test(top().textContent));
mvNote.value = "магазин просил позже";
await click(btn(top(), "Перенести"));
ok("перенесено на следующий день", /перенесена на/.test(toastText()) && !rowCafe(), toastText());
// новая заявка из офиса
await click(btn(main, "+ Заявка"));
await settle();
const qtyInputs = () => top().all().filter((n) => n.tagName === "INPUT" && /^Пачек/.test(n.attrs["aria-label"] || ""));
ok("новая заявка: покупатели и прайс загрузились, выключенной позиции нет", /Новая оптовая заявка/.test(top().textContent) && qtyInputs().length === 7
  && !qtyInputs().some((n) => /Сырники/.test(n.attrs["aria-label"])) && top().all().filter((n) => n.tagName === "OPTION" && /ример/.test(n.textContent)).length === 4 && !/Закрыт/.test(top().textContent),
  { inputs: qtyInputs().length, buyers: top().all().filter((n) => n.tagName === "OPTION" && /Пример/.test(n.textContent)).map((n) => n.textContent) });
await click(btn(top(), "Сохранить"));
ok("новая заявка без покупателя - просит выбрать", /Выберите покупателя/.test(top().textContent));
const bsel = top().all().find((n) => n.tagName === "SELECT");
const priceCell = (title) => { const inp = qtyInputs().find((n) => n.attrs["aria-label"] === "Пачек: " + title); return inp && inp.parentNode.parentNode.childNodes[2].textContent; };
ok("новая заявка: без покупателя - общий прайс", priceCell("Пельмени говяжьи, пачка 0,7 кг") === O.money(2250) && priceCell("Вареники с вишней, пачка 0,7 кг") === O.money(2300),
  priceCell("Пельмени говяжьи, пачка 0,7 кг"));
bsel.value = "3"; bsel.dispatch("change");
ok("новая заявка: цены покупателя со своей скидкой 30%, своя цена позиции - для всех", priceCell("Пельмени говяжьи, пачка 0,7 кг") === O.money(2100)
  && priceCell("Вареники с вишней, пачка 0,7 кг") === O.money(2300) && /своя скидка 30%/.test(top().textContent), priceCell("Пельмени говяжьи, пачка 0,7 кг"));
bsel.value = "2"; bsel.dispatch("change");
await click(btn(top(), "Сохранить"));
ok("новая заявка без количества - просит вписать", /хотя бы у одной/.test(top().textContent));
const q0 = top().all().find((n) => n.tagName === "INPUT" && /^Пачек/.test(n.attrs["aria-label"] || ""));
q0.value = "30"; q0.dispatch("input");
ok("новая заявка: подсказка про лимит долга для собственника", /больше лимита/.test(top().textContent) && /запишется сразу, с вашим разрешением/.test(top().textContent)
  && /1 поз\., 30 уп\., около/.test(top().textContent));
await click(btn(top(), "Сохранить"));
ok("новая заявка сверх лимита у собственника записана сразу", /^Заявка №\d+ записана$/.test(toastText()) && /Ждут решения по долгу: 1/.test(tx()), toastText());
await click(btn(main, "Отказать"));
await click(btn(top(), "Отказать"));
ok("«Отказать» без причины - просит причину", /Напишите причину/.test(top().textContent));
top().all().find((n) => n.tagName === "INPUT").value = "сначала долг";
await click(btn(top(), "Отказать"));
ok("отказано", /Отказано/.test(toastText()) && !/Ждут решения по долгу/.test(tx()), toastText());

// вкладки
opt.setTab("buyers"); await settle();
ok("покупатели: таблица, дни словами, лимит, долг с днями, «Оплата долга»", /Кафе «Пример 2»/.test(tx()) && /вт, чт/.test(tx()) && /без лимита/.test(tx()) && /дн\./.test(tx())
  && !!btn(main, "Оплата долга") && /выключен/.test(tx()) && clean(main), tx().slice(0, 300));
await click(main.all().find((n) => n.tagName === "TR" && /row/.test(n.className) && /Магазин «Пример 1»/.test(n.textContent)));
ok("карточка покупателя: все поля", ["Название", "Адрес", "БИН/ИИН", "Контактное лицо", "Телефон", "Дни доставки", "Лимит долга", "Своя скидка", "Скидка акции", "Акция до", "Заметка", "ЭСФ"]
  .every((t) => top().textContent.includes(t)) && top().all().filter((n) => n.attrs.type === "checkbox").length === 9);
await click(btn(top(), "Сохранить"));
ok("покупатель сохранён", /Сохранено/.test(toastText()) && overlays().length === 0);
await click(btn(main, "+ Покупатель"));
await click(btn(top(), "Сохранить"));
ok("новый покупатель без названия - просит название", /Впишите название/.test(top().textContent));
const pdInput = top().all().filter((n) => n.tagName === "INPUT")[0];
pdInput.value = "Магазин «Новый»";
const own = top().all().find((n) => n.tagName === "INPUT" && /Своя скидка/.test(n.parentNode.textContent));
own.value = "100";
await click(btn(top(), "Сохранить"));
ok("своя скидка 100% - нельзя, как на сервере (0-99)", /от 0 до 99%/.test(top().textContent));
own.value = "";
top().all().find((n) => n.tagName === "INPUT" && /Скидка акции/.test(n.parentNode.textContent)).value = "10";
await click(btn(top(), "Сохранить"));
ok("новый покупатель с акцией без даты сохранён, акция - без срока", /добавлен/.test(toastText()) && overlays().length === 0 && /акция 10% без срока/.test(tx()), toastText());
opt.setTab("prices"); await settle();
ok("прайс: настройки, «нет техкарты», «своя», выключенные", /Настройки опта/.test(tx()) && /нет техкарты/.test(tx()) && /своя/.test(tx()) && /В опте 7 из 8/.test(tx()) && !!btn(main, "Изменить") && clean(main));
await click(btn(main, "Изменить"));
await settle();
ok("настройки: склады загружены (выключенный не предлагается)", top().all().some((n) => n.tagName === "SELECT") && /Кухня \(пример\)/.test(top().textContent) && !/Старый склад/.test(top().textContent));
const cut = top().all().find((n) => n.tagName === "INPUT" && n.attrs.placeholder === "16:00");
cut.value = "25:00";
await click(btn(top(), "Сохранить"));
ok("настройки: неверная отсечка - понятная ошибка", /время вида 16:00/.test(top().textContent));
cut.value = "15:30";
await click(btn(top(), "Сохранить"));
ok("настройки сохранены и видны", /Настройки опта сохранены/.test(toastText()) && /до 15:30/.test(tx()), toastText());
await click(main.all().find((n) => n.tagName === "TR" && /row/.test(n.className) && /Вареники с вишней/.test(n.textContent)));
ok("позиция прайса: формула и своя цена", /по формуле: 2 180 ₸|по формуле: 2 180 ₸/.test(top().textContent) && /Цена кассы Енешки/.test(top().textContent), top().textContent.slice(0, 300));
await click(btn(top(), "Сохранить"));
ok("позиция сохранена", /Сохранено/.test(toastText()));
opt.setTab("cash"); await settle();
const dayRow = main.all().find((n) => n.tagName === "TR" && n.textContent.startsWith(U.dayTitle(plus(-1))));
ok("деньги: собрано и сдано по дням, не сдано 2 000", !!dayRow && /2\s000 ₸/.test(dayRow.textContent) && /Итого/.test(tx()) && /Оплаты и сдача по дням/.test(tx()) && clean(main), dayRow && dayRow.textContent);
await click(btn(dayRow, "Принял от водителя"));
ok("«Принял от водителя»: не сданное подставлено", /Принял от водителя/.test(top().textContent) && top().all().some((n) => n.tagName === "INPUT" && n.value === "2000"));
await click(btn(top(), "Записать"));
ok("сдача записана", /Записано: принято/.test(toastText()) && !/2\s000 ₸\s*Принял/.test(main.all().find((n) => n.tagName === "TR" && n.textContent.startsWith(U.dayTitle(plus(-1)))).textContent), toastText());
await click(btns(main).find((n) => n.textContent === "Отменить"));
ok("отмена оплаты спрашивает причину", /Отменить оплату/.test(top().textContent));
top().all().find((n) => n.tagName === "INPUT").value = "записали дважды";
await click(btn(top(), "Отменить оплату"));
ok("оплата отменена", /Оплата отменена/.test(toastText()));
opt.setTab("report"); await settle();
ok("отчёт: открывается прошлой неделей", tx().includes("Опт за " + O.periodText(O.lastWeek(T).from, O.lastWeek(T).to)) && !!btn(main, "Эта неделя") && !!btn(main, "Печать"));
const dates = main.all().filter((n) => n.tagName === "INPUT" && n.attrs.type === "date");
dates[0].value = plus(-7); dates[0].dispatch("change"); await settle();
const dates2 = main.all().filter((n) => n.tagName === "INPUT" && n.attrs.type === "date");
dates2[1].value = plus(7); dates2[1].dispatch("change"); await settle();
ok("отчёт за две недели: итоги, по магазинам, позициям, группам, кг по дням, деньги водителя", ["Заявок", "Отгружено", "Вовремя", "Маржа", "Собрал водитель", "По магазинам", "По позициям",
  "По группам", "Производство и отгрузка опта по дням", "Не полностью", "Деньги водителя", "Новые магазины", "Не заказывали 2 недели"].every((t) => tx().includes(t)) && clean(main), tx().slice(0, 300));
ok("отчёт: «нет цены сырья» у позиции без техкарты", /нет цены сырья/.test(tx()));
await click(btn(main, "Печать"));
ok("отчёт: «Печать» печатает страницу", printCalls === 1);
opt.setTab("esf"); await settle();
const ed = main.all().filter((n) => n.tagName === "INPUT" && n.attrs.type === "date");
ed[0].value = plus(-10); ed[0].dispatch("change"); await settle();
const ed2 = main.all().filter((n) => n.tagName === "INPUT" && n.attrs.type === "date");
ed2[1].value = plus(10); ed2[1].dispatch("change"); await settle();
ok("ЭСФ: отгрузки покупателю с ЭСФ, не выписанные сверху", /ИП «Пример 3»/.test(tx()) && /не выписана/.test(tx()) && !!btn(main, "ЭСФ выписана") && clean(main));
await click(btn(main, "ЭСФ выписана"));
await click(btn(top(), "Отметить"));
ok("ЭСФ без номера - просит номер", /Впишите номер ЭСФ/.test(top().textContent));
top().all().find((n) => n.tagName === "INPUT").value = "ESF-KZ-0001";
await click(btn(top(), "Отметить"));
ok("ЭСФ отмечена, номер виден", /ЭСФ выписана/.test(toastText()) && /ESF-KZ-0001/.test(tx()) && !!btn(main, "Снять отметку"));
await click(btn(main, "Снять отметку"));
ok("отметка ЭСФ снята", /Отметка снята/.test(toastText()));
// блок опта в плане кухни
const box = document.createElement("div"); body.append(box);
await opt.kitchenBlock(box, plus(2));
ok("план кухни: что лепить, по группам, загрузка цеха словами договорённости", /Опт на этот день: что лепить/.test(box.textContent) && /По группам/.test(box.textContent)
  && /Пельмени и вареники в опте: [\d,]+ кг\. Мощность цеха - 45 кг в день на всё: опт, Енешку и буфеты/.test(box.textContent) && /Заявки:/.test(box.textContent) && clean(box), box.textContent.slice(0, 400));
const box2 = document.createElement("div"); body.append(box2);
await opt.kitchenBlock(box2, plus(40));
ok("план кухни: пустой день - тихая строка", /Оптовых заявок на этот день нет/.test(box2.textContent));
ok("после всех окон открытых окон не осталось", overlays().length === 0, overlays().map((o) => o.textContent.slice(0, 60)));

console.log(`\nИтог: ${pass} ok, ${fail} FAIL`);
process.exit(fail ? 1 : 0);
