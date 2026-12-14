// Касса: продавец пробивает каждую продажу в течение дня. Чек уходит на сервер сразу и там же
// попадает в дневной отчёт точки и на склад (миграция 0033). Связь на точках нестабильная, поэтому
// чек сначала кладётся в очередь планшета (localStorage) и досылается в фоне; сервер узнаёт
// повторную досылку по uid и второй чек не создаёт.
import { el, fmt, toast, today, debounce, isoDate } from "../office/ui.js?v=46";
import { mountOrders, stopOrders } from "./orders.js?v=46";
import { initFiscal, fiscalOn, fiscalize, retryPending, fiscalBadges, xReport, moneyOp, autoPrint, setAutoPrint, pendingCount, queueFiscal, moneyJournal } from "./fiscal.js?v=46";

// Без config.js (не загрузился): на GitHub Pages - тестовая база Supabase, на любом другом адресе - сервер на том же
// адресе (рабочий прокси и стенды отдают экраны и API вместе). Раньше запасным везде был Supabase, и рабочий экран
// без config.js молча писал бы в тестовую базу (ревизия 22.11.2026).
const API = window.TANDEM_API_URL || (/\.github\.io$/.test(location.hostname) ? "https://qeehxcnnuzuwskznhdyg.supabase.co/functions/v1/uchet" : location.origin + "/");
const $ = (id) => document.getElementById(id);
// 0075: оплату делят по банкам, а не по способу: kaspi_qr - всё на Kaspi (QR, карта, перевод), card - терминал Народного
// (QR и карта). transfer остался у старых чеков и считается вместе с Kaspi.
const PAY = { cash: "Наличные", kaspi_qr: "Kaspi", card: "Народный" };
const payName = (k) => PAY[k] || (k === "transfer" ? PAY.kaspi_qr : k);
const MAX_TILES = 150, TILE_CHUNK = 36;
const TIMEOUT = 20000;   // дольше ответа не ждём: повисший запрос не должен останавливать досылку
const CLOSED_POLL = 180000;   // как часто переспрашивать, не закрыли ли смену с другого устройства
const PAST_POLL = 600000;     // 0065: как часто искать не пробитые в налоговой чеки двух прошлых дней
const BIG_KG = 20, BIG_SUM = 100000;   // выше — переспросить: граммы вместо килограммов, лишний ноль
// Номер сборки — из адреса самого модуля (?v=…): отдельной константы, которую забудут поменять, нет.
const BUILD = (() => { try { return new URL(import.meta.url).searchParams.get("v") || ""; } catch { return ""; } })();
// Планшет без клавиатуры: фокус в поиск после Enter открыл бы экранную клавиатуру поверх чека.
const touch = () => !!(window.matchMedia && window.matchMedia("(pointer: coarse)").matches);

// sess меняется при каждом входе и выходе: ответ, пришедший после смены точки, к новой смене не относится.
// flushing — идущий проход досылки, sending — запись, которая сейчас в пути ({uid, ver}).
// closed — смена сегодняшнего дня уже закрыта ({day, at, late, lateSum}); editPay — способ оплаты
// исправляемого чека до правки; scrollTo — код строки чека, к которой прокрутить после отрисовки.
// pastFiscal - 0065: не пробитые в налоговой чеки двух прошлых дней (вкладка «Смена»), pastAt - когда их читали.
const S = { point: null, pin: "", seller: "", items: [], shown: [], byCode: new Map(), cat: "__fav", q: "",
  cart: [], editUid: null, editNo: null, editDate: null, editPay: null, queue: [], flushing: null, sending: null,
  online: true, authFail: false, sess: 0, closed: null, scrollTo: null, pastFiscal: [], pastAt: 0 };

// ---------------------------------------------------------------- хранилище планшета
const store = {
  get(k, d) { try { const v = localStorage.getItem(k); return v === null ? d : JSON.parse(v); } catch { return d; } },
  set(k, v) { try { localStorage.setItem(k, JSON.stringify(v)); return true; } catch { return false; } },
};
const qKey = () => "tandem_kassa_queue_" + S.point.id;
const gKey = () => "tandem_kassa_gone_" + S.point.id;   // 0065: uid → версия записи, ушедшей на сервер или убранной
const iKey = () => "tandem_kassa_items_" + S.point.id;
// 0065: очередь общая для всех вкладок кассы на планшете. Перед записью она перечитывается и сливается по uid
// (берётся старшая версия): раньше вкладка записывала свою копию целиком и затирала чеки другой вкладки - без
// связи закрыли одну вкладку, и её чек пропал. Ушедшее на сервер и убранное помнится в gKey и из чужой копии
// не воскресает.
function mergedQueue() {
  const disk = (store.get(qKey(), []) || []).filter((q) => q && q.uid), gone = store.get(gKey(), {}) || {};
  const by = new Map(disk.map((q) => [q.uid, q]));
  for (const q of S.queue) { const d = by.get(q.uid); if (!d || (q.ver || 0) >= (d.ver || 0)) by.set(q.uid, q); }
  const out = [], seen = new Set();
  for (const q of [...disk, ...S.queue]) {
    if (seen.has(q.uid)) continue;
    seen.add(q.uid);
    const x = by.get(q.uid);
    if (!((gone[q.uid] || 0) >= (x.ver || 0))) out.push(x);
  }
  return out;
}
function saveQueue() {
  S.queue = mergedQueue();
  if (!store.set(qKey(), S.queue)) toast("Память планшета переполнена — чеки не сохраняются. Позвоните в офис.", "bad");
  drawSync();
}
// Запись ушла на сервер или убрана с планшета: из очереди - и отметка для других вкладок (версия - время
// планшета, отметки старше трёх дней не нужны).
function unqueue(q) {
  S.queue = S.queue.filter((x) => x !== q);
  const gone = store.get(gKey(), {}) || {}, old = Date.now() - 3 * 86400000;
  for (const u of Object.keys(gone)) if (!(gone[u] > old)) delete gone[u];
  gone[q.uid] = Math.max(gone[q.uid] || 0, q.ver || 0);
  store.set(gKey(), gone);
}

// ---------------------------------------------------------------- сервер
// Отказ сервера (ok:false) возвращается как есть; обрыв связи, таймаут и 5xx — исключение с offline=true.
// server=true — сервер ответил ошибкой; maybe=true — запрос мог дойти до сервера (всё, кроме обрыва
// при выключенной сети). who = {pin, point} — от чьего имени слать: досылка шлёт от имени точки, чья
// это очередь, а не той, что открыта сейчас.
async function call(action, payload, who, ms) {
  const pin = who ? who.pin : S.pin, point_id = who ? who.point : (S.point ? S.point.id : null);
  const ctl = new AbortController(), timer = setTimeout(() => ctl.abort(), ms || TIMEOUT);
  const fail = (text, server) => { const w = new Error(text); w.offline = true; w.server = server;
    w.maybe = server || ctl.signal.aborted || !(typeof navigator !== "undefined" && navigator.onLine === false); return w; };
  try {
    let res;
    try {
      res = await fetch(API, { method: "POST", headers: { "content-type": "application/json" }, signal: ctl.signal,
        body: JSON.stringify({ action, payload: { pin, point_id, ...payload } }) });
    } catch (e) { throw fail("Нет связи с сервером", false); }
    if (res.status >= 500) throw fail("Сервер не ответил", true);
    try { return await res.json(); }
    catch { throw ctl.signal.aborted ? fail("Нет связи с сервером", false) : fail("Сервер ответил непонятно", true); }
  } finally { clearTimeout(timer); }
}
const norm = (s) => String(s || "").toLowerCase().replace(/ё/g, "е").replace(/[^a-zа-я0-9]+/g, " ").trim();
const money = (n) => fmt(n || 0) + " ₸";
const step = (unit) => (/^(кг|л)$/i.test(unit || "") ? 0.1 : 1);
const r2 = (n) => Math.round(n * 100) / 100;
const r3 = (n) => Math.round(n * 1000) / 1000;   // вес — до грамма: 0,355 кг не должно стать 0,36
// 0065: сумма строки - в целых тиынах, как в базе (round(qty * price, 2), половина - вверх): умножение дробных
// чисел давало 569,71 вместо 569,72, и «К оплате» расходилось с чеком и Webkassa на тиыны.
const lineSum = (qty, price) => Math.floor((Math.round(Number(qty) * 1000) * Math.round(Number(price) * 100) + 500) / 1000) / 100;
// Число, как его пишут люди: «0,85», «0.85», «2 000». Мусор — NaN, а не первые цифры («350abc» ≠ 350).
const num = (v) => { const s = String(v ?? "").replace(/[\s\u00a0\u202f]/g, "").replace(",", ".");
  return /^(\d+\.?\d*|\.\d+)$/.test(s) ? Number(s) : NaN; };
const QTY = new Intl.NumberFormat("ru-RU", { maximumFractionDigits: 3 }), fmtQty = (n) => QTY.format(Number(n));
const qtyStr = (n) => String(r3(Number(n))).replace(".", ",");
const hhmm = (ts) => new Date(ts).toLocaleTimeString("ru-RU", { hour: "2-digit", minute: "2-digit" });
const uuid = () => (crypto.randomUUID ? crypto.randomUUID()
  : "10000000-1000-4000-8000-100000000000".replace(/[018]/g, (c) => (c ^ (crypto.getRandomValues(new Uint8Array(1))[0] & (15 >> (c / 4)))).toString(16)));
const ddmm = (d) => d.split("-").reverse().join(".");
const dm = (d) => d.slice(8, 10) + "." + d.slice(5, 7);

// ---------------------------------------------------------------- вход
// Режим обучения (0066): в браузере есть учётки обучения (страница обучения кладёт их в tandem_training) или это
// тестовая база. Только тогда в списке есть «Учебная касса»: на рабочем планшете продавец не выберет её по привычке
// с обучения. Точка, в которую этот планшет уже входил (keep), остаётся в списке.
const trainingMode = () => !!window.TANDEM_TEST_BASE || !!((store.get("tandem_training", null) || {}).creds);
async function initLogin() {
  $("shell").hidden = true; $("login").hidden = false;
  const saved = store.get("tandem_login", null);
  $("lseller").value = store.get("tandem_kassa_seller", "") || "";
  const sel = $("lpoint");
  let points = null;
  try {
    points = (await call("points", { training: trainingMode(), keep: (saved && saved.point_id) || "" }, {})).filter((p) => p.mode === "checks");
    store.set("tandem_kassa_points", points);
  } catch { points = store.get("tandem_kassa_points", null); }
  sel.innerHTML = "";
  if (!points) { sel.append(el("option", { value: "" }, "Нет связи — точки не загрузились")); $("lerr").textContent = "Нет связи с сервером. Проверьте интернет и обновите страницу."; return; }
  if (!points.length) { sel.append(el("option", { value: "" }, "Касса не включена ни у одной точки")); $("lerr").textContent = "Режим «касса» включает администратор в настройках точки."; return; }
  if (points.length > 1) sel.append(el("option", { value: "" }, "— выберите точку —"));
  for (const p of points) sel.append(el("option", { value: p.id }, p.name));
  if (saved && points.some((p) => p.id === saved.point_id)) { sel.value = saved.point_id; $("lpin").value = saved.pin || ""; }
}

