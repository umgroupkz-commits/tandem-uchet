// Опт (0083): чистые функции раздела «Опт» бэк-офиса - деньги и количество для глаз, недели отчёта, дни доставки,
// кнопки по статусу заявки, проверка форм «Частично», «Отгрузка» и новой заявки, фасовка и группа из названия,
// накладная для печати. Без DOM и без сети: их проверяет node tools/opt-office-unit.mjs.
import * as U from "../kassa/orders-util.js?v=45";

const r2 = (n) => Math.round(Number(n) * 100) / 100;
const empty = (v) => v === null || v === undefined || v === "";

// ---------------------------------------------------------------- деньги, количество, проценты
// «25 000 ₸»; с тиынами - «12 345,50 ₸». Пустое и не число - пустая строка.
export function money(n) {
  if (empty(n) || !Number.isFinite(Number(n))) return "";
  const v = r2(n);
  return v.toLocaleString("ru-RU", Number.isInteger(v) ? { maximumFractionDigits: 0 } : { minimumFractionDigits: 2, maximumFractionDigits: 2 }) + " ₸";
}
export const kg = (n) => (empty(n) || !Number.isFinite(Number(n)) ? "" : U.qtyStr(r2(n)) + " кг");
export const pct = (n) => (empty(n) || !Number.isFinite(Number(n)) ? "" : (Math.round(Number(n) * 10) / 10).toLocaleString("ru-RU") + " %");
// Скидка в тексте: «25%».
export const pctShort = (n) => (empty(n) || !Number.isFinite(Number(n)) ? "" : String(r2(n)).replace(".", ",") + "%");
// Число из поля, как его пишут люди: пусто - null, «1 500,5» - 1500.5, мусор - NaN.
export function numOf(v) {
  const t = String(v ?? "").replace(/[\s  ]/g, "").replace(",", ".");
  if (t === "") return null;
  return /^-?\d+(\.\d+)?$/.test(t) ? Number(t) : NaN;
}
// «1 заявка», «3 заявки», «5 заявок».
export function zayavki(n) {
  const a = Math.abs(n) % 100, b = a % 10;
  return n + " " + (a > 10 && a < 20 ? "заявок" : b === 1 ? "заявка" : b >= 2 && b <= 4 ? "заявки" : "заявок");
}
export const phoneText = (p) => { const d = U.phoneDigits(p); return d.length >= 11 ? U.phoneView(d) : String(p || ""); };

// ---------------------------------------------------------------- даты
export const dmy = (iso) => { const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(iso || "")); return m ? `${m[3]}.${m[2]}.${m[1]}` : ""; };
// Неделя с понедельника по воскресенье, в которую входит день; прошлая неделя - та же неделей раньше.
export function weekOf(iso) {
  const shift = (new Date(iso + "T12:00:00Z").getUTCDay() + 6) % 7, from = U.addDays(iso, -shift);
  return { from, to: U.addDays(from, 6) };
}
export const lastWeek = (iso) => weekOf(U.addDays(weekOf(iso).from, -7));
export const monthStart = (iso) => String(iso).slice(0, 8) + "01";
export function prevMonth(iso) {
  const first = monthStart(iso);
  return { from: U.addMonth(U.monthOf(iso), -1) + "-01", to: U.addDays(first, -1) };
}
// «07.12 - 13.12.2026»; один день - «07.12.2026»; через Новый год - полные даты.
export function periodText(from, to) {
  if (!from || !to) return "";
  if (from === to) return dmy(from);
  return (from.slice(0, 4) === to.slice(0, 4) ? U.ddmm(from) : dmy(from)) + " - " + dmy(to);
}

// ---------------------------------------------------------------- дни доставки
export const DAYS = ["пн", "вт", "ср", "чт", "пт", "сб", "вс"];
// [1,2,3,4,5] - «пн-пт», [1,3,5] - «пн, ср, пт», все семь - «каждый день», пусто - «-».
export function daysText(days) {
  const s = [...new Set((days || []).map(Number).filter((d) => d >= 1 && d <= 7))].sort((a, b) => a - b);
  if (!s.length) return "-";
  if (s.length === 7) return "каждый день";
  const out = [];
  for (let i = 0; i < s.length;) {
    let j = i;
    while (j + 1 < s.length && s[j + 1] === s[j] + 1) j++;
    if (j - i >= 2) out.push(DAYS[s[i] - 1] + "-" + DAYS[s[j] - 1]);
    else for (let k = i; k <= j; k++) out.push(DAYS[s[k] - 1]);
    i = j + 1;
  }
  return out.join(", ");
}

