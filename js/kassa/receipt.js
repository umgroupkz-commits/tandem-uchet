// Чек на ленте 58 и 80 мм: строки моноширинным шрифтом и QR-код. Один код у кассы (fiscal.js) и у проверки принтера
// (pechat.html): пробный чек печатается ровно так же, как настоящий.
// Форма Webkassa - 36 знаков в строке на ленте 58 мм и 48 на 80. Размер шрифта считается от длины строки и ширины печати,
// иначе цена переносится на вторую строку или обрезается справа.
const QR_LIB = "https://cdnjs.cloudflare.com/ajax/libs/qrcode-generator/1.4.4/qrcode.min.js";
// Consolas: при той же длине строки буквы выше, чем у Courier New. Жирный - обычный на ленте бледный; ss07 - ноль без
// перечёркивания: у жирного перечёркнутые нули в «660,00» заплывают.
const FONT = 'Consolas, "Courier New", monospace', WEIGHT = 700;
const DOT = 0.125;   // мм, точка принтера (203 на дюйм): размеры кратны ей, иначе края букв и QR-кода плывут

// Ширина печати, мм. Драйверы обещают 48 мм на ленте 58 и 72 на 80, а на бумаге выходит меньше: у принтера магазина Енешки
// из 36 знаков, занявших 48 мм, видно 33 (пробный чек 04.12.2026), то есть 44 мм. Поэтому берём с запасом. Обрезает и так -
// «Уже» на странице проверки принтера: ширина помнится на этом устройстве, по ней печатает и касса.
const TAPE = { 58: { cols: 36, mm: 44, min: 30, max: 48 }, 80: { cols: 48, mm: 64, min: 46, max: 72 } };
const KEY = "tandem_tape";
const kind = (paper) => (Number(paper) === 80 ? 80 : 58);
const saved = () => { try { return JSON.parse(localStorage.getItem(KEY) || "{}") || {}; } catch (e) { return {}; } };
const sizeFor = (mm, cols) => Math.floor(mm / DOT / cols / advance() + 1e-6);   // высота шрифта в точках
export function tape(paper) {
  const t = TAPE[kind(paper)], mm = Math.min(t.max, Math.max(t.min, Number(saved()[kind(paper)]) || t.mm)), size = sizeFor(mm, t.cols);
  return { cols: t.cols, mm, size, text: t.cols * advance() * size * DOT,   // text - ширина строки формы, мм
    less: !!stepMm(t, size - 1), more: !!stepMm(t, size + 1) };
}
// Шаг ширины - одна точка высоты букв: около 2,5 мм на ленте 58 и 3,3 мм на 80. Ответ false - дальше некуда.
function stepMm(t, size) {
  const mm = Math.ceil(t.cols * advance() * size * DOT * 100) / 100;
  return mm >= t.min && mm <= t.max ? mm : 0;
}
export function tapeStep(paper, step) {
  const mm = stepMm(TAPE[kind(paper)], tape(paper).size + step);
  if (!mm) return false;
  try { localStorage.setItem(KEY, JSON.stringify({ ...saved(), [kind(paper)]: mm })); } catch (e) { return false; }
  return true;
}

// Ширина знака в долях размера шрифта: Consolas 0,55, Courier New 0,6, на планшете шрифт может быть третий.
let adv = 0;
function advance() {
  if (adv) return adv;
  const c = document.createElement("canvas").getContext("2d");
  c.font = WEIGHT + " 100px " + FONT;
  return (adv = c.measureText("0".repeat(20)).width / 2000 || 0.6);
}

const isUrl = (l) => /^https?:\/\//i.test(String(l).trim());
const len = (l) => [...String(l).trimEnd()].length;
const esc = (s) => String(s).replace(/&/g, "&amp;").replace(/</g, "&lt;");

function loadQr() {
  if (window.qrcode) return Promise.resolve();
  return new Promise((ok, fail) => { const s = document.createElement("script"); s.src = QR_LIB; s.onload = ok; s.onerror = fail; document.head.append(s); });
}
// QR-код: клетка - целое число точек принтера, вокруг кода чистое поле в четыре клетки.
async function qrBlock(link, dots) {
  await loadQr();
  const q = window.qrcode(0, "M"); q.addData(link); q.make();
  const n = q.getModuleCount(), cell = Math.max(3, Math.min(6, Math.floor((dots * 0.8) / n)));
  let d = "";
  for (let r = 0; r < n; r++) for (let c = 0; c < n; c++) {
    if (!q.isDark(r, c)) continue;
    let w = 1; while (c + w < n && q.isDark(r, c + w)) w++;
    d += "M" + c + " " + r + "h" + w + "v1h-" + w + "z"; c += w;
  }
  const size = n * cell * DOT, left = Math.max(0, Math.floor((dots - n * cell) / 2)) * DOT, gap = 4 * cell * DOT;
  return `<svg class="qr" xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${n} ${n}" shape-rendering="crispEdges" style="width:${size}mm;height:${size}mm;margin:${gap}mm 0 ${gap}mm ${left}mm"><path d="${d}"/></svg>`;
}

// lines - строки печатной формы. Строка-ссылка (или url, если в форме её нет) печатается QR-кодом на своём месте;
// библиотека QR не загрузилась - ссылка остаётся строкой, а не пропадает совсем (0065).
export async function receiptHtml(lines, { paper = 58, url = "" } = {}) {
  const t = tape(paper), dots = t.mm / DOT;
  const link = String(lines.find(isUrl) || url || "").trim();
  let qr = "";
  if (link) { try { qr = await qrBlock(link, dots); } catch (e) { /* без QR */ } }
  // строка чуть длиннее формы ужимает шрифт, совсем длинная (ссылка) - переносится
  const cols = Math.max(t.cols, ...lines.filter((l) => !isUrl(l)).map(len).filter((n) => n <= t.cols * 1.2));
  const size = sizeFor(t.mm, cols), left = Math.max(0, Math.floor((dots - cols * advance() * size) / 2));
  const parts = [[]];
  let drawn = !link;
  const draw = () => { if (drawn) return; drawn = true; if (qr) parts.push(qr, []); else parts[parts.length - 1].push(link); };
  for (const l of lines) { if (isUrl(l)) draw(); else parts[parts.length - 1].push(String(l).trimEnd()); }
  draw();
  const body = parts.map((p) => (Array.isArray(p) ? (p.length ? `<pre>${p.map(esc).join("\n")}</pre>` : "") : p)).join("\n");
  return `<!doctype html><html lang="ru"><head><meta charset="utf-8"><title>Чек</title><style>
    @page { margin: 0 }
    html, body { margin: 0; padding: 0; background: #fff; color: #000 }
    body { width: ${t.mm}mm }
    pre { margin: 0 0 0 ${left * DOT}mm; width: ${cols + 0.3}ch; white-space: pre-wrap; overflow-wrap: anywhere;
      font: ${WEIGHT} ${size * DOT}mm/${Math.round(size * 1.25) * DOT}mm ${FONT}; font-feature-settings: "ss07" }
    .qr { display: block }
  </style></head><body>${body}</body></html>`;
}

export function printHtml(html) {
  const fr = document.createElement("iframe");
  fr.setAttribute("style", "position:fixed;right:0;bottom:0;width:0;height:0;border:0"); fr.setAttribute("aria-hidden", "true");
  document.body.append(fr);
  const d = fr.contentWindow.document; d.open(); d.write(html); d.close();
  setTimeout(() => { try { fr.contentWindow.focus(); fr.contentWindow.print(); } finally { setTimeout(() => fr.remove(), 60000); } }, 300);
}