async function doLogin() {
  const pid = $("lpoint").value, pin = $("lpin").value.trim(), seller = $("lseller").value.trim();
  const err = $("lerr"); err.textContent = "";
  if (!pid) { err.textContent = "Выберите точку"; return; }
  if (!pin) { err.textContent = "Введите код точки"; return; }
  if (!seller) { err.textContent = "Напишите, кто за кассой — имя попадёт в каждый чек"; return; }
  const btn = $("lbtn"); btn.disabled = true;
  S.pin = pin; S.point = { id: pid };
  try {
    const r = await call("login", {});
    if (!r.ok) { err.textContent = r.code === "throttled" ? (r.error || "Вход временно закрыт") : "Код не подошёл. Проверьте точку и код."; S.point = null; return; }
    if (r.role !== "point" || r.point.mode !== "checks") { err.textContent = "У этой точки касса не включена"; S.point = null; return; }
    S.point = r.point;
    store.set("tandem_kassa_point_" + pid, r.point);   // для входа без связи: признак фискализации, лента
  } catch (e) {
    // Без связи пускаем только на этот же планшет с тем же кодом, что входил раньше: меню есть в памяти.
    const saved = store.get("tandem_login", null), pts = store.get("tandem_kassa_points", []) || [];
    const p = pts.find((x) => x.id === pid);
    if (!(saved && saved.point_id === pid && saved.pin === pin && p && store.get("tandem_kassa_items_" + pid, null))) {
      err.textContent = "Нет связи с сервером — войти не получилось"; S.point = null; return;
    }
    S.point = store.get("tandem_kassa_point_" + pid, null) || { id: p.id, name: p.name, mode: p.mode };
  } finally { btn.disabled = false; }
  S.seller = seller;
  store.set("tandem_login", { point_id: pid, pin }); store.set("tandem_kassa_seller", seller);
  openShell();
}

function logout() {
  if (S.cart.length && !window.confirm("В чеке есть позиции. Выйти и очистить чек?")) return;
  const n = S.queue.filter(unsent).length;
  if (n && !window.confirm("Ещё не ушли на сервер чеки: " + n + ". Они останутся на планшете и уйдут, когда сюда снова войдут в эту точку. Выйти?")) return;
  // Идущая досылка увидит смену sess и остановится; чеки этой точки остаются в её очереди на планшете.
  S.sess++; S.flushing = null; S.sending = null; clearTimeout(retryTimer); retryTimer = null;
  clearInterval(closedTimer); closedTimer = null; clearInterval(pastTimer); pastTimer = null;
  S.point = null; S.pin = ""; S.cart = []; S.editUid = null; S.editPay = null; S.queue = []; S.authFail = false; S.closed = null;
  S.pastFiscal = []; S.pastAt = 0; drawFiscalWarn();
  stopOrders();
  initLogin();
}
// 0065: сервер не принял код точки (его сменили): опросы смены и чеков прошлых дней с этим кодом засчитывались бы
// неверным кодом и заперли бы точку - останавливаем их, как досылку, и просим войти заново.
function authLost() {
  if (S.authFail) return;
  S.authFail = true;
  clearInterval(closedTimer); closedTimer = null; clearInterval(pastTimer); pastTimer = null; clearTimeout(retryTimer); retryTimer = null;
  toast("Сервер не принял код точки. Чеки сохранены на планшете - выйдите и войдите заново.", "bad");
  drawSync();
}

// ---------------------------------------------------------------- каркас
function openShell() {
  S.sess++; S.authFail = false; S.online = true;
  $("login").hidden = true; $("shell").hidden = false; $("shift").innerHTML = "";
  $("pname").textContent = S.point.name || "Касса";
  $("sellerbtn").textContent = "Продавец: " + S.seller;
  // Записи прежних сборок — без версии и точки: очередь хранится по точке, значит запись её.
  S.queue = (store.get(qKey(), []) || []).map((q) => ({ ...q, ver: q.ver || nextVer(), point: q.point || S.point.id }));
  S.cart = []; S.editUid = null; S.editPay = null; S.cat = "__fav"; S.q = ""; $("q").value = ""; S.closed = null;
  showTab("sale"); drawCart(); drawSync(); loadItems(); flush();
  // Чек выданного заказа пробивается в налоговой; печать - при выдаче на кассе, доставленный курьер уже увёз.
  mountOrders($("orders"), { call: (a, p) => call(a, p), seller: () => S.seller,
    onCheck: (uid, to) => { if (fiscalOn()) { queueFiscal(uid); fiscalize(uid, { print: to === "issued" && autoPrint() }); } },
    onCount: (n) => { const b = $("ordcount"); b.hidden = !n; b.textContent = String(n); } });
  refreshClosed(); clearInterval(closedTimer); closedTimer = setInterval(refreshClosed, CLOSED_POLL);
  // 0065: не пробитые в налоговой чеки и возвраты прошлых дней - при входе и раз в 10 минут
  S.pastFiscal = []; S.pastAt = 0; clearInterval(pastTimer);
  if (fiscalOn()) { setTimeout(() => catchUpPast(true), 3000); pastTimer = setInterval(() => catchUpPast(true), PAST_POLL); }
}
function showTab(name) {
  $("sale").hidden = name !== "sale"; $("shift").hidden = name !== "shift"; $("orders").hidden = name !== "orders";
  $("tab-sale").setAttribute("aria-selected", String(name === "sale"));
  $("tab-shift").setAttribute("aria-selected", String(name === "shift"));
  $("tab-orders").setAttribute("aria-selected", String(name === "orders"));
  $("cartbar").hidden = name !== "sale" || !S.cart.length;
  drawClosed(); drawFiscalWarn();
  if (name === "shift") drawShift();
}

// ---------------------------------------------------------------- закрытая смена
// Сервер принимает новый чек и в закрытую смену (опоздавшая досылка не должна теряться), и такой чек
// молча меняет уже сданный отчёт. Поэтому продавец видит это постоянно, на экране продажи, а не только
// во вкладке «Смена», и подтверждает каждый такой чек.
let closedTimer = null, closedSeq = 0, pastTimer = null;
function closedText() {
  const c = S.closed;
  if (!c || c.day !== today()) return null;   // после полуночи закрыт вчерашний день, а не текущий
  return "Смена за " + dm(c.day) + " закрыта в " + hhmm(c.at) + " — новый чек пойдёт отдельно от закрытия; после продажи закройте смену заново.";
}
// Чеки, пришедшие после закрытия (late_checks/late_sum сервер отдаёт с миграции 0047; до неё полей нет).
const lateText = () => S.closed && S.closed.late > 0 && S.closed.day === today()
  ? "После закрытия пробито чеков: " + S.closed.late + " на " + money(S.closed.lateSum) + "." : null;
function setClosed(r, day) {
  S.closed = r && r.closed_at ? { day, at: r.closed_at, late: Number(r.late_checks) || 0, lateSum: Number(r.late_sum) || 0 } : null;
  drawClosed();
}
async function refreshClosed() {
  if (!S.point || S.authFail) return;
  const seq = ++closedSeq, sess = S.sess, day = today();
  try {
    const r = await call("check_list", { date: day });
    if (seq === closedSeq && sess === S.sess && r && r.ok) setClosed(r, day);
    else if (sess === S.sess && r && r.error === "Нет доступа") authLost();   // 0065: опрос с неверным кодом не продолжаем
  } catch { /* без связи — остаётся то, что знали */ }
}
// Окно оплаты: правка позднего чека — не «новый чек», но после неё смену тоже закрывают заново.
function payWarn() {
  const t = closedText();
  return t && S.editUid ? "Смена за " + dm(S.closed.day) + " закрыта в " + hhmm(S.closed.at) + " — после исправления закройте смену заново." : t;
}
// Поздний чек — пробит после закрытия смены: в закрытый отчёт он не вошёл, и сервер (с K1 сборки 21)
// даёт его исправить и отменить, пока смену не закрыли заново. Признак — поле late, если сервер его
// отдал, иначе время чека позже closed_at. После повторного закрытия чек поздним быть перестаёт.
function isLate(c, closedAt) {
  if (!closedAt) return false;
  if (typeof c.late === "boolean") return c.late;
  const a = Date.parse(c.created_at || ""), b = Date.parse(closedAt);
  return a > b;
}
function drawClosed() {
  const bar = $("closedbar"), text = closedText();
  bar.hidden = !text || $("sale").hidden;
  bar.innerHTML = "";
  if (!text) return;
  bar.append(el("span", {}, text, lateText() ? el("b", {}, " " + lateText()) : null),
    el("a", { class: "link", href: "index.html", onclick: closeShift }, "Закрыть смену заново →"));
}
// 0065: не пробитые в налоговой чеки видны на экране продажи всё время (а не всплывашкой на 2,6 секунды):
// покупатель без фискального чека не должен уйти незамеченным. Полоса - как «смена закрыта», под ней.
let fiscalWarnBar = null;
function drawFiscalWarn() {
  const n = S.point && !S.authFail ? pendingCount() : 0;
  if (!fiscalWarnBar) {
    if (!n) return;
    fiscalWarnBar = el("div", { class: "closedbar", role: "status", id: "fiscalwarn" });
    $("closedbar").after(fiscalWarnBar);
  }
  const bar = fiscalWarnBar;
  bar.hidden = !n || $("sale").hidden;
  bar.innerHTML = "";
  if (!n) return;
  bar.append(el("span", {}, "Не пробиты в налоговой: " + n + " - покупателю чек не выдан. Касса повторяет сама."),
    el("a", { class: "link", href: "#", onclick: (e) => { e.preventDefault(); showTab("shift"); } }, "Открыть «Смену» →"));
}

