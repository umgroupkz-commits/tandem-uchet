// Опт (0083): чистые функции страницы водителя opt.html - даты с отсечкой, деньги, количества, статусы заявок,
// маршрут дня, группировка заявок по дням, поиск по прайсу и магазинам. Без DOM и без импортов: их проверяет
// node tools/opt-unit.mjs.

// ---------------------------------------------------------------- даты
// «Сегодня» и «сейчас» по Казахстану (UTC+5): сервер считает дни и отсечку по местному времени, а телефон может стоять
// в другом поясе.
export const kzNowDate = (ms = Date.now()) => new Date(ms + 5 * 3600e3);
export const kzToday = (ms) => kzNowDate(ms).toISOString().slice(0, 10);
export const kzTime = (ms) => kzNowDate(ms).toISOString().slice(11, 16);
// Время записи (ISO с поясом) -> «HH:MM» по Казахстану.
export function kzHm(iso) {
  if (!iso) return "";
  const t = new Date(iso).getTime();
  return Number.isFinite(t) ? kzTime(t) : "";
}
export const addDays = (iso, n) => { const d = new Date(iso + "T12:00:00Z"); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
export const ddmm = (iso) => (iso ? String(iso).slice(8, 10) + "." + String(iso).slice(5, 7) : "");
const MONTHS_GEN = ["января", "февраля", "марта", "апреля", "мая", "июня", "июля", "августа", "сентября", "октября", "ноября", "декабря"];
const WEEKDAYS = ["воскресенье", "понедельник", "вторник", "среда", "четверг", "пятница", "суббота"];
export const WD_SHORT = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"];
// Номер дня недели как у сервера: 1 = понедельник … 7 = воскресенье.
export const isoWeekday = (iso) => ((new Date(iso + "T12:00:00Z").getUTCDay() + 6) % 7) + 1;
export function dayTitle(iso) { const d = new Date(iso + "T12:00:00Z"); return d.getUTCDate() + " " + MONTHS_GEN[d.getUTCMonth()] + ", " + WEEKDAYS[d.getUTCDay()]; }
// Заголовок дня в списке заявок: «Сегодня, 11 декабря» / «Завтра, …» / «Вчера, …» / «14 декабря, понедельник».
export function dayHead(iso, today) {
  if (!iso) return "Без даты";
  const d = new Date(iso + "T12:00:00Z"), short = d.getUTCDate() + " " + MONTHS_GEN[d.getUTCMonth()];
  if (iso === today) return "Сегодня, " + short;
  if (iso === addDays(today, 1)) return "Завтра, " + short;
  if (iso === addDays(today, -1)) return "Вчера, " + short;
  return dayTitle(iso);
}
// «Пятница, 11 декабря» - для шапки.
export function longDate(iso) {
  const d = new Date(iso + "T12:00:00Z"), w = WEEKDAYS[d.getUTCDay()];
  return w[0].toUpperCase() + w.slice(1) + ", " + d.getUTCDate() + " " + MONTHS_GEN[d.getUTCMonth()];
}
// Время «HH:MM» -> минуты; мусор -> null.
export function minutesOf(t) {
  const m = /^(\d{1,2}):(\d{2})/.exec(String(t || "").trim());
  if (!m) return null;
  const h = Number(m[1]), mi = Number(m[2]);
  return h > 23 || mi > 59 ? null : h * 60 + mi;
}
// Минуты -> «HH:MM» (больше суток - 23:59: дальше полуночи часы сервера не двигаем).
export function hmOf(min) {
  const m = Math.max(0, Math.min(23 * 60 + 59, Math.floor(Number(min) || 0)));
  return String(Math.floor(m / 60)).padStart(2, "0") + ":" + String(m % 60).padStart(2, "0");
}
// Время сервера сейчас: «now» из ответа плюс минуты, прошедшие с того ответа (страница может висеть открытой часами).
export function serverNow(now, loadedAt, ms = Date.now()) {
  const n = minutesOf(now);
  return n === null ? null : hmOf(n + Math.max(0, (ms - loadedAt) / 60000));
}
// Заявки на завтра принимаются до отсечки (16:00 по умолчанию). Неразборчивое время - не запрещаем: решит сервер.
export function tomorrowOpen(now, cutoff) {
  const n = minutesOf(now), c = minutesOf(cutoff);
  return n === null || c === null ? true : n < c;
}
// День заявки по умолчанию: до отсечки - завтра, после - послезавтра.
export const defaultDate = (today, now, cutoff) => addDays(today, tomorrowOpen(now, cutoff) ? 1 : 2);
// Ближайший день доставки магазина не раньше from (дней нет - from).
export function nextDeliveryDate(days, from) {
  if (!Array.isArray(days) || !days.length || !from) return from;
  for (let k = 0; k < 7; k++) { const d = addDays(from, k); if (days.includes(isoWeekday(d))) return d; }
  return from;
}
export const MAX_DAYS = 30;
// Проверка дня до отправки (последнее слово - за сервером): сегодня можно (из того, что есть), завтра - до отсечки,
// не дальше 30 дней.
export function dateError(date, today, now, cutoff) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(String(date || ""))) return "Выберите день";
  if (date < today) return "Этот день уже прошёл";
  if (date > addDays(today, MAX_DAYS)) return "Заявку можно записать не дальше чем на " + MAX_DAYS + " дней вперёд";
  if (date === addDays(today, 1) && !tomorrowOpen(now, cutoff)) return "Заявки на завтра принимались до " + (cutoff || "16:00") + ". Выберите послезавтра или сегодня - из того, что есть на складе";
  return null;
}
// Подсказка под полем дня (не ошибка).
export function dateHint(date, today, cutoff) {
  if (date === today) return "Сегодня - только из того, что есть на складе";
  if (date === addDays(today, 1)) return "Заявки на завтра - до " + (cutoff || "16:00");
  return "";
}