// ---------------------------------------------------------------- цена
// Оптовая цена по формуле: цена кассы минус скидка, округлено до 10 ₸ (2 980 и 25% - 2 240). Как сервер: round(x/10)*10.
export function wholesale(retail, discount) {
  const r = Number(retail), d = Number(discount);
  if (empty(retail) || !Number.isFinite(r) || r <= 0 || empty(discount) || !Number.isFinite(d)) return null;
  return Math.round((r * (100 - d)) / 1000) * 10;
}
// Акция действует на дату: до promo_until включительно, без даты - без срока (как tandem.opt_discount).
const promoOn = (b, date) => !!b && !empty(b.promo_discount) && (!b.promo_until || b.promo_until >= date);
// Скидка покупателя словами на дату: акция (пока действует), своя скидка или общая.
export function discountText(b, date, general) {
  if (!b) return "";
  if (promoOn(b, date)) return `акция ${pctShort(b.promo_discount)} ` + (b.promo_until ? `до ${dmy(b.promo_until)}` : "без срока");
  if (!empty(b.discount)) return `своя скидка ${pctShort(b.discount)}`;
  return empty(general) ? "" : `общая скидка ${pctShort(general)}`;
}
// Скидка покупателя в процентах на дату: акция, иначе своя, иначе общая.
export const buyerDiscount = (b, date, general) => (promoOn(b, date) ? Number(b.promo_discount) : b && !empty(b.discount) ? Number(b.discount) : Number(general));
// Цена позиции прайса для покупателя на дату - как сервер (tandem.opt_price): своя цена позиции для всех, иначе цена кассы
// минус скидка покупателя с округлением до 10 ₸. Цены нет - null.
export function priceFor(it, b, date, general) {
  if (!it) return null;
  if (!empty(it.own_price) && Number(it.own_price) > 0) return Number(it.own_price);
  return wholesale(it.retail, buyerDiscount(b, date, general));
}

// ---------------------------------------------------------------- заявка
export const STATUS_NAME = { hold: "ждёт решения по долгу", new: "новая", accepted: "принята", partial: "частично", shipped: "отгружена", cancelled: "отменена" };
export const STATUS_CLASS = { hold: "warn", new: "", accepted: "ok", partial: "warn", shipped: "ok", cancelled: "bad" };
export const PAY_NAME = { paid: "оплачено", part: "оплачено частично", debt: "в долг" };
export const PAY_CLASS = { paid: "ok", part: "warn", debt: "bad" };
export const METHOD = { cash: "наличные", kaspi: "Kaspi", transfer: "перевод" };
// У старых записей экрана развоза способа нет - это наличные.
export const methodName = (m) => METHOD[m] || "наличные";
export const MOVE_TITLE = { approve: "Разрешить", reject: "Отказать", accept: "Принять", partial: "Частично", move: "Перенос", ship: "Отгрузить",
  print: "Печать накладной", pay: "Оплата", debt: "В долг", unship: "Отменить отгрузку", edit: "Править", cancel: "Отменить" };
// Что можно сделать с заявкой: p = {edit, approve, ship} - права человека из opt_home_get.can (вести опт, решать по долгу,
// проводить накладные). ship не передан - как edit.
export function orderMoves(o, p = {}) {
  const s = o && o.status, out = [], ship = p.ship === undefined ? !!p.edit : !!p.ship;
  if (s === "hold") { if (p.approve) out.push("approve", "reject"); if (p.edit) out.push("edit", "cancel"); }
  else if (s === "new") { if (p.edit) out.push("accept", "partial", "move", "edit", "cancel"); }
  else if (s === "accepted" || s === "partial") { if (p.edit) { if (ship) out.push("ship"); out.push("partial", "move", "edit", "cancel"); } }
  else if (s === "shipped") {
    out.push("print");
    if (p.edit) { if (o.pay_status !== "paid") out.push("pay"); if (!o.pay_status) out.push("debt"); }
    if (p.edit && ship) out.push("unship");
  }
  return out;
}
// Кнопки прямо в строке дня - следующий шаг; остальное - в карточке заявки.
export const INLINE = ["accept", "ship", "print", "pay"];
export const inlineMoves = (o, p) => orderMoves(o, p).filter((x) => INLINE.includes(x));