// ---------------------------------------------------------------- меню
async function loadItems() {
  const sess = S.sess, key = iKey();
  const cached = store.get(key, null);
  const was = cached ? JSON.stringify(cached) : "";
  if (cached) setItems(cached); else drawState("Загружаю меню точки…");
  try {
    const r = await call("items", {});
    if (sess !== S.sess) return;   // пока грузилось, вошли в другую точку — это меню не её
    if (!r.ok) throw new Error(r.error || "Меню не загрузилось");
    // меню то же, что в памяти планшета, - не перерисовывать его второй раз за вход
    if (JSON.stringify(r.items) !== was) { store.set(key, r.items); setItems(r.items); }
  } catch (e) {
    if (!cached && sess === S.sess) drawState(e.offline ? "Нет связи — меню не загрузилось." : e.message, loadItems);
  }
}
const hasPrice = (i) => Number(i.price) > 0;
function setItems(items) {
  S.items = items.map((i) => ({ ...i, _n: norm(i.name) + " " + norm(i.name2) + " " + norm(i.artikul) }));   // 0077: name2 - прежнее название (iiko), ищут и по нему
  S.byCode = new Map(S.items.map((i) => [i.code, i]));
  // 0077: ассортимент точки - это её цены. У магазина в тех же группах лежало 263 позиции без цены (чужие манты,
  // снятые соки), и кнопки путались. В группах и «Все» - только с ценой; без цены найдёт поиск, касса спросит цену.
  S.shown = S.items.some(hasPrice) ? S.items.filter(hasPrice) : S.items;
  if (S.cat === "__fav" && !S.items.some((i) => i.rank !== null && i.rank !== undefined)) S.cat = "__all";
  drawChips(); drawTiles();
}
function drawState(text, retry) {
  const t = $("tiles"); t.innerHTML = "";
  t.append(el("div", { class: "state" }, text, retry ? el("div", {}, el("button", { onclick: retry }, "Повторить")) : null));
}
// 0073: кнопка группы - папка как в iiko («Завтрак · ТЭМК», «Выпечка · ТЭМК Вып»): одноимённые группы разных папок
// больше не сливаются. Старый сервер или меню из кэша без folder - по имени группы, как раньше.
const folderOf = (i) => i.folder || i.category;
function drawChips() {
  const c = $("chips"); c.innerHTML = "";
  const cats = [...new Set(S.shown.map(folderOf).filter(Boolean))].sort((a, b) => a.localeCompare(b, "ru"));
  if (!S.cat.startsWith("__") && !cats.includes(S.cat)) S.cat = "__all";   // группу сняли, пока касса была открыта
  const list = [["__all", "Все"], ...cats.map((x) => [x, x])];
  if (S.items.some((i) => i.rank !== null && i.rank !== undefined)) list.unshift(["__fav", "Частые"]);
  for (const [id, title] of list)
    c.append(el("button", { "data-cat": id, "aria-pressed": String(S.cat === id), onclick: () => {
      S.cat = id; S.q = ""; $("q").value = "";
      for (const b of c.children) b.setAttribute("aria-pressed", String(b.dataset.cat === id));
      drawTiles();
    } }, title));
}
function visibleItems() {
  if (S.q) {
    // Сначала с ценой, среди них - те, что начинаются с набранного: «самса» - это «Самса с курицей», а не «Мини-самса».
    const words = norm(S.q).split(" ").filter(Boolean), at = (i) => i._n.indexOf(words[0]);
    return S.items.filter((i) => words.every((w) => i._n.includes(w))).sort((a, b) => hasPrice(b) - hasPrice(a) || at(a) - at(b));
  }
  if (S.cat === "__fav") return S.items.filter((i) => i.rank !== null && i.rank !== undefined).sort((a, b) => a.rank - b.rank);
  if (S.cat === "__all") return S.shown;
  return S.shown.filter((i) => folderOf(i) === S.cat);
}
// Кнопки меню рисуются порциями, следующая - когда до неё докрутили, а нажатие меняет только кружок с количеством (markCart).
// Процессор терминала магазина Енешки в десятки раз слабее ноутбука: пока на каждое нажатие рисовались заново все кнопки,
// касса отвечала через 1-2 секунды, а группа «Все» открывалась 4 (замер 04.12.2026 с замедлением в 20 раз).
let tail = null;
const tile = (i) => el("button", { class: "tile", "data-code": i.code, onclick: () => addItem(i.code) },
  el("span", { class: "tn" }, String(i.name).replace(/п\/ф/g, "п/\u2060ф")),   // «п/ф» не рвётся на две строки
  hasPrice(i) ? el("span", { class: "tp" }, fmt(i.price) + " ₸ ", el("i", {}, "/ " + (i.unit || "шт"))) : el("span", { class: "noprice" }, "цена не задана"),
  el("span", { class: "cnt" }));
function drawTiles() {
  if (tail) { tail.disconnect(); tail = null; }
  const t = $("tiles"); t.innerHTML = "";
  if (!S.items.length) { drawState("В меню точки нет позиций. Их включает технолог в бэк-офисе: «Номенклатура» → позиция → «В продаже»."); return; }
  const list = visibleItems();
  if (!list.length) { drawState(S.q ? "По запросу «" + S.q + "» ничего не нашлось. Попробуйте часть названия или артикул." : "В этой группе пусто."); return; }
  const show = list.slice(0, MAX_TILES), end = el("div", { class: "more" });
  let at = 0;
  const next = () => {
    end.before(...show.slice(at, at + TILE_CHUNK).map(tile)); at += TILE_CHUNK; markCart();
    if (at < show.length) { if (tail) { tail.unobserve(end); tail.observe(end); } return; }   // ещё виден конец списка - сразу следующая порция
    if (tail) { tail.disconnect(); tail = null; }
    end.remove();
    if (list.length > MAX_TILES) t.append(el("div", { class: "state dim" }, "Показаны первые " + MAX_TILES + " из " + list.length + ". Уточните поиском или выберите группу."));
  };
  t.append(end); next();
  if (at >= show.length) return;
  const obs = tail = new IntersectionObserver((es) => { if (tail === obs && es.some((e) => e.isIntersecting)) next(); }, { root: t, rootMargin: "400px" });
  obs.observe(end);
}
// Сколько уже в чеке - кружок на кнопке позиции.
function markCart() {
  const qty = new Map(S.cart.map((c) => [c.code, fmtQty(c.qty)]));
  for (const b of $("tiles").children) {
    if (!b.dataset.code) continue;   // не кнопка: конец списка или подсказка
    const cnt = b.lastElementChild, v = qty.get(b.dataset.code) || "";
    if (cnt.textContent !== v) { cnt.textContent = v; cnt.className = "cnt" + (v ? " on" : "") + (v.length > 3 ? " w" : ""); }
  }
}

// ---------------------------------------------------------------- чек
// Позиция без цены в меню сначала спрашивает цену: раньше она уходила в чек за 0 ₸.
async function addItem(code) {
  const i = S.byCode.get(code); if (!i || dlgOpen) return;
  const line = S.cart.find((c) => c.code === code);
  if (line) line.qty = r3(line.qty + step(line.unit));
  else {
    const unit = i.unit || "шт", has = Number(i.price) > 0;
    const price = has ? Number(i.price) : await askPrice({ name: i.name, unit, list: null, cur: null });
    if (price === null) return;
    if (S.cart.some((c) => c.code === code)) return;   // пока спрашивали цену, позицию уже добавили
    S.cart.push({ code, name: i.name, unit, qty: step(i.unit) === 1 ? 1 : 0.1, price, price_list: has ? Number(i.price) : null });
  }
  S.scrollTo = code;
  drawCart(); markCart();
}
const cartTotal = () => S.cart.reduce((s, c) => s + Math.round(lineSum(c.qty, c.price) * 100), 0) / 100;
// Подозрительная строка: больше 20 кг — скорее всего, вбили граммы; строка дороже 100 000 ₸ — лишний ноль.
// Подтверждённое значение запоминается (sure), чтобы второй раз не спрашивать то же самое.
const isKg = (c) => /^кг$/i.test(String(c.unit || "").trim());
const sureKey = (c) => c.qty + "|" + c.price;
const suspicious = (c) => ((isKg(c) && c.qty > BIG_KG) || lineSum(c.qty, c.price) > BIG_SUM) && c.sure !== sureKey(c);
// bad — в поле количества сейчас не число (стёрли, «0,»): сумму не показываем, чтобы не врать.
function setTotals(bad) {
  const text = bad ? "—" : money(cartTotal());
  $("rsum").textContent = text;
  const bar = $("cartbar");
  bar.hidden = !S.cart.length || $("sale").hidden;
  bar.innerHTML = ""; bar.append(el("span", {}, (S.editUid ? "Правка чека · " : "Чек · ") + S.cart.length + " поз."), el("b", {}, text));
}
// Поле количества ведёт себя как числовые поля бэк-офиса (inputs.js): запятая и точка при любом языке,
// значение выделяется при входе (набор заменяет, а не дописывает), сумма пересчитывается на каждой цифре.
function qtyInput(c, sumEl) {
  const inp = el("input", { type: "text", inputmode: "decimal", autocomplete: "off", spellcheck: "false",
    value: qtyStr(c.qty), "aria-label": "Количество: " + c.name });
  let justFocused = false;
  inp.addEventListener("focus", () => { justFocused = true; inp.select(); });
  inp.addEventListener("mouseup", (e) => { if (justFocused) { e.preventDefault(); justFocused = false; } });
  inp.addEventListener("blur", () => { justFocused = false; });
  inp.addEventListener("input", () => {
    const clean = inp.value.replace(/[^\d.,\s]/g, "");
    if (clean !== inp.value) inp.value = clean;
    // Каждая цифра сразу меняет количество строки: «К оплате» на экране — ровно то, что пробьётся.
    const v = num(inp.value), ok = v > 0;
    if (ok) c.qty = r3(v);
    sumEl.textContent = ok ? fmt(lineSum(c.qty, c.price)) : "—";
    setTotals(!ok);
  });
  inp.addEventListener("keydown", (e) => {
    if (e.key !== "Enter") return;
    e.preventDefault(); inp._done = true;
    // С последнего поля строки — в поиск следующей позиции (как в формах бэк-офиса); на планшете — нет.
    commitQty(c, inp.value).then((ok) => { if (ok && !dlgOpen && !touch()) $("q").focus(); });
  });
  inp.addEventListener("change", () => { if (!inp._done) { inp._done = true; commitQty(c, inp.value); } });
  return inp;
}
// Количество набрано (Enter или ушли из поля): не число — вернуть прежнее; 350 кг — переспросить.
// false — продавец выбрал «Исправить» или закрыл вопрос: фокус остаётся в строке.
async function commitQty(c, text) {
  if (!S.cart.includes(c)) return false;
  const v = num(text);
  if (v > 0) c.qty = r3(v); else if (String(text).trim()) toast("Количество — число больше нуля, например 0,35", "bad");
  rows.delete(c);   // поле с недописанным числом заменить, даже если количество прежнее
  drawCart(); markCart();
  if (suspicious(c) && !dlgOpen) return askBig(c);
  return true;
}
// Строка чека рисуется заново, только если в ней что-то изменилось (слабый терминал, см. drawTiles).
const rows = new WeakMap();   // строка S.cart → {node, sig}
function cartRow(c) {
  const sum = el("div", { class: "rs" }, fmt(lineSum(c.qty, c.price)));
  const cut = c.price_list !== null && c.price !== c.price_list;
  const price = el("button", { class: "price" + (cut ? " cut" : "") + (c.price > 0 ? "" : " zero"), title: "Скидка или своя цена", onclick: () => editPrice(c) },
    cut ? el("s", {}, fmt(c.price_list)) : null, c.price > 0 ? fmt(c.price) + " ₸ / " + c.unit : "цена?");
  const drop = () => { const k = S.cart.indexOf(c); if (k >= 0) S.cart.splice(k, 1); };
  return el("div", { class: "rline", "data-code": c.code },
    el("div", { class: "rn" }, c.name), sum,
    el("div", { class: "rctl" },
      el("button", { "aria-label": "Меньше", onclick: () => { c.qty = r3(c.qty - step(c.unit)); if (c.qty <= 0) drop(); drawCart(); markCart(); } }, "−"),
      qtyInput(c, sum),
      el("button", { "aria-label": "Больше", onclick: () => { c.qty = r3(c.qty + step(c.unit)); S.scrollTo = c.code; drawCart(); markCart(); } }, "+"),
      price,
      el("button", { class: "x", tabindex: "-1", "aria-label": "Убрать из чека: " + c.name, onclick: () => { drop(); drawCart(); markCart(); } }, "×")));
}
function drawCart() {
  const box = $("rlines");
  $("receipt").classList.toggle("editing", !!S.editUid);
  $("rtitle").textContent = S.editUid ? "Исправление чека №" + (S.editNo || "—") : "Чек";
  $("rclear").hidden = !S.cart.length && !S.editUid;
  $("rclear").textContent = S.editUid ? "Отменить правку" : "Очистить";
  let target = null;
  const want = S.cart.map((c) => {
    const sig = [c.qty, c.price, c.price_list, c.unit, c.name].join("|");
    let r = rows.get(c);
    if (!r || r.sig !== sig) rows.set(c, r = { node: cartRow(c), sig });
    if (c.code === S.scrollTo) target = r.node;
    return r.node;
  });
  if (!want.length) want.push(el("div", { class: "rempty" }, "Нажмите на позицию слева — она появится в чеке."));
  const keep = new Set(want);
  for (const n of [...box.children]) if (!keep.has(n)) n.remove();
  want.forEach((n, i) => { if (box.children[i] !== n) box.insertBefore(n, box.children[i] || null); });
  // Новая или изменённая строка — в поле зрения: длинный чек иначе растёт вниз за край экрана.
  if (target) {
    target.classList.add("flash");
    if (target.scrollIntoView) target.scrollIntoView({ block: "nearest" });
  }
  S.scrollTo = null;
  setTotals(false);
  // Исправление чека: прежний способ оплаты подсвечен, чтобы было видно, что именно меняется.
  for (const b of $("pay").querySelectorAll("button")) {
    b.disabled = !S.cart.length;
    const was = !!S.editUid && b.dataset.pay === (S.editPay === "transfer" ? "kaspi_qr" : S.editPay);
    b.classList.toggle("was", was);
    b.title = was ? "Этим способом чек был оплачен до исправления" : "";
  }
}
// Цена строки: скидка −5 % / −10 % от цены по прейскуранту или своя цена — своим окном, а не окном
// браузера, где новую цену приходилось считать в уме. Цена 0 не принимается.
async function editPrice(c) {
  if (!S.cart.includes(c) || dlgOpen) return;
  const v = await askPrice({ name: c.name, unit: c.unit, list: c.price_list, cur: c.price });
  if (v === null || !S.cart.includes(c)) return;
  c.price = v; drawCart();
  if (suspicious(c)) await askBig(c);
}
function clearCart() {
  if (S.editUid ? !window.confirm("Отменить правку чека? Чек останется прежним.") : (S.cart.length > 2 && !window.confirm("Очистить чек?"))) return;
  S.cart = []; S.editUid = null; S.editNo = null; S.editPay = null; drawCart(); markCart(); sheet(false);
}
function sheet(open) { $("receipt").classList.toggle("open", open); $("scrim").hidden = !open; }

