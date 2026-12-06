// Scenari del test chaos: sezione "chiavi" (spostata da run.mjs, codice invariato).
import { request } from "node:http";
import { mkdtemp, writeFile, chmod } from "node:fs/promises";
import { randomBytes } from "node:crypto";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { ctx, SCENARIOS, TOKEN, CHAOS_KEY, extraProcs, extraDirs, startProcess, api, QUESTION, okMsgs, errMsgs } from "../lib.mjs";

// ---------- chiavi dall'app (hello sullo stdin) ----------

/** Ambiente pulito per un motore in più: nessuna chiave delle prove ereditata dal runner. */
export function cleanEnv(extra) {
  const env = { ...process.env, PORT: "0", COUNCIL_PARENT: "app", ...extra };
  for (const k of Object.keys(env)) if (/_(API_)?KEY$|_TOKEN$/.test(k) || k === "NODE_OPTIONS") delete env[k];
  return env;
}

/** Avvia un motore separato (dati e config propri) con la riga di hello data. */
export async function startExtraEngine(cfg, hello, { dotenv, env: extra } = {}) {
  const dir = await mkdtemp(join(tmpdir(), "council-chaos-keys-"));
  extraDirs.push(dir);
  const cfgPath = join(dir, "models.json");
  await writeFile(cfgPath, JSON.stringify(cfg));
  if (dotenv) await writeFile(join(dir, ".env"), dotenv);
  const e = await startProcess(process.execPath, ["--disable-warning=ExperimentalWarning", "src/server.ts"],
    cleanEnv({ COUNCIL_DATA: dir, COUNCIL_MODELS: cfgPath, ...extra }), "COUNCIL_PORT", hello);
  extraProcs.push(e.proc);
  e.proc.removeAllListeners("exit");
  e.proc.on("exit", (code) => { e.proc.exited = code ?? "signal"; });
  return { ...e, dir };
}

export const authed = (tok) => ({ Authorization: `Bearer ${tok}` });

// Chiavi passate dall'app sullo stdin: arrivano al provider (con precedenza su .env), la Claude
// CLI non le eredita, e se il provider le ripete nell'errore non compaiono in log né cronologia.
SCENARIOS.w = async function w() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const tok = randomBytes(32).toString("hex");
  const APP_KEY = "app-keychain-key-" + randomBytes(12).toString("hex");
  const DOTENV_KEY = "dotenv-key-should-lose-0123456789";
  // Finta Claude CLI: risponde con i nomi delle variabili sensibili che ha ereditato.
  const bin = await mkdtemp(join(tmpdir(), "council-chaos-bin-"));
  extraDirs.push(bin);
  await writeFile(join(bin, "claude"), `#!${process.execPath}\nprocess.stdin.resume();process.stdin.on("end",()=>{const n=Object.keys(process.env).filter(k=>/_KEY$|_TOKEN$|^COUNCIL_/.test(k));process.stdout.write(JSON.stringify({result:"ENV["+n.join(",")+"]"}))});\n`);
  await chmod(join(bin, "claude"), 0o755);
  const cfg = {
    providers: { app: { name: "Dall'app", baseUrl: `http://127.0.0.1:${ctx.mockPort}/v1`, keyEnv: "APP_PROV_API_KEY" } },
    judge: { id: "j", label: "Giudice", kind: "openai", provider: "app", model: "whoami" },
    models: [
      { id: "whoami", label: "Whoami", kind: "openai", provider: "app", model: "whoami", family: "whoami", default: false },
      { id: "leaky", label: "Leaky", kind: "openai", provider: "app", model: "leaky", family: "leaky", default: false },
      { id: "fakeclaude", label: "Finta Claude", kind: "claude-cli", model: "sonnet", default: false },
    ],
  };
  const e = await startExtraEngine(cfg, JSON.stringify({ token: tok, keys: { APP_PROV_API_KEY: APP_KEY } }),
    { dotenv: `APP_PROV_API_KEY=${DOTENV_KEY}\n`, env: { PATH: `${bin}:${process.env.PATH}` } });
  const c = await api("POST", "/api/debates", { port: e.port, headers: authed(tok),
    body: { question: QUESTION("w"), models: ["whoami", "leaky", "fakeclaude"], rounds: 0, judge: "whoami", claudeModel: "sonnet" } });
  if (c.status !== 201) return [false, `POST /api/debates → ${c.status}`, secs()];
  let state;
  for (let i = 0; i < 100; i++) {
    state = (await api("GET", `/api/debates/${c.body.id}`, { port: e.port, headers: authed(tok) })).body;
    if (state?.status && state.status !== "running") break;
    await new Promise((res) => setTimeout(res, 300));
  }
  if (state?.status !== "done") return [false, `stato "${state?.status}"`, secs()];
  const got = (await api("GET", "/stats", { port: ctx.mockPort })).body?.auths?.whoami;
  if (got !== `Bearer ${APP_KEY}`) return [false, `il provider ha ricevuto ${got?.includes(DOTENV_KEY) ? "la chiave di .env" : "un'altra intestazione"}`, secs()];
  const claudeOut = okMsgs(state, "fakeclaude")[0]?.content ?? "";
  if (!claudeOut.startsWith("ENV[")) return [false, `finta Claude senza risposta: ${claudeOut.slice(0, 60)}`, secs()];
  if (/APP_PROV_API_KEY|COUNCIL_/.test(claudeOut)) return [false, `la Claude CLI eredita: ${claudeOut.slice(0, 80)}`, secs()];
  const err = errMsgs(state, "leaky")[0]?.error ?? "";
  if (!err.includes("[chiave nascosta]")) return [false, `errore di leaky senza maschera`, secs()];
  const where = { cronologia: JSON.stringify(state), log: e.proc.log.join("\n") };
  const leaks = Object.entries(where).flatMap(([k, t]) =>
    [[APP_KEY, "chiave dall'app"], [DOTENV_KEY, "chiave di .env"], [tok, "token"]].filter(([v]) => t.includes(v)).map(([, n]) => `${n} in ${k}`));
  if (leaks.length) return [false, `segreti visibili: ${leaks.join(", ")}`, secs()];
  return [true, `Bearer dall'app (non .env), Claude CLI senza chiavi, errore mascherato`, secs()];
};

