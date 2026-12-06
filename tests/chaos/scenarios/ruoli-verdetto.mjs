// Scenari del test chaos: sezione "ruoli-verdetto" (spostata da run.mjs, codice invariato).
import { SCENARIOS, api, QUESTION, debate, doneEvent, expectDone } from "../lib.mjs";
import { promptsOf } from "./ricerca.mjs";
import { FQ, turnMsgs, turnOf, baseDebate } from "./chat.mjs";

// ---------- ruoli assegnabili ----------

// Verificatore su ok-a: solo il suo prompt lo contiene, l'avvocato casuale tocca l'altro (ok-b); ruolo
// sconosciuto → 400; id che non partecipa → ignorato; senza ruoli resta l'avvocato casuale (uno solo).
SCENARIOS.bb = async function bb() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const wrong = [];
  const crit = async (tag) => (await promptsOf(tag)).filter((x) => x.phase === "critique");
  const r1 = await debate("conv-roles-checker", ["ok-a", "ok-b"], 1, "ok-a", 60_000, { extra: { roles: { "ok-a": "checker", "altro-id": "devil" } } });
  const bad = expectDone(r1, 60);
  if (bad) return [false, bad, secs()];
  const c1 = await crit("conv-roles-checker");
  if (c1.length !== 2) wrong.push(`${c1.length} prompt di critica invece di 2`);
  if (c1.filter((x) => x.user.includes("VERIFICATORE DI FATTI")).length !== 1) wrong.push("verificatore non su un solo prompt");
  const d1 = c1.filter((x) => x.user.includes("AVVOCATO DEL DIAVOLO"));
  if (d1.length !== 1 || d1[0].user.includes("VERIFICATORE DI FATTI")) wrong.push("avvocato casuale: deve essere uno, e non il verificatore");
  const r2 = await debate("conv-roles-none", ["ok-a", "ok-b"], 1, "ok-a", 60_000);
  const bad2 = expectDone(r2, 60);
  if (bad2) return [false, bad2, secs()];
  const c2 = await crit("conv-roles-none");
  if (c2.filter((x) => x.user.includes("AVVOCATO DEL DIAVOLO")).length !== 1) wrong.push("senza ruoli: avvocato casuale non unico");
  for (const roles of [{ "ok-a": "boss" }, "devil", ["devil"]]) {
    const r = await api("POST", "/api/debates", { body: { question: QUESTION("conv-roles-bad"), models: ["ok-a", "ok-b"], rounds: 1, judge: "ok-a", claudeModel: "sonnet", roles } });
    if (r.status !== 400) wrong.push(`roles ${JSON.stringify(roles)} → ${r.status}, atteso 400`);
  }
  if (wrong.length) return [false, wrong.slice(0, 4).join("; "), secs()];
  return [true, "ruolo applicato a un solo prompt, avvocato casuale solo tra chi non ha un ruolo, validazione 400", secs()];
};

// ---------- verdetto breve: riga AFFIDABILITÀ e tempi medi ----------

// splitConfidence (unità): riga assente, tradotta, con markdown, prima o dopo TITOLO, valori tradotti.
SCENARIOS.ax = async function ax() {
  const { splitConfidence, splitTitle } = await import("../../../src/debate/prompts.ts");
  const cases = [
    ["AFFIDABILITÀ: alta\n## Risposta\nTesto", "alta", "## Risposta\nTesto"],
    ["Nessuna riga.\n## Risposta\nTesto", null, "Nessuna riga.\n## Risposta\nTesto"],
    ["RELIABILITY: High\nTesto", "alta", "Testo"],
    ["**CONFIDENCE:** medium\nTesto", "media", "Testo"],
    ["**CONFIDENCE**: Low\nTesto", "bassa", "Testo"],
    ["## FIABILIDAD: Baja\nTesto", "bassa", "Testo"],
    ["> AFFIDABILITÀ: **Media**\nTesto", "media", "Testo"],
    ["FIABILITÉ: élevée\nTesto", "alta", "Testo"],
    ["AFFIDABILITA: BASSA\nTesto", "bassa", "Testo"],
    ["AFFIDABILITÀ: boh\nTesto", null, "Testo"],
    ["AFFIDABILITÀ:\n## Risposta\nTesto", null, "## Risposta\nTesto"],
    ["## Affidabilità\nalta, perché…", null, "## Affidabilità\nalta, perché…"],
    [`${"x".repeat(500)}\nAFFIDABILITÀ: alta\nTesto`, null, `${"x".repeat(500)}\nAFFIDABILITÀ: alta\nTesto`],
  ];
  const wrong = cases.filter(([input, conf, verdict]) => {
    const r = splitConfidence(input);
    return r.confidence !== conf || r.verdict !== verdict;
  }).map(([input]) => JSON.stringify(input.slice(0, 30)));
  // Insieme al titolo, in entrambi gli ordini.
  for (const input of ["TITOLO: Treno\nAFFIDABILITÀ: media\n## Risposta\nTesto", "AFFIDABILITÀ: media\nTITOLO: Treno\n## Risposta\nTesto"]) {
    const t = splitTitle(input);
    const c = splitConfidence(t.verdict);
    if (t.title !== "Treno" || c.confidence !== "media" || c.verdict !== "## Risposta\nTesto") wrong.push(`titolo+affidabilità ${JSON.stringify(input.slice(0, 20))}`);
  }
  if (wrong.length) return [false, `casi sbagliati: ${wrong.slice(0, 4).join(", ")}`, 0];
  return [true, `${cases.length + 2} casi di affidabilità corretti`, 0];
};