// Кнопка способа оплаты. До пробития: цена у каждой строки (чек на 0 ₸ не пробивается ни одним способом),
// переспрос подозрительных строк, затем окно подтверждения — у наличных окно сдачи, у Kaspi
// и Народного «оплата прошла?»: одно случайное касание больше не пробивает чек.
let paying = false;
async function startPay(kind) {
  if (!S.cart.length || dlgOpen || paying) return;
  paying = true;
  try {
    // Количество, которое ещё набирают, фиксируется первым: пробивается то, что на экране.
    const a = document.activeElement, row = a && a.tagName === "INPUT" && a.closest ? a.closest("#rlines [data-code]") : null;
    if (row && !a._done) { a._done = true; const c = S.cart.find((x) => x.code === row.dataset.code); if (c) await commitQty(c, a.value); }
    if (dlgOpen || !S.cart.length) return;
    const zero = S.cart.findIndex((c) => !(c.price > 0));
    if (zero >= 0) {
      toast("У «" + S.cart[zero].name + "» нет цены — впишите её. Чек на 0 ₸ не пробивается.", "bad");
      await editPrice(zero); return;
    }
    for (const c of [...S.cart]) if (suspicious(c) && !(await askBig(c))) return;
    if (!S.cart.length) return;
    if (kind === "cash") { askCash(); return; }
    if (await confirmPay(kind)) pay(kind);
  } finally { paying = false; }
}
// got — сколько дал покупатель (окно наличных; пусто — без расчёта сдачи).
function pay(kind, got) {
  if (!S.cart.length) return;
  if (S.cart.some((c) => !(c.price > 0)) || !(cartTotal() > 0)) { toast("Чек на 0 ₸ не пробивается — впишите цену", "bad"); return; }
  const late = !!closedText(), edit = !!S.editUid;
  // Правка чека, который ещё в очереди: та же запись с новой версией. День, продавец и время пробития —
  // прежние; «правкой» (edit) она становится, только если чек уже был на сервере.
  const prev = S.editUid ? S.queue.find((q) => q.uid === S.editUid) : null;
  const entry = { uid: S.editUid || uuid(), ver: nextVer(), point: S.point.id, no: S.editNo || (prev && prev.no) || null,
    date: prev ? prev.date : S.editUid ? (S.editDate || today()) : today(), seller: prev ? prev.seller : S.seller,
    pay_kind: kind, total: cartTotal(), created: prev ? prev.created : new Date().toISOString(), state: "wait",
    edit: prev ? !!prev.edit : !!S.editUid, sent: !!prev && (!!prev.sent || inFlight(prev.uid)),
    lines: S.cart.map((c) => ({ item_code: c.code, item_name: c.name, unit: c.unit, qty: c.qty, price: c.price, price_list: c.price_list })) };
  const k = S.queue.findIndex((q) => q.uid === entry.uid);   // правка остаётся на месте: номера чекам сервер даёт по порядку
  if (k >= 0) S.queue[k] = entry; else S.queue.push(entry);
  saveQueue();
  // «Чек пробит · 810 ₸ · Наличные · сдача 190 ₸»: сдача остаётся перед глазами и после окна наличных.
  // Без связи — честно: чек на планшете и уйдёт позже (досылка), а не «пробит».
  const change = kind === "cash" && got > 0 ? r2(got - entry.total) : null;
  const what = money(entry.total) + " · " + payName(kind) + (change === null ? "" : change > 0 ? " · сдача " + money(change) : " · без сдачи")
    + (late ? ". Смена уже закрыта — закройте её заново" : "");
  const offMsg = (edit ? "Правка чека сохранена на планшете" : "Чек сохранён на планшете") + ", уйдёт при связи · " + what;
  const off = !S.online || (typeof navigator !== "undefined" && navigator.onLine === false);
  // 0065: на точке с фискальным чеком «пробит» скажет налоговая («Чек пробит в налоговой · ФП …», там же сдача):
  // до её ответа чек только сохранён
  const fiscal = fiscalOn() && !off;
  toast(off ? offMsg : fiscal ? (edit ? "Правка чека сохранена · " : "Чек сохранён · ") + what + ". Пробиваю в налоговую…"
    : (edit ? "Чек исправлен · " : "Чек пробит · ") + what);
  if (fiscal && change !== null) changeNote.set(entry.uid, change > 0 ? "сдача " + money(change) : "без сдачи");
  S.cart = []; S.editUid = null; S.editNo = null; S.editPay = null; drawCart(); sheet(false);
  // Следующий покупатель начинает с чистого поиска, а не со старого фильтра.
  if (S.q) { S.q = ""; $("q").value = ""; drawTiles(); } else { $("q").value = ""; markCart(); }
  // Связь пропала только что (планшет ещё считал себя на связи): чек не ушёл — сказать об этом.
  const sess = S.sess;
  flush().then(() => {
    if (!off && sess === S.sess && !S.online && S.queue.some((q) => q.uid === entry.uid && q.ver === entry.ver && unsent(q))) toast(offMsg);
  });
}

// Наличные: сколько дал покупатель и сколько сдачи. Можно пропустить — сдача ни на что не влияет,
// в учёт идёт сумма чека.
function askCash() {
  if (!S.cart.length) return;
  const total = cartTotal(), box = $("cashbox"), inp = $("cashgot");
  const round = (n, s) => Math.ceil(n / s) * s;
  const opts = [...new Set([total, round(total, 500), round(total, 1000), round(total, 5000), round(total, 10000)])].filter((v) => v >= total).slice(0, 4);
  $("cashsum").textContent = money(total); inp.value = "";
  $("cashok").textContent = S.editUid ? "Исправить чек" : "Пробить чек";
  const warn = payWarn(); $("cashwarn").hidden = !warn; $("cashwarn").textContent = warn || "";
  const quick = $("cashquick"); quick.innerHTML = "";
  for (const v of opts) quick.append(el("button", { type: "button", onclick: () => { inp.value = v; show(); } }, v === total ? "Без сдачи" : fmt(v)));
  const show = () => { const got = num(inp.value); const ch = got - total;
    $("cashchange").textContent = !(got > 0) ? "—" : ch < 0 ? "не хватает " + money(-ch) : money(ch);
    $("cashchange").className = ch < 0 && got > 0 ? "bad" : ""; $("cashok").disabled = got > 0 && ch < 0; };
  inp.oninput = show; show();
  $("cashok").onclick = () => { if ($("cashok").disabled || box.hidden) return; box.hidden = true; pay("cash", num(inp.value)); };
  $("cashcancel").onclick = () => { box.hidden = true; };
  // Enter в окне сдачи пробивает чек, Esc — назад. Не хватает денег — Enter ничего не делает.
  box.onkeydown = (e) => {
    if (e.key === "Escape") { e.preventDefault(); box.hidden = true; }
    else if (e.key === "Enter" && !e.repeat && e.target === inp) { e.preventDefault(); $("cashok").click(); }
  };
  box.hidden = false; setTimeout(() => inp.focus(), 0);
}

