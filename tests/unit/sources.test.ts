// Fonti della ricerca: confronto degli indirizzi, numerazione del dossier e controllo del verdetto.
import { test } from "node:test";
import assert from "node:assert/strict";
import { checkSources, cutDossier, findUrls, lastSourceNumber, normalizeUrl, numberDossier, parseSources, NOT_IN_DOSSIER } from "../../src/debate/sources.ts";

const urls = (t: string) => findUrls(t).map((u) => u.url);

test("findUrls: punteggiatura attaccata, parentesi, link e link tra angoli", () => {
  assert.deepEqual(urls("Vedi https://a.it/x. E (https://b.it/y), poi **https://c.it/z**: fine."), ["https://a.it/x", "https://b.it/y", "https://c.it/z"]);
  assert.deepEqual(urls("[Treno](https://it.wikipedia.org/wiki/Treno_(mezzo)) e <https://d.it/q?a=1>"), ["https://it.wikipedia.org/wiki/Treno_(mezzo)", "https://d.it/q?a=1"]);
  assert.deepEqual(urls("(https://it.wikipedia.org/wiki/Treno_(mezzo))."), ["https://it.wikipedia.org/wiki/Treno_(mezzo)"]);
  assert.deepEqual(urls("[https://e.it](https://e.it) e https:// da solo"), ["https://e.it"]);
});

test("normalizeUrl: differenze banali ignorate, percorsi e parametri no", () => {
  const same = ["https://www.Example.org/a/b/", "http://example.org/a/b", "https://example.org/a/b#sezione", "https://example.org/a/b?utm_source=x"];
  for (const u of same) assert.equal(normalizeUrl(u), "example.org/a/b", u);
  assert.equal(normalizeUrl("https://it.wikipedia.org/wiki/Citt%C3%A0"), normalizeUrl("https://it.wikipedia.org/wiki/Città"));
  assert.notEqual(normalizeUrl("https://example.org/a"), normalizeUrl("https://example.org/b"));
  assert.notEqual(normalizeUrl("https://example.org/a?id=1"), normalizeUrl("https://example.org/a?id=2"));
});

const RAW = `## Punti chiave
- Fatto uno (2026) [F7].
- Fatto due [F3], senza fonte [F9].
## Non trovato o incerto
- Niente.
## Fonti
- [F3] Pagina due: https://example.org/due
- [F7] [Pagina uno](https://example.org/uno)

**Pagine consultate**
- https://example.org/tre
- https://example.org/uno/`;

test("numberDossier: numerazione del motore, etichette tradotte, un solo elenco", () => {
  const d = numberDossier(RAW);
  assert.deepEqual(parseSources(d), [
    { n: 1, title: "Pagina due", url: "https://example.org/due" },
    { n: 2, title: "Pagina uno", url: "https://example.org/uno" },
    { n: 3, title: "example.org/tre", url: "https://example.org/tre" },
  ]);
  assert.match(d, /Fatto uno \(2026\) \[F2\]\./);
  assert.match(d, /Fatto due \[F1\], senza fonte\./);
  assert.equal(d.match(/^## Fonti$/gm)?.length, 1);
  assert.doesNotMatch(d, /Pagine consultate/);
  assert.match(d, /## Non trovato o incerto\n- Niente\./);
  // Turno successivo: la numerazione continua.
  assert.equal(lastSourceNumber([d]), 3);
  assert.equal(parseSources(numberDossier(RAW, 4))[0].n, 4);
});

test("numberDossier: senza indirizzi resta il testo, senza numeri a vuoto", () => {
  assert.equal(numberDossier("## Punti chiave\n- Fatto [F1]."), "## Punti chiave\n- Fatto.");
});

test("cutDossier: si taglia il corpo, l'elenco delle fonti resta", () => {
  const d = numberDossier(`${"parola ".repeat(2000)}\n## Fonti\n- Uno: https://example.org/uno`);
  const cut = cutDossier(d, 1000);
  assert.ok(cut.length < 1100);
  assert.equal(parseSources(cut).length, 1);
});

const DOSSIER = numberDossier("## Fonti\n- Uno: https://example.org/uno\n- Due: https://example.org/due");

test("checkSources: segnala solo ciò che non è nel dossier né nel materiale dell'utente", () => {
  const verdict = "## Risposta\nSì [F1], vedi https://www.example.org/uno/. Anche [qui](https://inventata.it/x) e https://utente.it/pagina, www no: https://www.miosito.com/a.\n\n<!-- dibattito -->\n\n## Errori\n- https://altra.it [F8]";
  const out = checkSources(verdict, [DOSSIER], ["Leggi https://utente.it/pagina e miosito.com/a"]);
  assert.ok(out.includes(`[qui](https://inventata.it/x) ${NOT_IN_DOSSIER}`));
  assert.ok(out.includes(`https://altra.it ${NOT_IN_DOSSIER} [F8] ${NOT_IN_DOSSIER}`));
  assert.equal(out.split(NOT_IN_DOSSIER).length - 1, 3);
  const [main, debate] = out.split("<!-- dibattito -->");
  assert.match(main, /## Fonti del dossier\n- \[F1\] \[Uno\]\(https:\/\/example\.org\/uno\)\s*$/);
  assert.doesNotMatch(debate, /Fonti del dossier/);
  // Ripetuto non aggiunge altre note.
  assert.equal(checkSources(main, [DOSSIER], ["https://utente.it/pagina miosito.com/a"]).split(NOT_IN_DOSSIER).length - 1, 1);
});

test("checkSources: senza citazioni si elencano solo le fonti della ricerca del turno", () => {
  const next = numberDossier("## Fonti\n- Tre: https://example.org/tre?srsltid=abc", 2);
  const withSearch = checkSources("Sì, vedi https://example.org/due", [DOSSIER, next], [], next);
  assert.match(withSearch, /## Fonti del dossier\n- \[F2\] \[Due\]/);
  const own = checkSources("Sì.", [DOSSIER, next], [], next);
  assert.ok(own.includes("[Tre]") && !own.includes("[Uno]"));
  assert.equal(checkSources("Tradotto.", [DOSSIER], [], ""), "Tradotto.");
  assert.ok(!checkSources("https://example.org/tre", [DOSSIER, next], [], next).includes(NOT_IN_DOSSIER));
});

test("numberDossier: un titolo pieno di trattini non blocca", () => {
  const start = Date.now();
  numberDossier(`## Fonti\n- a${"-".repeat(60_000)}b: https://example.org/x`);
  assert.ok(Date.now() - start < 500);
});

test("checkSources: gruppi di numeri, nessuna citazione (tutte le fonti), codice, senza dossier", () => {
  assert.match(checkSources("Sì [F1, F2].", [DOSSIER], []), /Sì \[F1\]\[F2\]\./);
  const none = checkSources("Sì.\n\n```\ncurl https://api.finta.it\n```", [DOSSIER], []);
  assert.ok(!none.includes(NOT_IN_DOSSIER));
  assert.match(none, /\[F1\] \[Uno\][^\n]*\n- \[F2\] \[Due\]/);
  assert.equal(checkSources("https://x.it", [], []), "https://x.it");
});
