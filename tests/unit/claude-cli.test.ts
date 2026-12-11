// Claude CLI: con il segnale già annullato `claude` non parte; il figlio non eredita chiavi e token.
// Usa una finta `claude` nel PATH, mai quella vera.
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, rmSync, writeFileSync, chmodSync, existsSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const dir = mkdtempSync(join(tmpdir(), "council-unit-claude-"));
const marker = join(dir, "avviata");
const envOut = join(dir, "env.json");
// La finta CLI segna di essere partita e salva i nomi delle variabili che ha ricevuto.
writeFileSync(join(dir, "claude"), `#!${process.execPath}
require("node:fs").writeFileSync(${JSON.stringify(marker)}, "1");
require("node:fs").writeFileSync(${JSON.stringify(envOut)}, JSON.stringify(Object.keys(process.env)));
// Modi scelti dal testo del prompt: risposta troncata (streaming o json) ed errore che chiede crediti separati.
let input = "";
process.stdin.setEncoding("utf8");
process.stdin.on("data", (d) => (input += d));
process.stdin.on("end", () => {
  const out = (j) => process.stdout.write(JSON.stringify(j) + "\\n");
  const streaming = process.argv.includes("stream-json");
  if (input.includes("CREDITS")) {
    out({ type: "result", is_error: true, result: "Claude Code programmatic usage (claude -p) now requires Agent SDK credits. Purchase credits or upgrade your plan at claude.ai/settings/billing." });
    process.exit(1);
  }
  if (process.argv.includes("--input-format")) {
    // Prompt come stream-json sullo stdin (immagini vere): risponde con quel che ha ricevuto.
    const c = JSON.parse(input.trim()).message.content;
    const imgs = c.filter((b) => b.type === "image");
    const txt = c.filter((b) => b.type === "text").map((b) => b.text).join("");
    if (txt.includes("REJECTIMG")) { out({ type: "result", is_error: true, result: "Could not process image" }); process.exit(1); }
    out({ type: "system", subtype: "init" });
    out({ type: "result", is_error: false, result: "IMGS=" + imgs.length + ";MT=" + imgs.map((b) => b.source.media_type).join(",") + ";DATA=" + imgs.map((b) => b.source.data).join(",")
      + ";OUT=" + process.argv[process.argv.indexOf("--output-format") + 1] + ";VERBOSE=" + process.argv.includes("--verbose") + ";TXT=" + txt });
    return;
  }
  if (input.includes("MAXTOK") && streaming) {
    out({ type: "stream_event", event: { type: "message_start" } });
    out({ type: "stream_event", event: { type: "content_block_delta", delta: { type: "text_delta", text: "Risposta lunga" } } });
    out({ type: "stream_event", event: { type: "message_delta", delta: { stop_reason: "max_tokens" } } });
    out({ type: "result", result: "Risposta lunga", is_error: false });
    return;
  }
  if (input.includes("MAXTOK")) return out({ result: "Risposta lunga", stop_reason: "max_tokens" });
  if (input.includes("QUOTE") && streaming) {
    // Risposta completa che finisce citando l'avviso: non è troncata.
    const t = "Una risposta finiva con […risposta troncata dal limite di lunghezza]";
    out({ type: "stream_event", event: { type: "content_block_delta", delta: { type: "text_delta", text: t } } });
    out({ type: "stream_event", event: { type: "message_delta", delta: { stop_reason: "end_turn" } } });
    out({ type: "result", result: t, is_error: false, stop_reason: "end_turn" });
    return;
  }
  out({ result: "ok" });
});
`);
chmodSync(join(dir, "claude"), 0o755);
process.env.COUNCIL_DATA = dir;
process.env.PATH = `${dir}:${process.env.PATH}`;
const { chatClaude, claudeImages, claudeStdinMessage } = await import("../../src/adapters/claude-cli.ts");
const { config } = await import("../../src/config.ts");
test.after(() => rmSync(dir, { recursive: true, force: true }));

test("segnale già annullato: claude non viene avviato", async () => {
  const ac = new AbortController();
  ac.abort();
  await assert.rejects(chatClaude("sonnet", { system: "s", user: "u", signal: ac.signal }), (e: Error) => e.name === "AbortError");
  // Margine per un eventuale processo partito comunque.
  await new Promise((ok) => setTimeout(ok, 300));
  assert.equal(existsSync(marker), false, "la finta claude è partita");
});

