// Scenari del test chaos: sezione "za-qualita" (spostata da run.mjs, codice invariato).
import { randomBytes } from "node:crypto";
import { join } from "node:path";
import { ctx, SCENARIOS, CHAOS_KEY, extraProcs, startProcess, api, QUESTION, debate, okMsgs, verdictRow, doneEvent, expectDone } from "../lib.mjs";
import { cleanEnv, startExtraEngine, authed } from "./chiavi.mjs";
import { promptsOf } from "./ricerca.mjs";
import { FQ, turnMsgs, turnOf } from "./chat.mjs";
import { DESCR } from "./descr.mjs";
import { followOn } from "./streaming.mjs";
import { moEngine } from "./motore.mjs";

// ---------- za: selezione, coda del giudice, rinomina ----------

/**
 * Provider finto per gli scenari za: models() dà la risposta di GET /models (null = HTTP 500), reply(model, user,
 * system) il copione di una chat { text, delay } (risposta intera, non in streaming). Le prove "OK" rispondono subito.
 */
async function zaProvider(models, reply) {
  const { createServer } = await import("node:http");
  const timers = new Set();
  const srv = createServer(async (req, res) => {
    let s = "";
    for await (const c of req) s += c;
    const send = (status, body) => { if (!res.destroyed) { res.writeHead(status, { "Content-Type": "application/json" }); res.end(JSON.stringify(body)); } };
    if (req.method === "GET" && req.url.endsWith("/models")) {
      const list = models();
      return list ? send(200, { data: list.map((id) => ({ id })) }) : send(500, { error: { message: "catalogo non disponibile" } });
    }
    let body = {};
    try { body = JSON.parse(s || "{}"); } catch { /* corpo non JSON */ }
    const system = String(body.messages?.find((m) => m.role === "system")?.content ?? "");
    const user = String(body.messages?.find((m) => m.role === "user")?.content ?? "");
    const done = (text) => send(200, { choices: [{ index: 0, finish_reason: "stop", message: { role: "assistant", content: text } }] });
    if (user.trim() === "Scrivi solo: OK") return done("OK");
    const p = reply(body.model, user, system);
    const t = setTimeout(() => { timers.delete(t); done(p.text); }, p.delay ?? 300);
    timers.add(t);
  });
  await new Promise((ok) => srv.listen(0, "127.0.0.1", ok));
  return {
    url: "http://127.0.0.1:" + srv.address().port,
    close() { timers.forEach(clearTimeout); srv.closeAllConnections?.(); srv.close(); },
  };
}
const zaVoice = (id, provider, model, family = id) => ({ id, label: id, kind: "openai", provider, family, model, default: false });
const zaJudgeText = (title = "Titolo del giudice") => "TITOLO: " + title + "\nAFFIDABILITÀ: alta\n\nVerdetto di prova.";
const zaReply = (judgeDelay = 300) => (model, user, system) =>
  /giudice/i.test(system) ? { text: zaJudgeText(), delay: judgeDelay } : { text: "Risposta di prova.", delay: 300 };
const zaIdle = async (call) => {
  for (let i = 0; i < 150; i++) {
    const r = await call("GET", "/api/models");
    if (r.status === 200 && !r.body.checking) return true;
    await new Promise((ok) => setTimeout(ok, 200));
  }
  return false;
};

// Task 1: una selezione salvata con PUT (in attesa del riavvio) non viene sovrascritta dal controllo dei modelli
// che sostituisce un modello ritirato; la sostituzione si applica alla selezione nuova se contiene la stessa voce.
SCENARIOS.za1 = async function za1() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const { readFile } = await import("node:fs/promises");
  // All'avvio il catalogo non risponde (nessun ritiro rilevabile); poi m1 sparisce dall'elenco.
  let listed = null;
  const prov = await zaProvider(() => listed, zaReply());
  try {
    const { e, call } = await moEngine({
      providers: { za: { name: "Za", baseUrl: prov.url + "/v1", keyEnv: "CHAOS_KEY" } },
      judge: zaVoice("g", "za", "x2", "famg"),
      models: [zaVoice("v1", "za", "m1", "fam1"), zaVoice("v2", "za", "x2", "fam2")],
    });
    const wanted = { auto: true, models: [
      { id: "v1", label: "V1 scelta", kind: "openai", provider: "za", model: "m1", family: "fam1" },
      { id: "v3", label: "V3 nuova", kind: "openai", provider: "za", model: "x2", family: "fam3" },
    ] };
    const put = await call("PUT", "/api/selection", wanted);
    if (put.status !== 200) return [false, "PUT → " + put.status + " " + JSON.stringify(put.body), secs()];
    const bad = await call("PUT", "/api/selection", { models: "niente" });
    if (bad.status !== 400) return [false, "PUT non valido → " + bad.status + " (atteso 400)", secs()];
    listed = ["x2"];
    const h = await call("POST", "/api/health", {});
    if (h.status !== 202) return [false, "POST /api/health → " + h.status, secs()];
    if (!(await zaIdle(call))) return [false, "controllo dei modelli mai finito", secs()];
    const saved = JSON.parse(await readFile(join(e.dir, "selection.json"), "utf8"));
    const ids = saved.models.map((m) => m.id).join(",");
    if (ids !== "v1,v3") return [false, "selection.json sovrascritta: voci " + ids + " invece di v1,v3", secs()];
    const v1 = saved.models.find((m) => m.id === "v1");
    if (v1.model !== "auto") return [false, "ritiro di m1 non applicato alla selezione nuova (v1 = " + v1.model + ")", secs()];
    // La selezione attiva resta quella di prima fino al riavvio (GET /api/models); GET /api/selection mostra quella
    // salvata in attesa (gruppo motore, 28 nov 2026: riaprendo le Impostazioni si vede l'ultima scelta).
    const active = (await call("GET", "/api/models")).body;
    if (active?.models?.map((m) => m.id).join(",") !== "v1,v2") return [false, "selezione attiva cambiata prima del riavvio", secs()];
    const shown = (await call("GET", "/api/selection")).body;
    if (shown?.models?.map((m) => m.id).join(",") !== "v1,v3" || shown.pending !== true) return [false, "GET /api/selection non mostra la selezione in attesa", secs()];
    return [true, "PUT conservata (v1,v3), ritiro di m1 applicato a v1, attiva invariata fino al riavvio", secs()];
  } finally {
    prov.close();
  }
};
DESCR.za1 = "selezione salvata non sovrascritta dal controllo dei modelli";

