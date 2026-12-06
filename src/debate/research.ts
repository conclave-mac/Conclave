// Ricerca sul web prima del dibattito: un solo ricercatore prepara un dossier di fatti
// recenti con le fonti, che entra nel prompt iniziale e in quello del giudice.
// Chi cerca: Claude (strumenti WebSearch/WebFetch, inclusi nell'abbonamento) solo se l'utente l'ha
// scelto come voce o come giudice; altrimenti GPT-OSS su Groq con browser_search (gratuito, anche
// se non è tra le voci); altrimenti nessuno. Gemini gratuito non ha la ricerca, OpenRouter la fa
// pagare, Mistral non la offre in chat/completions.
import { config, isAvailable, type ModelDef } from "../config.ts";
import { chatClaude } from "../adapters/claude-cli.ts";
import { chatOpenAI, HttpError, stripCitations } from "../adapters/openai-compat.ts";
import type { ChatRequest, ChatResult, SearchStep } from "../adapters/types.ts";
import { modelsToTry, getHealth } from "../health.ts";
import { familyOf } from "../family.ts";
import * as P from "./prompts.ts";
import { numberDossier } from "./sources.ts";

/** Su Groq browser_search funziona solo con questi due modelli. */
const GROQ_SEARCH_MODEL = /(^|\/)gpt-oss-(120b|20b)$/;
const GROQ_SEARCH_DEFAULT = ["openai/gpt-oss-120b", "openai/gpt-oss-20b"];
/** Un tentativo con la ricerca dura più di una risposta normale. */
const GROQ_ATTEMPT_MS = 120_000;

export interface Researcher {
  def: ModelDef;
  /** Etichetta leggibile per l'interfaccia ("Claude", "GPT-OSS (Groq)"). */
  via: string;
}