// Hello ostili: il motore parte comunque e nessun campo non valido diventa una variabile.
SCENARIOS.x = async function x() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const names = ["HOSTILE_API_KEY", "HOSTILE2_API_KEY", "HOSTILE3_API_KEY", "HOSTILE4_API_KEY", "HOSTILE5_API_KEY",
    "HOSTILE6_API_KEY", "HOSTILE7_TOKEN", "NODE_OPTIONS", "COUNCIL_TEST_TOKEN", "VALID_API_KEY"];
  const providers = Object.fromEntries(names.map((n) => [n.toLowerCase().replace(/_/g, "-"), { baseUrl: `http://127.0.0.1:${ctx.mockPort}/v1`, keyEnv: n }]));
  const first = Object.keys(providers)[0];
  const cfg = {
    providers,
    judge: { id: "j", label: "Giudice", kind: "openai", provider: first, model: "ok-a" },
    models: [{ id: "m", label: "M", kind: "openai", provider: first, model: "ok-a", family: "m", default: false }],
  };
  const secretValues = ["valid-looking-key-123", "lowercase-key-1234", "trailing-space-name-123", "no-suffix-12345",
    "--require=/nonexistent/x.js", "test-token-that-should-not-apply-0123456789", "break-123456", "y".repeat(5000)];
  const mixed = {
    "__proto__": { HOSTILE_API_KEY: secretValues[0] },
    "hostile_api_key": secretValues[1],
    "HOSTILE_API_KEY ": secretValues[2],
    "HOSTILE_API": secretValues[3],
    "NODE_OPTIONS": secretValues[4],
    "COUNCIL_TEST_TOKEN": secretValues[5],
    "HOSTILE2_API_KEY": `line\n${secretValues[6]}`,
    "HOSTILE3_API_KEY": secretValues[7],
    "HOSTILE4_API_KEY": 12345678901,
    "HOSTILE5_API_KEY": "",
    "HOSTILE6_API_KEY": "short",
    "HOSTILE7_TOKEN": { nested: "object-value-12345" },
    "VALID_API_KEY": "valid-key-0123456789",
  };
  const hellos = [["stringa", "HOSTILE_API_KEY=abc12345678"], ["array", ["HOSTILE_API_KEY", "abc12345678"]], ["null", null], ["numero", 42], ["misto", mixed]];
  const tok = randomBytes(32).toString("hex");
  // JSON.stringify ignora "__proto__" scritto in un letterale (è il prototipo): lo si inserisce a mano.
  const helloText = (keys) => JSON.stringify({ token: tok, keys }).replace('"keys":{', `"keys":{"__proto__":${JSON.stringify(mixed.__proto__)},`);
  const wrong = [];
  await Promise.all(hellos.map(async ([label, keys]) => {
    let e;
    try {
      e = await startExtraEngine(cfg, label === "misto" ? helloText(keys) : JSON.stringify({ token: tok, keys }));
    } catch (err) { wrong.push(`${label}: motore non partito (${err.message})`); return; }
    const r = await api("GET", "/api/providers", { port: e.port, headers: authed(tok) });
    if (r.status !== 200) { wrong.push(`${label}: /api/providers ${r.status}`); return; }
    const set = r.body.filter((p) => p.hasKey).map((p) => providers[p.id]?.keyEnv ?? p.id);
    const expected = label === "misto" ? ["VALID_API_KEY"] : [];
    if (set.join() !== expected.join()) wrong.push(`${label}: chiavi impostate [${set.join(",")}]`);
    const log = e.proc.log.join("\n");
    const shown = secretValues.filter((v) => log.includes(v.slice(0, 40)));
    if (shown.length) wrong.push(`${label}: ${shown.length} valori nel log`);
    if (e.proc.exited !== undefined) wrong.push(`${label}: motore terminato`);
  }));
  if (wrong.length) return [false, wrong.join("; "), secs()];
  return [true, `${hellos.length} hello ostili: motore vivo, solo VALID_API_KEY impostata, nessun valore nel log`, secs()];
};