// Task 5: giudice e risposta rapida in coda sul provider (limite 1, posto occupato 20 s da un altro dibattito):
// l'attesa non conta nel loro tempo (abbreviato a 6 s), quindi rispondono loro e non una riserva.
SCENARIOS.za2 = async function za2() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const prov = await zaProvider(() => ["m-fa", "m-fb", "slow20", "m-j"], (model, user, system) =>
    model === "slow20" ? { text: "Risposta lenta.", delay: 20_000 }
      : /giudice/i.test(system) ? { text: zaJudgeText(), delay: 300 } : { text: "Risposta di prova.", delay: 300 });
  try {
    const { call, waitDone } = await moEngine({
      providers: {
        uno: { name: "Uno alla volta", baseUrl: prov.url + "/a", keyEnv: "CHAOS_KEY", maxConcurrent: 1 },
        libero: { name: "Libero", baseUrl: prov.url + "/b", keyEnv: "CHAOS_KEY" },
      },
      judge: zaVoice("g", "libero", "m-fa", "famg"),
      models: [zaVoice("fa", "libero", "m-fa"), zaVoice("fb", "libero", "m-fb"), zaVoice("slowv", "uno", "slow20"), zaVoice("jq", "uno", "m-j")],
    }, { COUNCIL_JUDGE_BUDGET_MS: "6000" });
    const occupy = (tag) => call("POST", "/api/debates", { question: QUESTION(tag), models: ["slowv", "fb"], rounds: 0, judge: "fa", claudeModel: "sonnet" });
    const wrong = [];
    // 1. Verdetto: jq aspetta che slowv liberi il posto (~19 s).
    const b = await occupy("za2b");
    await new Promise((ok) => setTimeout(ok, 1000));
    const a = await call("POST", "/api/debates", { question: QUESTION("za2a"), models: ["fa", "fb"], rounds: 0, judge: "jq", claudeModel: "sonnet" });
    if (a.status !== 201 || b.status !== 201) return [false, "POST → " + a.status + "/" + b.status + " " + a.text + b.text, secs()];
    const [sa, sb] = await Promise.all([waitDone(a.body.id, 90), waitDone(b.body.id, 90)]);
    if (sa?.status !== "done" || sb?.status !== "done") return [false, "stati " + sa?.status + "/" + sb?.status, secs()];
    const verdicts = (sa.messages ?? []).filter((m) => m.phase === "verdict");
    if (verdicts.some((m) => m.error)) wrong.push("giudice: " + verdicts.filter((m) => m.error).map((m) => m.model_id + " (" + m.error + ")").join(", "));
    if (!verdicts.some((m) => m.model_id === "judge:jq" && m.content)) wrong.push("verdetto non di jq");
    // 2. Risposta rapida: jq di nuovo in coda dietro slowv.
    const c = await occupy("za2c");
    await new Promise((ok) => setTimeout(ok, 1000));
    const f = await call("POST", "/api/debates/" + a.body.id + "/followups", { question: FQ("za2a", "E di notte?"), mode: "quick", responder: "jq", claudeModel: "sonnet" });
    if (c.status !== 201 || f.status !== 201) return [false, "POST seguito → " + c.status + "/" + f.status, secs()];
    const [sf] = await Promise.all([waitDone(a.body.id, 90), waitDone(c.body.id, 90)]);
    const answers = turnMsgs(sf, 1).filter((m) => m.phase === "answer");
    if (answers.some((m) => m.error)) wrong.push("risposta rapida: " + answers.filter((m) => m.error).map((m) => m.model_id + " (" + m.error + ")").join(", "));
    if (!answers.some((m) => m.model_id === "jq" && m.content)) wrong.push("risposta rapida non di jq");
    if (wrong.length) return [false, wrong.slice(0, 4).join("; "), secs()];
    return [true, "giudice e risposta rapida in coda ~19 s rispondono loro (tempo di 6 s fermo in coda)", secs()];
  } finally {
    prov.close();
  }
};
DESCR.za2 = "giudice e risposta rapida in coda sul provider non scadono";

