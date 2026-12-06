// Fonti della ricerca sul web: il motore numera quelle del dossier ([F1], [F2]…) e, dopo il verdetto,
// segna gli indirizzi che nel dossier non ci sono. Solo funzioni pure sul testo (Markdown).

export interface Source { n: number; url: string; title?: string }

export const NOT_IN_DOSSIER = "(fonte non nel dossier)";
const MAX_SOURCES = 30;
/** Stesso valore di `DEBATE_MARKER` in prompts.ts (che importa questo file). */
const DEBATE_SPLIT = "<!-- dibattito -->";
const DOSSIER_HEADING = "## Fonti";
const VERDICT_HEADING = "## Fonti del dossier";

// Link Markdown, link tra angoli, indirizzo nudo: in quest'ordine, così un link si legge intero.
const URL_RE = new RegExp(
  [
    String.raw`!?\[((?:[^\[\]\n]|\[[^\[\]\n]*\])*)\]\(\s*<?(https?:\/\/(?:[^()\s<>]|\([^()\s<>]*\))+)>?(?:\s+"[^"\n]*")?\s*\)`,
    String.raw`<(https?:\/\/[^<>\s]+)>`,
    String.raw`https?:\/\/(?:(?!\]\()[^\s<>"\x60|【】「」«»“”]){1,2000}`,
  ].join("|"),
  "gi",
);

export interface FoundUrl {
  url: string;
  /** Inizio del riferimento (per i link, dalla parentesi quadra). */
  start: number;
  /** Fine del riferimento: qui si può aggiungere una nota senza rompere il link. */
  end: number;
  /** Testo del link Markdown. */
  label?: string;
}