// Motore ucciso (SIGKILL, come un crash) con un dibattito "running": riavviato sulla stessa cartella
// dati, il dibattito risulta "interrupted" sia nel dettaglio sia nella lista, e non è più live.
SCENARIOS.y = async function y() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const dir = await mkdtemp(join(tmpdir(), "council-chaos-restart-"));
  extraDirs.push(dir);
  const cfgPath = join(dir, "models.json");
  await writeFile(cfgPath, JSON.stringify({
    providers: { chaos: { name: "Chaos", baseUrl: `http://127.0.0.1:${ctx.mockPort}/v1`, keyEnv: "CHAOS_KEY" } },
    judge: { id: "j", label: "Giudice", kind: "openai", provider: "chaos", model: "ok-a" },
    models: [
      { id: "lento", label: "Lento", kind: "openai", provider: "chaos", model: "slow", family: "lento", default: false },
      { id: "bloccato", label: "Bloccato", kind: "openai", provider: "chaos", model: "hang", family: "bloccato", default: false },
    ],
  }));
  const boot = async () => {
    const tok = randomBytes(32).toString("hex");
    const e = await startProcess(process.execPath, ["--disable-warning=ExperimentalWarning", "src/server.ts"],
      cleanEnv({ COUNCIL_DATA: dir, COUNCIL_MODELS: cfgPath }), "COUNCIL_PORT", JSON.stringify({ token: tok, keys: { CHAOS_KEY } }));
    extraProcs.push(e.proc);
    e.proc.removeAllListeners("exit");
    e.proc.on("exit", (code) => { e.proc.exited = code ?? "signal"; });
    return { ...e, h: authed(tok) };
  };
  const e1 = await boot();
  const c = await api("POST", "/api/debates", { port: e1.port, headers: e1.h,
    body: { question: QUESTION("y"), models: ["lento", "bloccato"], rounds: 1, judge: "lento", claudeModel: "sonnet" } });
  if (c.status !== 201) return [false, `POST /api/debates → ${c.status}`, secs()];
  const id = c.body.id;
  // Attende che il dibattito sia davvero in corso (salvato come running) prima del crash.
  await new Promise((res) => setTimeout(res, 1500));
  const before = await api("GET", `/api/debates/${id}`, { port: e1.port, headers: e1.h });
  if (before.body?.status !== "running") return [false, `prima del crash stato "${before.body?.status}"`, secs()];
  const gone = new Promise((res) => e1.proc.once("exit", res));
  e1.proc.kill("SIGKILL");
  await gone;
  const e2 = await boot();
  const d = await api("GET", `/api/debates/${id}`, { port: e2.port, headers: e2.h });
  if (d.status !== 200) return [false, `GET dopo il riavvio → ${d.status}`, secs()];
  if (d.body.status !== "interrupted") return [false, `stato dopo il riavvio "${d.body.status}"`, secs()];
  if (d.body.live) return [false, "dibattito interrotto ancora segnato live", secs()];
  const l = await api("GET", "/api/debates", { port: e2.port, headers: e2.h });
  const row = Array.isArray(l.body) ? l.body.find((x) => x.id === id) : null;
  if (!row) return [false, `dibattito assente dalla lista (${l.status})`, secs()];
  if (row.status !== "interrupted") return [false, `nella lista stato "${row.status}"`, secs()];
  const ev = await api("GET", `/api/debates/${id}/events`, { port: e2.port, headers: e2.h });
  if (ev.status !== 404) return [false, `flusso eventi di un dibattito interrotto → ${ev.status}`, secs()];
  e2.proc.kill("SIGTERM");
  return [true, `dopo SIGKILL e riavvio: interrupted in dettaglio e lista, non live, eventi 404`, secs()];
};

