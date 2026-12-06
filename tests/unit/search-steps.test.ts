// Passi della ricerca: da `executed_tools` di Groq al testo mostrato in diretta.
import { test, after } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const dir = mkdtempSync(join(tmpdir(), "council-unit-steps-"));
process.env.COUNCIL_DATA = dir;
const { stepFromTool } = await import("../../src/adapters/openai-compat.ts");
const { progressText } = await import("../../src/debate/research.ts");
after(() => rmSync(dir, { recursive: true, force: true }));

test("stepFromTool: ricerca, pagina aperta, elemento senza informazioni", () => {
  const s = stepFromTool({ type: "browser_search", arguments: '{"query":"treni"}', search_results: { results: [{ title: "x", url: "https://a.it/1" }] } }, "0");
  assert.deepEqual(s, { id: "0", kind: "search", query: "treni", results: [{ title: "x", url: "https://a.it/1" }] });
  assert.deepEqual(stepFromTool({ type: "browser.open", arguments: '{"id":2}', browser_results: [{ title: "y", url: "https://b.it" }] }, "1"), { id: "1", kind: "fetch", url: "https://b.it" });
  assert.equal(stepFromTool({ type: "browser.find", arguments: "non json" }, "2"), null);
});

test("progressText: passi, link col sito, query ripulita, bozza sotto", () => {
  const t = progressText([
    { id: "a", kind: "search", query: "treni\n[oggi](x)", results: [{ url: "https://www.a.it/1" }] },
    { id: "b", kind: "fetch", url: "https://b.it/pagina", failed: true },
  ], "## Punti chiave");
  assert.equal(t, "**Passi della ricerca**\n\n- Ricerca: «treni oggi (x)» — 1 fonte: [a.it](https://www.a.it/1)\n- Pagina aperta: [b.it/pagina](https://b.it/pagina) — non riuscita\n\n---\n\n## Punti chiave");
  assert.equal(progressText([], ""), "");
});
