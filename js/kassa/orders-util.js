// Предзаказы (0081): чистые функции модуля заказов клиентов - календарь, телефон, форма заказа, кнопки статусов,
// лист «Что приготовить» для печати. Без DOM и без импортов: их проверяет node tools/predzakazy-unit.mjs.

// ---------------------------------------------------------------- даты
// «Сегодня» по Казахстану (UTC+5): сервер считает дни по местному времени, а планшет может стоять в другом поясе.
export const kzToday = () => new Date(Date.now() + 5 * 3600e3).toISOString().slice(0, 10);
export const addDays = (iso, n) => { const d = new Date(iso + "T12:00:00Z"); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
export const monthOf = (iso) => String(iso).slice(0, 7);
export function addMonth(month, k) {
  const [y, m] = month.split("-").map(Number), t = y * 12 + (m - 1) + k;
  return Math.floor(t / 12) + "-" + String((t % 12) + 1).padStart(2, "0");
}
export const ddmm = (iso) => String(iso).slice(8, 10) + "." + String(iso).slice(5, 7);
const MONTHS = ["январь", "февраль", "март", "апрель", "май", "июнь", "июль", "август", "сентябрь", "октябрь", "ноябрь", "декабрь"];
const MONTHS_GEN = ["января", "февраля", "марта", "апреля", "мая", "июня", "июля", "августа", "сентября", "октября", "ноября", "декабря"];
const WEEKDAYS = ["воскресенье", "понедельник", "вторник", "среда", "четверг", "пятница", "суббота"];
export const WD_SHORT = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"];
export function monthTitle(month) { const [y, m] = month.split("-").map(Number); return MONTHS[m - 1][0].toUpperCase() + MONTHS[m - 1].slice(1) + " " + y; }
export function dayTitle(iso) { const d = new Date(iso + "T12:00:00Z"); return d.getUTCDate() + " " + MONTHS_GEN[d.getUTCMonth()] + ", " + WEEKDAYS[d.getUTCDay()]; }

// Сетка месяца с понедельника: недели по 7 дней; дни соседних месяцев - inMonth:false (по ним тоже можно нажать).
export function monthGrid(month) {
  const [y, m] = month.split("-").map(Number);
  const shift = (new Date(Date.UTC(y, m - 1, 1)).getUTCDay() + 6) % 7;   // понедельник = 0
  const days = new Date(Date.UTC(y, m, 0)).getUTCDate();
  const start = Date.UTC(y, m - 1, 1 - shift), out = [];
  for (let w = 0; w < Math.ceil((shift + days) / 7); w++) {
    const row = [];
    for (let k = 0; k < 7; k++) {
      const x = new Date(start + (w * 7 + k) * 86400e3), iso = x.toISOString().slice(0, 10);
      row.push({ date: iso, day: x.getUTCDate(), inMonth: iso.slice(0, 7) === month });
    }
    out.push(row);
  }
  return out;
}
// Клетки календаря с числами дня из corder_month (days:[{date, n, sum, new, wait}]).
export function calCells(month, days, today, sel) {
  const by = new Map((days || []).map((d) => [d.date, d]));
  return monthGrid(month).map((w) => w.map((c) => {
    const d = by.get(c.date) || {};
    return { ...c, n: Number(d.n) || 0, sum: Number(d.sum) || 0, new: Number(d.new) || 0, wait: Number(d.wait) || 0,
      today: c.date === today, sel: c.date === sel, past: c.date < today };
  }));
}
// «3 заказа», «1 заказ», «5 заказов»
export function ordersWord(n) {
  const a = Math.abs(n) % 100, b = a % 10;
  return n + " " + (a > 10 && a < 20 ? "заказов" : b === 1 ? "заказ" : b >= 2 && b <= 4 ? "заказа" : "заказов");
}

// ---------------------------------------------------------------- деньги и количество
export const money = (n) => (Math.round(Number(n || 0) * 100) / 100).toLocaleString("ru-RU") + " ₸";
// Количество, как его пишут люди: «1,5», «1.5», «2». Мусор - NaN (а не первые цифры).
export const qtyOf = (v) => { const t = String(v ?? "").replace(/[\s  ]/g, "").replace(",", "."); return /^\d+(\.\d+)?$/.test(t) ? Number(t) : NaN; };
export const qtyStr = (n) => String(Math.round(Number(n) * 1000) / 1000).replace(".", ",");
// Сумма строки - как в базе: round(round(qty, 3) * price, 2), половина вверх.
export const lineSum = (qty, price) => Math.floor((Math.round(Number(qty) * 1000) * Math.round(Number(price) * 100) + 500) / 1000) / 100;
export const linesTotal = (lines) => Math.round(lines.reduce((s, l) => s + (qtyOf(l.qty) > 0 ? lineSum(qtyOf(l.qty), l.price) : 0), 0) * 100) / 100;

// ---------------------------------------------------------------- телефон
// Как сервер: «8 701 …» и «701 …» (10 цифр) - это 7701…; «+7 701 …» остаётся.
export function phoneDigits(raw) {
  let d = String(raw || "").replace(/\D/g, "");
  if (d.length === 11 && d[0] === "8") d = "7" + d.slice(1);
  else if (d.length === 10) d = "7" + d;
  return d;
}
export const phoneOk = (raw) => { const d = phoneDigits(raw); return d.length >= 11 && d.length <= 15; };
export function phoneView(digits) {
  const d = String(digits || "").replace(/\D/g, "");
  if (d.length === 11 && d[0] === "7") return `+7 ${d.slice(1, 4)} ${d.slice(4, 7)} ${d.slice(7, 9)} ${d.slice(9)}`;
  return d ? "+" + d : "";
}
export const telHref = (digits) => "tel:+" + String(digits || "").replace(/\D/g, "");

// ---------------------------------------------------------------- поиск по меню заказов
export const norm = (s) => String(s || "").toLowerCase().replace(/ё/g, "е").replace(/[^a-zа-яәғқңөұүһі0-9]+/g, " ").trim();
// Строки меню (cmenu_point_list): пустой запрос - всё меню по разделам; иначе - где есть все слова, сначала те, что
// начинаются с первого слова («сет» - это «Сет Дастархан», а не «Набор ... сет»).
export function menuSearch(rows, q, limit = 40) {
  const words = norm(q).split(" ").filter(Boolean);
  const hay = (r) => norm(r.title_ru) + " " + norm(r.item_name) + " " + norm(r.section);
  if (!words.length) return rows.slice(0, limit);
  const at = (r) => { const i = norm(r.title_ru).indexOf(words[0]); return i < 0 ? 999 : i; };
  return rows.filter((r) => words.every((w) => hay(r).includes(w))).sort((a, b) => at(a) - at(b)).slice(0, limit);
}

// ---------------------------------------------------------------- форма заказа
// f = {client_name, client_phone, for_date, ready_by, kind, address, comment, prepay, lines:[{item_code, title, unit, qty, price}]}
export const PREPAY = [["none", "без предоплаты"], ["wait", "ждёт предоплаты"], ["paid", "предоплата получена"]];
export function formError(f, { isNew = true } = {}) {
  if (!String(f.client_name || "").trim()) return "Впишите имя клиента";
  if (!phoneOk(f.client_phone)) return "Телефон клиента - 10 или 11 цифр, например 8 701 123 45 67";
  if (!/^\d{4}-\d{2}-\d{2}$/.test(f.for_date || "")) return "Выберите дату заказа";
  if (!/^\d{2}:\d{2}$/.test(f.ready_by || "")) return "Укажите, к какому часу";
  if (f.kind !== "pickup" && f.kind !== "delivery") return "Выберите: самовывоз или доставка";
  if (f.kind === "delivery" && !String(f.address || "").trim()) return "Для доставки нужен адрес";
  if (!f.lines || !f.lines.length) return "Добавьте в заказ хотя бы одну позицию";
  for (const l of f.lines) {
    const q = qtyOf(l.qty);
    if (!(q > 0)) return `Количество «${l.title}» - число больше нуля`;
    if (l.unit !== "кг" && q !== Math.trunc(q)) return `«${l.title}» - только целым числом`;
  }
  if (isNew && !PREPAY.some(([k]) => k === f.prepay)) return "Выберите, как с предоплатой";
  return null;
}
export function newPayload(f, uid) {
  return { uid, client_name: String(f.client_name).trim(), client_phone: phoneDigits(f.client_phone), kind: f.kind,
    address: f.kind === "delivery" ? String(f.address || "").trim() : "", for_date: f.for_date, ready_by: f.ready_by,
    comment: String(f.comment || "").trim(), prepay: f.prepay,
    lines: f.lines.map((l) => ({ item_code: l.item_code, qty: qtyOf(l.qty) })) };
}
// Правка ручного заказа: на сервер - только изменённое. Состав - целиком, если поменялась хоть одна строка
// (прежние строки сервер оставляет по цене, по которой заказ приняли).
export function editPayload(o, f) {
  const out = {};
  const lines = f.lines.map((l) => ({ item_code: l.item_code, qty: qtyOf(l.qty) }));
  const was = new Map((o.lines || []).map((l) => [l.item_code, Number(l.qty)]));
  if (lines.length !== (o.lines || []).length || lines.some((l) => !was.has(l.item_code) || Math.abs(l.qty - was.get(l.item_code)) > 1e-9)) out.lines = lines;
  if (f.for_date !== o.for_date) out.for_date = f.for_date;
  if (f.ready_by !== o.ready_by) out.ready_by = f.ready_by;
  if (f.kind !== o.kind) out.kind = f.kind;
  if (f.kind === "delivery" && String(f.address || "").trim() !== String(o.address || "").trim()) out.address = String(f.address || "").trim();
  if (String(f.comment || "").trim() !== String(o.comment || "").trim() && String(f.comment || "").trim()) out.comment = String(f.comment).trim();
  if (String(f.client_name || "").trim() !== String(o.client_name || "").trim()) out.client_name = String(f.client_name).trim();
  if (phoneDigits(f.client_phone) !== String(o.client_phone || "")) out.client_phone = phoneDigits(f.client_phone);
  return out;
}

// ---------------------------------------------------------------- кнопки статусов
// Заказ бота: прежняя цепочка (клиент получает сообщения на каждом шаге). Ручной заказ (0081): выдача в одно касание.
export const BOT_NEXT = {
  new: [["confirmed", "Подтвердить"], ["awaiting_prepay", "С предоплатой"], ["rejected", "Отказать"]],
  awaiting_prepay: [["paid", "Оплата пришла"], ["cancelled", "Отменить"]],
  paid: [["cooking", "Готовится"], ["cancelled", "Отменить"]],
  confirmed: [["cooking", "Готовится"], ["cancelled", "Отменить"]],
  cooking: [["assembled", "Собран"], ["cancelled", "Отменить"]],
  assembled: [["handed_to_courier", "Передан курьеру"], ["awaiting_pickup", "Ждёт клиента"], ["cancelled", "Отменить"]],
  handed_to_courier: [["on_the_way", "В пути"], ["delivered", "Доставлен"], ["not_collected", "Не доставлено"]],
  on_the_way: [["delivered", "Доставлен"], ["not_collected", "Не доставлено"]],
  awaiting_pickup: [["issued", "Выдан"], ["not_collected", "Не забрали"]],
};
const HANDOVER = [["issued", "Выдан"], ["handed_to_courier", "Передан курьеру"], ["cancelled", "Отменить"]];
export const MANUAL_NEXT = {
  awaiting_prepay: [["paid", "Оплата пришла"], ["cancelled", "Отменить"]],
  paid: HANDOVER, confirmed: HANDOVER, cooking: HANDOVER, assembled: HANDOVER,
  awaiting_pickup: [["issued", "Выдан"], ["not_collected", "Не забрали"]],
  handed_to_courier: [["delivered", "Доставлен"], ["not_collected", "Не доставлено"]],
  on_the_way: [["delivered", "Доставлен"], ["not_collected", "Не доставлено"]],
};
export const OPEN = new Set(Object.keys(BOT_NEXT));
export const REASON = new Set(["rejected", "cancelled", "not_collected"]);
export const PAYTO = new Set(["delivered", "issued"]);
export const isManual = (o) => o.channel === "manual";
// noIssue - страница заказов у точки с кассой: выдачу и оплату пробивают на кассе (там чек).
export function nextMoves(o, { noIssue = false } = {}) {
  const list = (isManual(o) && MANUAL_NEXT[o.status]) || BOT_NEXT[o.status] || [];
  return list.filter(([to]) => !(o.kind === "pickup" && to === "handed_to_courier")
    && !(o.kind === "delivery" && (to === "awaiting_pickup" || to === "issued"))
    && !(noIssue && PAYTO.has(to)));
}
// Выдачу спрятали (noIssue), а заказ до неё дошёл - подсказка «пробивайте на кассе».
export const issueHidden = (o, { noIssue = false } = {}) => noIssue
  && ((isManual(o) && MANUAL_NEXT[o.status]) || BOT_NEXT[o.status] || []).some(([to]) => PAYTO.has(to));
export const canEdit = (o) => ["new", "awaiting_prepay", "paid", "confirmed"].includes(o.status);
// Причины одним касанием (вписываются в поле, текст можно поправить).
export function quickReasons(o, to) {
  if (to === "not_collected") return o.kind === "delivery" ? ["Не было дома", "Клиент отказался"] : ["Не пришёл", "Не дозвонились"];
  if (isManual(o)) return ["Клиент отказался", "Не забрал", "Записали по ошибке"];
  return [];
}

// ---------------------------------------------------------------- день
export const ACTIVE = (o) => o.status !== "rejected" && o.status !== "cancelled";
export function daySum(orders) {
  const a = (orders || []).filter(ACTIVE);
  return { n: a.length, sum: Math.round(a.reduce((s, o) => s + Number(o.total || 0), 0) * 100) / 100 };
}
export const linesText = (lines) => (lines || []).map((l) => `${l.title} - ${qtyStr(l.qty)} ${l.unit}`).join(", ");

// Лист на печать: «Что приготовить» и заказы дня (с телефонами - он для магазина). prep = {items, sets}.
const esc = (s) => String(s ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
export function prepTableRows(prep) {
  return ((prep && prep.items) || []).map((x) => ({ name: x.name, unit: x.unit || "", qty: qtyStr(x.qty),
    in_sets: Number(x.in_sets) > 0 ? qtyStr(x.in_sets) : "", no_chart: !!x.no_chart }));
}
export function dayPrintHtml({ date, point = "", orders = [], prep = null }) {
  const s = daySum(orders), rows = prepTableRows(prep), sets = (prep && prep.sets) || [];
  const prepHtml = rows.length ? `<table><tr><th>Позиция</th><th>Ед.</th><th class="n">Всего</th><th class="n">из них в сетах</th></tr>${
    rows.map((r) => `<tr><td>${esc(r.name)}${r.no_chart ? " <i>(сет без техкарты - уточните состав)</i>" : ""}</td><td>${esc(r.unit)}</td><td class="n">${esc(r.qty)}</td><td class="n">${esc(r.in_sets)}</td></tr>`).join("")}</table>`
    + (sets.length ? `<p class="dim">Сеты в заказах: ${sets.map((x) => esc(x.name) + " - " + esc(qtyStr(x.qty)) + (x.has_chart ? "" : " (нет техкарты)")).join("; ")}</p>` : "")
    : "<p>Готовить нечего - заказов нет.</p>";
  const list = orders.length ? `<table><tr><th>К часу</th><th>№</th><th>Клиент</th><th>Что заказали</th><th class="n">Сумма</th><th>Статус</th></tr>${
    orders.map((o) => `<tr${ACTIVE(o) ? "" : ' class="off"'}><td>${esc(o.ready_by)}</td><td>${esc(o.no)}</td><td>${esc(o.client_name || "")}<br>${esc(phoneView(o.client_phone))}${
      o.kind === "delivery" ? "<br>Доставка: " + esc(o.address || "") : ""}</td><td>${esc(linesText(o.lines))}${o.comment ? "<br><i>" + esc(o.comment) + "</i>" : ""}</td><td class="n">${
      esc(money(o.total))}</td><td>${esc(o.status_name || o.status)}</td></tr>`).join("")}</table>` : "<p>Заказов нет.</p>";
  return `<!DOCTYPE html><html lang="ru"><head><meta charset="utf-8"><title>Заказы на ${esc(ddmm(date))}</title><style>
    @page{size:A4;margin:12mm}body{font:12pt/1.35 Arial,sans-serif;color:#000;margin:0}h1{font-size:16pt;margin:0 0 2mm}h2{font-size:13pt;margin:6mm 0 2mm}
    table{width:100%;border-collapse:collapse}th,td{border:1px solid #888;padding:1.5mm 2mm;text-align:left;vertical-align:top}th{background:#eee}
    .n{text-align:right;white-space:nowrap}.dim{color:#444}.off{color:#888;text-decoration:line-through}i{color:#444}
  </style></head><body><h1>Заказы клиентов на ${esc(dayTitle(date))}</h1><p class="dim">${esc(point)}${point ? " · " : ""}${esc(ordersWord(s.n))} на ${esc(money(s.sum))}</p>
  <h2>Что приготовить</h2>${prepHtml}<h2>Заказы</h2>${list}</body></html>`;
}