// ---------------------------------------------------------------- окна
// Своё окно вместо системных prompt/confirm: на планшете системное окно мелкое, без кнопок скидки и без
// понятного «Enter = главная кнопка». o: { title, text, warn, body: [узлы], focus: узел,
// buttons: [{ text, value | () => value, primary }] }. Значение нажатой кнопки — результат Promise;
// функция, вернувшая undefined, оставляет окно открытым (ошибка ввода). Esc и щелчок мимо окна — null.
let dlgOpen = null;
function dialog(o) {
  return new Promise((resolve) => {
    let done = false;
    const finish = (v) => { if (done) return; done = true; ov.remove(); dlgOpen = null; resolve(v); };
    const btns = o.buttons.map((b) => el("button", { type: "button", class: b.primary ? "primary" : "",
      onclick: () => { const v = typeof b.value === "function" ? b.value() : b.value; if (v !== undefined) finish(v); } }, b.text));
    const main = btns[o.buttons.findIndex((b) => b.primary)] || btns[btns.length - 1];
    const card = el("div", { class: "cashcard dlg" },
      o.title ? el("h3", {}, o.title) : null,
      o.text ? el("p", {}, o.text) : null,
      o.warn ? el("div", { class: "cashwarn" }, o.warn) : null,
      ...(o.body || []),
      el("div", { class: "dlgbtns", style: "grid-template-columns:repeat(" + btns.length + ",1fr)" }, btns));
    const ov = el("div", { class: "cashbox", role: "dialog", "aria-modal": "true", "aria-label": o.title || "Вопрос" }, card);
    ov.addEventListener("mousedown", (e) => { if (e.target === ov) finish(null); });
    ov.addEventListener("keydown", (e) => {
      if (e.key === "Escape") { e.preventDefault(); finish(null); return; }
      if (e.key === "Enter") {
        // Зажатый Enter (повтор) не должен проскочить подтверждение; на кнопке Enter нажимает её саму.
        if (e.repeat) { e.preventDefault(); return; }
        if (!(e.target instanceof HTMLButtonElement)) { e.preventDefault(); main.click(); }
        return;
      }
      if (e.key === "Tab") {   // фокус не уходит за окно, на кнопки оплаты под ним
        const f = [...card.querySelectorAll("button, input")].filter((n) => !n.disabled);
        const i = f.indexOf(document.activeElement);
        if (e.shiftKey && i <= 0) { e.preventDefault(); f[f.length - 1].focus(); }
        else if (!e.shiftKey && i === f.length - 1) { e.preventDefault(); f[0].focus(); }
      }
    });
    document.body.append(ov); dlgOpen = finish;
    setTimeout(() => { const f = o.focus || main; f.focus(); if (f.select) f.select(); }, 0);
  });
}
// Безнал: «Kaspi · 1 700 ₸ — оплата прошла?» Enter — пробить.
const PAY_HINT = { kaspi_qr: "QR, карта или перевод на Kaspi: проверьте, что деньги пришли.", card: "QR или карта: проверьте, что терминал Народного показал «Одобрено»." };
async function confirmPay(kind) {
  return !!(await dialog({ title: payName(kind) + " · " + money(cartTotal()) + " — оплата прошла?",
    text: (S.editUid ? "Исправление чека №" + (S.editNo || "—") + ". " : "") + (PAY_HINT[kind] || ""),
    warn: payWarn(),
    buttons: [{ text: "Отмена", value: false }, { text: S.editUid ? "Исправить чек" : "Пробить чек", value: true, primary: true }] }));
}
// Цена строки. list — цена по прейскуранту (null — в меню цены нет), cur — нынешняя. Результат — цена или null.
async function askPrice({ name, unit, list, cur }) {
  const err = el("div", { class: "err" });
  const inp = el("input", { type: "text", inputmode: "decimal", autocomplete: "off", "aria-label": "Своя цена за " + unit,
    value: cur > 0 && cur !== list ? qtyStr(cur) : "" });
  inp.addEventListener("input", () => { err.textContent = ""; });
  const own = () => {
    const v = num(inp.value);
    if (!(v > 0)) { err.textContent = "Впишите цену больше нуля"; inp.focus(); return undefined; }
    return r2(v);
  };
  const pick = (v) => { if (dlgOpen) dlgOpen(v); };
  const body = [];
  if (list > 0) {
    // Цена со скидкой — целыми тенге: на кассе тиынов нет.
    const opt = (pct) => Math.max(1, Math.round(list * (100 - pct) / 100));
    body.push(el("div", { class: "dlgquick" },
      el("button", { type: "button", onclick: () => pick(opt(5)) }, "−5 %", el("small", {}, fmt(opt(5)) + " ₸")),
      el("button", { type: "button", onclick: () => pick(opt(10)) }, "−10 %", el("small", {}, fmt(opt(10)) + " ₸")),
      el("button", { type: "button", disabled: cur === list, onclick: () => pick(list) }, "Без скидки", el("small", {}, fmt(list) + " ₸"))));
  }
  body.push(el("label", {}, "Своя цена за " + unit + ", ₸"), inp, err);
  const v = await dialog({ title: (list > 0 ? "Скидка · " : "Цена · ") + name,
    text: list > 0 ? "По прейскуранту " + fmt(list) + " ₸ / " + unit + "." : "Цена в меню не задана — впишите цену за " + unit + ".",
    body, focus: list > 0 && touch() ? null : inp,   // на планшете со скидкой — не открывать клавиатуру поверх кнопок
    buttons: [{ text: "Отмена", value: null }, { text: list > 0 ? "Своя цена" : "Добавить", value: own, primary: true }] });
  return v === null || v === undefined ? null : v;
}
// Переспрос подозрительной строки. true — строка теперь верна (исправили или подтвердили), false — отмена.
async function askBig(c) {
  const sum = lineSum(c.qty, c.price);
  let r;
  if (isKg(c) && c.qty > BIG_KG) {
    const alt = r3(c.qty / 1000), altS = alt.toLocaleString("ru-RU", { minimumFractionDigits: 3, maximumFractionDigits: 3 });
    r = await dialog({ title: "Вы ввели " + fmtQty(c.qty) + " кг. Может, " + altS + "?",
      text: "«" + c.name + "»: " + fmtQty(c.qty) + " кг на " + money(sum) + ". Вес вводится в килограммах: 350 г — это 0,350.",
      buttons: [{ text: altS + " кг", value: "fix", primary: true }, { text: "Да, " + fmtQty(c.qty) + " кг", value: "yes" }] });
    if (r === "fix" && S.cart.includes(c)) { c.qty = alt; S.scrollTo = c.code; drawCart(); markCart(); return true; }
  } else {
    r = await dialog({ title: "Строка на " + money(sum) + " — всё верно?",
      text: "«" + c.name + "»: " + fmtQty(c.qty) + " " + c.unit + " × " + fmt(c.price) + " ₸.",
      buttons: [{ text: "Исправить", value: "edit", primary: true }, { text: "Да, верно", value: "yes" }] });
    if (r === "edit") {
      const row = [...$("rlines").querySelectorAll(".rline")].find((n) => n.dataset.code === c.code);
      const inp = row && row.querySelector("input"); if (inp) inp.focus();
      return false;
    }
  }
  if (r === "yes") { c.sure = sureKey(c); return true; }
  return false;
}

// ---------------------------------------------------------------- очередь и досылка
// Запись очереди — чек целиком плюс служебные поля: ver — версия, меняется при каждой правке на планшете;
// point — чья запись; sent — отправка уже уходила без ответа, чек мог дойти до сервера.
// Состояния: wait — ждёт отправки; bad — сервер отказал; drop — продавец удалил чек, который мог уже
// дойти до сервера: досылка отменит его там (check_void) с причиной продавца.
// 0065: версия - время планшета (не меньше прежней +1): версии разных вкладок сравнимы при слиянии очереди.
let verSeq = Date.now();
const nextVer = () => (verSeq = Math.max(verSeq + 1, Date.now()));
const unsent = (q) => q.state === "wait" || q.state === "drop";
const inFlight = (uid) => !!S.sending && S.sending.uid === uid;
// Правку уже существующего чека сервер не принимает: смена закрыта или чек старый (контракт п. 5); 0065 - и чек,
// про который неизвестно, пробит ли он в налоговой.
const LOCKED = /^(Смена закрыта|Чек слишком старый|Чек уже пробит в налоговой|Чек пробивается в налоговой|Неизвестно, пробит ли чек)/;
const changeNote = new Map();   // 0065: uid → «сдача 190 ₸» для сообщения «Чек пробит в налоговой»
const sig = (pay, lines) => pay + "|" + lines.map((l) => l.item_code + ":" + Number(l.qty) + ":" + Number(l.price)).join(",");
let retryTimer = null;
function retry(ms) { clearTimeout(retryTimer); retryTimer = setTimeout(() => { retryTimer = null; flush(); }, ms); }

// Повтор после потерянного ответа: чек с этим uid уже на сервере, и правку сервер не принимает. Если там
// ровно то, что ушло с планшета, чек на месте — отказ относится не к нему.
async function landed(q, who) {
  try {
    const r = await call("check_list", { date: q.date }, who);
    const c = r && r.ok && (r.checks || []).find((x) => x.uid === q.uid);
    return !!c && c.status === "active" && sig(c.pay_kind, c.lines || []) === sig(q.pay_kind, q.lines);
  } catch { return false; }
}

// Досылка идёт по живой очереди, а не по снимку: каждый шаг берёт первую неотправленную запись своей
// точки. Пробитый во время отправки чек уйдёт следующим шагом, исправленный — новой версией: запись
// убирается из очереди, только если за время запроса её версия не изменилась.
async function flush() {
  if (S.flushing || !S.point || S.authFail) return;
  const run = {}, sess = S.sess, who = { pin: S.pin, point: S.point.id };
  const skip = new Set();   // uid:ver, на которых сервер ответил ошибкой 5xx: вернёмся к ним по таймеру
  let sentSome = false;     // дошёл хоть один чек — переспросить, не закрыта ли смена и сколько чеков после закрытия
  const jobs = [];          // 0053: чеки, дошедшие до сервера, - пробить в налоговой (точка с фискализацией)
  S.flushing = run; clearTimeout(retryTimer); retryTimer = null;
  try {
    for (;;) {
      const q = S.queue.find((x) => unsent(x) && x.point === who.point && !skip.has(x.uid + ":" + x.ver));
      if (!q) break;
      const sent = { uid: q.uid, ver: q.ver }, act = q.state === "drop" ? "check_void" : "check_save";
      let r;
      S.sending = sent;
      try {
        r = act === "check_void" ? await call("check_void", { uid: q.uid, reason: q.drop_reason }, who)
          : await call("check_save", { uid: q.uid, date: q.date, seller: q.seller, pay_kind: q.pay_kind,
              lines: q.lines.map((l) => ({ item_code: l.item_code, qty: l.qty, price: l.price })) }, who);
        r = r || {};
        if (act === "check_save" && !r.ok && LOCKED.test(r.error || "") && await landed(q, who)) r = { ok: true };
      } catch (e) {
        if (sess !== S.sess) return;
        const cur = S.queue.find((x) => x.uid === sent.uid);
        if (cur && act === "check_save" && !cur.sent && e.maybe) { cur.sent = true; saveQueue(); }
        if (e.server) { skip.add(sent.uid + ":" + sent.ver); continue; }
        S.online = false; retry(15000); return;
      } finally { if (S.sending === sent) S.sending = null; }
      if (sess !== S.sess) return;   // вышли или вошли в другую точку: её очередь этот проход не трогает
      S.online = true;
      if (r.code === "throttled") {
        toast("Сервер временно закрыл вход по коду. Чеки сохранены на планшете и уйдут позже.", "bad"); retry(60000); return;
      }
      if (r.error === "Нет доступа") {   // код точки сменили: каждый повтор считался бы неверным кодом
        authLost(); return;
      }
      const cur = S.queue.find((x) => x.uid === sent.uid), same = !!cur && cur.ver === sent.ver;
      if (act === "check_void") {
        if (r.ok || r.error === "Чек не найден") {
          if (r.ok && fiscalOn()) { queueFiscal(sent.uid, "return"); jobs.push({ uid: sent.uid, op: "return", print: false }); }   // пробитый - чек возврата
          if (same) unqueue(cur);
          if (r.ok) toast("Удалённый чек успел дойти до сервера — там он отменён");
        } else if (same) { cur.state = "bad"; cur.error = r.error || "Сервер не отменил чек"; toast("Чек не отменён: " + cur.error, "bad"); }
      } else if (r.ok) {
        sentSome = true;
        // Пробит только что (а не досылка вчерашнего) - печать чека сразу, если она включена.
        if (same && fiscalOn()) { queueFiscal(sent.uid); jobs.push({ uid: sent.uid, op: "sale", print: autoPrint() && Date.now() - Date.parse(cur.created || 0) < 600000,
          note: changeNote.get(sent.uid) || "" }); }
        if (same) unqueue(cur);
        else if (cur) { cur.sent = true; if (!cur.no && r.check) cur.no = r.check.no; }   // уйдёт новая версия
      } else if (same && cur.state === "wait") {
        cur.state = "bad"; cur.error = r.error || "Сервер не принял чек"; toast("Чек не принят: " + cur.error, "bad");
        // Смену закрыли (возможно, на другом устройстве) — полоса и окно оплаты должны знать новое время сразу,
        // а не через плановый опрос раз в 3 минуты.
        if (/^Смена закрыта/.test(cur.error)) refreshClosed();
      }
      saveQueue();
    }
    if (skip.size) retry(15000);
  } finally {
    if (S.flushing === run) S.flushing = null;
    if (sess === S.sess) { drawSync(); if (!$("shift").hidden) drawShift(); else if (sentSome) refreshClosed(); }
  }
  // 0053: пробить дошедшие чеки в налоговой и повторить не пробитые раньше. Уже после досылки: ответ Webkassa
  // идёт до 45 секунд, и пробитый за это время чек не должен ждать его в очереди.
  if (sess !== S.sess || !fiscalOn()) return;
  for (const j of jobs) { if (sess !== S.sess) return; await fiscalize(j.uid, { op: j.op, print: j.print, note: j.note }); changeNote.delete(j.uid); }
  if (sess === S.sess) await retryPending();
  if (sess === S.sess && !$("shift").hidden) drawShift();
}
function drawSync() {
  const s = $("sync"); if (!S.point) return;
  const wait = S.queue.filter(unsent).length, bad = S.queue.filter((q) => q.state === "bad").length;
  s.className = "sync" + (bad || S.authFail ? " bad" : wait ? " wait" : "");
  s.textContent = bad ? "Не приняты сервером: " + bad + (wait ? " · ждут: " + wait : "")
    : wait ? (S.authFail ? "Код точки не принят — войдите заново · ждут: " : S.online ? "Отправляю: " : "Нет связи · ждут отправки: ") + wait
    : S.authFail ? "Код точки не принят - войдите заново" : "Все чеки на сервере";
  drawFiscalWarn();
}

