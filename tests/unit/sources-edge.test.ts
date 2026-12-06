// Controllo fonti: sezione "Fonti" del giudice, indirizzi troppo lunghi, domini senza schema, schemi non http.
import { test } from "node:test";
import assert from "node:assert/strict";
import { checkSources, findUrls, numberDossier, parseSources, MAX_URL, NOT_IN_DOSSIER } from "../../src/debate/sources.ts";

const DOSSIER = numberDossier("## Fonti\n- Uno: https://example.org/uno\n- Due: https://example.org/due");
const heads = (t: string) => t.match(/^#{1,6} .*Fonti.*$/gim) ?? [];

test("sezione Fonti del giudice in fondo: una sola sezione, i link mancanti si aggiungono", () => {
  const out = checkSources("Sì [F1].\n\n## Fonti\n- [F1] Uno: https://example.org/uno", [DOSSIER], []);
  assert.equal(heads(out).length, 1);
  assert.equal(out.split("https://example.org/uno").length - 1, 1);
  const out2 = checkSources("Sì [F1] e [F2].\n\n## Fonti\n- Uno: https://example.org/uno", [DOSSIER], []);
  assert.equal(heads(out2).length, 1);
  assert.match(out2, /\[F2\] \[Due\]\(https:\/\/example\.org\/due\)\s*$/);
  // Ripassare il testo già controllato non duplica né sezioni né righe.
  assert.equal(checkSources(out2, [DOSSIER], []), out2);
});

test("sezione Fonti del giudice nel mezzo o nel codice: resta la sezione del motore", () => {
  const mid = checkSources("## Fonti\n- https://example.org/uno\n## Altro\ntesto [F2]", [DOSSIER], []);
  assert.equal(heads(mid).length, 2);
  const code = checkSources("Sì [F1].\n\n```\n## Fonti\n```", [DOSSIER], []);
  assert.match(code, /## Fonti del dossier/);
});

test("sezione Fonti del giudice e sintesi del dibattito: l'elenco resta prima della sintesi", () => {
  const out = checkSources("Sì [F2].\n\n## Fonti\n- Uno: https://example.org/uno\n\n<!-- dibattito -->\n\n## Errori\n- niente", [DOSSIER], []);
  const [main, debate] = out.split("<!-- dibattito -->");
  assert.equal(heads(main).length, 1);
  assert.match(main, /\[F2\] \[Due\]/);
  assert.doesNotMatch(debate, /Fonti/);
});

test("indirizzo nudo oltre il tetto: preso per intero, mai noto, nota dopo la fine, fuori dal dossier", () => {
  const long = `https://example.org/${"a".repeat(MAX_URL + 500)}`;
  const found = findUrls(`Vedi ${long}, fine`);
  assert.equal(found.length, 1);
  assert.equal(found[0].oversized, true);
  assert.equal(found[0].end - found[0].start, long.length);
  const out = checkSources(`Vedi ${long}, fine`, [DOSSIER], []);
  assert.equal(out.split(NOT_IN_DOSSIER).length - 1, 1);
  assert.ok(out.includes(`${long} ${NOT_IN_DOSSIER}, fine`));
  // Anche se sta nel dossier o nel messaggio dell'utente non diventa una fonte.
  const dos = numberDossier(`## Fonti\n- Lunga: ${long}\n- Uno: https://example.org/uno`);
  assert.deepEqual(parseSources(dos).map((s) => s.url), ["https://example.org/uno"]);
  assert.ok(checkSources(long, [DOSSIER], [long]).includes(NOT_IN_DOSSIER));
  // Esattamente al tetto è ancora un indirizzo normale.
  const ok = "https://example.org/" + "b".repeat(MAX_URL - 20);
  assert.equal(findUrls(ok)[0].oversized, undefined);
});

test("indirizzo molto lungo: tempi lineari", () => {
  const start = Date.now();
  checkSources(`https://example.org/${"a.".repeat(200_000)}`, [DOSSIER], []);
  assert.ok(Date.now() - start < 1000);
});

test("domini senza schema: con www o percorso si controllano, il solo sito e i nomi di file no", () => {
  const out = checkSources("Vedi www.inventata.it e inventata.it/x e example.org/uno, poi example.org e main.js/x e a@b.com/y.", [DOSSIER], []);
  assert.ok(out.includes(`www.inventata.it ${NOT_IN_DOSSIER}`));
  assert.ok(out.includes(`inventata.it/x ${NOT_IN_DOSSIER}`));
  assert.ok(!out.includes(`example.org/uno ${NOT_IN_DOSSIER}`));
  assert.equal(out.split(NOT_IN_DOSSIER).length - 1, 2);
  // Un dominio che l'utente ha scritto non è inventato.
  assert.ok(!checkSources("Vedi miosito.com/a.", [DOSSIER], ["miosito.com/a"]).includes(NOT_IN_DOSSIER));
  // Un indirizzo con schema non si conta due volte.
  assert.equal(checkSources("https://inventata.it/x", [DOSSIER], []).split(NOT_IN_DOSSIER).length - 1, 1);
});

test("schemi diversi da http/https non sono indirizzi: mai citati né elencati", () => {
  for (const u of ["ftp://example.org/x", "file:///etc/passwd", "javascript:alert(1)", "data:text/html,x"]) assert.deepEqual(findUrls(u), [], u);
  assert.deepEqual(parseSources(numberDossier("## Fonti\n- A: file:///etc/passwd\n- B: ftp://example.org/x\n- C: https://example.org/c")).map((s) => s.url), ["https://example.org/c"]);
  // Rete locale: il motore non scarica gli indirizzi citati, li confronta soltanto come testo.
  const out = checkSources("Vedi http://127.0.0.1:8080/admin", [DOSSIER], []);
  assert.ok(out.includes(NOT_IN_DOSSIER));
});
