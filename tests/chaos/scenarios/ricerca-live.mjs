// Scenari del test chaos: sezione "ricerca-live" (spostata da run.mjs, codice invariato).
import { mkdtemp, writeFile, chmod } from "node:fs/promises";
import { randomBytes } from "node:crypto";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { DOSSIER_URL } from "../mock-provider.mjs";
import { ctx, SCENARIOS, CHAOS_KEY, extraDirs, api, QUESTION, debate, okMsgs, errMsgs, doneEvent, expectDone } from "../lib.mjs";
import { startExtraEngine, authed } from "./chiavi.mjs";
import { promptsOf } from "./ricerca.mjs";
import { FQ, turnMsgs, turnOf } from "./chat.mjs";

SCENARIOS.fn1 = async function fn1() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const question = `${QUESTION("web-fn1")} Orari: https://utente.example.com/orari`;
  const r = await debate("web-fn1", ["ok-a", "ok-b"], 0, "ok-a", 60_000, { extra: { question, webSearch: true } });
  const bad = expectDone(r, 60);
  if (bad) return [false, bad, secs()];
  const wrong = [];
  let live = "";
  for (const e of r.events.filter((x) => x.type === "delta" && x.phase === "research")) {
    if (e.modelId !== "research:gptoss") wrong.push(`delta di ${e.modelId}`);
    live = e.reset ? e.text : live + e.text;
  }
  for (const part of ["Passi della ricerca", "Ricerca: «treno Roma Milano CHAOS» — 2 fonti", "Pagina aperta: [example.org/pagina-aperta]"]) {
    if (!live.includes(part)) wrong.push(`in diretta manca "${part}"`);
  }
  const dossier = okMsgs(r.state, "research:gptoss", "research")[0]?.content ?? "";
  if (/Passi della ricerca|pagina-aperta/.test(dossier)) wrong.push("i passi sono nel dossier salvato");
  if (!dossier.includes(`- [F1] [Fonte di prova](${DOSSIER_URL})`) || !dossier.includes("- [F2] [")) wrong.push("dossier non numerato");
  const check = (text, what) => {
    if (!text.includes("(https://inventata.example.net/x) (fonte non nel dossier)")) wrong.push(`${what}: URL inventato non segnalato`);
    const n = text.split("(fonte non nel dossier)").length - 1;
    if (n !== 1) wrong.push(`${what}: ${n} segnalazioni`);
    if (!text.includes(`## Fonti del dossier\n- [F1] [Fonte di prova](${DOSSIER_URL})`)) wrong.push(`${what}: sezione Fonti`);
  };
  check(r.state.verdict, "verdetto");
  if (doneEvent(r.events)?.verdict !== r.state.verdict) wrong.push("done e GET con verdetti diversi");
  if (r.state.verdict.indexOf("## Fonti del dossier") > r.state.verdict.indexOf("<!-- dibattito -->")) wrong.push("Fonti dopo la sintesi del dibattito");
  if (r.state.confidence !== "alta" || /AFFIDABILIT|TITOLO:/.test(r.state.verdict)) wrong.push("righe macchina");
  const judge = (await promptsOf("web-fn1")).find((p) => p.phase === "verdict");
  if (!judge?.user.includes("[F1]") || !judge.user.includes("l'elenco con i link si aggiunge da sé")) wrong.push("giudice senza fonti numerate");
  // Risposta rapida con una ricerca nuova: numeri che continuano, stesso controllo.
  const t = await turnOf(r.id, { question: FQ("web-fn1", "E domani?"), responder: "ok-b", webSearch: true }, 60_000);
  const answer = turnMsgs(t.state, 1).find((m) => m.phase === "answer" && m.content)?.content ?? "";
  check(answer, "risposta rapida");
  const second = turnMsgs(t.state, 1).find((m) => m.phase === "research" && m.content)?.content ?? "";
  if (!second.includes("- [F3] [")) wrong.push("la seconda ricerca non continua la numerazione");
  if (wrong.length) return [false, wrong.slice(0, 4).join("; "), secs()];
  return [true, "passi in diretta, dossier numerato senza passi, solo l'URL inventato segnalato (verdetto e risposta rapida)", secs()];
};