// ---------------------------------------------------------------- смена
// Закрыть смену с неотправленными чеками сегодняшнего дня нельзя: отчёт выйдет без них, а опоздавший чек
// потом молча изменит закрытый день. Чеки прошлых дней и непринятые — предупреждение.
let leaving = false;
function closeShift(e) {
  const day = today(), now = S.queue.filter((q) => unsent(q) && q.date === day).length;
  if (now) {
    e.preventDefault(); flush();
    window.alert("Ещё не ушли на сервер чеки за сегодня: " + now + ". Без них отчёт смены выйдет неполным и касса не сойдётся. " +
      (S.authFail ? "Сервер не принимает код точки — выйдите, войдите заново и дождитесь надписи «Все чеки на сервере»."
        : S.online ? "Дождитесь надписи «Все чеки на сервере» и закройте смену."
        : "Нет связи: когда она появится и чеки уйдут (надпись «Все чеки на сервере»), закройте смену."));
    return;
  }
  const old = S.queue.filter(unsent).length, bad = S.queue.filter((q) => q.state === "bad").length;
  if ((old || bad) && !window.confirm("На планшете есть чеки не на сервере" + (old ? ": прошлых дней ждут отправки — " + old : "") +
      (bad ? (old ? ", " : ": ") + "не приняты сервером — " + bad : "") +
      ". В отчёт они не попадут. Разберите их во вкладке «Смена» или позвоните в офис. Всё равно перейти к закрытию смены?")) { e.preventDefault(); return; }
  // 0065: точка с фискальным чеком: пока в налоговой не пробиты чеки дня, к закрытию не пускаем. Закрытие сначала
  // закрыло бы смену в учёте, Z-отчёт потом отказал бы, а чек, который не пробивается, после закрытия без
  // собственника уже не отменить.
  if (fiscalOn()) {
    e.preventDefault();
    const href = (e.currentTarget && e.currentTarget.getAttribute && e.currentTarget.getAttribute("href")) || "index.html";
    fiscalReadyToClose().then((go) => { if (go) leaveTo(href); });
    return;
  }
  leaveTo(null);
}
// Уход на страницу закрытия смены. Дневной отчёт (index.html) берёт «Смену сдал» из tandem_kassa_seller: перед
// уходом там - продавец именно этой кассы (вторая вкладка кассы могла записать туда своего). href - переход
// самой кассой (после проверки налоговой), null - ссылка уходит сама.
function leaveTo(href) {
  store.set("tandem_kassa_seller", S.seller);
  leaving = true; setTimeout(() => { leaving = false; }, 3000);
  if (href) window.location.href = href;
}
// 0065: можно ли закрывать смену с точки зрения налоговой. Без связи - можно (Z без связи всё равно не снимется,
// сервер сам откажет). Не пробиты продажи дня - нельзя; не пробиты возвраты - спросить.
async function fiscalReadyToClose() {
  const day = today();
  let r;
  try { r = await call("check_list", { date: day }); } catch { return true; }
  if (r && r.error === "Нет доступа") { authLost(); return false; }
  if (!r || !r.ok) return true;
  const list = (r.checks || []).map((c) => ({ ...c, date: day }));
  const sales = list.filter((c) => c.status === "active" && Number(c.total) > 0 && !["ok", "off"].includes((c.fiscal || {}).status)).length;
  const returns = list.filter((c) => c.status === "void" && fiscalOp(c) === "return").length;
  if (sales) {
    catchUpFiscal(list);
    showTab("shift");
    window.alert("Не пробиты в налоговой чеков за сегодня: " + sales + ". С ними смену не закрыть: Z-отчёт Webkassa не снимется, "
      + "а после закрытия такой чек без собственника не отменить.\n\nВо вкладке «Смена» нажмите у чека «Пробить в налоговой» "
      + "(или «Проверить в налоговой»). Не пробивается - позвоните в офис; чек, по которому продажи не было, отмените. Потом закройте смену.");
    return false;
  }
  if (returns) {
    catchUpFiscal(list);
    return window.confirm("Не пробиты в налоговой возвраты отменённых чеков: " + returns + ". Касса пробьёт их сама, но Z-отчёт "
      + "снимется без них, и в отчёте Webkassa за смену будет больше продаж, чем в учёте. Закрыть смену сейчас?");
  }
  return true;
}