// Task 6: PATCH /api/debates/:id rinomina (valido, 400, 404, 415), anche durante il dibattito; il verdetto, i seguiti
// e il riavvio non cambiano il titolo; updated_at fermo; lista e dettaglio con il titolo nuovo.
SCENARIOS.za3 = async function za3() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const prov = await zaProvider(() => ["m-a", "m-b", "m-j"], zaReply(4000));
  const cfg = {
    providers: { za: { name: "Za", baseUrl: prov.url + "/v1", keyEnv: "CHAOS_KEY" } },
    judge: zaVoice("g", "za", "m-a", "famg"),
    models: [zaVoice("ra", "za", "m-a"), zaVoice("rb", "za", "m-b"), zaVoice("rj", "za", "m-j")],
  };
  const tok = randomBytes(32).toString("hex");
  const hello = JSON.stringify({ token: tok, keys: { CHAOS_KEY } });
  const headers = authed(tok);
  try {
    const e = await startExtraEngine(cfg, hello);
    let port = e.port;
    const call = (method, path, body, extra = {}) => api(method, path, { port, headers: { ...headers, ...extra }, body });
    await zaIdle(call);
    const waitDone = async (id, maxS) => {
      for (let i = 0; i < maxS * 4; i++) {
        const r = await call("GET", "/api/debates/" + id);
        if (r.body?.status && r.body.status !== "running") return r.body;
        await new Promise((ok) => setTimeout(ok, 250));
      }
      return null;
    };
    const wrong = [];
    const patch = (id, title, extra) => call("PATCH", "/api/debates/" + id, title === undefined ? {} : { title }, extra);
    // 1. Rinomina durante il dibattito (il giudice impiega 4 s): il verdetto non la sostituisce, nemmeno nel done.
    const d = await call("POST", "/api/debates", { question: QUESTION("za3"), models: ["ra", "rb"], rounds: 0, judge: "rj", claudeModel: "sonnet" });
    if (d.status !== 201) return [false, "POST → " + d.status, secs()];
    const id = d.body.id;
    const sse = followOn(port, headers, id, 60_000);
    await new Promise((ok) => setTimeout(ok, 1500));
    const p1 = await patch(id, "  Nome scelto  ");
    if (p1.status !== 200 || p1.body?.ok !== true || p1.body?.title !== "Nome scelto") wrong.push("PATCH valido → " + p1.status + " " + p1.text);
    const ev = await sse;
    const done = ev.events.find((x) => x.type === "done");
    if (done?.status !== "done") return [false, "dibattito: " + JSON.stringify(done ?? null).slice(0, 120), secs()];
    if (done.title !== "Nome scelto") wrong.push("evento done con titolo " + JSON.stringify(done.title));
    let st = await waitDone(id, 30);
    if (st?.title !== "Nome scelto") wrong.push("dopo il verdetto: titolo " + JSON.stringify(st?.title));
    // 2. Richieste non valide.
    const cases = [["", 400], ["   ", 400], ["a\nb", 400], ["a\rb", 400], ["x".repeat(121), 400], ["😀".repeat(61), 400], [5, 400], [undefined, 400]];
    for (const [t, want] of cases) {
      const r = await patch(id, t);
      if (r.status !== want) wrong.push("titolo " + JSON.stringify(t)?.slice(0, 20) + " → " + r.status);
    }
    const r415 = await call("PATCH", "/api/debates/" + id, undefined, {});
    const r415b = await api("PATCH", "/api/debates/" + id, { port, headers: { ...headers, "Content-Type": "text/plain" }, body: "{\"title\":\"x\"}", raw: true });
    if (r415b.status !== 415) wrong.push("senza JSON → " + r415b.status);
    if (r415.status === 200) wrong.push("PATCH senza corpo accettato");
    const r404 = await patch(999_999, "Nessuno");
    if (r404.status !== 404) wrong.push("id sconosciuto → " + r404.status);
    // 3. Limite esatto (120 unità UTF-16) e updated_at fermo.
    const before = (await call("GET", "/api/debates/" + id)).body;
    await new Promise((ok) => setTimeout(ok, 1100));
    const long = "😀".repeat(60);
    const p2 = await patch(id, long);
    if (p2.status !== 200) wrong.push("120 unità UTF-16 → " + p2.status);
    const p3 = await patch(id, "Nome scelto");
    if (p3.status !== 200) wrong.push("rinomina di nuovo → " + p3.status);
    st = (await call("GET", "/api/debates/" + id)).body;
    if (st?.updated_at !== before?.updated_at) wrong.push("updated_at cambiato: " + before?.updated_at + " → " + st?.updated_at);
    // 4. Seguito rapido e consiglio rilanciato: il titolo resta.
    const q = await call("POST", "/api/debates/" + id + "/followups", { question: FQ("za3", "E di sera?"), mode: "quick", responder: "ra", claudeModel: "sonnet" });
    if (q.status !== 201) wrong.push("seguito rapido → " + q.status + " " + q.text);
    st = await waitDone(id, 30);
    const c = await call("POST", "/api/debates/" + id + "/followups", { question: FQ("za3", "Rifate il punto"), mode: "council", models: ["ra", "rb"], rounds: 0, judge: "rj", claudeModel: "sonnet" });
    if (c.status !== 201) wrong.push("consiglio rilanciato → " + c.status);
    st = await waitDone(id, 30);
    if (st?.status !== "done") wrong.push("dopo i seguiti: stato " + st?.status);
    if (st?.title !== "Nome scelto") wrong.push("dopo i seguiti: titolo " + JSON.stringify(st?.title));
    const listed = (await call("GET", "/api/debates")).body?.find((x) => x.id === id);
    if (listed?.title !== "Nome scelto") wrong.push("lista: titolo " + JSON.stringify(listed?.title));
    // 5. Riavvio sulla stessa cartella dati.
    e.proc.kill("SIGTERM");
    await new Promise((ok) => (e.proc.exitCode !== null ? ok() : e.proc.once("exit", ok)));
    const again = await startProcess(process.execPath, ["--disable-warning=ExperimentalWarning", "src/server.ts"],
      cleanEnv({ COUNCIL_DATA: e.dir, COUNCIL_MODELS: join(e.dir, "models.json") }), "COUNCIL_PORT", hello);
    extraProcs.push(again.proc);
    again.proc.removeAllListeners("exit");
    port = again.port;
    const after = (await call("GET", "/api/debates/" + id)).body;
    if (after?.title !== "Nome scelto") wrong.push("dopo il riavvio: titolo " + JSON.stringify(after?.title));
    if (wrong.length) return [false, wrong.slice(0, 4).join("; "), secs()];
    return [true, "rinomina durante il dibattito, 400/404/415, limite 120 UTF-16, updated_at fermo, titolo dopo seguiti e riavvio", secs()];
  } finally {
    prov.close();
  }
};
DESCR.za3 = "rinomina di una discussione (PATCH /api/debates/:id)";