// Giudice lento (mock "slow", 20 s): il flusso SSE non deve restare muto più di HEARTBEAT_MAX_S
// mentre il giudice lavora. Si contano anche i commenti SSE (righe ":"), che fanno da heartbeat.
// I tempi del motore non sono configurabili: lo scenario dura ~25 s.
const HEARTBEAT_MAX_S = 16;
SCENARIOS.z = async function z() {
  const started = Date.now();
  const secs = () => (Date.now() - started) / 1000;
  const c = await api("POST", "/api/debates", { body: { question: QUESTION("z"), models: ["ok-a", "ok-b"], rounds: 0, judge: "slow", claudeModel: "sonnet" } });
  if (c.status !== 201) return [false, `POST /api/debates → ${c.status}`, secs()];
  const id = c.body.id;
  const res = await new Promise((resolve) => {
    let last = Date.now(), maxGap = 0, comments = 0, judgeAt = null, done = false, buf = "";
    const finish = (timedOut) => {
      clearTimeout(timer);
      req.destroy();
      resolve({ maxGap, comments, judgeAt, done, timedOut });
    };
    const timer = setTimeout(() => finish(true), 60_000);
    const req = request({ host: "127.0.0.1", port: ctx.enginePort, path: `/api/debates/${id}/events`, headers: { Host: `127.0.0.1:${ctx.enginePort}`, Authorization: `Bearer ${TOKEN}` } }, (r) => {
      if (r.statusCode !== 200) { r.resume(); return finish(false); }
      r.setEncoding("utf8");
      r.on("data", (chunk) => {
        const now = Date.now();
        // Il silenzio conta solo durante il giudice: prima i modelli ok rispondono subito.
        if (judgeAt !== null) maxGap = Math.max(maxGap, (now - last) / 1000);
        last = now;
        buf += chunk;
        let i;
        while ((i = buf.indexOf("\n\n")) >= 0) {
          const block = buf.slice(0, i);
          buf = buf.slice(i + 2);
          for (const line of block.split("\n")) {
            if (line.startsWith(":")) comments++;
            if (!line.startsWith("data: ")) continue;
            try {
              const e = JSON.parse(line.slice(6));
              if (e.type === "phase" && e.phase === "verdict" && judgeAt === null) judgeAt = now;
              if (e.type === "done") { done = true; return finish(false); }
            } catch { /* riga non JSON */ }
          }
        }
      });
      r.on("end", () => finish(false));
    });
    req.on("error", () => finish(false));
    req.end();
  });
  if (res.timedOut || !res.done) return [false, `nessun evento done (${res.timedOut ? "scaduto" : "flusso chiuso"})`, secs()];
  if (res.judgeAt === null) return [false, "nessun evento phase del giudice nel flusso", secs()];
  if (res.maxGap > HEARTBEAT_MAX_S)
    return [false, `DIFETTO: flusso muto ${res.maxGap.toFixed(1)} s durante il giudice (${res.comments} heartbeat; il motore non manda commenti SSE)`, secs()];
  return [true, `silenzio massimo ${res.maxGap.toFixed(1)} s, ${res.comments} heartbeat`, secs()];
};