// Сколько по строке возьмут: отгружено, иначе принято, иначе заказано.
export const lineQty = (l) => (!empty(l.shipped_qty) ? Number(l.shipped_qty) : !empty(l.accepted_qty) ? Number(l.accepted_qty) : Number(l.qty));
// «Блины с курицей - 5; Пельмени - 3 (заказано 4)».
export const linesText = (lines) => (lines || []).map((l) => {
  const q = lineQty(l);
  return `${l.title} - ${U.qtyStr(q)}` + (q !== Number(l.qty) ? ` (заказано ${U.qtyStr(l.qty)})` : "");
}).join("; ");
// Сумма заявки для глаз: отгружено, иначе принято, иначе заказано.
export const orderSum = (o) => (!empty(o.shipped_total) ? Number(o.shipped_total) : !empty(o.accepted_total) ? Number(o.accepted_total) : Number(o.total || 0));
export const toPay = (o) => Math.max(0, r2(orderSum(o) - Number(o.paid || 0)));
const valOf = (values, k) => (values && typeof values.get === "function" ? values.get(k) : values && values[k]);

// «Частично»: сколько даём по каждой строке (не больше заказанного) и обязательная причина.
export function partialCheck(lines, values, note) {
  if (!String(note || "").trim()) return { error: "Напишите причину: что заменили или почему меньше" };
  const out = [];
  let changed = false;
  for (const l of lines || []) {
    const v = numOf(valOf(values, l.item_code));
    if (v === null || Number.isNaN(v) || v < 0) return { error: `Проверьте количество: ${l.title}` };
    if (v > Number(l.qty)) return { error: `Больше заказанного нельзя: ${l.title} (заказано ${U.qtyStr(l.qty)})` };
    if (v !== (empty(l.accepted_qty) ? Number(l.qty) : Number(l.accepted_qty))) changed = true;
    out.push({ item_code: l.item_code, accepted_qty: v });
  }
  if (!out.some((x) => x.accepted_qty > 0)) return { error: "Везде 0 - это отмена: нажмите «Отменить» у заявки" };
  if (!changed) return { error: "Количество не изменилось" };
  return { lines: out };
}
// «Отгрузка»: факт по каждой строке; хоть что-то больше нуля.
export function shipCheck(lines, values) {
  const out = [];
  for (const l of lines || []) {
    const v = numOf(valOf(values, l.item_code));
    if (v === null || Number.isNaN(v) || v < 0) return { error: `Проверьте количество: ${l.title}` };
    out.push({ item_code: l.item_code, qty: v });
  }
  if (!out.some((x) => x.qty > 0)) return { error: "Отгружать нечего: везде 0. Если не везём - «Отменить» у заявки" };
  return { lines: out };
}
// Новая заявка или правка: строки с количеством больше нуля.
export function orderLinesCheck(items, values) {
  const lines = [];
  for (const x of items || []) {
    const v = numOf(valOf(values, x.item_code));
    if (v === null || v === 0) continue;
    if (Number.isNaN(v) || v < 0) return { error: `Проверьте количество: ${x.title}` };
    lines.push({ item_code: x.item_code, qty: v });
  }
  if (!lines.length) return { error: "Впишите количество пачек хотя бы у одной позиции" };
  return { lines };
}
// Сумма по ценам строк при введённых количествах (мусор и пустое не считаются).
export function previewSum(lines, values) {
  let s = 0;
  for (const l of lines || []) { const v = numOf(valOf(values, l.item_code)); if (v > 0) s += U.lineSum(v, l.price); }
  return r2(s);
}

// Предупреждения проведения накладной (склад уходит в минус): «Манты 0,7 кг: -2; Пельмени: -1».
export function warnText(ws) {
  return (Array.isArray(ws) ? ws : []).map((w) => {
    if (typeof w === "string") return w;
    const name = (w && (w.name || w.item_name || w.item_code)) || "позиция";
    return w && !empty(w.balance_after) ? `${name}: ${U.qtyStr(w.balance_after)}` : name;
  }).filter(Boolean).join("; ");
}

// ---------------------------------------------------------------- прайс
// Группы опта по умолчанию (из таблицы опта Енешки); поле группы свободное, сервер отдаёт только занятые группы.
export const GROUPS = ["Блины", "Вареники", "Выпечка", "Котлеты", "Манты", "Пельмени", "Сырники", "Тефтели и фрикадельки", "Фаршированное",
  "Хинкали, чебуреки, равиоли"];