// ---------- gruppo qualità: note per lettera nel prompt del giudice ----------

// Ruolo scelto (verificatore), avvocato estratto a caso, round di critica saltato (flaky-critique) e risposta
// troncata (length): il prompt del giudice ricevuto dal provider ha una riga per lettera con il fatto giusto,
// e nessuna riga per chi non ha nulla da segnalare.
SCENARIOS.zc1 = async function zc1() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const models = ["ok-a", "ok-b", "flaky-critique", "length"];
  const r = await debate("zc1-notes", models, 2, "ok-a", 90_000, { extra: { roles: { "ok-b": "checker" } } });
  const bad = expectDone(r, 90);
  if (bad) return [false, bad, secs()];
  let meta = [];
  try { meta = JSON.parse((r.state?.messages ?? []).find((m) => m.model_id === "_meta" && m.phase === "start")?.content ?? "[]"); } catch { /* sotto */ }
  const letter = Object.fromEntries(meta.map((p) => [p.id, p.letter]));
  if (models.some((id) => !letter[id])) return [false, `lettere mancanti in _meta: ${JSON.stringify(letter)}`, secs()];
  const judge = (await promptsOf("zc1-notes")).filter((x) => x.phase === "verdict");
  if (judge.length !== 1) return [false, `${judge.length} prompt del giudice invece di 1`, secs()];
  const user = judge[0].user;
  const at = user.indexOf("NOTE SUI MEMBRI");
  if (at < 0) return [false, "sezione NOTE SUI MEMBRI assente nel prompt del giudice", secs()];
  const lines = user.slice(at).split("\n\n")[0].split("\n").slice(1);
  const line = (id) => lines.find((l) => l.startsWith(`- Risposta ${letter[id]}:`)) ?? "";
  const wrong = [];
  if (!/verificatore di fatti/.test(line("ok-b"))) wrong.push(`verificatore: «${line("ok-b").slice(0, 80)}»`);
  if (!/ha saltato il round 1 \(critica\)/.test(line("flaky-critique"))) wrong.push(`round saltato: «${line("flaky-critique").slice(0, 80)}»`);
  if (!/troncata/.test(line("length"))) wrong.push(`troncata: «${line("length").slice(0, 80)}»`);
  const devils = lines.filter((l) => /avvocato del diavolo/.test(l));
  if (devils.length !== 1 || /verificatore/.test(devils[0] ?? "")) wrong.push(`avvocato: ${devils.length} righe`);
  // Righe solo per chi ha un fatto: ok-a ne ha una solo se è l'avvocato estratto.
  const expected = 3 + (/avvocato/.test(line("ok-a")) ? 1 : 0);
  if (lines.length !== expected) wrong.push(`${lines.length} righe invece di ${expected}`);
  if (lines.some((l) => !/^- Risposta [A-J]: /.test(l))) wrong.push("riga fuori formato");
  if (wrong.length) return [false, wrong.slice(0, 4).join("; "), secs()];
  return [true, "verificatore, avvocato estratto, round 1 saltato e troncatura nelle righe giuste del giudice", secs()];
};
DESCR.zc1 = "note sui membri nel prompt del giudice: ruolo, round saltato, troncatura";

// ---------- gruppo motore: troncatura dall'adattatore, giudice usato, selezione in attesa ----------

// La nota "troncata" per il giudice viene dall'adattatore (finish_reason "length"), non dal testo: "tailmark" risponde
// per intero (finish_reason "stop") ma finisce citando l'avviso, e non deve avere la nota; "length" sì.
SCENARIOS.zd1 = async function zd1() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const models = ["ok-a", "length", "tailmark"];
  const r = await debate("zd1-trunc", models, 0, "ok-b", 60_000);
  const bad = expectDone(r, 60);
  if (bad) return [false, bad, secs()];
  const mark = "[…risposta troncata dal limite di lunghezza]";
  const tail = okMsgs(r.state, "tailmark", "initial")[0]?.content ?? "";
  if (!tail.trimEnd().endsWith(mark)) return [false, "la risposta di tailmark non finisce con l'avviso (scenario inutile)", secs()];
  if (!(okMsgs(r.state, "length", "initial")[0]?.content ?? "").trimEnd().endsWith(mark)) return [false, "avviso mancante nel testo di length", secs()];
  let meta = [];
  try { meta = JSON.parse((r.state?.messages ?? []).find((m) => m.model_id === "_meta" && m.phase === "start")?.content ?? "[]"); } catch { /* sotto */ }
  const letter = Object.fromEntries(meta.map((p) => [p.id, p.letter]));
  if (models.some((id) => !letter[id])) return [false, `lettere mancanti in _meta: ${JSON.stringify(letter)}`, secs()];
  const judge = (await promptsOf("zd1-trunc")).filter((x) => x.phase === "verdict");
  if (judge.length !== 1) return [false, `${judge.length} prompt del giudice invece di 1`, secs()];
  const user = judge[0].user;
  const at = user.indexOf("NOTE SUI MEMBRI");
  if (at < 0) return [false, "sezione NOTE SUI MEMBRI assente nel prompt del giudice", secs()];
  const lines = user.slice(at).split("\n\n")[0].split("\n").slice(1);
  const line = (id) => lines.find((l) => l.startsWith(`- Risposta ${letter[id]}:`)) ?? "";
  const wrong = [];
  if (!/troncata/.test(line("length"))) wrong.push(`length senza nota: «${line("length").slice(0, 80)}»`);
  if (line("tailmark")) wrong.push(`tailmark con nota: «${line("tailmark").slice(0, 80)}»`);
  if (line("ok-a")) wrong.push(`ok-a con nota: «${line("ok-a").slice(0, 80)}»`);
  if (wrong.length) return [false, wrong.join("; "), secs()];
  return [true, "nota di troncatura solo per finish_reason length, non per chi cita l'avviso", secs()];
};
DESCR.zd1 = "troncatura per il giudice dall'adattatore, non dal testo";