let shiftSeq = 0;
async function drawShift() {
  const box = $("shift"), seq = ++shiftSeq, sess = S.sess, day = today();
  const head = (extra) => { box.innerHTML = ""; box.append(el("h2", {}, "Смена · " + ddmm(day)), ...(extra || []).filter(Boolean)); };
  if (!box.firstChild) head([el("div", { class: "state" }, "Загружаю чеки…")]);
  let data = null, offline = false;
  // 0065: журнал внесений и изъятий дня - рядом, для сверки с формой закрытия смены
  const jr = fiscalOn() && !S.authFail ? moneyJournal(day) : Promise.resolve(null);
  try {
    if (S.authFail) throw new Error("Нет доступа");   // 0065: с непринятым кодом сервер не спрашиваем
    const r = await call("check_list", { date: day });
    if (r.ok) data = r;
    else { if (r.error === "Нет доступа" && sess === S.sess) authLost(); throw new Error(r.error); }
  } catch (e) { offline = true; }
  const journal = await jr;
  if (seq !== shiftSeq || sess !== S.sess) return;
  if (data) setClosed(data, day);
  const server = data ? data.checks.map((c) => ({ ...c, date: day })) : [];
  if (data && fiscalOn()) { catchUpFiscal(server); catchUpPast(false); }
  const onSrv = new Map(server.map((c) => [c.uid, c]));
  const t = { count: 0, total: 0, cash: 0, kaspi_qr: 0, transfer: 0, card: 0 };
  if (data) for (const k of Object.keys(t)) t[k] = Number(data.totals[k]) || 0;
  // Итоги — по тому, что пробито, а не по тому, что дошло: неотправленный чек добавляем, правка дошедшего
  // заменяет его сумму, удаляемый вычитаем.
  for (const q of S.queue.filter((x) => unsent(x) && x.date === day)) {
    const c = onSrv.get(q.uid);
    if (c && c.status !== "active") continue;
    if (c) { t.count -= 1; t.total -= Number(c.total); t[c.pay_kind] -= Number(c.total); }
    if (q.state === "wait") { t.count += 1; t.total += q.total; t[q.pay_kind] += q.total; }
  }
  // Всё, что лежит на планшете, — любой даты: ждёт отправки, удаляется или отклонено сервером.
  const local = [...S.queue].sort((a, b) => (b.date + b.created).localeCompare(a.date + a.created));
  head([
    offline ? el("div", { class: "note" }, "Нет связи: показаны только чеки, которые ещё не ушли на сервер. ", el("button", { class: "link", onclick: drawShift }, "Обновить")) : null,
    // Закрытая смена: чеки, вошедшие в закрытие, правятся только после того, как собственник откроет смену;
    // поздние (пробиты после закрытия) — здесь же, кнопками у чека, до повторного закрытия.
    data && data.closed_at ? el("div", { class: "note" },
      el("b", {}, "Смена за " + dm(day) + " закрыта в " + hhmm(data.closed_at) + "."),
      " Чтобы исправить или отменить чек, вошедший в закрытие, попросите собственника открыть смену: сводка по точкам → отчёт дня → «Открыть смену для исправления».",
      lateText() ? el("div", { class: "late" }, el("b", {}, lateText()),
        " Эти чеки (пометка «после закрытия») можно исправить или отменить здесь, затем закройте смену заново.") : null) : null,
    // Без связи итогов сервера нет: честно показываем, сколько ещё не отправлено, а не «Итого за смену».
    el("div", { class: "kpis" },
      el("div", { class: "kpi main" }, el("span", {}, offline ? "Не отправлено" : "Итого за смену"), el("b", {}, money(t.total))),
      el("div", { class: "kpi" }, el("span", {}, offline ? "Чеков не отправлено" : "Чеков"), el("b", {}, String(t.count))),
      ...(offline ? [] : Object.entries(PAY).map(([k, title]) => el("div", { class: "kpi" }, el("span", {}, title),
        el("b", {}, money(t[k] + (k === "kaspi_qr" ? t.transfer : 0))))))),
    el("div", { class: "shiftbar" },
      el("a", { class: "link", href: "index.html", onclick: closeShift }, "Закрыть смену: пересчёт наличных и расходы →"),
      el("button", { class: "link", onclick: drawShift }, "Обновить список")),
    fiscalBar(journal),
    local.length ? el("h3", { class: "qhead" }, "Не на сервере: " + local.length) : null,
    local.some((q) => q.date !== day) ? el("div", { class: "dim" }, "Здесь и чеки прошлых дней: они уходят в отчёт своего дня. Если сервер не принял чек по дате — позвоните в офис.") : null,
  ]);
  for (const q of local) box.append(checkCard(q, true));
  // 0065: прошлые дни - только то, что не пробито в налоговой: касса пробивает сама, здесь видно и можно нажать
  const past = fiscalOn() ? S.pastFiscal.filter((c) => !S.queue.some((q) => q.uid === c.uid)) : [];
  if (past.length) {
    box.append(el("h3", { class: "qhead" }, "Не пробиты в налоговой за прошлые дни: " + past.length),
      el("div", { class: "dim" }, "Чек прошлого дня пробивается в сегодняшнюю смену Webkassa. Отменить или исправить его можно, пока смена того дня не закрыта."));
    for (const c of past) box.append(checkCard(c, false, c.closedAt, () => catchUpPast(true)));
  }
  const list = server.filter((c) => !S.queue.some((q) => q.uid === c.uid));
  if ((local.length || past.length) && list.length) box.append(el("h3", { class: "qhead" }, "На сервере"));
  for (const c of list) box.append(checkCard(c, false, data.closed_at));
  if (!local.length && !list.length && !offline) box.append(el("div", { class: "state" }, "За сегодня чеков ещё нет. Пробейте первый на вкладке «Продажа»."));
}
// 0053, 0065: что чеку нужно от налоговой: sale - пробить продажу, return - пробить возврат (у «проверить
// продажу» сервер сначала узнаёт у Webkassa, была ли она), null - ничего. «Пробивается» тоже в очередь: свежий
// сервер отклонит («пробивается»), зависший - проверит. Чек до включения фискализации и с расхождением
// с налоговой (только отмена и офис) повтор не трогает.
function fiscalOp(c) {
  const f = c.fiscal || {};
  if (f.status === "off" || f.status === "mismatch") return null;
  if (c.status === "void") return f.return_status === "check" || (f.status === "ok" && f.return_status !== "ok" && f.return_status !== "manual") ? "return" : null;
  return c.status === "active" && Number(c.total) > 0 && f.status !== "ok" ? "sale" : null;
}
// 0053: что сервер видит не пробитым (чек сохранён, а вкладку закрыли до пробития; отмена, пока продажа ещё
// пробивалась; 0065 - «неизвестно, пробит ли» и зависший «пробивается»), - в очередь пробития: повтор
// (retryPending) пробьёт и такие чеки, а не только начатые на этом планшете.
// 0065: новый в списке чек после попытки перерисовывается всегда (пометка «неизвестно, пробит ли» или причина
// отказа видна сразу), уже известные - только если что-то пробилось: иначе «Смена» перерисовывалась бы по кругу.
function catchUpFiscal(list) {
  let added = false, fresh = false;
  for (const c of list) {
    const op = fiscalOp(c);
    if (op && pendingCount() < 50) { if (queueFiscal(c.uid, op)) fresh = true; added = true; }
  }
  if (added) retryPending().then((n) => { if ((n || fresh) && !$("shift").hidden) drawShift(); });
}
// 0065: не пробитые в налоговой чеки и возвраты двух прошлых дней (раньше касса искала только сегодняшние,
// и чек 23:50, не пробитый до полуночи, оставался без фискального признака). force - не ждать минуту с прошлого раза.
const shiftDay = (day, n) => { const d = new Date(day + "T12:00:00"); d.setDate(d.getDate() + n); return isoDate(d); };
async function catchUpPast(force) {
  if (!S.point || !fiscalOn() || S.authFail) return;
  if (!force && Date.now() - S.pastAt < 60000) return;
  const sess = S.sess, out = [], base = today();
  S.pastAt = Date.now();
  for (const back of [1, 2]) {
    const day = shiftDay(base, -back);
    let r;
    try { r = await call("check_list", { date: day }); } catch { return; }
    if (sess !== S.sess) return;
    if (!r || !r.ok) { if (r && r.error === "Нет доступа") authLost(); return; }
    for (const c of r.checks || []) {
      const x = { ...c, date: day, closedAt: r.closed_at }, f = x.fiscal || {};
      if (fiscalOp(x) || (x.status === "active" && f.status === "mismatch")) out.push(x);
    }
  }
  S.pastFiscal = out;
  catchUpFiscal(out);
  if (!$("shift").hidden) drawShift();
}
// 0053: полоса фискализации в «Смене» - сколько чеков не пробито в налоговой, X-отчёт, печать чека сразу;
// 0065 - журнал внесений и изъятий дня для сверки с формой закрытия смены (расчёт отчёта он не меняет).
function fiscalBar(journal) {
  if (!fiscalOn()) return null;
  const n = pendingCount();
  const auto = el("input", { type: "checkbox", checked: autoPrint(), onchange: (e) => setAutoPrint(e.target.checked) });
  return el("div", { class: "fiscalbar" },
    n ? el("div", { class: "note" }, el("b", {}, "Не пробиты в налоговой: " + n + "."),
      " Касса повторяет сама, когда есть связь. Чек без фискального признака покупателю не выдан - пробейте его кнопкой у чека.") : null,
    el("div", { class: "shiftbar" },
      el("button", { class: "link", onclick: (e) => showX(e.target) }, "X-отчёт: что пробито в налоговой"),
      el("button", { class: "link", onclick: () => showMoney("in") }, "Внести размен"),
      el("button", { class: "link", onclick: () => showMoney("out") }, "Изъять наличные"),
      el("label", { class: "chkopt" }, auto, "Печатать чек сразу после оплаты")),
    moneyLog(journal));
}
// 0065: внесения и изъятия дня в Webkassa. При закрытии смены их вписывают в форму сами: размен - в «Остаток на
// начало», изъятия на расходы - в «Расходы из кассы»; остаток при закрытии касса изымет сама («выручка сдана»).
function moneyLog(j) {
  const rows = j && Array.isArray(j.journal) ? j.journal : [];
  if (!rows.length) return null;
  const line = (m) => el("li", {}, el("span", {}, hhmm(m.at) + " · " + (m.kind === "in" ? "внесено" : "изъято") + " " + money(m.sum)
      + (m.reason ? " · " + m.reason : "") + (m.seller ? " · " + m.seller : "")),
    m.ok ? null : el("b", {}, " - не прошло" + (m.error ? ": " + m.error : "")));
  return el("div", { class: "note ok moneylog" },
    el("b", {}, "Размен и изъятия за сегодня (Webkassa): внесено " + money(j.in) + ", изъято " + money(j.out) + "."),
    " Сверьте с формой закрытия смены: размен - «Остаток на начало», изъятия на расходы - «Расходы из кассы».",
    el("ul", { class: "clines" }, rows.map(line)));
}
// Webkassa: 0 наличные, 1 карта (у нас - Народный), 4 мобильный платёж (у нас - Kaspi).
const WK_PAY = { 0: "Наличные", 1: "Народный (карта)", 4: "Kaspi (мобильный платёж)" };
async function showX(btn) {
  if (dlgOpen) return;
  btn.disabled = true;
  let x;
  try { x = await xReport(); } finally { btn.disabled = false; }
  if (!x || dlgOpen) return;
  const row = (k, v) => el("div", { class: "cashrow" }, el("span", {}, k), el("b", {}, v));
  const part = (title, p) => p && p.Count ? [el("label", {}, title + ": чеков " + p.Count),
    ...(p.PaymentsByTypesApiModel || []).filter((t) => t && t.Sum).map((t) => row(WK_PAY[t.Type] || "Оплата " + t.Type, money(t.Sum)))] : [];
  await dialog({ title: "X-отчёт · смена Webkassa №" + x.ShiftNumber,
    text: "Открыта " + (x.StartOn || "-") + ". Сверьте с итогами кассы: суммы совпадут, если все чеки смены пробиты в налоговой.",
    warn: x.OfflineMode || x.CashboxOfflineMode ? "Касса Webkassa в автономном режиме: чеки уйдут в налоговую, когда у неё появится связь." : null,
    body: [row("Документов", String(x.DocumentCount || 0)), ...part("Продажи", x.Sell), ...part("Возвраты", x.ReturnSell),
      // SumInCashbox копит наличные и прошлых смен, пока их не изъяли операцией Webkassa, - не сумма этой смены
      row("Наличные в Webkassa с прошлыми сменами", money(x.SumInCashbox))],
    buttons: [{ text: "Закрыть", value: true, primary: true }] });
}
// 0056: внесение размена и изъятие наличных - операции Webkassa, чтобы наличные в Webkassa совпадали с ящиком.
// Номер операции живёт, пока продавец не закрыл окно: повтор после обрыва связи не задвоит её, а сумма тогда
// не меняется. Отказ Webkassa операцию не провёл - следующая попытка идёт под новым номером.
async function showMoney(kind) {
  if (dlgOpen) return;
  const out = kind === "out";
  let ext = uuid(), sumV = "", whyV = "", msg = "", locked = false;
  for (;;) {
    const err = el("div", { class: "err", role: "alert" }, msg);
    const sum = el("input", { type: "text", inputmode: "decimal", class: "reason", autocomplete: "off", value: sumV, readonly: locked, "aria-label": "Сумма" });
    const why = out ? el("input", { type: "text", class: "reason", autocomplete: "off", maxlength: "300", value: whyV, readonly: locked, "aria-label": "На что" }) : null;
    for (const i of [sum, why]) if (i) i.addEventListener("input", () => { err.textContent = ""; });
    const v = await dialog({ title: out ? "Изъять наличные" : "Внести размен",
      text: out ? "Деньги, которые взяли из ящика посреди смены: расходы, часть выручки. Остаток при закрытии смены изымается сам."
        : "Размен в ящике на начало смены. При закрытии смены остаток наличных изымается сам, поэтому размен вносят каждое утро.",
      body: [el("label", {}, "Сумма, ₸"), sum, why ? el("label", {}, "На что") : null, why, err], focus: touch() ? null : sum,
      buttons: [{ text: "Назад", value: null }, { text: out ? "Изъять" : "Внести", primary: true, value: () => {
        const n = num(sum.value);
        if (!(n > 0)) { err.textContent = "Впишите сумму"; return undefined; }
        if (out && !why.value.trim()) { err.textContent = "Напишите, на что изъяли наличные"; return undefined; }
        return { sum: r2(n), reason: out ? why.value.trim() : "Размен" };
      } }] });
    if (!v) return;
    sumV = qtyStr(v.sum); whyV = out ? v.reason : "";
    const r = await moneyOp(kind, v.sum, v.reason, ext);
    if (r.ok) {
      toast((out ? "Изъято " : "Внесено ") + money(v.sum) + (r.cash != null ? " · наличных в Webkassa " + money(r.cash) : "") + (r.note ? ". " + r.note : ""));
      if (!$("shift").hidden) drawShift();   // 0065: журнал дня под кнопками
      return;
    }
    msg = r.error;
    // 0065: network - и обрыв до сервера, и «Webkassa не ответила» (операция могла пройти): тот же номер, сумма не меняется
    if (r.network) locked = true; else { ext = uuid(); locked = false; }
  }
}
// Что сказать продавцу о записи очереди и какие действия ей оставить.
function localNote(c) {
  if (c.state === "drop") return { text: "Чек уже отправлялся. Если он дошёл до сервера, его там отменят с причиной: " + c.drop_reason, acts: [] };
  if (c.state !== "bad") return { text: null, acts: ["edit", "drop"] };
  if (c.drop_reason) return { text: "Чек удалён на планшете, но на сервере остался: " + c.error + ".", acts: ["forget"] };
  if (LOCKED.test(c.error || "")) return { text: c.error + (c.edit ? ". На сервере чек остался прежним." : "."), acts: ["forget"] };
  if (/^Дата чека/.test(c.error || "")) return { text: "Сервер не принял чек за " + ddmm(c.date) + ": " + c.error + ". Позвоните в офис — чек внесут вручную, после этого удалите его здесь.", acts: ["edit", "drop"] };
  return { text: c.error + ". Исправьте чек или удалите его.", acts: ["edit", "drop"] };
}
// closedAt — время закрытия смены дня (null — не закрыта): чек, вошедший в закрытие, в кассе уже не
// правится и не отменяется; поздний чек — правится и отменяется до повторного закрытия.
// onAct - что сделать после кнопки налоговой у чека (по умолчанию - перерисовать «Смену»).
function checkCard(c, local, closedAt, onAct) {
  const isVoid = c.status === "void", bad = local && c.state === "bad", drop = local && c.state === "drop";
  const time = new Date(c.created_at || c.created).toLocaleTimeString("ru-RU", { hour: "2-digit", minute: "2-digit" });
  const n = local ? localNote(c) : null;
  const late = !local && !isVoid && isLate(c, closedAt);
  // 0053: пробитый в налоговой чек не исправляется - только отмена (чек возврата) и новый чек. 0065: так же -
  // «пробивается», «неизвестно, пробит ли» (мог уйти в налоговую) и «в налоговой другая сумма».
  const fiscalLocked = !local && c.fiscal && ["ok", "pending", "unknown", "mismatch"].includes(c.fiscal.status);
  const acts = local ? n.acts : isVoid || (closedAt && !late) ? [] : fiscalLocked ? ["void"] : ["edit", "void"];
  const fb = local ? { pills: [], acts: [], note: null } : fiscalBadges(c, { onAct: onAct || drawShift });
  return el("div", { class: "chk" + (isVoid ? " void" : "") + (local ? (bad ? " rejected" : " pending") : "") },
    el("div", { class: "chead" },
      el("b", {}, c.no ? "Чек №" + c.no : "Новый чек"), el("span", { class: "dim" }, (local || (c.date && c.date !== today()) ? ddmm(c.date) + " " : "") + time + (c.seller ? " · " + c.seller : "")),
      el("span", { class: "pill" }, payName(c.pay_kind)),
      local ? el("span", { class: "pill " + (bad ? "bad" : "warn") }, drop ? "удаляется" : bad ? "не принят" : "ждёт отправки") : null,
      late ? el("span", { class: "pill late", title: "Пробит после закрытия смены: в закрытый отчёт не вошёл" }, "после закрытия") : null,
      !local && c.edited ? el("span", { class: "pill warn" }, "исправлен") : null,
      isVoid ? el("span", { class: "pill bad" }, "отменён" + (c.void_reason ? ": " + c.void_reason : "")) : null,
      ...fb.pills,
      el("span", { class: "sum" }, money(c.total))),
    n && n.text ? el("div", { class: bad ? "err" : "dim" }, n.text) : null,
    fb.note ? el("div", { class: "err" }, fb.note) : null,
    el("ul", { class: "clines" }, c.lines.map((l) => el("li", {}, el("span", {}, l.item_name + " × " + fmtQty(l.qty)), el("span", {}, fmt(lineSum(l.qty, l.price)))))),
    acts.length || fb.acts.length ? el("div", { class: "cact" },
      ...fb.acts,
      acts.includes("edit") ? el("button", { onclick: () => startEdit(c) }, "Исправить") : null,
      acts.includes("drop") ? el("button", { onclick: () => dropLocal(c) }, "Удалить") : null,
      acts.includes("forget") ? el("button", { onclick: () => dropLocal(c) }, "Убрать с планшета") : null,
      acts.includes("void") ? el("button", { onclick: (e) => voidCheck(c, e.target) }, "Отменить чек") : null) : null);
}
function startEdit(c) {
  if (S.cart.length && !window.confirm("В чеке уже есть позиции. Заменить их исправляемым чеком?")) return;
  S.editUid = c.uid; S.editNo = c.no || null; S.editDate = c.date || today(); S.editPay = c.pay_kind || null;
  S.cart = c.lines.map((l) => { const i = S.byCode.get(l.item_code);
    return { code: l.item_code, name: l.item_name, unit: l.unit || (i && i.unit) || "шт", qty: Number(l.qty), price: Number(l.price),
      price_list: l.price_list === null || l.price_list === undefined ? null : Number(l.price_list) }; });
  showTab("sale"); drawCart(); markCart(); sheet(true);
}
// Причина отмены обязательна: её видят собственник и офис. Своё окно, как окно скидки: системное окно
// браузера на планшете мелкое, а частые причины здесь — одним касанием (касание вписывает причину в поле,
// но чек не отменяет: отмену подтверждает главная кнопка). Результат — причина или null (передумали).
const REASONS = ["Покупатель отказался", "Ошибка при пробитии", "Пробит дважды"];
async function askReason({ title, text, ok }) {
  const err = el("div", { class: "err", role: "alert" });
  const inp = el("input", { type: "text", class: "reason", autocomplete: "off", maxlength: "500", "aria-label": "Причина" });
  inp.addEventListener("input", () => { err.textContent = ""; });
  const quick = el("div", { class: "dlgreasons" }, REASONS.map((t) => el("button", { type: "button",
    onclick: () => { inp.value = t; err.textContent = ""; if (!touch()) inp.focus(); } }, t)));
  const take = () => {
    const v = inp.value.trim();
    if (!v) { err.textContent = "Без причины чек не отменить — выберите её выше или напишите свою"; inp.focus(); return undefined; }
    return v;
  };
  const v = await dialog({ title, text, body: [quick, el("label", {}, "Причина"), inp, err], focus: touch() ? null : inp,
    buttons: [{ text: "Назад", value: null }, { text: ok, value: take, primary: true }] });
  return v === null || v === undefined ? null : v;
}
async function dropLocal(c) {
  if (dlgOpen) return;
  const q = S.queue.find((x) => x.uid === c.uid);
  if (!q) { drawShift(); return; }   // уже ушёл на сервер или убран
  const maybe = q.sent || inFlight(q.uid);   // мог уже дойти до сервера
  if (q.state === "bad" && (q.drop_reason || LOCKED.test(q.error || ""))) {
    if (!window.confirm("Убрать чек с планшета? На сервере он останется таким, какой там сейчас. Если это неверно — позвоните в офис.")) return;
  } else if (q.edit) {
    if (!window.confirm(maybe ? "Правка уже отправлялась и могла дойти до сервера. Убрать её с планшета? Если дошла, чек на сервере останется исправленным — его можно исправить ещё раз."
      : "Убрать неотправленную правку? На сервере чек останется прежним.")) return;
  } else if (maybe) {
    // Удалённый чек не должен молча появиться на сервере: досылка проверит и, если он там, отменит его.
    const reason = await askReason({ title: "Удалить чек на " + money(q.total) + "?",
      text: "Чек уже отправлялся и мог дойти до сервера — тогда его там отменят. Причину увидит собственник.", ok: "Удалить чек" });
    if (reason === null) return;
    // Пока выбирали причину, досылка могла донести чек до сервера: тогда отменять его — кнопкой у чека.
    if (!S.queue.includes(q)) { toast("Чек уже на сервере — отмените его кнопкой «Отменить чек»", "bad"); drawShift(); return; }
    Object.assign(q, { state: "drop", drop_reason: reason, error: null, ver: nextVer() });
    saveQueue(); drawShift(); flush(); return;
  } else if (!window.confirm("Удалить чек, который ещё не ушёл на сервер?")) return;
  unqueue(q); saveQueue(); drawShift();
}
async function voidCheck(c, btn) {
  if (dlgOpen) return;
  const reason = await askReason({ title: "Отменить чек №" + c.no + " на " + money(c.total) + "?",
    text: (c.seller ? "Пробил: " + String(c.seller).replace(/\.+\s*$/, "") + ". " : "") + "Причину увидит собственник.", ok: "Отменить чек" });
  if (reason === null) return;
  btn.disabled = true;
  try {
    const r = await call("check_void", { uid: c.uid, reason });
    if (!r.ok) toast(r.error || "Чек не отменился", "bad"); else toast("Чек №" + c.no + " отменён");
    // 0053: отменён пробитый в налоговой чек - пробить чек возврата (не пробьётся - кнопка у чека и повтор).
    // Нужен ли возврат, решает сервер: карточка могла быть нарисована, пока продажа ещё пробивалась.
    if (r.ok && fiscalOn()) { queueFiscal(c.uid, "return"); await fiscalize(c.uid, { op: "return", print: autoPrint() }); }
  } catch (e) { toast("Нет связи — отмените чек, когда она появится", "bad"); }
  drawShift();
}

