// Дымовой тест интерфейса: открывает экраны в настоящем браузере и проверяет, что они живы.
// Только читает — ничего не создаёт и не проводит, поэтому безопасен на боевом сайте.
// Зависимостей нет: Chrome запускается без окна и управляется по протоколу отладки (CDP).
//
// Запуск:  node tools/ui-smoke.mjs
// Переменные: TANDEM_SITE_URL (по умолчанию сайт на GitHub Pages), TANDEM_ADMIN_LOGIN (admin),
//   TANDEM_ADMIN_PIN — без него проверяются только экраны без входа; CHROME_PATH — путь к браузеру;
//   TANDEM_KASSA_PIN (+ TANDEM_KASSA_POINT, по умолчанию ucheb_kassa) — вход в кассу: чек набирается, но не пробивается.
import { spawn } from "child_process";
import fs from "fs"; import os from "os"; import path from "path";

const SITE = (process.env.TANDEM_SITE_URL || "https://umgroupkz-commits.github.io/tandem-uchet/").replace(/\/?$/, "/");
const LOGIN = process.env.TANDEM_ADMIN_LOGIN || "admin", PIN = process.env.TANDEM_ADMIN_PIN || "";
const CHROME = process.env.CHROME_PATH || ["C:/Program Files/Google/Chrome/Application/chrome.exe",
  "C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe", "/usr/bin/google-chrome", "/usr/bin/chromium",
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"].find((p) => fs.existsSync(p));
if (!CHROME) { console.error("Не нашёл браузер: задайте CHROME_PATH"); process.exit(2); }

let passed = 0, failed = 0;
const check = (name, cond, detail) => { if (cond) { passed++; console.log("  ok   " + name); } else { failed++; console.log("  FAIL " + name + (detail !== undefined ? "  → " + JSON.stringify(detail).slice(0, 300) : "")); } };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

const port = 9300 + Math.floor(Math.random() * 500);
const profile = fs.mkdtempSync(path.join(os.tmpdir(), "tandem-ui-"));
const chrome = spawn(CHROME, ["--headless=new", "--disable-gpu", "--no-first-run", "--window-size=1280,900",
  "--remote-debugging-port=" + port, "--user-data-dir=" + profile, "about:blank"], { stdio: "ignore" });

async function connect() {
  for (let i = 0; i < 50; i++) {
    try { const list = await (await fetch(`http://127.0.0.1:${port}/json`)).json(); const pg = list.find((t) => t.type === "page"); if (pg) return pg.webSocketDebuggerUrl; } catch {}
    await sleep(200);
  }
  throw new Error("браузер не ответил");
}
const ws = new WebSocket(await connect());
await new Promise((r) => ws.addEventListener("open", r, { once: true }));
let seq = 0; const waiting = new Map(); const pageErrors = [];
ws.addEventListener("message", (e) => {
  const m = JSON.parse(e.data);
  if (m.id && waiting.has(m.id)) { waiting.get(m.id)(m); waiting.delete(m.id); }
  if (m.method === "Runtime.exceptionThrown") pageErrors.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text);
  if (m.method === "Log.entryAdded" && m.params.entry.level === "error" && !/favicon/.test(m.params.entry.url || "")) pageErrors.push(m.params.entry.text + " " + (m.params.entry.url || ""));
});
const send = (method, params = {}) => new Promise((res) => { const id = ++seq; waiting.set(id, res); ws.send(JSON.stringify({ id, method, params })); });
await send("Runtime.enable"); await send("Log.enable"); await send("Page.enable");
async function go(page) { pageErrors.length = 0; await send("Page.navigate", { url: SITE + page }); await sleep(1500); }
async function js(expr) {
  const r = await send("Runtime.evaluate", { expression: `(async () => { ${expr} })()`, awaitPromise: true, returnByValue: true });
  if (r.result?.exceptionDetails) throw new Error(r.result.exceptionDetails.exception?.description || "ошибка в странице");
  return r.result?.result?.value;
}
// Ждём условия на странице, а не фиксированную паузу: сеть бывает медленной.
async function until(expr, ms = 15000) {
  const t0 = Date.now();
  while (Date.now() - t0 < ms) { try { const v = await js("return (" + expr + ")"); if (v) return v; } catch {} await sleep(300); }
  return null;
}
const clickText = (sel, text) => js(`const b = [...document.querySelectorAll(${JSON.stringify(sel)})].find((x) => x.textContent.trim() === ${JSON.stringify(text)}); if (b) b.click(); return !!b;`);