// judge_used: il giudice scelto ("empty") fallisce, scrive una riserva; il campo descrive la riserva sul messaggio del
// verdetto (GET) e sull'evento done, la riga _judge non compare. Poi un consiglio rilanciato (turno 1) con un giudice
// esterno che risponde subito: judge_used sul verdetto del turno 1, participated false.
SCENARIOS.zd2 = async function zd2() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const r = await debate("zd2-judge", ["ok-a", "ok-b"], 0, "empty", 120_000);
  const bad = expectDone(r, 120);
  if (bad) return [false, bad, secs()];
  const wrong = [];
  const v = verdictRow(r.state);
  const id = v?.model_id?.replace(/^judge:/, "");
  if (!v || id === "empty") return [false, `verdetto non da una riserva (${v?.model_id})`, secs()];
  const failed = (r.state.messages ?? []).some((m) => m.model_id === "judge:empty" && m.error);
  if (!failed) wrong.push("nessun errore registrato per il giudice scelto");
  const expected = { id, label: id === "chaos-judge" ? "Chaos giudice predefinito" : `Chaos ${id}`, participated: ["ok-a", "ok-b"].includes(id) };
  if (JSON.stringify(v.judge_used) !== JSON.stringify(expected)) wrong.push(`judge_used nel GET: ${JSON.stringify(v.judge_used)} invece di ${JSON.stringify(expected)}`);
  const done = doneEvent(r.events);
  if (JSON.stringify(done?.judge_used) !== JSON.stringify(expected)) wrong.push(`judge_used nel done: ${JSON.stringify(done?.judge_used)}`);
  if ((r.state.messages ?? []).some((m) => m.model_id === "_judge")) wrong.push("riga _judge visibile nel GET");
  if ((r.state.messages ?? []).some((m) => m.judge_used && m !== v)) wrong.push("judge_used su un messaggio che non è il verdetto");
  // Turno 1 con consiglio: giudice ok-b esterno al consiglio (ok-a e length).
  const t = await turnOf(r.id, { question: FQ("zd2-judge", "E di notte?"), mode: "council", models: ["ok-a", "length"], rounds: 0, judge: "ok-b" }, 90_000);
  if (t.post.status !== 201) return [false, `followup → ${t.post.status} ${JSON.stringify(t.post.body).slice(0, 120)}`, secs()];
  const tv = turnMsgs(t.state, t.turn).find((m) => m.phase === "verdict" && m.content && !m.error);
  const te = { id: "ok-b", label: "Chaos ok-b", participated: false };
  if (JSON.stringify(tv?.judge_used) !== JSON.stringify(te)) wrong.push(`turno 1: judge_used ${JSON.stringify(tv?.judge_used)}`);
  const td = t.events.find((e) => e.type === "done" && e.turn === t.turn);
  if (JSON.stringify(td?.judge_used) !== JSON.stringify(te)) wrong.push(`turno 1: done con judge_used ${JSON.stringify(td?.judge_used)}`);
  // Il turno 0 conserva il suo.
  const v0 = turnMsgs(t.state, 0).find((m) => m.phase === "verdict" && m.content && !m.error);
  if (JSON.stringify(v0?.judge_used) !== JSON.stringify(expected)) wrong.push("turno 0: judge_used cambiato dopo il turno 1");
  if (wrong.length) return [false, wrong.slice(0, 4).join("; "), secs()];
  return [true, `riserva ${id} (participated ${expected.participated}) nel GET e nel done, turno 1 con ok-b esterno`, secs()];
};
DESCR.zd2 = "judge_used: giudice che ha scritto davvero il verdetto (riserva, turni ≥ 1)";

// GET /api/selection con un riavvio rimandato: dopo PUT mostra la selezione salvata con pending: true (la attiva resta in
// /api/models); prima di ogni PUT niente pending; un secondo PUT sostituisce quella mostrata.
SCENARIOS.zd3 = async function zd3() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const voice = (id, model) => ({ id, label: `Voce ${id}`, kind: "openai", provider: "chaos", model, family: `fam-${id}`, default: false });
  const { call } = await moEngine({
    providers: { chaos: { name: "Chaos", baseUrl: `http://127.0.0.1:${ctx.mockPort}/v1`, keyEnv: "CHAOS_KEY" } },
    judge: voice("g", "ok-a"),
    models: [voice("s1", "ok-a"), voice("s2", "ok-b")],
  });
  const ids = (s) => (s?.models ?? []).map((m) => m.id).join(",");
  const wrong = [];
  const before = (await call("GET", "/api/selection")).body;
  if (ids(before) !== "s1,s2" || "pending" in (before ?? {})) wrong.push(`prima del PUT: ${ids(before)} pending=${before?.pending}`);
  for (const want of [["s1", "s3"], ["s3"]]) {
    const put = await call("PUT", "/api/selection", { auto: false, models: want.map((id) => voice(id, "ok-b")) });
    if (put.status !== 200) return [false, `PUT → ${put.status}`, secs()];
    const shown = (await call("GET", "/api/selection")).body;
    if (ids(shown) !== want.join(",") || shown?.pending !== true || shown?.auto !== false) wrong.push(`dopo PUT ${want}: ${ids(shown)} pending=${shown?.pending} auto=${shown?.auto}`);
    const active = (await call("GET", "/api/models")).body;
    if (ids(active) !== "s1,s2") wrong.push(`attiva cambiata prima del riavvio: ${ids(active)}`);
  }
  if (wrong.length) return [false, wrong.slice(0, 4).join("; "), secs()];
  return [true, "selezione salvata con pending: true dopo ogni PUT, attiva invariata, niente pending prima", secs()];
};
DESCR.zd3 = "GET /api/selection con un riavvio rimandato";