/** Toglie la punteggiatura attaccata in coda a un indirizzo nudo (anche parentesi senza l'apertura). */
function trimUrl(s: string): string {
  const count = (t: string, c: string) => t.split(c).length - 1;
  for (;;) {
    const last = s.at(-1) ?? "";
    if (/[.,;:!?'*_~…’，。、]/.test(last)) s = s.slice(0, -1);
    else if (last === ")" && count(s, ")") > count(s, "(")) s = s.slice(0, -1);
    else if (last === "]" && count(s, "]") > count(s, "[")) s = s.slice(0, -1);
    else if (last === "}" && count(s, "}") > count(s, "{")) s = s.slice(0, -1);
    else return s;
  }
}

/** Gli indirizzi citati in un testo Markdown. */
export function findUrls(text: string): FoundUrl[] {
  const out: FoundUrl[] = [];
  for (const m of text.matchAll(URL_RE)) {
    const start = m.index;
    if (m[2]) out.push({ url: m[2], label: m[1], start, end: start + m[0].length });
    else if (m[3]) out.push({ url: m[3], start, end: start + m[0].length });
    else {
      const url = trimUrl(m[0]);
      if (/^https?:\/\/[^/?#]/i.test(url)) out.push({ url, start, end: start + url.length });
    }
  }
  return out;
}

/**
 * Forma di confronto di un indirizzo: contano sito, percorso e parametri. Non contano http/https, "www.",
 * maiuscole del sito, barra finale, ancora, parametri di tracciamento e codifica percentuale.
 */
export function normalizeUrl(url: string): string {
  const decode = (s: string) => { try { return decodeURIComponent(s); } catch { return s; } };
  try {
    const u = new URL(url);
    for (const k of [...u.searchParams.keys()]) if (/^(utm_\w+|fbclid|gclid|srsltid)$/i.test(k)) u.searchParams.delete(k);
    const query = u.searchParams.toString();
    return `${u.host.toLowerCase().replace(/^www\./, "")}${decode(u.pathname).replace(/\/+$/, "")}${query ? `?${decode(query)}` : ""}`;
  } catch {
    return url.toLowerCase();
  }
}

/** Etichette "[F1]", anche raggruppate ("[F1, F3]"), riscritte una per una. Non tocca i link "[F1](…)". */
const expandLabels = (text: string) =>
  text.replace(/\[\s*F\s?\d{1,3}(?:\s*[,;]\s*F?\s?\d{1,3})*\s*\](?!\()/g, (m) => (m.match(/\d+/g) ?? []).map((n) => `[F${Number(n)}]`).join(""));

const LABEL_RE = /\[F(\d{1,3})\](?!\()/g;
const SECTION_RE = /^[ \t]*(?:#{1,6}[ \t]*\**[ \t]*(?:Fonti|Sources)\b.*|\*\*Pagine consultate\*\*[ \t]*)$/i;
const HEADING_RE = /^[ \t]*(?:#{1,6}[ \t]|\*\*[^*]+\*\*[ \t]*$)/;

const shortUrl = (url: string) => {
  const s = url.replace(/^https?:\/\/(www\.)?/i, "").replace(/\/+$/, "");
  return s.length > 70 ? `${s.slice(0, 69)}…` : s;
};

/** Testo di un titolo che può stare tra le quadre di un link. */
const cleanTitle = (s: string) =>
  // Prima il taglio: la pulizia in coda costa il quadrato della lunghezza su lunghe serie di trattini.
  s.slice(0, 500).replace(/\[F\d+\]/g, "").replace(/\[/g, "(").replace(/\]/g, ")").replace(/[*\x60|<>]/g, "").replace(/\s+/g, " ")
    .replace(/^[\s\-–—:•.,;]+|[\s\-–—:,;(]+$/g, "").slice(0, 120);

/** Indirizzo scritto come destinazione di un link Markdown. */
const linkTarget = (url: string) => url.replace(/\(/g, "%28").replace(/\)/g, "%29");

const sourceLine = (s: Source) => `- [F${s.n}] [${s.title || cleanTitle(shortUrl(s.url))}](${linkTarget(s.url)})`;

/**
 * Numera le fonti del dossier a partire da `first`: le etichette del ricercatore si traducono nella
 * numerazione del motore (quelle senza indirizzo si tolgono) e in fondo va l'elenco "## Fonti", una per riga.
 */
export function numberDossier(text: string, first = 1): string {
  // "[F2](https://…)" vale come etichetta seguita dall'indirizzo.
  const body = expandLabels(text.replace(/\[(F\d{1,3})\]\((https?:\/\/(?:[^()\s]|\([^()\s]*\))+)\)/g, "[$1] $2"));
  let inSection = false;
  const rows = body.split("\n").map((line) => {
    const heading = SECTION_RE.test(line);
    if (heading) inSection = true;
    else if (HEADING_RE.test(line)) inSection = false;
    return { line, inSection, heading, urls: findUrls(line), labels: [...line.matchAll(LABEL_RE)].map((m) => Number(m[1])) };
  });

  // Etichetta del ricercatore → fonte: righe con una sola etichetta e un solo indirizzo, l'elenco per primo.
  const labeled = new Map<number, string>();
  for (const r of [...rows.filter((x) => x.inSection), ...rows.filter((x) => !x.inSection)]) {
    if (r.labels.length === 1 && r.urls.length === 1 && !labeled.has(r.labels[0])) labeled.set(r.labels[0], normalizeUrl(r.urls[0].url));
  }
  const found = new Map<string, { url: string; title?: string }>();
  for (const r of rows) {
    for (const u of r.urls) {
      const key = normalizeUrl(u.url);
      const s = found.get(key) ?? { url: u.url };
      // Titolo: dalle righe dell'elenco (nel corpo il resto della riga è il fatto, non il titolo) o dal testo del link.
      let title = "";
      if (r.inSection && r.urls.length === 1) {
        const rest = r.line.slice(0, u.start) + (u.label ?? "") + r.line.slice(u.end);
        title = cleanTitle(rest.replace(/^[ \t]*(?:[-*+]|\d+[.)])[ \t]+/, "").replace(/\(\s*\)/g, ""));
      } else if (u.label) title = cleanTitle(u.label);
      if (title && !/^(https?:|F\d+$)/i.test(title)) s.title ??= title;
      found.set(key, s);
    }
  }
  const unlabel = (s: string) => s.replace(/[ \t]*\[F\d{1,3}\](?!\()/g, "");
  if (!found.size) return unlabel(body).trim();

  // Prima le fonti nell'ordine delle etichette del ricercatore, poi le altre nell'ordine di lettura.
  const order = [...new Set([...[...labeled].sort((a, b) => a[0] - b[0]).map(([, k]) => k), ...found.keys()])].slice(0, MAX_SOURCES);
  const numberOf = new Map(order.map((k, i) => [k, first + i]));
  const relabel = (line: string) => line.replace(/([ \t]*)\[F(\d{1,3})\](?!\()/g, (_m, space: string, n: string) => {
    const now = numberOf.get(labeled.get(Number(n)) ?? "");
    return now === undefined ? "" : `${space}[F${now}]`;
  });

  // Le righe dell'elenco del ricercatore (e delle "Pagine consultate") lasciano il posto all'elenco numerato.
  const moved = (r: (typeof rows)[number]) =>
    r.inSection && /^[ \t]*(?:[-*+]|\d+[.)]|\[F\d)/.test(r.line) && r.urls.length === 1 && numberOf.has(normalizeUrl(r.urls[0].url));
  const kept: string[] = [];
  for (let i = 0; i < rows.length; i++) {
    const r = rows[i];
    if (r.heading) {
      // Sezione rimasta senza righe: via anche l'intestazione.
      let j = i + 1;
      while (j < rows.length && rows[j].inSection && !rows[j].heading && (moved(rows[j]) || !rows[j].line.trim())) j++;
      if (j >= rows.length || !rows[j].inSection || rows[j].heading) { i = j - 1; continue; }
    }
    if (!moved(r)) kept.push(relabel(r.line));
  }
  const list = order.map((k) => sourceLine({ n: numberOf.get(k)!, ...found.get(k)! }));
  return `${kept.join("\n").trim()}\n\n${DOSSIER_HEADING}\n${list.join("\n")}`.trim();
}

/** Le fonti numerate di un dossier salvato (elenco scritto da `numberDossier`). */
export function parseSources(dossier: string): Source[] {
  return [...dossier.matchAll(/^- \[F(\d{1,3})\] \[([^\]\n]*)\]\((https?:\/\/[^\s]+)\)$/gim)]
    .map((m) => ({ n: Number(m[1]), title: m[2], url: m[3] }));
}

/** Numero più alto già usato nei dossier precedenti: la ricerca di un turno nuovo continua da lì. */
export const lastSourceNumber = (dossiers: string[]) => Math.max(0, ...dossiers.flatMap((d) => parseSources(d).map((s) => s.n)));

/** Dossier accorciato per un prompt: si taglia il corpo, l'elenco numerato delle fonti resta. */
export function cutDossier(text: string, max: number): string {
  const mark = "\n[…testo troncato]";
  if (text.length <= max) return text;
  const i = text.lastIndexOf(`\n${DOSSIER_HEADING}\n`);
  if (i < 0) return text.slice(0, max) + mark;
  let tail = text.slice(i);
  const room = Math.floor(max * 0.6);
  if (tail.length > room) tail = tail.slice(0, Math.max(tail.lastIndexOf("\n", room), 0));
  return `${text.slice(0, Math.min(i, Math.max(max - tail.length, 0)))}${mark}${tail}`;
}

/** Indirizzi scritti dall'utente, anche senza "https://": non sono inventati. */
function userUrls(texts: string[]): string[] {
  const bare = /(?<![\w@/.-])(?:[a-z0-9-]+\.)+[a-z]{2,}(?:\/[^\s<>()"|]*)?/gi;
  return texts.flatMap((t) => [
    ...findUrls(t).map((u) => u.url),
    ...(t.match(bare) ?? []).map((s) => `https://${trimUrl(s)}`),
  ]);
}

/**
 * Controlla le fonti di un verdetto (o di una risposta rapida): ogni indirizzo che non sta nei dossier né
 * nel materiale dell'utente, e ogni numero [Fn] inesistente, prende la nota "(fonte non nel dossier)"; in fondo
 * al verdetto (prima della sintesi del dibattito) va l'elenco delle fonti citate; se non ne cita, quelle di
 * `own`, il dossier della ricerca di questo turno (vuoto se il turno non ha cercato).
 * Senza dossier il testo resta com'è.
 */
export function checkSources(text: string, dossiers: string[], userTexts: string[], own = dossiers.at(-1) ?? ""): string {
  if (!dossiers.length) return text;
  const sources = dossiers.flatMap(parseSources);
  const known = new Set([...dossiers.flatMap((d) => findUrls(d).map((u) => u.url)), ...userUrls(userTexts)].map(normalizeUrl));
  const numbers = new Set(sources.map((s) => s.n));
  const cited = new Set<number>();
  const flag = (part: string) => {
    const inserts: number[] = [];
    for (const u of findUrls(part)) {
      const key = normalizeUrl(u.url);
      for (const s of sources) if (normalizeUrl(s.url) === key) cited.add(s.n);
      if (known.has(key)) continue;
      // Dentro un tratto di codice la nota va dopo l'apice di chiusura.
      inserts.push(part[u.end] === "\x60" ? u.end + 1 : u.end);
    }
    if (sources.length) {
      for (const m of part.matchAll(LABEL_RE)) {
        if (numbers.has(Number(m[1]))) cited.add(Number(m[1]));
        else inserts.push(m.index + m[0].length);
      }
    }
    for (const at of inserts.sort((a, b) => b - a)) {
      if (!part.slice(at).trimStart().startsWith(NOT_IN_DOSSIER)) part = `${part.slice(0, at)} ${NOT_IN_DOSSIER}${part.slice(at)}`;
    }
    return part;
  };
  // I blocchi di codice sono esempi, non citazioni: restano com'erano.
  const check = (part: string) => part.split(/(^[ \t]*\x60\x60\x60[\s\S]*?(?:^[ \t]*\x60\x60\x60[ \t]*$|(?![\s\S])))/m)
    .map((piece, i) => (i % 2 ? piece : flag(expandLabels(piece)))).join("");
  const at = text.indexOf(DEBATE_SPLIT);
  let main = check(at < 0 ? text : text.slice(0, at)).trimEnd();
  const rest = at < 0 ? "" : check(text.slice(at));
  const list = sources.filter((s) => cited.has(s.n));
  const shown = list.length ? list : parseSources(own);
  if (shown.length) main += `\n\n${VERDICT_HEADING}\n${shown.map(sourceLine).join("\n")}`;
  return rest ? `${main}\n\n${rest}` : main;
}