// ---------------------------------------------------------------- числа и деньги
// Число из поля: пробелы (и неразрывные) убираем, запятая = точка; пусто и мусор -> NaN.
export function num(v) {
  if (typeof v === "number") return v;
  const s = String(v ?? "").replace(/[\s  ]/g, "").replace(",", ".");
  return s === "" || !/^-?(\d+(\.\d*)?|\.\d+)$/.test(s) ? NaN : Number(s);
}
// Количество пачек: только целое число от нуля; иначе NaN. Пустое поле - 0 (позиции нет в заявке).
export function qtyInt(v) {
  if (String(v ?? "").trim() === "") return 0;
  const n = num(v);
  return Number.isInteger(n) && n >= 0 ? n : NaN;
}
export const MAX_QTY = 9999;
// Сумма оплаты: больше нуля, не больше двух знаков после запятой; иначе NaN.
export function amountOf(v) {
  const n = num(v);
  return Number.isFinite(n) && n > 0 && Math.abs(Math.round(n * 100) - n * 100) < 1e-6 ? n : NaN;
}
// Сумма строки как в базе: до копеек.
export const lineSum = (qty, price) => Math.round(Number(qty) * Number(price) * 100) / 100;
// Группы по три цифры через неразрывный пробел, копейки - через запятую (только если есть).
export function grouped(n) {
  const v = Math.round(Number(n) * 100) / 100;
  if (!Number.isFinite(v)) return "";
  const neg = v < 0, a = Math.abs(v), int = Math.floor(a + 1e-9), frac = Math.round((a - int) * 100);
  const s = String(int).replace(/\B(?=(\d{3})+(?!\d))/g, " ");
  return (neg ? "-" : "") + s + (frac ? "," + String(frac).padStart(2, "0") : "");
}
export const money = (n) => (n === null || n === undefined || n === "" || !Number.isFinite(Number(n)) ? "" : grouped(n) + " ₸");
// Склонение: plural(3, ["пачка", "пачки", "пачек"]) -> «пачки».
export function plural(n, forms) {
  const a = Math.abs(Math.trunc(Number(n))) % 100, b = a % 10;
  if (a > 10 && a < 20) return forms[2];
  if (b === 1) return forms[0];
  if (b >= 2 && b <= 4) return forms[1];
  return forms[2];
}
export const count = (n, forms) => grouped(n) + " " + plural(n, forms);
export const PACK_FORMS = ["пачка", "пачки", "пачек"];
export const ORDER_FORMS = ["заявка", "заявки", "заявок"];
export const DAY_FORMS = ["день", "дня", "дней"];
// Вес пачки в подписи: 0.7 -> «пачка 0,7 кг».
export const packLabel = (kg) => (Number(kg) > 0 ? "пачка " + String(Number(kg)).replace(".", ",") + " кг" : "пачка");