// Lettere stabili nella discussione: in un consiglio rilanciato chi c'era tiene la sua lettera (il verdetto
// precedente cita [A] e deve restare lo stesso membro), chi entra ne prende una mai usata; idem al turno 2.
SCENARIOS.va = async function va() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const r = await debate("lettere-stabili", ["ok-a", "html"], 0, "ok-a", 60_000);
  const bad = expectDone(r, 60);
  if (bad) return [false, `dibattito di partenza: ${bad}`, secs()];
  const lettersOf = (events) => Object.fromEntries((events.find((e) => e.type === "start")?.participants ?? []).map((p) => [p.id, p.letter]));
  const l0 = lettersOf(r.events);
  if (Object.keys(l0).length !== 2) return [false, `lettere del turno 0: ${JSON.stringify(l0)}`, secs()];
  const wrong = [];
  const t1 = await turnOf(r.id, { question: FQ("lettere-stabili", "E ora?"), mode: "council", models: ["html", "ok-b", "ok-a"], rounds: 0, judge: "ok-a" }, 90_000);
  if (t1.state?.status !== "done") return [false, `turno 1: ${t1.post.status} ${t1.state?.status}`, secs()];
  const l1 = lettersOf(t1.events);
  for (const id of ["ok-a", "html"]) if (l1[id] !== l0[id]) wrong.push(`turno 1: ${id} ${l0[id]} → ${l1[id]}`);
  if (!l1["ok-b"] || Object.values(l0).includes(l1["ok-b"])) wrong.push(`turno 1: ok-b con lettera ${l1["ok-b"]} già usata (${JSON.stringify(l0)})`);
  // Anche quelle salvate in _meta (le rilegge l'app).
  const meta = turnMsgs(t1.state, 1).find((m) => m.model_id === "_meta" && m.phase === "start");
  try {
    const saved = Object.fromEntries(JSON.parse(meta?.content ?? "[]").map((p) => [p.id, p.letter]));
    if (JSON.stringify(saved) !== JSON.stringify(l1)) wrong.push(`_meta del turno 1 diverso dallo start: ${meta?.content}`);
  } catch { wrong.push("_meta del turno 1 illeggibile"); }
  const t2 = await turnOf(r.id, { question: FQ("lettere-stabili", "Ultima"), mode: "council", models: ["ok-b", "html"], rounds: 0, judge: "ok-a" }, 90_000);
  if (t2.state?.status !== "done") wrong.push(`turno 2: ${t2.post.status} ${t2.state?.status}`);
  const l2 = lettersOf(t2.events);
  for (const id of ["ok-b", "html"]) if (l2[id] !== l1[id]) wrong.push(`turno 2: ${id} ${l1[id]} → ${l2[id]}`);
  if (wrong.length) return [false, wrong.slice(0, 4).join("; "), secs()];
  return [true, `lettere conservate nei turni (${JSON.stringify(l2)}), voce nuova con lettera mai usata`, secs()];
};
DESCR.va = "lettere stabili nei turni del consiglio";

// ---------- ka, kb: giudice di riserva esterno e round saltato con `skipped` ----------

// P0.3: il giudice scelto partecipa e fallisce come giudice (scrive solo il titolo) → la riserva esterna (giudice
// predefinito, non partecipante) scrive il verdetto. Il prompt di ciascun giudice dice la sua partecipazione,
// judge_used descrive la riserva (participated false) sul done e nel GET, judgeParticipated di start resta del primo.
SCENARIOS.ka = async function ka() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const { startExtraEngine: start } = await import("./chiavi.mjs");
  const { followOn: follow } = await import("./streaming.mjs");
  const voice = (id, model) => ({ id, label: `Ka ${id}`, kind: "openai", provider: "chaos", family: id, model, default: false });
  const tok = randomBytes(32).toString("hex");
  const e = await start({
    providers: { chaos: { name: "Chaos", baseUrl: `http://127.0.0.1:${ctx.mockPort}/v1`, keyEnv: "CHAOS_KEY" } },
    judge: voice("ext", "ok-b"),
    models: [voice("tj", "titleonly"), voice("oa", "ok-a")],
  }, JSON.stringify({ token: tok, keys: { CHAOS_KEY } }));
  const h = authed(tok);
  const call = (method, path, body) => api(method, path, { port: e.port, headers: h, body });
  for (let i = 0; i < 60; i++) {
    const r = await call("GET", "/api/models");
    if (r.status === 200 && !r.body.checking) break;
    await new Promise((ok) => setTimeout(ok, 300));
  }
  const tag = "mo0ka-judge";
  const post = await call("POST", "/api/debates", { question: QUESTION(tag), models: ["tj", "oa"], rounds: 0, judge: "tj", claudeModel: "sonnet" });
  if (post.status !== 201) return [false, `POST → ${post.status}`, secs()];
  const { events, timedOut } = await follow(e.port, h, post.body.id, 90_000);
  if (timedOut) return [false, "nessun done entro 90 s", secs()];
  const state = (await call("GET", `/api/debates/${post.body.id}`)).body;
  const wrong = [];
  const expected = { id: "ext", label: "Ka ext", participated: false };
  const start0 = events.find((x) => x.type === "start");
  if (start0?.judgeParticipated !== true) wrong.push(`start.judgeParticipated ${start0?.judgeParticipated}`);
  if (!events.some((x) => x.type === "error" && x.phase === "verdict" && x.modelId === "judge:tj")) wrong.push("nessun errore del giudice scelto");
  const msg = events.find((x) => x.type === "message" && x.phase === "verdict");
  if (msg?.modelId !== "judge:ext") wrong.push(`verdetto da ${msg?.modelId}`);
  const done = events.find((x) => x.type === "done");
  if (done?.status !== "done" || JSON.stringify(done?.judge_used) !== JSON.stringify(expected)) wrong.push(`done ${done?.status} judge_used ${JSON.stringify(done?.judge_used)}`);
  const v = verdictRow(state);
  if (JSON.stringify(v?.judge_used) !== JSON.stringify(expected)) wrong.push(`GET judge_used ${JSON.stringify(v?.judge_used)}`);
  if (!(v?.content ?? "").startsWith("> Giudice di riserva: Ka ext")) wrong.push("verdetto senza la riga del giudice di riserva");
  const judges = (await promptsOf(tag)).filter((p) => p.phase === "verdict");
  const first = judges.find((p) => p.model === "titleonly");
  const reserve = judges.find((p) => p.model === "ok-b");
  if (!first?.system.includes("Hai fatto parte anche tu") || first.system.includes("Non hai partecipato")) wrong.push("prompt del giudice scelto: non dice che ha partecipato");
  if (!reserve?.system.includes("Non hai partecipato") || reserve.system.includes("Hai fatto parte")) wrong.push("prompt della riserva esterna: non dice che non ha partecipato");
  if (wrong.length) return [false, wrong.slice(0, 4).join("; "), secs()];
  return [true, "giudice partecipante fallito → riserva esterna: prompt «Non hai partecipato», judge_used participated false su done e GET", secs()];
};
DESCR.ka = "giudice scelto partecipante che fallisce → riserva esterna (prompt e judge_used)";