// Confidenza: salvata e restituita in done, GET, lista e messaggio del verdetto; nel turno council sul
// messaggio del verdetto del turno (la discussione resta invariata); il prompt del giudice ha le risposte iniziali.
SCENARIOS.ay = async function ay() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const r = await debate("conv-conf", ["ok-a", "ok-b"], 1, "ok-a", 60_000);
  const bad = expectDone(r, 60);
  if (bad) return [false, bad, secs()];
  const wrong = [];
  const done = doneEvent(r.events);
  if (done?.confidence !== "alta") wrong.push(`done.confidence ${JSON.stringify(done?.confidence)}`);
  if (r.state?.confidence !== "alta") wrong.push(`GET confidence ${JSON.stringify(r.state?.confidence)}`);
  if (/AFFIDABILIT/.test(r.state?.verdict ?? "") || /AFFIDABILIT/.test(done?.verdict ?? "")) wrong.push("la riga è rimasta nel verdetto");
  const vm = (r.state?.messages ?? []).find((m) => m.phase === "verdict" && m.content);
  if (vm?.confidence !== "alta") wrong.push("confidence non nel messaggio del verdetto");
  const list = (await api("GET", "/api/debates")).body;
  if (list?.find?.((d) => d.id === r.id)?.confidence !== "alta") wrong.push("confidence non nella lista");
  const jp = (await promptsOf("conv-conf")).find((p) => p.phase === "verdict");
  if (!jp?.user.includes("RISPOSTE INIZIALI") || !jp.user.includes("del modello ok-a") || !jp.user.includes("del modello ok-b")) wrong.push("prompt del giudice senza risposte iniziali");
  if (!jp?.user.includes("AFFIDABILITÀ: alta | media | bassa") || !jp.user.includes("## Dove divergono")) wrong.push("prompt del giudice senza la nuova struttura");
  const t = await turnOf(r.id, { question: FQ("conv-conf", "E per Napoli?"), mode: "council", models: ["ok-a", "ok-b"], rounds: 0, judge: "ok-b" }, 120_000);
  if (t.state?.status !== "done") return [false, `turno council: ${t.post.status} ${t.state?.status}`, secs()];
  if (doneEvent(t.events)?.confidence !== "alta") wrong.push("done del turno senza confidence");
  if (turnMsgs(t.state, 1).find((m) => m.phase === "verdict" && m.content)?.confidence !== "alta") wrong.push("confidence non nel verdetto del turno");
  if (t.state?.confidence !== "alta" || t.state?.verdict !== r.state.verdict) wrong.push("discussione cambiata dal turno");
  if (wrong.length) return [false, wrong.slice(0, 4).join("; "), secs()];
  return [true, "confidenza in done, GET, lista, messaggio e turno council; giudice con risposte iniziali", secs()];
};

