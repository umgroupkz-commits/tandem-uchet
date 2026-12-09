// Перенос декабря из iiko в рабочую базу (09.12.2026) по выгрузке tools/iiko-dekabr.mjs (data/iiko/dekabr_<дата>).
// Номенклатура в учёте после разборов 24.11, 03.12, 09.12 своя, поэтому лишнего не тянем:
//   - позиции сопоставляются по iiko_id; выключенные у нас (off_reason) в документы не идут - списком в отчёт;
//   - новые товары iiko заводятся, только если они есть в декабрьских документах (не весь новый справочник);
//   - склад и контрагент - по iiko_id/id; контрагент с именем нашего склада («…: Кухня ВТУЗ», «Буфет Мичурина») -
//     это отгрузка между своими точками: перемещение склад -> склад, без цены (себестоимость считает учёт сам).
//   node tools/iiko-dekabr-perenos.mjs pozicii [--dry] <папка>   завести новые товары из документов (перенос migrate)
//   node tools/iiko-dekabr-perenos.mjs sql <папка>                собрать <папка>/dokumenty.sql (в репозиторий не идёт:
//                                                                 поставщики и цены закупа)
// Перед «sql» - свежий снимок справочников базы в <папка>/nasha_baza.json (запрос - в шапке README раздела про декабрь).
// Документы сохраняются и проводятся от пользователя admin функциями учёта (doc_save, doc_post); повтор не задваивает:
// у документа client_key «iiko:<id документа iiko>[:<склад>]».
import fs from "node:fs";

const [mode, ...rest] = process.argv.slice(2);
const DRY = rest.includes("--dry");
const DIR = rest.find((a) => !a.startsWith("--")) || "data/iiko/dekabr_2026-12-09";
const J = (f) => JSON.parse(fs.readFileSync(`${DIR}/${f}`, "utf8"));
const base = J("nasha_baza.json");
const itemsBy = new Map(base.items.filter((i) => i.iiko_id).map((i) => [i.iiko_id, i]));
const inc = J("incoming.json"), out = J("outgoing.json");
const docs = [...inc.map((d) => ({ ...d, kind: "in" })), ...out.map((d) => ({ ...d, kind: "out" }))];
const lines = (d) => d.doc.items || [];