// P2.6: round saltato con il campo additivo `skipped: true` sull'evento error e sul messaggio salvato; l'errore della
// risposta iniziale (voce esclusa) e gli altri messaggi non l'hanno.
SCENARIOS.kb = async function kb() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const r = await debate("kb-skip", ["ok-a", "flaky-critique", "empty"], 1, "ok-a", 90_000);
  const bad = expectDone(r, 90);
  if (bad) return [false, bad, secs()];
  const wrong = [];
  const ev = r.events.find((x) => x.type === "error" && x.modelId === "flaky-critique");
  if (ev?.phase !== "critique" || ev.skipped !== true || !ev.error.startsWith("ha saltato")) wrong.push(`evento del round saltato: ${JSON.stringify(ev)?.slice(0, 120)}`);
  const ini = r.events.find((x) => x.type === "error" && x.modelId === "empty");
  if (!ini || "skipped" in ini) wrong.push(`errore iniziale: ${JSON.stringify(ini)?.slice(0, 120)}`);
  const rows = r.state?.messages ?? [];
  const row = rows.find((m) => m.model_id === "flaky-critique" && m.phase === "critique");
  if (row?.skipped !== true) wrong.push(`messaggio salvato: skipped ${row?.skipped}`);
  const others = rows.filter((m) => m !== row && "skipped" in m);
  if (others.length) wrong.push(`${others.length} altri messaggi con skipped`);
  if (wrong.length) return [false, wrong.slice(0, 4).join("; "), secs()];
  return [true, "skipped true su evento e messaggio del round saltato, assente altrove", secs()];
};
DESCR.kb = "round saltato: campo skipped su evento error e messaggio";

// ---------- bf, bg: testi del motore con codici (gruppo testi-motore) ----------

// bf: "Aggiorna stato" con voci che non rispondono mai: il controllo finisce entro il tempo massimo per voce
// (qui 3 s; di norma 90 s) invece di restare "in corso" per minuti, e la nota ha il suo codice.
SCENARIOS.bf = async function bf() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const { createServer } = await import("node:http");
  const srv = createServer((req, res) => {
    if (req.method === "GET" && req.url.endsWith("/models")) {
      res.writeHead(200, { "Content-Type": "application/json" });
      return res.end(JSON.stringify({ data: ["m1", "m2", "m3", "m4"].map((id) => ({ id })) }));
    }
    req.socket.setTimeout(0); // le prove non ricevono mai risposta
  });
  await new Promise((ok) => srv.listen(0, "127.0.0.1", ok));
  const tok = randomBytes(32).toString("hex");
  try {
    const voice = (id) => ({ id, label: id, kind: "openai", provider: "hp", family: "m", model: "m1", fallback: ["m2", "m3", "m4"], default: false });
    const e = await startExtraEngine({
      providers: { hp: { name: "Hang", baseUrl: `http://127.0.0.1:${srv.address().port}/v1`, keyEnv: "HANG_KEY" } },
      judge: { id: "j", label: "J", kind: "openai", provider: "hp", model: "m1" },
      models: [voice("v1"), voice("v2")],
    }, JSON.stringify({ token: tok }), { dotenv: "HANG_KEY=x\n", env: { COUNCIL_HEALTH_VOICE_TIMEOUT_MS: "3000" } });
    const call = (m, p) => api(m, p, { port: e.port, headers: authed(tok), body: m === "POST" ? {} : undefined });
    const post = await call("POST", "/api/health");
    const t0 = Date.now();
    let r;
    for (let i = 0; i < 60; i++) {
      r = await call("GET", "/api/models");
      if (r.status === 200 && !r.body.checking) break;
      await new Promise((ok) => setTimeout(ok, 500));
    }
    const took = (Date.now() - t0) / 1000;
    const wrong = [];
    if (post.status !== 202) wrong.push(`POST /api/health → ${post.status}`);
    if (r.body.checking) wrong.push(`ancora in corso dopo ${took.toFixed(0)} s`);
    for (const m of r.body.models) {
      if (m.health.status !== "down" || m.health.note_code !== "health_timeout") wrong.push(`${m.id}: ${JSON.stringify(m.health).slice(0, 100)}`);
    }
    if (took > 20) wrong.push(`troppo lento: ${took.toFixed(0)} s`);
    if (wrong.length) return [false, wrong.slice(0, 4).join("; "), secs()];
    return [true, `2 voci mute: controllo concluso in ${took.toFixed(0)} s, down con note_code health_timeout`, secs()];
  } finally { srv.closeAllConnections?.(); srv.close(); }
};
DESCR.bf = "Aggiorna stato con voci mute: finisce entro il tempo massimo per voce, con note_code";