// ---------------------------------------------------------------- ответы сервера
// Неверный (или сменённый) код: шлюз отвечает «Нет доступа», вход - «Неверный код».
export const noAccess = (r) => !!r && r.ok === false && (r.error === "Нет доступа" || r.error === "Неверный код");
// Текст отказа для человека: message, иначе error, если это не код вида 'validation'.
export function errText(r) {
  if (r && r.message) return String(r.message);
  if (r && typeof r.error === "string" && r.error && !/^[a-z_]+$/.test(r.error)) return r.error;
  return "Не получилось - повторите";
}

// ---------------------------------------------------------------- телефон
// Цифры номера в виде 7XXXXXXXXXX; «8…» и номер без кода страны приводятся к 7.
export function phoneDigits(v) {
  let d = String(v || "").replace(/\D/g, "");
  if (d.length === 11 && d[0] === "8") d = "7" + d.slice(1);
  if (d.length === 10) d = "7" + d;
  return d;
}
export const phoneOk = (v) => phoneDigits(v).length === 11;
export function phoneView(v) {
  const d = phoneDigits(v);
  return d.length === 11 ? "+" + d[0] + " " + d.slice(1, 4) + " " + d.slice(4, 7) + " " + d.slice(7, 9) + " " + d.slice(9) : String(v || "").trim();
}
export function telHref(v) { const d = phoneDigits(v); return d.length === 11 ? "tel:+" + d : ""; }

// ---------------------------------------------------------------- статусы
export const STATUS_NAMES = { hold: "ждёт решения по долгу", new: "новая", accepted: "принята", partial: "частично", shipped: "отгружена", cancelled: "отменена" };
const STATUS_KIND = { hold: "warn", new: "", accepted: "ok", partial: "warn", shipped: "ok", cancelled: "bad" };
// Подпись и цвет значка статуса: подпись - с сервера, если пришла.
export function statusInfo(o) {
  const s = (o && o.status) || "new";
  return { text: (o && o.status_name) || STATUS_NAMES[s] || s, kind: STATUS_KIND[s] ?? "" };
}
export const PAY_NAMES = { paid: "оплачено", part: "оплачено частично", debt: "в долг" };
// Значок оплаты - только у отгруженной: «не оплачено» / «оплачено частично» / «оплачено» / «в долг».
export function payInfo(o) {
  if (!o || o.status !== "shipped") return null;
  const p = o.pay_status;
  if (!p) return { text: "не оплачено", kind: "bad" };
  return { text: o.pay_status_name || PAY_NAMES[p] || p, kind: p === "paid" ? "ok" : p === "part" ? "warn" : "bad" };
}
// Кнопка «Оплачено» - у отгруженной, пока не оплачена целиком (и у отданной в долг: долг принесли).
export const canPay = (o) => !!o && o.status === "shipped" && o.pay_status !== "paid";
// «В долг» - у отгруженной, по которой ещё ничего не записано (договорённость: «отгружена, оплаты нет»).
export const canDebt = (o) => !!o && o.status === "shipped" && !o.pay_status;
// Править и отменять с телефона можно, пока заведующая не взяла заявку в работу.
export const canEdit = (o) => !!o && (o.status === "hold" || o.status === "new");
export const canCancel = canEdit;
// Сумма заявки для глаз: отгружено, иначе принято, иначе заказано.
export const orderSum = (o) => Number((o && (o.shipped_total ?? o.accepted_total ?? o.total)) || 0);
// Сумма к оплате по заявке: отгружено (или принято, или заказано) минус уже оплаченное, не меньше нуля.
export function payDefault(o) {
  if (!o) return 0;
  return Math.max(0, Math.round((orderSum(o) - Number(o.paid || 0)) * 100) / 100);
}
// «перенос на 15.12» - если заведующая перенесла день.
export const movedText = (o) => (o && o.moved && o.plan_date ? "перенос на " + ddmm(o.plan_date) : "");
// Количество строки: заказано, а если приняли или отгрузили другое - «10 → 8».
export function lineQty(l) {
  const q = Number(l.qty), a = l.accepted_qty == null ? null : Number(l.accepted_qty), s = l.shipped_qty == null ? null : Number(l.shipped_qty);
  const last = s ?? a;
  return last !== null && last !== q ? grouped(q) + " → " + grouped(last) : grouped(q);
}
// Коротко о составе: «Пельмени с говядиной ×10, Манты ×5 и ещё 2».
export function orderSummary(o, max = 3) {
  const ls = (o && o.lines) || [];
  const parts = ls.slice(0, max).map((l) => (l.title || l.item_code) + " ×" + grouped(l.qty));
  return parts.join(", ") + (ls.length > max ? " и ещё " + (ls.length - max) : "");
}
// Сохранённая заявка отличается от отправленной (повтор uid вернул заявку, записанную раньше с другим составом).
export function linesDiffer(sent, order) {
  const a = new Map((sent || []).map((l) => [String(l.item_code), Number(l.qty)]));
  const b = new Map(((order && order.lines) || []).map((l) => [String(l.item_code), Number(l.qty)]));
  if (a.size !== b.size) return true;
  for (const [k, q] of a) if (b.get(k) !== q) return true;
  return false;
}