// Кг в пачке из названия: «пачка 0,7 кг», «0,7г» (так пишут килограммы), «500 г», «Котлеты 0,7 …». Нет - null.
export function packKgFromName(name) {
  const s = String(name || "");
  const m = /(\d+(?:[.,]\d+)?)\s*(кг|гр|г)(?![а-яё])/i.exec(s);
  if (m) {
    const v = Number(m[1].replace(",", "."));
    if (!(v > 0)) return null;
    return m[2].toLowerCase() === "кг" || v < 10 ? v : Math.round(v) / 1000;
  }
  const b = /(?:^|\s)(0[.,]\d{1,3})(?=\s|,|$)/.exec(s);
  return b ? Number(b[1].replace(",", ".")) : null;
}
// Группа опта по названию. Тефтели, голубцы и хинкали проверяются раньше котлет: «Котлеты 0,7 тефтели» - тефтели.
const GROUP_KEYS = [[/тефтел|фрикад/, "Тефтели и фрикадельки"], [/голубц|фарширов|перц/, "Фаршированное"],
  [/хинкал|чебурек|равиол/, "Хинкали, чебуреки, равиоли"], [/пельм/, "Пельмени"], [/варен/, "Вареники"], [/блин/, "Блины"],
  [/мант/, "Манты"], [/сырник/, "Сырники"], [/котлет/, "Котлеты"], [/курник|самс|пирог|пирож|беляш|выпеч/, "Выпечка"]];
export function guessGroup(name, groups = []) {
  const n = String(name || "").toLowerCase().replace(/ё/g, "е");
  const hit = GROUP_KEYS.find(([re]) => re.test(n));
  if (!hit) return "";
  return (groups || []).find((g) => String(g).toLowerCase() === hit[1].toLowerCase()) || hit[1];
}
// «Пельмени и вареники», «Пельмени, вареники и хинкали».
export function groupsPhrase(list) {
  const g = (list || []).map((x) => String(x).trim()).filter(Boolean).map((x, i) => (i ? x.charAt(0).toLowerCase() + x.slice(1) : x));
  if (g.length < 2) return g[0] || "";
  return g.slice(0, -1).join(", ") + " и " + g[g.length - 1];
}
// Строка загрузки цеха в плане кухни.
export function capacityText(p) {
  const what = groupsPhrase(p && p.small_groups) || "Мелкая лепка";
  const cap = p && !empty(p.capacity_kg) ? `Мощность цеха - ${kg(p.capacity_kg)} в день на всё: опт, Енешку и буфеты` : "Мощность цеха не задана (Опт → Прайс → настройки)";
  return `${what} в опте: ${kg((p && p.small_kg) || 0)}. ${cap}`;
}
export const overCapacity = (p) => !!p && !empty(p.capacity_kg) && Number(p.small_kg || 0) > Number(p.capacity_kg);

