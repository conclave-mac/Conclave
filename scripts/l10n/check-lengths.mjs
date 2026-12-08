#!/usr/bin/env node
// Segnala le traduzioni troppo lunghe per le etichette corte (pillole, toolbar, pulsanti, menu).
//
// Uso: node scripts/l10n/check-lengths.mjs [--strict] [--max-en 20] [--ratio 1.4] [lingua…]
//   Per ogni chiave il cui valore inglese è corto (al massimo --max-en colonne) stampa le lingue in cui la
//   traduzione supera --ratio volte l'inglese (e di almeno 4 colonne). Con --strict esce con 1 se ne trova.
//   È un avviso: molti termini standard di Apple sono lunghi ("Hinzufügen", "Rechercher", "キャンセル")
//   e restano così; vanno accorciate le parole scelte da noi in pillole, toolbar e pulsanti.
//   Le colonne contano doppi i caratteri larghi (cinese, giapponese), come occupano lo schermo.
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const CATALOG = join(dirname(fileURLToPath(import.meta.url)), '..', '..', 'macos', 'l10n', 'Localizable.xcstrings');
const argv = process.argv.slice(2);
const strict = argv.includes('--strict');
if (strict) argv.splice(argv.indexOf('--strict'), 1);
const opt = (name, def) => { const i = argv.indexOf(name); return i < 0 ? def : Number(argv.splice(i, 2)[1]); };
const maxEn = opt('--max-en', 20);
const ratio = opt('--ratio', 1.4);
const only = new Set(argv);

const wide = /[\u{1100}-\u{115F}\u{2E80}-\u{A4CF}\u{AC00}-\u{D7A3}\u{F900}-\u{FAFF}\u{FE30}-\u{FE4F}\u{FF00}-\u{FF60}\u{FFE0}-\u{FFE6}]/u;
const width = (s) => [...s.replace(/%(\d+\$)?[-+ #0]*\d*(\.\d+)?(hh|h|ll|l|q|z|t|j)?[@a-zA-Z%]/g, '%')]
  .reduce((n, c) => n + (wide.test(c) ? 2 : 1), 0);

const { strings } = JSON.parse(readFileSync(CATALOG, 'utf8'));
const long = [];
for (const [key, e] of Object.entries(strings)) {
  const en = e.localizations?.en?.stringUnit?.value;
  if (!en || width(en) > maxEn) continue;
  for (const [lang, l] of Object.entries(e.localizations)) {
    if (lang === 'en' || (only.size && !only.has(lang))) continue;
    const v = l.stringUnit?.value ?? '';
    if (width(v) > width(en) * ratio && width(v) - width(en) >= 4) long.push({ lang, key, en, v });
  }
}
for (const x of long) console.log(`${x.lang}\t${JSON.stringify(x.en)} → ${JSON.stringify(x.v)}\t(chiave ${JSON.stringify(x.key)})`);
console.log(`${long.length} traduzioni corte oltre ${Math.round((ratio - 1) * 100)}% dell'inglese`);
process.exit(strict && long.length ? 1 : 0);
