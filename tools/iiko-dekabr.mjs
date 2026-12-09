// Декабрь из iiko для параллельной работы (09.12.2026): что iiko отдаёт по API - забрать в data/iiko/dekabr_<дата>, в базу
// ничего. По API отвечает только предприятие «Темиртау ... ЕНЕШКА»; «Тандем Университет», «Сарань», «Алиханова 5» - 500/502
// (по ним - выгрузки файлами из iiko Office). Забирается: склады, приходные и расходные накладные с содержимым за период,
// остатки на начало периода и на сейчас. Перемещений по API нет (список пуст), списаний и актов реализации - тоже.
//   node tools/iiko-dekabr.mjs [с=2026-12-01] [по=сегодня]
// Только чтение; ключи iiko - IIKO_API_KEY, IIKO_APP_ID, IIKO_CLIENT_SECRET из окружения.
import fs from "node:fs";

const BASE = "https://api-ru.iiko.services";
const today = new Date(Date.now() + 5 * 3600e3).toISOString().slice(0, 10);
const FROM = process.argv[2] || "2026-12-01";
const TO = process.argv[3] || today;
const DIR = `data/iiko/dekabr_${today}`;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
let token = null;

async function call(path, body) {
  for (let i = 0; i < 4; i++) {
    const res = await fetch(BASE + path, { method: "POST", headers: { "content-type": "application/json", ...(token ? { authorization: "Bearer " + token } : {}) },
      body: JSON.stringify(body ?? {}) });
    const text = await res.text();
    let json = null; try { json = JSON.parse(text); } catch { /* не JSON */ }
    if (res.ok) return json;
    if (res.status === 401 && token) { token = null; await auth(); continue; }
    if ([429, 502, 503, 504].includes(res.status) && i < 3) { await sleep(2000 * (i + 1)); continue; }
    const e = new Error(`${path}: HTTP ${res.status} ${text.slice(0, 200)}`); e.status = res.status; throw e;
  }
}
async function auth() {
  const r = await call("/api/v2/access_token", { apiKey: process.env.IIKO_API_KEY, appId: process.env.IIKO_APP_ID, clientSecret: process.env.IIKO_CLIENT_SECRET });
  token = r?.token; if (!token) throw new Error("токен iiko не выдан");
}
const list = (j, ...keys) => Array.isArray(j) ? j : (keys.map((k) => j?.[k]).find(Array.isArray) || []);

await auth();
fs.mkdirSync(DIR, { recursive: true });
const orgs = list(await call("/api/1/organizations", { returnAdditionalInfo: false }), "organizations");
const org = orgs.find((o) => /ЕНЕШКА/i.test(o.name));
if (!org) throw new Error("предприятие ЕНЕШКА не найдено: " + orgs.map((o) => o.name).join(", "));
console.log(`предприятие: ${org.name}; период ${FROM} - ${TO}; папка ${DIR}`);
fs.writeFileSync(`${DIR}/organization.json`, JSON.stringify({ id: org.id, name: org.name, from: FROM, to: TO, taken: new Date().toISOString() }, null, 1));

const stores = await call("/api/inventory/v1/stores/list", { organizationId: org.id });
fs.writeFileSync(`${DIR}/stores.json`, JSON.stringify(stores));
console.log(`складов: ${list(stores, "stores", "items").length}`);

for (const [kind, path] of [["incoming", "incoming_invoice"], ["outgoing", "outgoing_invoice"]]) {
  const l = list(await call(`/api/inventory/v1/${path}/list`, { organizationId: org.id, from: FROM, to: TO }), "incomingInvoices", "outgoingInvoices", "documents", "items");
  const out = [];
  for (const d of l) {
    await sleep(250);
    const g = await call(`/api/inventory/v1/${path}/get`, { organizationId: org.id, documentId: d.documentId || d.id });
    out.push({ head: d, doc: g });
  }
  fs.writeFileSync(`${DIR}/${kind}.json`, JSON.stringify(out));
  console.log(`${kind === "incoming" ? "приходных" : "расходных"}: ${out.length} (удалённых ${l.filter((d) => d.deleted).length})`);
}

// остатки отдаются страницами (limit, offset, totalCount) - листаем до конца
for (const [name, at] of [["balances_start", `${FROM}T00:00:00.000`], ["balances_now", new Date(Date.now() + 5 * 3600e3).toISOString().slice(0, 19) + ".000"]]) {
  const items = []; let total = null;
  for (let off = 0; total === null || off < total; ) {
    await sleep(250);
    const b = await call("/api/inventory/v1/stock_balance/list", { organizationId: org.id, balanceAt: at, limit: 1000, offset: off });
    const page = list(b, "items", "stockBalances");
    total = b?.totalCount ?? page.length;
    items.push(...page);
    if (!page.length) break;
    off += page.length;
  }
  fs.writeFileSync(`${DIR}/${name}.json`, JSON.stringify({ at, totalCount: total, items }));
  console.log(`остатки на ${at}: ${items.length} строк из ${total}`);
}
console.log("готово");