// Giudice senza riga (null, nessun errore) o con riga tradotta/in grassetto; avgMs null senza dati e
// valorizzato dopo un dibattito.
SCENARIOS.az = async function az() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const m0 = (await api("GET", "/api/models")).body;
  const never = m0?.models?.find((m) => m.id === "badkey");
  if (!never || !("avgMs" in never) || never.avgMs !== null) return [false, `avgMs di un modello senza risposte: ${JSON.stringify(never?.avgMs)}`, secs()];
  const n = await baseDebate("conv-noconf");
  const c = await baseDebate("conv-confmd");
  const wrong = [];
  const dn = doneEvent(n.events);
  if (dn?.status !== "done" || !("confidence" in dn) || dn.confidence !== null) wrong.push(`senza riga: ${JSON.stringify(dn?.confidence)}`);
  if (n.state?.confidence !== null || !n.state?.verdict) wrong.push("senza riga: GET");
  if (doneEvent(c.events)?.confidence !== "alta" || c.state?.confidence !== "alta" || /CONFIDENCE/.test(c.state?.verdict ?? "")) wrong.push("riga tradotta in grassetto");
  const m1 = (await api("GET", "/api/models")).body;
  const ok = m1?.models?.find((m) => m.id === "ok-a");
  if (typeof ok?.avgMs !== "number" || ok.avgMs < 0) wrong.push(`avgMs ok-a ${JSON.stringify(ok?.avgMs)}`);
  if (typeof m1?.judgeAvgMs !== "number") wrong.push(`judgeAvgMs ${JSON.stringify(m1?.judgeAvgMs)}`);
  if (wrong.length) return [false, wrong.slice(0, 4).join("; "), secs()];
  return [true, "riga assente → null senza errori, riga tradotta letta, avgMs null/valorizzato, judgeAvgMs", secs()];
};

// Sintesi del dibattito: il giudice la scrive prima della riga VERDETTO; si salva dopo il verdetto,
// oltre il separatore. Senza riga (o con una parte vuota) il testo resta tutto verdetto.
SCENARIOS.ba = async function ba() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const { splitDebate, DEBATE_MARKER: M } = await import("../../../src/debate/prompts.ts");
  const cases = [
    ["## Su cosa\n- x\n\nVERDETTO\n\n## Risposta\nTesto", `## Risposta\nTesto\n\n${M}\n\n## Su cosa\n- x`],
    ["## Agreement\n- x\n**VERDICT:**\n## Answer\nText", `## Answer\nText\n\n${M}\n\n## Agreement\n- x`],
    ["## Su cosa\n- x\n## VERDETTO\n## Risposta\nTesto", `## Risposta\nTesto\n\n${M}\n\n## Su cosa\n- x`],
    ["## Risposta\nTesto senza riga", "## Risposta\nTesto senza riga"],
    ["VERDETTO\n## Risposta\nTesto", "## Risposta\nTesto"],
    ["## Su cosa\n- x\nVERDETTO\n", "## Su cosa\n- x\nVERDETTO\n"],
    ["## Risposta\nIl verdetto è chiaro.\nVerdetto finale: sì", "## Risposta\nIl verdetto è chiaro.\nVerdetto finale: sì"],
  ];
  const wrong = cases.filter(([input, out]) => splitDebate(input) !== out).map(([input]) => JSON.stringify(input.slice(0, 30)));
  const r = await debate("conv-sintesi", ["ok-a", "ok-b"], 0, "ok-a", 60_000);
  const bad = expectDone(r, 60);
  if (bad) return [false, bad, secs()];
  const v = r.state?.verdict ?? "";
  if (!v.startsWith("**Risposta di prova**") || !v.includes(`${M}\n\n## Su cosa concordano`) || /^VERDETTO$/m.test(v)) wrong.push("verdetto salvato senza sintesi dopo il separatore");
  if (doneEvent(r.events)?.verdict !== v) wrong.push("done diverso dal GET");
  const n = await debate("conv-nodebate", ["ok-a", "ok-b"], 0, "ok-a", 60_000);
  if (n.state?.status !== "done" || (n.state?.verdict ?? "").includes(M)) wrong.push("giudice senza sintesi: separatore aggiunto");
  const jp = (await promptsOf("conv-sintesi")).find((p) => p.phase === "verdict");
  if (!jp?.user.includes("## Errori emersi nel dibattito") || !jp.user.includes("la sola parola VERDETTO")) wrong.push("prompt del giudice senza le sezioni sul dibattito");
  if (wrong.length) return [false, wrong.slice(0, 4).join("; "), secs()];
  return [true, `${cases.length} casi di separazione corretti; sintesi salvata dopo il verdetto`, secs()];
};

