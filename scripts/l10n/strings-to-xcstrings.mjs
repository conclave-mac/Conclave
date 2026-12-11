#!/usr/bin/env node
// Fonde i file .strings rimasti in macos/l10n/*.lproj nel String Catalog macos/l10n/Localizable.xcstrings.
//
// Uso (dalla radice del repo, Node senza dipendenze; serve plutil di macOS per leggere i .strings):
//   node scripts/l10n/strings-to-xcstrings.mjs           fonde e poi cancella i .strings fusi
//   node scripts/l10n/strings-to-xcstrings.mjs --keep    fonde e lascia i .strings al loro posto
//   node scripts/l10n/strings-to-xcstrings.mjs --check   non scrive nulla; esce con 1 se restano .strings
//                                                        da fondere o se a una lingua mancano chiavi
//
// Plurali: accanto a Localizable.strings una lingua può avere macos/l10n/<lingua>.lproj/Localizable.stringsdict (formato
// Apple, letto con plutil). Ogni chiave ha UNA variabile plurale, per esempio
//   "%d round" = { NSStringLocalizedFormatKey = "%#@v@"; v = { NSStringFormatSpecTypeKey = NSStringPluralRuleType;
//                  NSStringFormatValueTypeKey = "d"; zero = "senza round"; one = "1 round"; other = "%d round"; }; }
// e finisce nel catalogo come variazione `localizations.<lingua>.variations.plural.{zero,one,two,few,many,other}.stringUnit`
// (il formato di Xcode). `other` è obbligatoria; ja e zh-Hans hanno solo `other` (più `zero` se serve). `zero` vale per 0
// in ogni lingua (xcstringstool lo compila nello stringsdict); fr e pt-BR trattano 0 come singolare solo senza `zero`.
// Una chiave è plurale in tutte le lingue o in nessuna (la prova --check lo controlla). Nel codice Swift:
//   String.localizedStringWithFormat(L("%d round"), n)      // L("%d round") dà il formato, il plurale lo sceglie il bundle
// La lingua sorgente (it) deve avere le sue variazioni, la chiave non basta. Il .strings di una chiave già plurale la
// riporta a stringa semplice (vince il più recente).
//
// Regole:
// - La lingua sorgente è l'italiano ("sourceLanguage" : "it"): le chiavi sono il testo italiano e non serve
//   una traduzione "it". Un it.lproj/Localizable.strings con valore uguale alla chiave aggiunge solo la chiave.
// - Rieseguibile: le traduzioni già nel catalogo restano; per la stessa chiave e lingua vince il valore del .strings
//   (è la modifica più recente). Le chiavi nuove di un .strings entrano nel catalogo.
// - Le lingue nuove si aggiungono con macos/l10n/<lingua>.lproj/Localizable.strings (stesse chiavi di en) e una
//   esecuzione di questo script; vedi CONTRIBUTING.md, "Adding a language".
// - Le chiavi non si cancellano mai da sole: una chiave non più usata si toglie a mano dal catalogo.
// - Alla fine stampa, per lingua, quante chiavi mancano: la prova tests/swift/run.sh fallisce finché non sono zero.
import { execFileSync } from 'node:child_process';
import { existsSync, readdirSync, readFileSync, rmSync, rmdirSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const L10N = join(ROOT, 'macos', 'l10n');
const CATALOG = join(L10N, 'Localizable.xcstrings');
const SOURCE = 'it';
const args = new Set(process.argv.slice(2));
const check = args.has('--check');
const keep = args.has('--keep') || check;

/** Legge un .strings (anche con commenti ed escape) tramite plutil, che usa il parser di Apple. */
function readStrings(file) {
  const json = execFileSync('plutil', ['-convert', 'json', '-o', '-', file], { encoding: 'utf8' });
  return JSON.parse(json);
}

const catalog = existsSync(CATALOG)
  ? JSON.parse(readFileSync(CATALOG, 'utf8'))
  : { sourceLanguage: SOURCE, strings: {}, version: '1.0' };
if (catalog.sourceLanguage !== SOURCE) {
  console.error(`sourceLanguage del catalogo è "${catalog.sourceLanguage}", deve essere "${SOURCE}"`);
  process.exit(1);
}

const PLURAL_CATEGORIES = ['zero', 'one', 'two', 'few', 'many', 'other'];

/** Legge un .stringsdict e lo porta al formato delle variazioni del catalogo: { chiave: { zero?, one?, …, other } }. */
function readStringsDict(file) {
  const out = {};
  for (const [key, entry] of Object.entries(readStrings(file))) {
    const vars = Object.entries(entry).filter(([k, v]) => k !== 'NSStringLocalizedFormatKey' && typeof v === 'object');
    if (vars.length !== 1 || entry.NSStringLocalizedFormatKey !== `%#@${vars[0][0]}@`
        || vars[0][1].NSStringFormatSpecTypeKey !== 'NSStringPluralRuleType') {
      console.error(`${file}: "${key}" deve avere una sola variabile plurale e formato "%#@nome@"`);
      process.exit(1);
    }
    const forms = {};
    for (const [cat, text] of Object.entries(vars[0][1])) {
      if (cat.startsWith('NSString')) continue;
      if (!PLURAL_CATEGORIES.includes(cat) || typeof text !== 'string') {
        console.error(`${file}: "${key}" ha una categoria non valida: ${cat}`);
        process.exit(1);
      }
      forms[cat] = text;
    }
    out[key] = forms;
  }
  return out;
}

const merged = [];
for (const dir of readdirSync(L10N).filter((d) => d.endsWith('.lproj')).sort()) {
  const lang = dir.slice(0, -'.lproj'.length);
  const dictFile = join(L10N, dir, 'Localizable.stringsdict');
  if (existsSync(dictFile)) {
    const table = readStringsDict(dictFile);
    let added = 0, changed = 0;
    for (const [key, forms] of Object.entries(table)) {
      if (!(key in catalog.strings)) added++;
      const entry = (catalog.strings[key] ??= {});
      entry.extractionState ??= 'manual';
      const locs = (entry.localizations ??= {});
      const plural = Object.fromEntries(Object.entries(forms).map(([c, value]) => [c, { stringUnit: { state: 'translated', value } }]));
      if (JSON.stringify(locs[lang]?.variations?.plural) !== JSON.stringify(plural)) changed++;
      locs[lang] = { variations: { plural } };
    }
    merged.push({ lang, file: dictFile, keys: Object.keys(table).length, added, changed });
  }
  const file = join(L10N, dir, 'Localizable.strings');
  if (!existsSync(file)) continue;
  const table = readStrings(file);
  let added = 0, changed = 0;
  for (const [key, value] of Object.entries(table)) {
    if (!(key in catalog.strings)) added++;
    const entry = (catalog.strings[key] ??= {});
    if (lang === SOURCE && value === key) continue;
    entry.extractionState ??= 'manual';
    const locs = (entry.localizations ??= {});
    const old = locs[lang]?.stringUnit?.value;
    if (old !== value) changed++;
    locs[lang] = { stringUnit: { state: 'translated', value } };
  }
  for (const entry of Object.values(catalog.strings)) entry.extractionState ??= 'manual';
  merged.push({ lang, file, keys: Object.keys(table).length, added, changed });
}

// Chiavi e lingue in ordine stabile, formato come lo scrive Xcode ("chiave" : valore, rientro di 2 spazi).
const sortObj = (o) => Object.fromEntries(Object.keys(o).sort().map((k) => [k, o[k]]));
const strings = {};
const problems = [];
for (const key of Object.keys(catalog.strings).sort()) {
  const e = { ...catalog.strings[key] };
  if (e.localizations) e.localizations = sortObj(e.localizations);
  strings[key] = sortObj(e);
  for (const [lang, loc] of Object.entries(strings[key].localizations ?? {})) {
    if (loc.variations?.plural) loc.variations = { plural: sortObj(loc.variations.plural) };
    for (const [cat, v] of Object.entries(loc.variations?.plural ?? {})) {
      if (!PLURAL_CATEGORIES.includes(cat)) problems.push(`${key} [${lang}]: categoria plurale sconosciuta "${cat}"`);
    }
    if (loc.variations?.plural && !loc.variations.plural.other) problems.push(`${key} [${lang}]: manca la forma "other"`);
  }
  // Plurale in tutte le lingue o in nessuna.
  const kinds = new Set(Object.values(strings[key].localizations ?? {}).map((l) => (l.variations ? 'plurale' : 'semplice')));
  if (kinds.size > 1) problems.push(`${key}: plurale solo in alcune lingue`);
}
const out = { sourceLanguage: SOURCE, strings, version: catalog.version ?? '1.0' };
const text = JSON.stringify(out, null, 2).replace(/^(\s*"(?:[^"\\]|\\.)*"): /gm, '$1 : ') + '\n';

const langs = [...new Set(Object.values(strings).flatMap((e) => Object.keys(e.localizations ?? {})))]
  .filter((l) => l !== SOURCE).sort();
const missing = Object.fromEntries(langs.map((l) => [l, Object.values(strings).filter((e) => !e.localizations?.[l]).length]));

for (const m of merged) console.log(`${m.lang}: ${m.keys} chiavi lette, ${m.added} nuove nel catalogo, ${m.changed} valori aggiornati`);
console.log(`catalogo: ${Object.keys(strings).length} chiavi, lingue ${[SOURCE, ...langs].join(', ')}`);
for (const [l, n] of Object.entries(missing)) if (n) console.log(`  ${l}: mancano ${n} traduzioni`);

if (problems.length) console.error(`variazioni plurali non valide (${problems.length}): ${problems.slice(0, 5).join('; ')}`);
if (check) {
  const pending = merged.length > 0;
  if (pending) console.error(`da fondere: ${merged.map((m) => m.file.slice(ROOT.length + 1)).join(', ')}`);
  process.exit(pending || problems.length || Object.values(missing).some(Boolean) ? 1 : 0);
}
if (problems.length) process.exit(1);
writeFileSync(CATALOG, text);
if (!keep) {
  for (const m of merged) {
    rmSync(m.file);
    const dir = dirname(m.file);
    if (readdirSync(dir).length === 0) rmdirSync(dir);
  }
}