test("ambiente del figlio: niente *_KEY, *_TOKEN, keyEnv dei provider né COUNCIL_*; PATH e HOME restano", async () => {
  const provKey = Object.values(config.providers)[0]?.keyEnv;
  const extra: Record<string, string> = {
    SOME_SERVICE_KEY: "x", GH_TOKEN: "x", OTHER_API_KEY: "x", COUNCIL_FOO: "x", CLAUDE_CODE_OAUTH_TOKEN: "x", ANTHROPIC_AUTH_TOKEN: "x", AWS_SECRET_ACCESS_KEY: "x",
    ...(provKey ? { [provKey]: "x" } : {}),
  };
  Object.assign(process.env, extra);
  try {
    const r = await chatClaude("sonnet", { system: "s", user: "u" });
    assert.equal(r.text, "ok");
    const names: string[] = JSON.parse(readFileSync(envOut, "utf8"));
    const leaked = names.filter((k) => /_KEY$|_TOKEN$|^COUNCIL_/.test(k) && !k.startsWith("CLAUDE_CODE_") && !k.startsWith("AWS_") && k !== "ANTHROPIC_AUTH_TOKEN");
    assert.deepEqual(leaked, []);
    if (provKey) assert.ok(!names.includes(provKey));
    assert.ok(names.includes("PATH") && names.includes("HOME"));
    assert.ok(names.includes("CLAUDE_CODE_OAUTH_TOKEN"), "le variabili di Claude stesso restano");
    assert.ok(names.includes("ANTHROPIC_AUTH_TOKEN") && names.includes("AWS_SECRET_ACCESS_KEY"), "gateway e Bedrock restano");
  } finally {
    for (const k of Object.keys(extra)) delete process.env[k];
  }
});

test("troncatura dalla CLI: stop_reason max_tokens (streaming e json) → truncated e avviso in fondo", async () => {
  const mark = "[…risposta troncata dal limite di lunghezza]";
  const streamed = await chatClaude("sonnet", { system: "s", user: "MAXTOK", onText: () => {} });
  assert.equal(streamed.truncated, true);
  assert.ok(streamed.text.endsWith(mark));
  const whole = await chatClaude("sonnet", { system: "s", user: "MAXTOK" });
  assert.equal(whole.truncated, true);
  assert.ok(whole.text.endsWith(mark));
  // Chi cita l'avviso senza essere troncato non lo è.
  const quoted = await chatClaude("sonnet", { system: "s", user: "QUOTE", onText: () => {} });
  assert.equal(!!quoted.truncated, false);
  const plain = await chatClaude("sonnet", { system: "s", user: "u" });
  assert.equal(!!plain.truncated, false);
});

test("Claude che chiede crediti separati per claude -p: codice claude_credits", async () => {
  await assert.rejects(chatClaude("sonnet", { system: "s", user: "CREDITS" }), (e: Error & { code?: string }) => e.code === "claude_credits");
});

test("immagini: prompt come stream-json sullo stdin, un blocco image JPEG per immagine, testo con l'avviso", async () => {
  const r = await chatClaude("sonnet", { system: "s", user: "Domanda", images: ["QUJD", "REVG"] });
  assert.match(r.text, /^IMGS=2;MT=image\/jpeg,image\/jpeg;DATA=QUJD,REVG;OUT=stream-json;VERBOSE=true;TXT=Domanda/);
  assert.ok(r.text.includes("Le immagini allegate sono unite a questo messaggio."));
  // Anche in streaming (con i pezzi del messaggio) il flusso si legge allo stesso modo.
  const s = await chatClaude("sonnet", { system: "s", user: "Domanda", images: ["QUJD"], onText: () => {} });
  assert.match(s.text, /^IMGS=1;/);
});

test("immagini: oltre 5 ne arrivano 5 e il testo lo dice; vuote ignorate; senza immagini il prompt resta testo semplice", async () => {
  const many = Array.from({ length: 7 }, (_, i) => "QUJD" + i);
  const r = await chatClaude("sonnet", { system: "s", user: "D", images: many });
  assert.match(r.text, /^IMGS=5;/);
  assert.ok(r.text.includes("ne ricevi solo 5 su 7"));
  assert.deepEqual(claudeImages(["", "QUJD"]), ["QUJD"]);
  assert.deepEqual(claudeImages(undefined), []);
  // Nessuna immagine valida: formato json e stdin di testo come prima (la finta risponde "ok" solo al prompt di testo).
  assert.equal((await chatClaude("sonnet", { system: "s", user: "u", images: [""] })).text, "ok");
  assert.equal((await chatClaude("sonnet", { system: "s", user: "u", images: [] })).text, "ok");
});

test("immagini rifiutate dalla CLI: si riprova una volta col solo testo; altri errori restano errori", async () => {
  assert.equal((await chatClaude("sonnet", { system: "s", user: "REJECTIMG", images: ["QUJD"] })).text, "ok");
  // Errore senza relazione con le immagini (crediti): nessun secondo tentativo.
  await assert.rejects(chatClaude("sonnet", { system: "s", user: "CREDITS", images: ["QUJD"] }), (e: Error & { code?: string }) => e.code === "claude_credits");
});

test("claudeStdinMessage: una sola riga JSON terminata da a capo, immagini prima del testo", () => {
  const m = claudeStdinMessage("T", ["QUJD"], 1);
  assert.ok(m.endsWith("\n") && m.indexOf("\n") === m.length - 1);
  const j = JSON.parse(m);
  assert.equal(j.type, "user");
  assert.deepEqual(j.message.content.map((b: { type: string }) => b.type), ["image", "text"]);
  assert.deepEqual(j.message.content[0].source, { type: "base64", media_type: "image/jpeg", data: "QUJD" });
});