try {
  console.log("сайт: " + SITE + "\n\n== одно нажатие - одна попытка входа");
  // Сервер считает каждый неверный код: пятый PIN закрывает вход в бэк-офис на 15 минут (0084), десятый код точки - её кассу на
  // 5 минут. Двойной щелчок и удержанный Enter обязаны уйти одним запросом. Нажатия настоящие (CDP), а ответы входа
  // подставные: на сервер эти попытки не уходят, поэтому секция безопасна и на рабочем сайте.
  let stubId = null;
  async function stubbed(page, answers, session) {
    if (stubId) await send("Page.removeScriptToEvaluateOnNewDocument", { identifier: stubId });
    stubId = !answers ? null : (await send("Page.addScriptToEvaluateOnNewDocument", { source: `(() => {
      const real = window.fetch, A = ${JSON.stringify(answers)}, s = ${JSON.stringify(session || null)};
      try { localStorage.clear(); if (s) localStorage.setItem("tandem_office", JSON.stringify(s)); } catch {}
      window.__sent = {}; window.__answers = A;
      window.fetch = async (u, o) => {
        let a = ""; try { a = JSON.parse(o.body).action; } catch {}
        if (!(a in A)) return real(u, o);
        __sent[a] = (__sent[a] || 0) + 1;
        await new Promise((r) => setTimeout(r, 300));
        return new Response(JSON.stringify(A[a]), { headers: { "content-type": "application/json" } });
      };
    })()` })).result.identifier;
    if (!page) return;
    await go(page);
    // Список точек пришёл: до него «Заказы клиентов» с заполненными полями входят сами, и запросов было бы два.
    await until("!document.getElementById('lpoint') || document.getElementById('lpoint').options.length > 0");
  }
  const fill = (fields) => js(`const s = document.getElementById("lpoint");
    if (s) { s.append(new Option("ZZ", "zz_ui")); s.value = "zz_ui"; }
    const o = document.getElementById("ownerbox"); if (o) o.hidden = false;
    for (const [id, v] of Object.entries(${JSON.stringify(fields)})) document.getElementById(id).value = v;
    window.__sent = {}; return true;`);
  const sent = (action) => js(`return __sent[${JSON.stringify(action)}] || 0`);
  async function dblClick(sel) {
    const [x, y] = await js(`const b = document.querySelector(${JSON.stringify(sel)}); b.scrollIntoView({ block: "center" });
      const r = b.getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2];`);
    for (const n of [1, 2]) {
      for (const type of ["mousePressed", "mouseReleased"]) await send("Input.dispatchMouseEvent", { type, x, y, button: "left", clickCount: n });
      await sleep(90);
    }
    await sleep(900);
  }
  async function holdEnter(sel) {   // как на клавиатуре: нажатие, полсекунды тишины, потом повторы 25 раз в секунду
    await js(`document.querySelector(${JSON.stringify(sel)}).focus(); return true;`);
    const key = { key: "Enter", code: "Enter", windowsVirtualKeyCode: 13, nativeVirtualKeyCode: 13 };
    await send("Input.dispatchKeyEvent", { ...key, type: "rawKeyDown" });
    await sleep(500);
    for (let i = 0; i < 25; i++) { await send("Input.dispatchKeyEvent", { ...key, type: "rawKeyDown", autoRepeat: true }); await sleep(40); }
    await send("Input.dispatchKeyEvent", { ...key, type: "keyUp" });
    await sleep(900);
  }
  async function onePress(name, action, btn, field, fields) {
    await fill(fields); await dblClick(btn);
    const two = await sent(action);
    await fill(fields); await holdEnter(field);
    const held = await sent(action);
    check(name + ": двойной щелчок и удержанный Enter - по одному запросу", two === 1 && held === 1, { "двойной щелчок": two, "Enter": held });
  }
  const noCode = { ok: false, error: "Неверный код" }, noPin = { ok: false, error: "bad_credentials", message: "Неверный логин или PIN" };
  for (const [name, page, action, answer, btn, field, fields] of [
    ["бэк-офис", "office.html", "office_login", noPin, "#lbtn", "#lpin", { llogin: "zz_ui", lpin: "0000" }],
    ["склад с телефона", "stock.html", "office_login", noPin, "#lbtn", "#lpin", { llogin: "zz_ui", lpin: "0000" }],
    ["касса", "kassa.html", "login", noCode, "#lbtn", "#lseller", { lpin: "0000", lseller: "ZZ" }],
    ["заявка на кухню", "order.html", "login", noCode, "#lbtn", "#lwho", { lpin: "0000", lwho: "ZZ" }],
    ["заказы клиентов", "zakazy.html", "login", noCode, "#lbtn", "#lwho", { lpin: "0000", lwho: "ZZ" }],
    ["опт", "opt.html", "opt", { ok: false, error: "Нет доступа" }, "#lbtn", "#lpin", { lpin: "0000" }],
    ["код обучения", "test.html", "training_info", noCode, "#codebtn", "#code", { code: "zz" }],
    ["главная, вход точки", "index.html", "login", noCode, "#btn-login", "#lpin", { lpin: "0000" }],
    ["главная, вход собственника и водителя", "index.html", "login", noCode, "#btn-owner", "#opin", { opin: "0000" }],
  ]) { await stubbed(page, { [action]: answer }); await onePress(name, action, btn, field, fields); }
  // Открытая сессия: «Сменить PIN» с неверным текущим PIN (пятая ошибка закрывает все сессии человека) и «Войдите снова».
  const zzUser = { id: "zz", login: "zz_ui", name: "ZZ", role: "smm", store_ids: [] }, zzSession = { token: "zz-old", user: zzUser, permissions: [], must_change_pin: false };
  const alive = { office_me: { ok: true, user: zzUser, permissions: [] }, office_login: noPin, office_change_pin: { ok: false, error: "bad_credentials", message: "Неверный текущий PIN" } };
  await stubbed("office.html", alive, zzSession);
  await js("document.getElementById('chpin').click(); return true;");
  await onePress("бэк-офис, «Сменить PIN»", "office_change_pin", "#nbtn", "#npin2", { opin: "0000", npin: "12345", npin2: "12345" });
  await stubbed("office.html", alive, zzSession);
  await js("dispatchEvent(new CustomEvent('tandem:unauthorized', { detail: {} })); return true;");
  await onePress("бэк-офис, «Войдите снова»", "office_login", "#rbtn", "#rpin", { rlogin: "zz_ui", rpin: "0000" });

  console.log("\n== код или сессию сменили, пока страница открыта");
  // Страницу открыли до выкладки, раздел загрузился после неё: у раздела свой экземпляр api.js со старой сессией.
  const renew = (other) => js(`
    const was = ${JSON.stringify(zzSession)}, now = { ...was, token: "zz-new", user: { ...was.user, ...${JSON.stringify(other || {})} } };
    localStorage.setItem("tandem_office", JSON.stringify(was));
    const m = await import(new URL("js/office/api.js?v=" + Math.random(), location.href).href); m.session();
    localStorage.setItem("tandem_office", JSON.stringify(now));
    let windows = 0; const count = () => windows++; addEventListener("tandem:unauthorized", count);
    const real = window.fetch, tokens = [];
    window.fetch = async (u, o) => { const k = JSON.parse(o.body).payload.token; tokens.push(k);
      return new Response(JSON.stringify(k === "zz-new" ? { ok: true } : { ok: false, error: "unauthorized", message: "Войдите заново" })); };
    let r; try { r = await m.api("units_list", {}); } finally { window.fetch = real; removeEventListener("tandem:unauthorized", count); localStorage.removeItem("tandem_office"); }
    return { ok: r.ok, windows, tokens: tokens.join() };`);
  await stubbed("help.html", {});
  const same = await renew(), stranger = await renew({ id: "zz2" });
  check("раздел узнаёт о повторном входе того же человека и не просит войти ещё раз", same.ok === true && same.windows === 0 && same.tokens === "zz-old,zz-new", same);
  check("чужую сессию с этого же компьютера раздел не берёт", stranger.ok === false && stranger.windows === 1 && stranger.tokens === "zz-old", stranger);
  // Код собственника и водителя сменили (бэк-офис → «Пользователи»): телефон со старым кодом обязан вернуться на вход, иначе
  // каждое нажатие считается неверным кодом, и после десяти не пускает и новый.
  const gone = { ok: false, error: "Нет доступа" }, full = { ok: false, error: "Слишком много неверных кодов. Подождите 5 минут", code: "throttled" };
  const ownerScreen = async (role, answer) => {
    await stubbed("index.html", { login: { ok: true, role }, dashboard: answer, realization: answer });
    await js("document.getElementById('opin').value = '000000'; document.getElementById('btn-owner').click(); return true;");
    await sleep(1800);
    return js("const h = (id) => document.getElementById(id).hidden; return { вход: !h('screen-login'), сводка: !h('screen-dash'), развоз: !h('screen-driver'), текст: document.getElementById('oerr').textContent };");
  };
  for (const [who, role] of [["собственника", "owner"], ["водителя", "driver"]]) {
    const v = await ownerScreen(role, gone);
    check("код " + who + " сменили: страница вернулась на вход и просит код", v.вход && !v.сводка && !v.развоз && /могли сменить/.test(v.текст), v);
  }
  // Водителя возвращает посреди записи: после входа дата и клиент в форме новые, поэтому и суммы обязаны быть пустыми.
  await ownerScreen("driver", { ok: true, clients: [{ id: "zz1", name: "ZZ 1", debt: 0 }, { id: "zz2", name: "ZZ 2", debt: 0 }], recent: [] });
  const again = await js(`const $ = (id) => document.getElementById(id), was = __answers.realization;
    $("rclient").value = "zz2"; $("rpaid").value = "5000"; $("rnote").value = "ZZ";
    __answers.realization = ${JSON.stringify(gone)}; $("rsave").click(); await new Promise((r) => setTimeout(r, 900));
    const out = !$("screen-login").hidden; __answers.realization = was;
    $("opin").value = "000001"; $("btn-owner").click(); await new Promise((r) => setTimeout(r, 1500));
    return { "вернуло на вход": out, "журнал открыт": !$("screen-driver").hidden, "клиент": $("rclient").value, "деньги": $("rpaid").value, "примечание": $("rnote").value, "текст": $("rmsg").textContent };`);
  check("водитель вошёл заново посреди записи: суммы прежней записи не остались в форме", again["вернуло на вход"] && again["журнал открыт"] && again["деньги"] === "" && again["примечание"] === "" && again["текст"] === "", again);
  const wait = await ownerScreen("owner", full);
  check("«подождите 5 минут» из сводки не выкидывает", !wait.вход && wait.сводка, wait);
  await stubbed(null, null);
  await js("localStorage.clear(); return true;");

  console.log("\n== экраны без входа");
  await go("index.html");
  check("экран точки: список точек загрузился", await until("document.querySelector('select') && document.querySelector('select').options.length > 2"), null);
  await go("guide.html");
  const steps = await until("document.querySelectorAll('details.step').length");
  check("маршрут проверки: шаги отрисованы", steps >= 25, steps);
  check("маршрут проверки: отчёт собирается", (await js("return document.getElementById('report').value.length")) > 200);
  // Обучение (сборка 22): роль из адреса, уроки роли; без кода обучения уроки не запускаются; неверный код — отказ сервера.
  await go("test.html#sklad");
  const tles = await until("document.querySelectorAll('#lessons .lesson').length");
  check("обучение: роль из адреса, уроки кладовщика", tles >= 8
    && await js("return document.querySelector('#roles button.on b') && document.querySelector('#roles button.on b').textContent === 'Кладовщик кухни'"), tles);
  check("обучение: уроки всех шести ролей загружены", await js("return ['sklad','buh','tech','kassa','point','owner'].every((r) => TandemTour.lessons(r).length >= 3)"),
    await js("return ['sklad','buh','tech','kassa','point','owner'].map((r) => r + ':' + TandemTour.lessons(r).length).join(' ')"));
  check("обучение: без кода кнопки «Начать» выключены", await js("return localStorage.getItem('tandem_training') === null && !document.getElementById('needcode').hidden && [...document.querySelectorAll('#lessons .lesson button')].every((b) => b.disabled)"));
  await js("document.getElementById('code').value = 'zz-неверный-код'; document.getElementById('codebtn').click(); return true;");
  check("обучение: неверный код — отказ сервера", await until("/не подошёл|не настроено/i.test(document.getElementById('codeerr').textContent)"), await js("return document.getElementById('codeerr').textContent"));
  await go("help.html#tech");
  check("памятки: роль из адреса выбрана, шапка на месте", await js("return document.querySelector('nav button[aria-selected=true]').textContent === 'Технолог' && window.scrollY === 0"));
  await clickText("nav button", "Собственник");
  check("памятки: переключение роли", await js("return [...document.querySelectorAll('section')].filter((s) => !s.hidden).map((s) => s.id).join() === 'r-owner'"));
  await go("help.html#kassa");
  check("памятки: памятка продавца кассы", await js("return document.querySelector('nav button[aria-selected=true]').textContent === 'Касса' && !document.getElementById('r-kassa').hidden"));
  // Чек на принтере (pechat.html, js/kassa/receipt.js): пробный чек той же вёрсткой, что и настоящий. Строка формы Webkassa -
  // 36 знаков на ленте 58 мм и 48 на 80; до сборки 39 она не помещалась, и «1 120,00» печаталось в две строки.
  await go("pechat.html");
  check("принтер: образец пробного чека нарисован, QR-код есть", await until("document.getElementById('sample').contentDocument.querySelector('svg.qr path') && !document.getElementById('go').disabled"), null);
  const slip = (paper, broken) => js(`
    const m = await import(new URL("js/kassa/receipt.js", location.href).href), t = m.tape(${paper}), n = t.cols;
    const link = "http://consumer.wofd.kz/?i=1385377003523&f=537743712858&s=1120.00&t=20261110T184129";
    const lines = ["1234567890".repeat(5).slice(0, n), "БАРЛЫҒЫ/ИТОГО:" + "1 120,00".padStart(n - 14), "-".repeat(n), "Ә Ғ Қ Ң Ө Ұ Ү Һ І", link, "WEBKASSA.KZ"];
    const lib = window.qrcode; if (${!!broken}) window.qrcode = () => { throw new Error("нет библиотеки"); };
    let html; try { html = await m.receiptHtml(lines, { paper: ${paper} }); } finally { window.qrcode = lib; }
    const f = document.createElement("iframe"); f.style.cssText = "width:600px;height:900px"; document.body.append(f);
    const d = f.contentDocument; d.open(); d.write(html); d.close();
    const mm = (x) => Math.round(x / 96 * 254) / 10, pre = [...d.querySelectorAll("pre")], svg = d.querySelector("svg.qr");
    const out = { band: t.mm, text: Math.round(t.text * 10) / 10, cols: n, lines: pre.map((p) => p.textContent.split("\\n").length), rows: pre.map((p) => Math.round(p.getBoundingClientRect().height / parseFloat(getComputedStyle(p).lineHeight))),
      right: mm(Math.max(...pre.map((p) => { const g = d.createRange(); g.selectNodeContents(p); return g.getBoundingClientRect().right; }))), font: mm(parseFloat(getComputedStyle(pre[0]).fontSize)),
      qr: svg ? [mm(svg.getBoundingClientRect().left), mm(svg.getBoundingClientRect().right)] : null, link: d.body.textContent.includes(link) };
    f.remove(); return out;`);
  // 44 и 64 мм - столько на деле помещается у принтера магазина (драйвер обещает 48 и 72), буквы не мельче 2 мм
  const fits = (s, cols, band) => s.cols === cols && s.band <= band && s.rows.join() === s.lines.join() && s.lines.join() === "4,1" && s.right <= s.band
    && s.qr && s.qr[0] >= 2 && s.qr[1] <= s.band - 2 && !s.link;
  const width = {};
  for (const [paper, cols, band] of [[58, 36, 44], [80, 48, 64]]) {
    const s = width[paper] = await slip(paper);
    check("чек " + paper + " мм: " + cols + " знаков в строке без переноса, текст и QR в полосе " + band + " мм", fits(s, cols, band) && s.font >= 2, s);
  }
  const noqr = await slip(58, true);
  check("чек без QR-кода: ссылка на чек напечатана строкой", !noqr.qr && noqr.link && noqr.right <= 44, noqr);
  // «Уже» и «Шире»: ширина меняется, помнится на устройстве и действует на чек кассы (тот же receiptHtml)
  await js("document.getElementById('less').click(); document.getElementById('less').click(); return true;");
  const thin = await slip(58);
  check("«Уже» дважды: чек уже на 5 мм, строки по-прежнему не переносятся", fits(thin, 36, 44) && width[58].text - thin.text > 4 && width[58].text - thin.text < 6
    && (await js("return document.getElementById('mm').textContent")) === String(Math.round(thin.text)), [width[58].text, thin]);
  const limits = await js("const L = document.getElementById('less'), M = document.getElementById('more'); let a = 0, b = 0; while (!L.disabled && a < 20) { L.click(); a++; } const min = +document.getElementById('mm').textContent; while (!M.disabled && b < 20) { M.click(); b++; } return { a, b, min, max: +document.getElementById('mm').textContent };");
  check("ширина чека 58 мм меняется в пределах 30-48 мм", limits.min >= 30 && limits.max <= 48 && limits.a < 20 && limits.b < 20 && limits.max > limits.min + 10, limits);
  await js("localStorage.removeItem('tandem_tape'); return true;");
  check("принтер: ошибок в консоли нет", pageErrors.length === 0, pageErrors);
  await go("pechat.html?chek=proba");
  check("принтер: QR-код пробного чека открывает «QR-код с чека читается»", await js("return !document.getElementById('fromqr').hidden && document.getElementById('check').hidden"));

  // Касса (0066): учебные точки в списке входа - только в режиме обучения. С кодом учебной кассы тест входит как
  // ученик: кладёт учётки обучения в localStorage, как страница обучения, и тогда касса обязана быть в списке. Без кода
  // список - только рабочие кассы; в базе без кассовых точек экран должен объяснить, почему он пуст.
  const KPIN = process.env.TANDEM_KASSA_PIN || "", KPOINT = process.env.TANDEM_KASSA_POINT || "ucheb_kassa";
  await go("kassa.html");
  if (KPIN) {
    await js(`localStorage.setItem("tandem_training", ${JSON.stringify(JSON.stringify({ creds: { kassa: { point: KPOINT, pin: KPIN } }, at: "ui-smoke" }))}); return true;`);
    await go("kassa.html");
  }
  const hasKassa = await until("[...document.getElementById('lpoint').options].some((o) => o.value)");
  const why = await js("return document.getElementById('lerr').textContent");
  check(KPIN ? "касса: в режиме обучения на входе есть учебная касса" : "касса: на входе есть точка с кассой или объяснение, почему их нет",
    hasKassa || (!KPIN && /Режим «касса» включает администратор/.test(why)), why);
  check("экраны без входа: ошибок в консоли нет", pageErrors.length === 0, pageErrors);

  if (!KPIN) console.log("\n== касса пропущена: задайте TANDEM_KASSA_PIN");
  else {
    console.log("\n== касса (чек набирается, но не пробивается)");
    await js(`document.getElementById('lpoint').value = ${JSON.stringify(KPOINT)}; document.getElementById('lpin').value = ${JSON.stringify(KPIN)}; document.getElementById('lseller').value = 'Автотест'; document.getElementById('lbtn').click();`);
    check("касса: вход и меню точки", await until("document.querySelectorAll('#tiles .tile').length > 5"), await js("return document.getElementById('lerr').textContent + ' ' + document.getElementById('tiles').innerText.slice(0, 120)"));
    await js("document.querySelector('#tiles .tile').click(); document.querySelector('#tiles .tile').click();");
    check("касса: позиция попала в чек, сумма посчитана, оплата доступна",
      await js("return document.querySelectorAll('#rlines .rline').length === 1 && /[1-9]/.test(document.getElementById('rsum').textContent) && !document.querySelector('#pay button').disabled"), await js("return document.getElementById('receipt').innerText.slice(0, 200)"));
    // Терминал магазина в десятки раз слабее ноутбука: нажатие меняет кружок на той же кнопке, а не рисует меню заново, и
    // длинная группа рисуется порциями по мере прокрутки (сборка 40).
    const mark = await js("const b = document.querySelector('#tiles .tile'), line = document.querySelector('#rlines .rline'); b.click(); return { same: document.querySelector('#tiles .tile') === b, cnt: b.querySelector('.cnt.on') && b.querySelector('.cnt').textContent, qty: document.querySelector('#rlines input').value, lines: document.querySelectorAll('#rlines .rline').length, fresh: document.querySelector('#rlines .rline') !== line };");
    check("касса: нажатие меняет кружок с количеством, меню не рисуется заново", mark.same && mark.fresh && mark.lines === 1 && mark.cnt && mark.cnt === mark.qty, mark);
    const lazy = await js("const t = document.getElementById('tiles'), chip = (n) => [...document.querySelectorAll('#chips button')].find((b) => b.textContent.trim() === n); chip('Все').click(); const n = [t.querySelectorAll('.tile').length]; for (let i = 0; i < 8; i++) { t.scrollTop = t.scrollHeight; await new Promise((r) => setTimeout(r, 200)); n.push(t.querySelectorAll('.tile').length); } const on = [...document.querySelectorAll('#chips button[aria-pressed=true]')].map((b) => b.textContent.trim()).join(); document.querySelector('#chips button').click(); return { n, on };");
    check("касса: длинная группа рисуется порциями при прокрутке", lazy.on === "Все" && lazy.n[0] <= 72 && lazy.n[lazy.n.length - 1] > lazy.n[0], lazy);
    await js("document.querySelector('#pay button[data-pay=cash]').click();");
    const cash = await js("const sum = parseFloat(document.getElementById('rsum').textContent.replace(/[^0-9,]/g, '').replace(',', '.')); const i = document.getElementById('cashgot'); i.value = String(sum + 250); i.dispatchEvent(new Event('input')); return { open: !document.getElementById('cashbox').hidden, change: document.getElementById('cashchange').textContent };");
    check("касса: наличные — окно сдачи, сдача посчитана", cash && cash.open && /^250/.test(cash.change.replace(/s/g, "")), cash);
    if (process.env.TANDEM_SHOTS) { const sh = await send("Page.captureScreenshot", { format: "png" }); fs.writeFileSync(path.join(process.env.TANDEM_SHOTS, "kassa-cash.png"), Buffer.from(sh.result.data, "base64")); }
    await js("document.getElementById('cashcancel').click();");
    await js("document.getElementById('tab-shift').click();");
    check("касса: вкладка «Смена» показывает итоги: наличные, Kaspi, Народный", await until("document.querySelectorAll('#shift .kpi').length === 5 && [...document.querySelectorAll('#shift .kpi span')].map((e) => e.textContent).join().endsWith('Наличные,Kaspi,Народный')"), await js("return document.getElementById('shift').innerText.slice(0, 160)"));
    await send("Emulation.setDeviceMetricsOverride", { width: 375, height: 812, deviceScaleFactor: 2, mobile: true });
    await js("document.getElementById('tab-sale').click();");
    check("касса на телефоне: страница не шире экрана, чек спрятан в нижнюю панель", await js("return document.documentElement.scrollWidth <= 380 && getComputedStyle(document.getElementById('cartbar')).display !== 'none'"), await js("return document.documentElement.scrollWidth"));
    await send("Emulation.clearDeviceMetricsOverride");
    // Чек не пробит: чистим корзину, иначе страница спросит подтверждение ухода.
    await js("window.confirm = () => true; document.getElementById('rclear').click();");
    check("касса: ошибок в консоли нет", pageErrors.length === 0, pageErrors);

    // Заявка на кухню (order.html): вход тем же кодом точки, день и поиск — без отправки заявки.
    await send("Emulation.setDeviceMetricsOverride", { width: 390, height: 844, deviceScaleFactor: 2, mobile: true });
    await go("order.html");
    await until("[...document.getElementById('lpoint').options].some((o) => o.value === " + JSON.stringify(KPOINT) + ")");
    await js(`document.getElementById('lpoint').value = ${JSON.stringify(KPOINT)}; document.getElementById('lpin').value = ${JSON.stringify(KPIN)}; document.getElementById('lwho').value = 'Автотест'; document.getElementById('lbtn').click();`);
    check("заявка: вход, выбор дня и статус приёма", await until("document.querySelectorAll('.day button').length === 2 && document.querySelector('.status')"), await js("return document.body.innerText.slice(0, 200)"));
    const open = await js("return document.querySelector('.status').classList.contains('open')");
    if (open) {
      await js("const i = document.querySelector('#main input'); i.value = 'а'; i.dispatchEvent(new Event('input'));");
      check("заявка: поиск по меню точки находит позиции", await until("document.querySelectorAll('.sres .sitem').length > 0"), null);
    }
    check("заявка на телефоне: страница не шире экрана", await js("return document.documentElement.scrollWidth <= 395"), await js("return document.documentElement.scrollWidth"));
    if (process.env.TANDEM_SHOTS) { const sh = await send("Page.captureScreenshot", { format: "png" }); fs.writeFileSync(path.join(process.env.TANDEM_SHOTS, "order.png"), Buffer.from(sh.result.data, "base64")); }
    await send("Emulation.clearDeviceMetricsOverride");
    check("заявка: ошибок в консоли нет", pageErrors.length === 0, pageErrors);
  }

  const OPIN = process.env.TANDEM_OWNER_PIN || "";
  if (OPIN) {
    console.log("\n== сводка собственника");
    await go("index.html");
    await until("document.getElementById('opin')");
    await js(`document.getElementById('opin').value = ${JSON.stringify(OPIN)}; document.getElementById('btn-owner').click();`);
    check("сводка: открылась, показатели посчитаны", await until("!document.getElementById('screen-dash').hidden && /[0-9]/.test(document.getElementById('k1').textContent)"), await js("return document.body.innerText.slice(0, 160)"));
    check("сводка: ошибок в консоли нет", pageErrors.length === 0, pageErrors);
  }
  if (!PIN) console.log("\n== бэк-офис пропущен: задайте TANDEM_ADMIN_PIN");
  else {
    console.log("\n== бэк-офис");
    await go("office.html");
    await until("document.getElementById('llogin')");
    await js(`document.getElementById('llogin').value = ${JSON.stringify(LOGIN)}; document.getElementById('lpin').value = ${JSON.stringify(PIN)}; document.getElementById('lbtn').click();`);
    check("вход администратора", await until("document.getElementById('uname') && document.getElementById('uname').textContent.length > 0 && !document.getElementById('shell').hidden"), null);
    const sections = { "Номенклатура": "#main table tr.row, #main .tree, #main input", "Техкарты": "#main table tr", "Склады": "#main table tr.row",
      "Контрагенты": "#main table tr.row", "Пользователи": "#main table tr.row", "Склад": "#main table" };
    for (const [title, probe] of Object.entries(sections)) {
      await clickText("#menu button", title);
      check("раздел «" + title + "» открылся", await until(`document.querySelector(${JSON.stringify(probe)}) && !/Раздел не открылся|Загрузка…/.test(document.getElementById('main').innerText)`), await js("return document.getElementById('main').innerText.slice(0, 120)"));
    }
    for (const [tab, probe] of Object.entries({ "Остатки": "#bal-root table", "Продажи": "#sales-root table", "Ведомость": "#turn-root table", "Заявки": "#ord-root table", "Расход для 1С": "#c1-root table", "Отчёты": "#rep-root table", "Готовность": "#ready-root details", "Документы": "#main table" })) {
      await clickText("#main .tabs button", tab);
      check("склад → «" + tab + "»", await until(`document.querySelector(${JSON.stringify(probe)})`), await js("return document.getElementById('main').innerText.slice(0, 120)"));
    }
    await clickText("#main .tabs button", "Отчёты");
    for (const kind of ["purchases", "dishes"]) {
      await until("document.querySelector('#rep-root select')");
      await js(`const s = document.querySelector("#rep-root select"); s.value = "${kind}"; s.dispatchEvent(new Event("change"));`);
      check("отчёты: " + kind + " открылся", await until("document.querySelector('#rep-root table') && !/Считаю/.test(document.getElementById('rep-root').innerText)"), await js("return document.getElementById('rep-root').innerText.slice(0, 120)"));
    }
    await clickText("#main .tabs button", "Готовность");
    const checks = await until("document.querySelectorAll('#ready-root details').length");
    check("готовность: все проверки отрисованы", checks >= 8, checks);
    await clickText("#menu button", "Склады");
    check("склады: таблица точек продаж", await until("[...document.querySelectorAll('#main h3')].some((h) => h.textContent === 'Точки продаж') && document.querySelectorAll('#main table').length === 2"), await js("return document.getElementById('main').innerText.slice(0, 160)"));
    await js("document.querySelector('#main table tr.row').click()");
    check("точка открывается: режимы и группы меню", await until("document.querySelectorAll('.cats input').length > 10 && [...document.querySelectorAll('select option')].some((o) => o.textContent.startsWith('касса'))"), null);
    await js("[...document.querySelectorAll('button')].find((b) => b.offsetParent && b.textContent === 'Отмена').click()");
    // Прейскурант: файл подкладывается в окно загрузки, проверяется разбор; цены не загружаются.
    const PL = process.env.TANDEM_PRICELIST_FILE || "";
    if (PL) {
      await clickText("#menu button", "Номенклатура");
      await until("[...document.querySelectorAll('button')].some((b) => b.textContent === 'Загрузить прейскурант')");
      await clickText("button", "Загрузить прейскурант");
      await until("document.querySelector('input[type=file][accept=\".xlsx,.xls\"]')");
      const doc = await send("DOM.getDocument", {});
      const q = await send("DOM.querySelector", { nodeId: doc.result.root.nodeId, selector: "input[type=file][accept=\".xlsx,.xls\"]" });
      await send("DOM.setFileInputFiles", { nodeId: q.result.nodeId, files: [PL] });
      check("прейскурант: файл разобран, подразделения и точки показаны", await until("[...document.querySelectorAll('button')].some((b) => b.textContent === 'Загрузить цены') && document.querySelectorAll('.modal table tr, table tr').length > 3", 20000),
        await js("return (document.querySelector('.err') || {}).textContent"));
      await js("[...document.querySelectorAll('button')].filter((b) => b.offsetParent && b.textContent === 'Закрыть').pop().click()");
    }
    await clickText("#menu button", "Техкарты");
    await until("document.querySelector('#main table tr.row')");
    await js("document.querySelector('#main table tr.row').click()");
    check("техкарта открывается в окне", await until("[...document.querySelectorAll('h2')].some((h) => h.offsetParent && h.textContent === 'Состав')"), null);
    check("бэк-офис: ошибок в консоли нет", pageErrors.length === 0, pageErrors);

    console.log("\n== склад с телефона");
    await send("Emulation.setDeviceMetricsOverride", { width: 375, height: 812, deviceScaleFactor: 2, mobile: true });
    await go("stock.html");
    // Сессия общая с бэк-офисом: вход уже выполнен, экран должен показать выбор склада или меню.
    check("открылся выбор склада или меню сценариев", await until("document.querySelectorAll('#main button').length > 0"), await js("return document.body.innerText.slice(0, 160)"));
    check("страница не шире экрана телефона", await js("return document.documentElement.scrollWidth <= 380"), await js("return document.documentElement.scrollWidth"));
    check("склад с телефона: ошибок в консоли нет", pageErrors.length === 0, pageErrors);
    await js("const b = document.getElementById('logout') || [...document.querySelectorAll('button')].find((x) => x.textContent.trim() === 'Выйти'); if (b) b.click();");
    await sleep(1500);
  }
} catch (e) {
  failed++; console.log("  FAIL тест оборвался: " + e.message);
} finally {
  try { ws.close(); } catch {}
  chrome.kill();
  await sleep(500);
  try { fs.rmSync(profile, { recursive: true, force: true }); } catch {}
}
console.log(`\nпройдено ${passed}, провалено ${failed}`);
process.exit(failed ? 1 : 0);