// fn2: Claude CLI finta con la ricerca in stream-json: passi dagli eventi tool_use/tool_result, 23 s di silenzio
// (oltre l'attesa dello streaming) senza scadere; una ricerca che fallisce dopo i passi chiude la stessa voce.
SCENARIOS.fn2 = async function fn2() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const tok = randomBytes(32).toString("hex");
  const bin = await mkdtemp(join(tmpdir(), "council-chaos-fn-"));
  extraDirs.push(bin);
  const fake = `#!${process.execPath}
let input = "";
process.stdin.on("data", (d) => (input += d));
process.stdin.on("end", () => {
  const out = (j) => process.stdout.write(JSON.stringify(j) + "\\n");
  if (!process.argv.includes("WebSearch,WebFetch")) return out({ type: "result", result: "Risposta di Claude finto", is_error: false });
  if (!process.argv.includes("stream-json")) return out({ result: "senza stream-json", is_error: true });
  out({ type: "system", subtype: "init" });
  out({ type: "assistant", message: { content: [{ type: "tool_use", id: "t1", name: "WebSearch", input: { query: "orari treni FN2" } }] } });
  out({ type: "user", message: { content: [{ type: "tool_result", tool_use_id: "t1", content: 'Web search results\\n\\nLinks: [{"title":"Orari","url":"https://example.org/orari"}]\\n\\nTesto' }] } });
  out({ type: "assistant", message: { content: [{ type: "tool_use", id: "t2", name: "WebFetch", input: { url: "https://example.org/orari", prompt: "x" } }] } });
  if (input.includes("fn2-ko")) return setTimeout(() => { out({ type: "result", is_error: true, result: "ricerca finta fallita" }); }, 300);
  setTimeout(() => {
    out({ type: "stream_event", event: { type: "message_start" } });
    out({ type: "stream_event", event: { type: "content_block_delta", delta: { type: "text_delta", text: "## Fonti" } } });
    out({ type: "result", is_error: false, result: "## Fonti\\n- Orari: https://example.org/orari" });
  }, input.includes("fn2-ok") ? 23000 : 0);
});
`;
  await writeFile(join(bin, "claude"), fake);
  await chmod(join(bin, "claude"), 0o755);
  const cfg = {
    providers: { chaos: { name: "Chaos", baseUrl: `http://127.0.0.1:${ctx.mockPort}/v1`, keyEnv: "CHAOS_KEY" } },
    judge: { id: "j", label: "Giudice", kind: "openai", provider: "chaos", model: "ok-a" },
    models: [
      { id: "ok-a", label: "A", kind: "openai", provider: "chaos", model: "ok-a", family: "ok-a", default: false },
      { id: "fakeclaude", label: "Finta Claude", kind: "claude-cli", model: "sonnet", default: false },
    ],
  };
  const e = await startExtraEngine(cfg, JSON.stringify({ token: tok, keys: { CHAOS_KEY } }), { env: { PATH: `${bin}:${process.env.PATH}` } });
  const wrong = [];
  const one = async (tag) => {
    const opt = { port: e.port, headers: authed(tok) };
    const c = await api("POST", "/api/debates", { ...opt, body: { question: QUESTION(tag), models: ["ok-a", "fakeclaude"], rounds: 0, judge: "ok-a", claudeModel: "haiku", webSearch: true } });
    if (c.status !== 201) throw new Error(`POST /api/debates → ${c.status}`);
    const sse = await api("GET", `/api/debates/${c.body.id}/events`, opt);
    const events = sse.text.split("\n").filter((l) => l.startsWith("data: ")).map((l) => JSON.parse(l.slice(6)));
    let live = "";
    for (const x of events.filter((y) => y.type === "delta" && y.phase === "research")) live = x.reset ? x.text : live + x.text;
    return { events, live, state: (await api("GET", `/api/debates/${c.body.id}`, opt)).body };
  };
  const [ok, ko] = await Promise.all([one("fn2-ok"), one("fn2-ko")]);
  e.proc.kill("SIGTERM");
  for (const part of ["Ricerca: «orari treni FN2» — 1 fonte: [example.org](https://example.org/orari)", "Pagina aperta: [example.org/orari]"]) {
    if (!ok.live.includes(part)) wrong.push(`in diretta manca "${part}"`);
  }
  const dossier = okMsgs(ok.state, "research:fakeclaude", "research")[0]?.content;
  if (dossier !== "## Fonti\n- [F1] [Orari](https://example.org/orari)") wrong.push(`dossier: ${JSON.stringify(dossier)?.slice(0, 120)}; errore: ${errMsgs(ok.state, "research")[0]?.error ?? "-"}`);
  if (ok.state.status !== "done" || ko.state.status !== "done") wrong.push(`stati ${ok.state.status}/${ko.state.status}`);
  const err = ko.events.find((x) => x.type === "error" && x.phase === "research");
  if (err?.modelId !== "research:fakeclaude" || !ko.live.includes("orari treni FN2")) wrong.push(`ricerca fallita: errore su ${err?.modelId}`);
  if (okMsgs(ko.state, "research:fakeclaude", "research").length) wrong.push("dossier salvato per la ricerca fallita");
  if (wrong.length) return [false, wrong.slice(0, 4).join("; "), secs()];
  return [true, "passi dagli eventi della CLI, 23 s di silenzio senza scadere, fallimento sulla stessa voce", secs()];
};

// fn3: Groq rifiuta la ricerca in streaming (400): si chiede la risposta intera, il dossier arriva lo stesso.
// fn4: la ricerca cade dopo il primo passo: risponde la riserva e i passi del tentativo caduto spariscono.
SCENARIOS.fn3 = async function fn3() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const [a, b] = await Promise.all(["web-fn3", "web-fn4"].map((tag) => debate(tag, ["ok-a", "ok-b"], 0, "ok-a", 60_000, { extra: { webSearch: true } })));
  const wrong = [];
  for (const [tag, r] of [["fn3", a], ["fn4", b]]) {
    const bad = expectDone(r, 60);
    if (bad) { wrong.push(`${tag}: ${bad}`); continue; }
    const row = okMsgs(r.state, "research:gptoss", "research")[0];
    if (!row?.content.includes(`](${DOSSIER_URL})`)) wrong.push(`${tag}: dossier assente`);
  }
  let live = "";
  for (const e of b.events.filter((x) => x.type === "delta" && x.phase === "research")) live = e.reset ? e.text : live + e.text;
  const all = JSON.stringify(b.events.filter((x) => x.type === "delta" && x.phase === "research"));
  if (!all.includes("tentativo caduto FN4")) wrong.push("fn4: passo del primo tentativo mai mostrato");
  if (live.includes("tentativo caduto FN4") || !live.includes("treno Roma Milano CHAOS")) wrong.push("fn4: passi del tentativo caduto rimasti");
  if (!/gpt-oss-20b$/.test(b.events.find((x) => x.type === "message" && x.phase === "research")?.model ?? "")) wrong.push("fn4: non ha risposto la riserva");
  if (wrong.length) return [false, wrong.slice(0, 4).join("; "), secs()];
  return [true, "400 sullo streaming → risposta intera; caduta a metà → riserva con passi puliti", secs()];
};