if (mode === "pozicii") {
  const units = JSON.parse(fs.readFileSync("data/iiko/units.json", "utf8"));
  const unitName = Object.fromEntries(units.map((u) => [u.id, u.name]));
  const typeMap = { GOODS: "goods", DISH: "dish", PREPARED: "prepared", SERVICE: "service" };
  const need = new Set(docs.flatMap((d) => lines(d).map((l) => l.product)).filter((p) => !itemsBy.has(p)));
  const prods = J("unknown_products.json").filter((p) => need.has(p.productId));
  const missing = [...need].filter((id) => !prods.some((p) => p.productId === id));
  if (missing.length) throw new Error("нет в выгрузке товаров iiko: " + missing.join(", "));
  const rows = prods.map((p) => ({ id: p.productId, code: String(p.code), name: p.name, artikul: p.productArticle || "",
    group_id: p.parentGroupId || null, unit: unitName[p.amountUnitId] || "шт", type: typeMap[p.type] || "dish", deleted: !!p.deleted,
    price: p.defaultSalePrice ? String(p.defaultSalePrice) : null }));
  for (const r of rows) console.log(`  ${r.code} ${r.name} | ${r.unit} | ${r.type}`);
  if (DRY) { console.log(`--dry: к заведению ${rows.length}, в базу ничего`); process.exit(0); }
  const key = process.env.TANDEM_SERVICE_KEY || fs.readFileSync("data/service_key.txt", "utf8").trim();
  const r = await fetch(process.env.TANDEM_API_URL || "https://uchet.eneshka.kz/", { method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ action: "migrate", payload: { service_key: key, kind: "items", rows } }) }).then((x) => x.json());
  if (!r.ok) throw new Error("перенос позиций: " + (r.message || r.error));
  console.log(`позиции: вставлено ${r.inserted}, обновлено ${r.updated}, пропущено ${r.skipped}`);
  // без process.exit: после fetch на Windows он роняет node (Assertion failed в libuv), выход - сам, по концу файла
} else if (mode !== "sql") { console.log("режим: pozicii [--dry] | sql"); process.exit(2); } else {

const norm = (s) => String(s || "").toLowerCase().replace(/ё/g, "е").replace(/\s+/g, " ").trim();
const stores = base.stores.filter((s) => s.active && !s.training);
const storeBy = new Map(base.stores.flatMap((s) => [[s.id, s], ...(s.iiko_id ? [[s.iiko_id, s]] : [])]));
const caBy = new Map(base.counteragents.filter((c) => c.iiko_id).map((c) => [c.iiko_id, c]));
// контрагент - свой склад: имя после «предприятие: », равное имени склада или его началу («Буфет Мичурина» - «Буфет Мичурина 49»)
const ownStore = (ca) => {
  if (!ca) return null;
  const n = norm(ca.name.includes(":") ? ca.name.split(":").pop() : ca.name);
  return stores.find((s) => norm(s.name) === n) || stores.find((s) => norm(s.name).startsWith(n) && n.length >= 6) || null;
};
const units = JSON.parse(fs.readFileSync("data/iiko/units.json", "utf8"));
const unitName = Object.fromEntries(units.map((u) => [u.id, u.name]));
const report = [], plan = [];
const r4 = (x) => Math.round(x * 10000) / 10000;

for (const d of docs.sort((a, b) => String(a.doc.date).localeCompare(String(b.doc.date)) || (a.kind === "in" ? -1 : 1))) {
  const doc = d.doc, date = String(doc.date).slice(0, 10), no = doc.number;
  const ca = caBy.get(doc.counteragent), own = ownStore(ca);
  const label = `${d.kind === "in" ? "приход" : "расходная"} iiko №${no} от ${date}`;
  if (!ca) { report.push(`${label}: контрагента нет в учёте - не перенесена`); continue; }
  // строки - по складу строки (в iiko у строк свои склады); один товар на складе - одна строка (учёт повтор не принимает)
  const byStore = new Map();
  for (const l of lines(d)) {
    const it = itemsBy.get(l.product), st = storeBy.get(l.store);
    if (!st || !st.active) { report.push(`${label}: склад строки ${l.store} в учёте не найден или выключен - строка ${l.productArticle} не перенесена`); continue; }
    if (!it) { report.push(`${label}: товара ${l.productArticle} нет в учёте - строка не перенесена`); continue; }
    if (!it.active) { report.push(`${label}: «${it.name}» (${it.code}) в учёте выключена (${(it.off_reason || "").split(":")[0]}) - строка не перенесена`); continue; }
    if (!(l.amount > 0)) { report.push(`${label}: «${it.name}» - количество ${l.amount}, строка не перенесена`); continue; }
    const un = unitName[l.amountUnit];
    if (un && it.unit_id && un !== it.unit_id) { report.push(`${label}: «${it.name}» - в iiko ${un}, в учёте ${it.unit_id}: строка не перенесена (количество в других единицах)`); continue; }
    if (!byStore.has(st.id)) byStore.set(st.id, new Map());
    const m = byStore.get(st.id), k = it.code, prev = m.get(k);
    if (prev) { prev.qty += l.amount; prev.sum += Number(l.sum) || 0; prev.merged = true; }
    else m.set(k, { item_code: k, qty: l.amount, sum: Number(l.sum) || 0, name: it.name });
  }
  for (const [sid, m] of byStore) {
    const ls = [...m.values()];
    for (const l of ls) if (l.merged) report.push(`${label}: «${l.name}» в нескольких строках - объединено в одну (цена - средняя)`);
    const key = byStore.size > 1 ? `iiko:${doc.documentId}:${sid.slice(0, 8)}` : `iiko:${doc.documentId}`;
    let payload;
    if (own && own.id !== sid) {
      // между своими точками: в приходе свой склад - отправитель, в расходной - получатель
      const [from, to] = d.kind === "in" ? [own.id, sid] : [sid, own.id];
      payload = { doc_type: "transfer", doc_date: date, store_from: from, store_to: to,
        comment: `Из iiko: ${d.kind === "in" ? "приходная" : "расходная"} №${no} (${ca.name})`, client_key: key,
        lines: ls.map((l) => ({ item_code: l.item_code, qty: r4(l.qty) })) };
    } else if (d.kind === "in") {
      payload = { doc_type: "invoice_in", doc_date: date, store_to: sid, counteragent_id: ca.id,
        ext_number: doc.incomingDocumentNumber || no, ext_date: (doc.incomingDate || doc.date || "").slice(0, 10),
        comment: `Из iiko: приходная №${no}`, client_key: key,
        lines: ls.map((l) => ({ item_code: l.item_code, qty: r4(l.qty), price: r4(l.sum / l.qty) })) };
    } else {
      payload = { doc_type: "invoice_out", doc_date: date, store_from: sid, counteragent_id: ca.id,
        comment: `Из iiko: расходная №${no}`, client_key: key,
        lines: ls.map((l) => ({ item_code: l.item_code, qty: r4(l.qty), price: r4(l.sum / l.qty) })) };
    }
    plan.push({ label, payload });
  }
}

const json = JSON.stringify(plan);
if (json.includes("$iiko$")) throw new Error("в данных встретилось $iiko$");
const sql = `-- Декабрь из iiko (${DIR}): ${plan.length} документов. Сгенерировано tools/iiko-dekabr-perenos.mjs, в репозиторий не идёт.
begin;
create temp table _r (n int, label text, doc_type text, ok boolean, number text, msg text) on commit drop;
do $imp$
declare
  u tandem.users;
  x jsonb; r jsonb; p jsonb; v_id uuid; n int := 0;
begin
  select * into u from tandem.users where login = 'admin' and active;
  if u.id is null then raise exception 'нет пользователя admin'; end if;
  for x in select e from jsonb_array_elements($iiko$${json}$iiko$::jsonb) e loop
    n := n + 1;
    select id into v_id from tandem.documents where client_key = x->'payload'->>'client_key';
    if v_id is not null then
      insert into _r values (n, x->>'label', x->'payload'->>'doc_type', true, (select number from tandem.documents where id = v_id), 'уже перенесён');
      continue;
    end if;
    r := tandem.office_stock('doc_save', x->'payload', u);
    if not coalesce((r->>'ok')::boolean, false) then
      insert into _r values (n, x->>'label', x->'payload'->>'doc_type', false, null, 'не сохранён: ' || coalesce(r->>'message', r->>'error', '?'));
      continue;
    end if;
    v_id := (r->>'id')::uuid;
    p := tandem.doc_post(v_id, u);
    insert into _r values (n, x->>'label', x->'payload'->>'doc_type', coalesce((p->>'ok')::boolean, false),
      (select number from tandem.documents where id = v_id),
      case when coalesce((p->>'ok')::boolean, false) then null else 'черновик, не проведён: ' || coalesce(p->>'message', p->>'error', '?') end);
  end loop;
end $imp$;
select n || ' | ' || label || ' | ' || doc_type || ' | ' || coalesce(number, '-') || ' | ' || case when ok then 'проведён' else 'НЕТ' end || coalesce(' | ' || msg, '') from _r order by n;
select 'итог: документов ' || count(*) || ', проведено ' || count(*) filter (where ok) || ', с ошибкой ' || count(*) filter (where not ok) from _r;
commit;
`;
fs.writeFileSync(`${DIR}/dokumenty.sql`, sql);
fs.writeFileSync(`${DIR}/otchet.txt`, report.join("\n") + "\n");
const kinds = plan.reduce((a, p) => ((a[p.payload.doc_type] = (a[p.payload.doc_type] || 0) + 1), a), {});
console.log(`документов к переносу: ${plan.length} (${Object.entries(kinds).map(([k, v]) => k + " " + v).join(", ")}); заметок: ${report.length}`);
for (const r of report) console.log("  " + r);
}