// ---------------------------------------------------------------- заявки по дням, маршрут
// Ближайшие дни сверху (сегодня и дальше по возрастанию), прошедшие - ниже, от вчера назад.
export function groupByDay(orders, today) {
  const by = new Map();
  for (const o of orders || []) {
    const d = o.plan_date || o.want_date || "";
    if (!by.has(d)) by.set(d, []);
    by.get(d).push(o);
  }
  const days = [...by.keys()].sort((a, b) => {
    const fa = a >= today, fb = b >= today;
    if (fa !== fb) return fa ? -1 : 1;
    return fa ? (a < b ? -1 : a > b ? 1 : 0) : (a > b ? -1 : a < b ? 1 : 0);
  });
  // Внутри дня: отменённые - в конце, остальные по номеру.
  return days.map((d) => {
    const list = by.get(d).slice().sort((x, y) => ((x.status === "cancelled") - (y.status === "cancelled")) || (Number(x.no ?? x.id) - Number(y.no ?? y.id)));
    return { date: d, orders: list, total: Math.round(list.filter((o) => o.status !== "cancelled").reduce((s, o) => s + orderSum(o), 0) * 100) / 100 };
  });
}
// Заявки магазина для его карточки: не отгруженные и не отменённые (и просроченные - их тоже надо довезти) и
// отгруженные без полной оплаты. По дню, затем по номеру.
export function buyerOrders(orders, buyerId) {
  return (orders || []).filter((o) => o.buyer_id === buyerId && ((o.status !== "shipped" && o.status !== "cancelled") || canPay(o)))
    .sort((a, b) => (a.plan_date < b.plan_date ? -1 : a.plan_date > b.plan_date ? 1 : Number(a.no ?? a.id) - Number(b.no ?? b.id)));
}
const byName = (a, b) => String(a.name || "").localeCompare(String(b.name || ""), "ru");
// Маршрут дня: магазины, у которых сегодня день доставки, и те, кому сегодня везём заявку (extra - только из-за
// заявки), остальные - отдельно. Сверху - кому сегодня есть что везти, дальше по названию.
export function routeSplit(buyers, today, orders) {
  const planned = new Set((orders || []).filter((o) => o.plan_date === today && ["new", "accepted", "partial"].includes(o.status)).map((o) => o.buyer_id));
  const t = [], rest = [], extra = new Set();
  for (const b of buyers || []) {
    const day = b.today === true || (b.today === undefined && !!today && Array.isArray(b.days) && b.days.includes(isoWeekday(today)));
    if (day) t.push(b);
    else if (planned.has(b.id)) { t.push(b); extra.add(b.id); }
    else rest.push(b);
  }
  t.sort((a, b) => (planned.has(b.id) - planned.has(a.id)) || byName(a, b));
  return { today: t, rest: rest.sort(byName), extra, planned };
}
export const daysText = (days) => (Array.isArray(days) && days.length ? days.slice().sort((a, b) => a - b).map((d) => WD_SHORT[d - 1]).filter(Boolean).join(", ") : "");
// Сверх лимита: долг + заявка больше лимита (лимита нет - никогда).
export function overLimit(debt, total, limit) {
  if (limit === null || limit === undefined || limit === "") return false;
  return Number(debt || 0) + Number(total || 0) > Number(limit);
}
// Цвет долга: больше лимита - красный, просто долг - жёлтый, нет долга - зелёный.
export function debtKind(debt, limit) {
  const d = Number(debt || 0);
  if (d <= 0) return "ok";
  if (limit !== null && limit !== undefined && limit !== "" && d > Number(limit)) return "bad";
  return "warn";
}
const norm = (s) => String(s || "").toLowerCase().replace(/ё/g, "е").replace(/[«»"]/g, "").replace(/\s+/g, " ").trim();
// Поиск магазина: каждое слово - в названии, адресе или контакте; цифры - ещё и в телефоне.
export function searchBuyers(buyers, q) {
  const words = norm(q).split(" ").filter(Boolean);
  if (!words.length) return (buyers || []).slice();
  return (buyers || []).filter((b) => {
    const hay = norm([b.name, b.address, b.contact].join(" ")), tel = String(b.phone || "").replace(/\D/g, "");
    return words.every((w) => hay.includes(w) || (/^\d{3,}$/.test(w) && tel.includes(w)));
  });
}
// Новый магазин: название обязательно, телефон - если указан, то целиком.
export function buyerFormError(f) {
  if (String(f.name || "").trim().length < 2) return "Напишите название магазина";
  if (String(f.phone || "").trim() && !phoneOk(f.phone)) return "Проверьте телефон: нужно 10 или 11 цифр, например 8 701 123 45 67";
  return null;
}

// ---------------------------------------------------------------- прайс и корзина
// Поиск по названию (каждое слово запроса - в названии, названии в учёте или группе), фильтр по группе.
export function filterItems(items, q, grp) {
  const words = norm(q).split(" ").filter(Boolean);
  return (items || []).filter((x) => (!grp || x.grp === grp) && words.every((w) => norm(x.title + " " + (x.name || "") + " " + (x.grp || "")).includes(w)));
}
// Группы прайса в порядке первого появления (сервер отдаёт прайс уже упорядоченным).
export function groupsOf(items) {
  const out = [];
  for (const x of items || []) if (x.grp && !out.includes(x.grp)) out.push(x.grp);
  return out;
}
// Корзина: Map(item_code -> qty). Итог - по ценам прайса; позиции, которых в прайсе нет, в итог не входят.
export function cartTotal(cart, prices) {
  const by = new Map((prices || []).map((p) => [String(p.item_code), p]));
  let s = 0;
  for (const [code, q] of cart || []) {
    const p = by.get(String(code));
    if (p && Number(q) > 0) s += lineSum(q, p.price);
  }
  return Math.round(s * 100) / 100;
}
export const cartLines = (cart) => [...(cart || [])].filter(([, q]) => Number(q) > 0).map(([item_code, qty]) => ({ item_code, qty: Number(qty) }));
export const cartCount = (cart) => cartLines(cart).reduce((s, l) => s + l.qty, 0);
// Позиции корзины, которых нет в прайсе (выключили из опта или нет у этого магазина).
export function cartMissing(cart, prices) {
  const have = new Set((prices || []).map((p) => String(p.item_code)));
  return cartLines(cart).filter((l) => !have.has(String(l.item_code)));
}
// Ошибка формы заявки до отправки (сервер всё равно проверит).
export function formError(f, today, now, cutoff) {
  if (!f.buyer_id) return "Выберите магазин";
  const d = dateError(f.date, today, now, cutoff);
  if (d) return d;
  if (!cartLines(f.cart).length) return "Добавьте хотя бы одну позицию";
  return null;
}

// ---------------------------------------------------------------- деньги водителя
export const METHOD_NAMES = { cash: "наличные", kaspi: "Kaspi", transfer: "перевод" };
export const methodName = (m) => METHOD_NAMES[m || "cash"] || m;
// Сводка дня: сколько собрал каждым способом, сколько сдал и сколько ещё сдать наличными.
export function cashSummary(c) {
  const col = (c && c.collected) || {};
  const cash = Number(col.cash || 0), kaspi = Number(col.kaspi || 0), transfer = Number(col.transfer || 0), handed = Number((c && c.handed) || 0);
  const toHand = c && c.to_hand != null ? Number(c.to_hand) : Math.round((cash - handed) * 100) / 100;
  return { cash, kaspi, transfer, handed, toHand, total: Math.round((cash + kaspi + transfer) * 100) / 100 };
}