// ---------------------------------------------------------------- запуск
// Пробитие в Webkassa ждёт ответа дольше обычного запроса: сервер сам повторяет вход и ищет уже пробитый чек.
// 0065: changed - список «не пробиты» изменился (полоса на экране продажи); blocked - код точки не принят: не слать.
initFiscal({ call: (a, p) => call(a, p, null, 45000), point: () => S.point, seller: () => S.seller, store,
  changed: () => drawFiscalWarn(), blocked: () => S.authFail });
$("lbtn").onclick = doLogin;
$("lpin").onkeydown = (e) => { if (e.key === "Enter") $("lseller").focus(); };
$("lseller").onkeydown = (e) => { if (e.key === "Enter" && !e.repeat) $("lbtn").click(); };   // одно нажатие - одна попытка
$("logout").onclick = logout;
$("tab-sale").onclick = () => showTab("sale");
$("tab-shift").onclick = () => showTab("shift");
$("tab-orders").onclick = () => showTab("orders");
$("q").oninput = debounce((e) => { S.q = e.target.value.trim(); drawTiles(); }, 120);
$("rclear").onclick = clearCart;
$("rclose").onclick = () => sheet(false);
$("scrim").onclick = () => sheet(false);
$("cartbar").onclick = () => sheet(true);
for (const b of $("pay").querySelectorAll("button")) b.onclick = () => startPay(b.dataset.pay);
$("sellerbtn").onclick = () => {
  const v = window.prompt("Кто сейчас за кассой?", S.seller);
  if (v && v.trim()) { S.seller = v.trim(); store.set("tandem_kassa_seller", S.seller); $("sellerbtn").textContent = "Продавец: " + S.seller; }
};
window.addEventListener("online", flush);
// 0065: другая вкладка кассы записала очередь - подтянуть её: видеть и досылать и её чеки.
window.addEventListener("storage", (e) => {
  if (S.point && (e.key === qKey() || e.key === gKey())) { S.queue = mergedQueue(); drawSync(); }
});
// Вернулись на вкладку (например, после закрытия смены в соседней вкладке) — узнать, не закрыта ли смена.
document.addEventListener("visibilitychange", () => { if (!document.hidden && S.point) refreshClosed(); });
// Неотправленные чеки лежат в памяти планшета и переживут закрытие вкладки, но предупредить стоит:
// без открытой кассы они не уйдут.
window.addEventListener("beforeunload", (e) => { if (S.cart.length || (!leaving && S.queue.some(unsent))) { e.preventDefault(); e.returnValue = ""; } });

// Замечание (сборка 21): своя кнопка в шапке, а не плавающая — плавающая закрывала бы плитки меню или
// кнопки оплаты. Отправка — действием feedback с кодом и точкой кассы, как любой запрос кассы; в
// сведения (context) код не попадает: их собирает feedback.js без кодов, касса добавляет только своё.
const mainTabName = () => (!$("orders").hidden ? "Заказы" : !$("shift").hidden ? "Смена" : "Продажа");
if (window.TandemFeedback) {
  window.TandemFeedback.mount({
    source: "kassa", build: BUILD, attachTo: $("fbbtn"),
    screen: () => ["Касса", S.point && S.point.name, mainTabName(),
      S.editUid ? "исправление чека №" + (S.editNo || "—") : null, closedText() ? "смена закрыта" : null].filter(Boolean).join(" · "),
    send: async (message, ctx) => {
      if (!S.point) return { ok: false, error: "Сначала войдите в кассу" };
      const r = await call("feedback", { source: "kassa", message, page: "kassa.html · " + mainTabName(),
        context: { ...ctx, seller: S.seller, cart_lines: S.cart.length, unsent: S.queue.filter(unsent).length,
          rejected: S.queue.filter((q) => q.state === "bad").length, shift_closed: !!closedText() } });
      if (r && r.error === "Нет доступа") return { ok: false, error: "Сервер не принял код точки — выйдите и войдите в кассу заново" };
      return r;
    },
  });
}
initLogin();