// ---------------------------------------------------------------- накладная для печати
// Строк до этого числа - два экземпляра на одном листе A4 (покупателю и себе), больше - каждый на своём листе.
export const TWO_PER_SHEET = 11;
const esc = (v) => String(v ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const m2 = (n) => Number(n).toLocaleString("ru-RU", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const pad = (n) => String(n).padStart(2, "0");
export function invoiceRows(o) {
  return (o.lines || []).filter((l) => Number(l.shipped_qty) > 0)
    .map((l) => ({ title: l.title || l.item_code, qty: Number(l.shipped_qty), price: Number(l.price), sum: U.lineSum(l.shipped_qty, l.price) }));
}
function invoiceCopy(o, rows, total, label, org, printed) {
  const who = [esc(o.buyer_name || "-"), o.buyer_bin ? "БИН/ИИН " + esc(o.buyer_bin) : "", esc(o.buyer_address || "")].filter(Boolean).join(", ");
  return `<div class="copy"><div class="hd"><span>${esc(org)}</span><span>${esc(label)}</span></div>
<h1>Накладная № ${esc(o.invoice_number || "")} от ${dmy(o.invoice_date)}</h1>
<table class="req"><tr><td>Покупатель:</td><td>${who}</td></tr><tr><td>Склад:</td><td>${esc(o.store_name || "")}</td></tr>`
    + (empty(o.no) ? "" : `<tr><td>Заявка:</td><td>№ ${esc(o.no)}${o.want_date ? " на " + dmy(o.want_date) : ""}</td></tr>`) + `</table>
<table class="grid"><thead><tr><th class="c" style="width:8mm">№</th><th>Наименование</th><th class="c" style="width:11mm">Ед.</th>`
    + `<th class="num" style="width:17mm">Кол-во</th><th class="num" style="width:22mm">Цена</th><th class="num" style="width:26mm">Сумма</th></tr></thead><tbody>`
    + rows.map((x, i) => `<tr><td class="c">${i + 1}</td><td>${esc(x.title)}</td><td class="c">уп.</td><td class="num">${esc(U.qtyStr(x.qty))}</td>`
      + `<td class="num">${m2(x.price)}</td><td class="num">${m2(x.sum)}</td></tr>`).join("")
    + `<tr class="total"><td colspan="5">Итого</td><td class="num">${m2(total)}</td></tr></tbody></table>
<div class="sum">Всего наименований ${rows.length}, на сумму <b>${m2(total)} ₸</b></div>
<table class="sign"><tr><td class="sl">Отпустил</td><td class="ln"></td><td class="sep">/</td><td class="ln"></td><td class="gap"></td>`
    + `<td class="sl">Получил</td><td class="ln"></td><td class="sep">/</td><td class="ln"></td></tr>`
    + `<tr class="cap"><td></td><td>подпись</td><td></td><td>расшифровка</td><td></td><td></td><td>подпись</td><td></td><td>расшифровка</td></tr></table>
<div class="printed">${esc(org)} · напечатано ${printed}</div></div>`;
}
const INVOICE_CSS = `*{box-sizing:border-box}html,body{margin:0;padding:0;background:#fff;color:#000}
body{font:9.5pt/1.3 Arial,"Helvetica Neue",Helvetica,sans-serif;-webkit-print-color-adjust:exact;print-color-adjust:exact}
@page{size:A4 portrait;margin:10mm 10mm 10mm 13mm}
.copy{break-inside:avoid;page-break-inside:avoid}
.hd{display:flex;justify-content:space-between;font-size:8pt;color:#444;letter-spacing:.03em}
h1{font-size:13pt;margin:1.5mm 0 1mm;font-weight:700}
table.req{border-collapse:collapse;margin:1.5mm 0 1mm}.req td{padding:.4mm 4mm .4mm 0;vertical-align:top}.req td:first-child{color:#444;white-space:nowrap}
table.grid{width:100%;border-collapse:collapse;margin-top:1.5mm}.grid thead{display:table-header-group}
.grid tr{break-inside:avoid;page-break-inside:avoid}
.grid th,.grid td{border:.6pt solid #000;padding:.6mm 1.2mm;vertical-align:top}
.grid th{font-size:8.5pt;font-weight:700;text-align:left;background:#ececec}.grid th.num,.grid th.c{text-align:center}
.grid td.num{text-align:right;white-space:nowrap}.grid td.c{text-align:center}
.grid tr.total td{font-weight:700;border-top:1.3pt solid #000}
.sum{margin-top:2mm}
table.sign{border-collapse:collapse;margin-top:6mm}.sign td{padding:0 1mm}
.sign td.sl{white-space:nowrap;vertical-align:bottom;height:7mm;padding-right:2mm}
.sign td.ln{width:27mm;border-bottom:.6pt solid #000}.sign td.sep{vertical-align:bottom}.sign td.gap{width:8mm}
.sign tr.cap td{font-size:7pt;color:#555;text-align:center;padding-top:.3mm}
.printed{margin-top:2mm;font-size:7pt;color:#666}
.cut{border-top:1px dashed #888;margin:7mm 0 6mm}
.brk{break-before:page;page-break-before:always}
@media screen{body{padding:10mm;max-width:210mm;margin:0 auto}}`;
// Лист печати: накладная по каждой заявке (только отгруженные строки), по два экземпляра; заявки - с нового листа.
export function invoiceHtml(orders, { org = "Тандем", printedAt = new Date() } = {}) {
  const list = (Array.isArray(orders) ? orders : [orders]).filter(Boolean);
  const d = printedAt;
  const printed = `${pad(d.getDate())}.${pad(d.getMonth() + 1)}.${d.getFullYear()} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
  const body = list.map((o, k) => {
    const rows = invoiceRows(o), total = r2(rows.reduce((s, x) => s + x.sum, 0)), two = rows.length <= TWO_PER_SHEET;
    return `<div class="sheet${k ? " brk" : ""}">${invoiceCopy(o, rows, total, "экземпляр покупателя", org, printed)}`
      + (two ? `<div class="cut"></div><div>` : `<div class="brk">`) + invoiceCopy(o, rows, total, "экземпляр поставщика", org, printed) + `</div></div>`;
  }).join("");
  const title = list.length === 1 ? `Накладная № ${list[0].invoice_number || ""}` : `Накладные (${list.length})`;
  return `<!doctype html><html lang="ru"><head><meta charset="utf-8"><title>${esc(title)}</title><style>${INVOICE_CSS}</style></head><body>${body}</body></html>`;
}