function isGroq(m: ModelDef): boolean {
  const p = m.provider ? config.providers[m.provider] : undefined;
  return m.provider === "groq" || /(^|\.)groq\.com(\/|$)/.test(p?.baseUrl.replace(/^https?:\/\//, "") ?? "");
}

/** Scelta dell'utente per il dibattito o il turno: voci e giudice (o risponditore). */
export interface ResearchSelection {
  models: ModelDef[];
  judge?: ModelDef;
}

/**
 * Chi farà la ricerca: Claude solo se è tra le voci scelte o è il giudice; altrimenti GPT-OSS su Groq (se
 * disponibile, anche se non scelto); altrimenti null. Senza `selection` (GET /api/models, campo `via`) si
 * risponde come se Claude fosse scelto: chi può fare la ricerca in generale.
 */
export function findResearcher(selection?: ResearchSelection): Researcher | null {
  // Claude "down" (es. limite del piano raggiunto): si passa subito a Groq invece di attendere l'errore.
  const usable = (m: ModelDef) => isAvailable(m) && getHealth(m.id).status !== "down";
  const chosen = selection ? [...selection.models, ...(selection.judge ? [selection.judge] : [])] : undefined;
  const claudeChosen = chosen ? chosen.find((m) => m.kind === "claude-cli") : true;
  if (claudeChosen) {
    // La voce Claude del catalogo (stato di salute), o quella scelta se il catalogo non ne ha.
    const claude = config.models.find((m) => m.kind === "claude-cli" && usable(m))
      ?? (typeof claudeChosen === "object" && usable(claudeChosen) ? claudeChosen : undefined);
    if (claude) return { def: claude, via: "Claude" };
  }
  const groq = config.models.find((m) =>
    m.kind === "openai" && isGroq(m) && (m.family ?? familyOf(m.model).id) === "gpt-oss" && usable(m));
  if (groq) return { def: groq, via: "GPT-OSS (Groq)" };
  return null;
}

const PROGRESS_STEPS = 20;
const PROGRESS_RESULTS = 3;

const oneLine = (s: string) => s.replace(/[\[\]<>\x60*|]/g, " ").replace(/\s+/g, " ").trim().slice(0, 160);

/** Link a una pagina, con il sito come testo (e il percorso, se richiesto). */
function pageLink(url: string, withPath: boolean): string {
  if (!/^https?:\/\/[^\s<>]+$/i.test(url)) return oneLine(url);
  const bare = url.replace(/^https?:\/\/(www\.)?/i, "").replace(/\/+$/, "");
  const label = oneLine(withPath ? bare : bare.split(/[/?#]/)[0]);
  return `[${label.length > 60 ? `${label.slice(0, 59)}…` : label}](${url.replace(/\(/g, "%28").replace(/\)/g, "%29")})`;
}

function stepLine(s: SearchStep): string {
  const failed = s.failed ? " — non riuscita" : "";
  if (s.kind === "fetch") return `- Pagina aperta: ${pageLink(s.url ?? "", true)}${failed}`;
  const found = s.results ?? [];
  const links = found.slice(0, PROGRESS_RESULTS).map((r) => pageLink(r.url, false)).join(", ");
  const sources = found.length ? ` — ${found.length === 1 ? "1 fonte" : `${found.length} fonti`}: ${links}${found.length > PROGRESS_RESULTS ? "…" : ""}` : "";
  return `- Ricerca: «${oneLine(s.query ?? "")}»${sources}${failed}`;
}

/** Testo mostrato mentre la ricerca lavora: i passi fatti e, sotto, il dossier che si sta scrivendo. Non si salva. */
export function progressText(steps: SearchStep[], draft: string): string {
  const parts: string[] = [];
  if (steps.length) {
    const skipped = steps.length - PROGRESS_STEPS;
    const earlier = skipped > 0 ? `- …altri ${skipped} passi prima\n` : "";
    parts.push(`**Passi della ricerca**\n\n${earlier}${steps.slice(-PROGRESS_STEPS).map(stepLine).join("\n")}`);
  }
  if (draft) parts.push(draft);
  return parts.join("\n\n---\n\n");
}

/**
 * Esegue la ricerca. Il segnale ferma tutto (annullamento del dibattito o tempo scaduto). `onProgress` riceve
 * il testo dei passi in diretta; il dossier restituito ha le fonti numerate a partire da `firstSource`.
 */
export async function runResearch(
  r: Researcher, question: string, claudeModel: string, signal: AbortSignal,
  { onProgress, firstSource = 1 }: { onProgress?: (text: string, model: string) => void; firstSource?: number } = {},
): Promise<ChatResult> {
  const today = new Date().toISOString().slice(0, 10);
  const steps = new Map<string, SearchStep>();
  let draft = "";
  let writing = r.def.kind === "claude-cli" ? claudeModel : r.def.model;
  const show = () => onProgress?.(progressText([...steps.values()], draft), writing);
  const req: ChatRequest = {
    system: P.SYSTEM_RESEARCHER, user: P.researchPrompt(question, today), signal, webSearch: true,
    ...(onProgress ? {
      onText: (t: string, m: string) => { writing = m; draft = stripCitations(t); show(); },
      onStep: (s: SearchStep | null) => { if (s) steps.set(s.id, s); else steps.clear(); show(); },
    } : {}),
  };
  const numbered = (res: ChatResult): ChatResult => ({ ...res, text: numberDossier(res.text, firstSource) });
  if (r.def.kind === "claude-cli") {
    const res = await chatClaude(claudeModel, req);
    return numbered({ ...res, model: res.model ?? claudeModel });
  }
  const p = config.providers[r.def.provider!];
  if (!p) throw new Error(`provider "${r.def.provider}" non definito in models.json`);
  // Solo le varianti che supportano lo strumento (non, ad esempio, gpt-oss-safeguard).
  const chain = (await modelsToTry(r.def)).filter((x) => GROQ_SEARCH_MODEL.test(x));
  const models = chain.length ? chain : GROQ_SEARCH_DEFAULT;
  const groq: ChatRequest = { ...req, timeoutMs: GROQ_ATTEMPT_MS, idleMs: GROQ_ATTEMPT_MS };
  try {
    return numbered(await chatOpenAI(p, models, groq));
  } catch (e) {
    // La documentazione di Groq non descrive browser_search in streaming: se lo rifiuta, si chiede la risposta intera.
    if (!onProgress || signal.aborted || !(e instanceof HttpError) || e.status !== 400) throw e;
    return numbered(await chatOpenAI(p, models, { ...groq, onText: undefined, onStep: undefined }));
  }
}