// bg: codici stabili additivi: note_code sull'evento di fase e error_code sulla riga _note salvata, error_code sugli
// errori HTTP (e error_args dove il testo ha un valore). I testi italiani restano com'erano.
SCENARIOS.bg = async function bg() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const r = await debate("bg", ["ok-a", "crash500"], 2, "ok-b", 120_000);
  const bad = expectDone(r, 120);
  if (bad) return [false, bad, secs()];
  const wrong = [];
  const ev = r.events.find((x) => x.type === "phase" && x.note);
  if (ev?.note_code !== "rounds_skipped_single" || !ev.note.startsWith("Round saltati")) wrong.push(`evento di fase: ${JSON.stringify(ev)?.slice(0, 120)}`);
  const row = r.state.messages.find((m) => m.model_id === "_note");
  if (row?.error_code !== "rounds_skipped_single" || !row.content.startsWith("Round saltati")) wrong.push(`nota salvata: ${JSON.stringify(row)?.slice(0, 120)}`);
  const miss = await api("GET", "/api/debates/999999");
  if (miss.status !== 404 || miss.body.error !== "non trovato" || miss.body.error_code !== "not_found") wrong.push(`404: ${miss.text.slice(0, 80)}`);
  const long = await api("PATCH", `/api/debates/${r.id}`, { body: { title: "x".repeat(500) } });
  if (long.status !== 400 || long.body.error_code !== "title_too_long" || !/^\d+$/.test(long.body.error_args?.[0] ?? "")) wrong.push(`titolo lungo: ${long.text.slice(0, 120)}`);
  const empty = await api("PATCH", `/api/debates/${r.id}`, { body: { title: "  " } });
  if (empty.status !== 400 || empty.body.error_code !== "title_empty") wrong.push(`titolo vuoto: ${empty.text.slice(0, 120)}`);
  if (wrong.length) return [false, wrong.slice(0, 4).join("; "), secs()];
  return [true, "note_code su evento e riga _note, error_code su 404 e titoli non validi", secs()];
};
DESCR.bg = "codici additivi: note di fase, errori HTTP";

// dp: "Fissa in alto" via API: `pinned` sempre numerico in elenco, PATCH {pinned} valido/errori, ordine, rinomina che non lo perde.
SCENARIOS.dp = async function dp() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const a = await debate("dp-a", ["ok-a", "ok-b"], 0, "ok-b", 120_000);
  const b = await debate("dp-b", ["ok-a", "ok-b"], 0, "ok-b", 120_000);
  const wrong = [];
  const ids = async () => (await api("GET", "/api/debates")).body;
  const pos = (list, id) => list.findIndex((x) => x.id === id);
  let list = await ids();
  if (!list.every((x) => x.pinned === 0)) wrong.push("pinned non 0 di partenza");
  const pin = await api("PATCH", `/api/debates/${a.id}`, { body: { pinned: true } });
  if (pin.status !== 200 || pin.body.pinned !== true) wrong.push(`fissa: ${pin.status} ${pin.text.slice(0, 80)}`);
  list = await ids();
  if (pos(list, a.id) !== 0 || list[0].pinned !== 1) wrong.push("la fissata non è in cima");
  const ren = await api("PATCH", `/api/debates/${a.id}`, { body: { title: "Titolo fissato" } });
  list = await ids();
  if (ren.status !== 200 || list[0].id !== a.id || list[0].pinned !== 1) wrong.push("la rinomina ha perso il fissaggio");
  for (const bad of ["si", 1, null]) {
    const r = await api("PATCH", `/api/debates/${a.id}`, { body: { pinned: bad } });
    if (r.status !== 400 || r.body.error_code !== "pinned_invalid") wrong.push(`pinned ${JSON.stringify(bad)}: ${r.status}`);
  }
  const miss = await api("PATCH", "/api/debates/999999", { body: { pinned: true } });
  if (miss.status !== 404 || miss.body.error_code !== "not_found") wrong.push(`id sconosciuto: ${miss.status}`);
  const noct = await api("PATCH", `/api/debates/${a.id}`, { body: { pinned: false }, headers: { "Content-Type": "text/plain" } });
  if (noct.status !== 415) wrong.push(`senza JSON: ${noct.status}`);
  const unpin = await api("PATCH", `/api/debates/${a.id}`, { body: { pinned: false } });
  list = await ids();
  if (unpin.status !== 200 || list.find((x) => x.id === a.id).pinned !== 0 || pos(list, b.id) > pos(list, a.id)) wrong.push("sgancio");
  if (wrong.length) return [false, wrong.slice(0, 4).join("; "), secs()];
  return [true, "pinned numerico, PATCH valido/errori (400/404/415), ordine e rinomina coerenti", secs()];
};
DESCR.dp = "Fissa in alto: PATCH {pinned}, ordine della cronologia, errori";
