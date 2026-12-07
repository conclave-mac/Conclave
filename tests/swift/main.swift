// Prove delle funzioni pure dell'app (compilate da tests/swift/run.sh con i file puri di macos/).
// Ogni prova descrive il comportamento attuale: se cambia, la prova va aggiornata di proposito.

import Foundation

var total = 0
var failures: [String] = []

func check<T: Equatable>(_ got: T, _ want: T, _ name: String, line: Int = #line) {
    total += 1
    if got != want { failures.append("riga \(line) – \(name)\n    atteso:  \(want)\n    ottenuto: \(got)") }
}

// MARK: parseMarkdownBlocks

check(parseMarkdownBlocks(""), [], "testo vuoto")
check(parseMarkdownBlocks("# Titolo"), [.heading(level: 1, text: "Titolo")], "titolo")
check(parseMarkdownBlocks("### Sotto ###"), [.heading(level: 3, text: "Sotto")], "titolo con # in chiusura")
check(parseMarkdownBlocks("a\nb\n\nc"), [.paragraph("a\nb"), .paragraph("c")], "paragrafi")
check(parseMarkdownBlocks("a\r\nb"), [.paragraph("a\nb")], "a capo di Windows")
check(parseMarkdownBlocks("- uno\n- due"),
      [.list([MarkdownListItem(level: 0, marker: "•", ordered: false, text: "uno"),
              MarkdownListItem(level: 0, marker: "•", ordered: false, text: "due")])], "elenco puntato")
check(parseMarkdownBlocks("1. a\n2. b"),
      [.list([MarkdownListItem(level: 0, marker: "1.", ordered: true, text: "a"),
              MarkdownListItem(level: 0, marker: "2.", ordered: true, text: "b")])], "elenco numerato")
check(parseMarkdownBlocks("- uno\n  segue"),
      [.list([MarkdownListItem(level: 0, marker: "•", ordered: false, text: "uno\nsegue")])], "continuazione di un punto")
check(parseMarkdownBlocks("| A | B |\n|---|---|\n| 1 | 2 |"), [.table(header: ["A", "B"], rows: [["1", "2"]])], "tabella")
check(parseMarkdownBlocks("| A |\n|---|\n| 1 | 2 |"), [.table(header: ["A"], rows: [["1"]])], "riga di tabella troppo lunga")
check(parseMarkdownBlocks("```swift\nlet x = 1\n```"), [.code(language: "swift", text: "let x = 1")], "codice")
check(parseMarkdownBlocks("```\naperto"), [.code(language: "", text: "aperto")], "codice non chiuso")
check(parseMarkdownBlocks("---"), [.rule], "riga orizzontale")
check(parseMarkdownBlocks("> citazione"), [.quote([.paragraph("citazione")])], "citazione")
check(parseMarkdownBlocks(String(repeating: ">", count: 50) + " x").count, 1, "citazioni annidate a fondo")
check(parseMarkdownBlocks("<b>html</b>"), [.paragraph("<b>html</b>")], "l'HTML resta testo")

// MARK: UpdateCheck.isNewer (ReleaseText)

check(ReleaseText.isNewer("0.10.0", than: "0.9.1"), true, "confronto numerico")
check(ReleaseText.isNewer("0.5.5", than: "0.5.5"), false, "stessa versione")
check(ReleaseText.isNewer("1.0", than: "1.0.0"), false, "componenti mancanti = 0")
check(ReleaseText.isNewer("0.5.6-beta", than: "0.5.5"), true, "suffisso ignorato")
check(ReleaseText.isNewer("0.5.4", than: "0.5.5"), false, "più vecchia")

// MARK: UpdateCheck.readableNotes (ReleaseText)

check(ReleaseText.readableNotes("## What's Changed\n* fix crash by @someone in https://github.com/a/b/pull/1\n\n**Full Changelog**: https://github.com/a/b/compare/v1...v2"),
      "• fix crash", "note generate da GitHub")
check(ReleaseText.readableNotes("## Novità\n- **Nuovo** [pagina](https://example.com) `codice`"),
      "Novità\n• Nuovo pagina codice", "segni Markdown tolti")
check(ReleaseText.readableNotes("## What's Changed\n\n**Full Changelog**: https://x"), "", "niente di utile")
check(parseMarkdownBlocks("a\rb"), [.paragraph("a\nb")], "a capo del vecchio Mac")

// MARK: debateTitle

check(debateTitle("  Titolo del giudice  ", question: "q"), "Titolo del giudice", "titolo del giudice")
check(debateTitle("", question: "come funziona il nucleare? e poi altro"), "Come funziona il nucleare?", "prima frase con ?")
check(debateTitle(nil, question: "uno due tre quattro cinque sei sette otto nove dieci"),
      "Uno due tre quattro cinque sei sette…", "prime 7 parole")
check(debateTitle(nil, question: "  spazi \n  e a capo  "), "Spazi e a capo", "spazi compressi")

// MARK: machineValue (MachineLine)

let changes = ["nessuno": "nessuno", "minori": "minori", "sostanziali": "sostanziali",
               "none": "nessuno", "minor": "minori", "substantial": "sostanziali"]
let trust = ["alta": "alta", "media": "media", "bassa": "bassa", "high": "alta", "medium": "media", "low": "bassa"]
check(MachineLine.value("testo\nCAMBIAMENTI: minori", keys: "CAMBIAMENTI|CHANGES", map: changes), "minori", "riga semplice")
check(MachineLine.value("**FIDUCIA:** alta", keys: "FIDUCIA|CONFIDENCE", map: trust), "alta", "con asterischi")
check(MachineLine.value("Confidence: High", keys: "FIDUCIA|CONFIDENCE", map: trust), "alta", "inglese, maiuscole")
check(MachineLine.value("FIDUCIA: bassa\n…\nFIDUCIA: media", keys: "FIDUCIA|CONFIDENCE", map: trust), "media", "vale l'ultima")
check(MachineLine.value("nessuna riga", keys: "FIDUCIA|CONFIDENCE", map: trust), nil, "assente")

// MARK: MachineLine.rewrite

func rewritten(_ text: String, _ kind: MachineLine.Kind = .changes) -> String? {
    MachineLine.rewrite(text, kind: kind) { "<\($0)>" }?.text
}
check(rewritten("testo\nCAMBIAMENTI: minori"), "testo\n\n*<minori>*", "riga in coda diventa frase")
check(rewritten("- voce\n**FIDUCIA:** Alta.", .trust), "- voce\n\n*<alta>*", "con asterischi, paragrafo suo")
check(rewritten("testo\n\n**CHANGES: substantial**\n"), "testo\n\n*<sostanziali>*", "inglese")
check(rewritten("a\nCAMBIAMENTI: minori (la data)"), "a\n\n*<minori>* (la data)", "commento tra parentesi")
check(rewritten("a\nCAMBIAMENTI: minori — corretta la data."), "a\n\n*<minori>* — corretta la data", "commento con trattino")
check(rewritten("a\nCAMBIAMENTI: minori, rinominato `foo`"), "a\n\n*<minori>* — rinominato `foo`", "codice in coda intatto")
check(rewritten("a\n**CAMBIAMENTI: minori** corretto *3*"), "a\n\n*<minori>* — corretto *3*", "corsivo in coda intatto")
check(rewritten("    codice\n\nCAMBIAMENTI: minori"), "    codice\n\n*<minori>*", "rientro iniziale intatto")
check(MachineLine.rewrite("a\nFIDUCIA: bassa", kind: .trust) { $0 }?.value, "bassa", "valore restituito")
check(rewritten("CAMBIAMENTI: nessuno | minori | sostanziali"), nil, "istruzioni ricopiate")
check(rewritten("i CAMBIAMENTI: minori restano"), nil, "in mezzo a una frase")
check(rewritten("```\nCAMBIAMENTI: minori\n```"), nil, "nel codice")
check(rewritten("FIDUCIA: alta"), nil, "riga dell'altra fase")
check(rewritten("CAMBIAMENTI: minorità"), nil, "parola più lunga")
check(rewritten("*<minori>*"), nil, "già riscritta")

func hidden(_ text: String) -> String { MachineLine.hidingTrailing(text, kind: .changes) }
check(hidden("testo\nCAMBIAMENTI: minori"), "testo", "riga completa nascosta")
check(hidden("testo\n**CAMBI"), "testo", "riga a metà")
check(hidden("testo\nCAMBIAMENTI"), "testo", "chiave senza due punti")
check(hidden("testo\nCambiare idea è lecito"), "testo\nCambiare idea è lecito", "prosa intatta")
check(hidden("testo\nCAMBIAMENTI climatici"), "testo\nCAMBIAMENTI climatici", "titolo maiuscolo intatto")
check(hidden("testo\nCamb"), "testo\nCamb", "inizio di parola in minuscolo intatto")
check(hidden("CAMBIAMENTI: minori\naltro testo"), "CAMBIAMENTI: minori\naltro testo", "solo in coda")

// MARK: VerifyPoints

let verdict = "## Risposta\nSì.\n\n## Dove divergono\nConcordano.\n\n## Da verificare\n- Il dato del **40%** [B].\n- La data [A, C].\n\n## Perché questa risposta\nPerché sì."
let section = VerifyPoints.section(in: verdict)
check(section?.body, "- Il dato del **40%** [B].\n- La data [A, C].", "sezione estratta")
check(section?.language, "it", "lingua italiana")
check(section.map { verdict.components(separatedBy: "\n")[$0.end] }, "## Perché questa risposta", "fine della sezione")
func body(_ title: String, _ text: String = "- x [A]") -> VerifyPoints.Section? {
    VerifyPoints.section(in: "## Risposta\nr\n## \(title)\n\(text)")
}
for (title, lang) in [("To Verify", "en"), ("Points to be verified", "en"), ("**Por verificar**", "es"), ("À vérifier", "fr"),
                      ("Zu überprüfen", "de"), ("Te verifiëren", "nl"), ("Da verificare:", "it")] {
    check(body(title)?.language, lang, "titolo \(title)")
}
check(body("A verificar", "- Não há dados [A]")?.language, "pt", "portoghese")
check(VerifyPoints.section(in: "## Risposta\nr\n## Perché questa risposta\np"), nil, "sezione assente")
check(body("Da verificare", ""), nil, "sezione vuota")
check(body("Da verificare", "Nessun punto da verificare."), nil, "dichiarata vuota")
check(body("To verify", "- None."), nil, "dichiarata vuota in inglese")
check(body("Da verificare", "Nessuno studio conferma il dato [B].") != nil, true, "punto che inizia con Nessuno")
check(body("Da verificare", "Nessuna fonte indipendente conferma l'efficacia dichiarata.") != nil, true, "punto senza citazioni che inizia con Nessuna")
check(body("Da verificare", "Non ci sono dati indipendenti sull'efficacia.") != nil, true, "mancanza di dati è un punto")
for real in ["Nulla conferma l'efficacia dichiarata.", "None of the answers cite a source for the speed claim.", "Niente prova che il dato sia aggiornato."] {
    check(body("Da verificare", real) != nil, true, "punto vero: \(real)")
}
for empty in ["Nulla da verificare.", "None to report.", "Nothing significant.", "Nessuno.", "Niente da segnalare.", "Non ci sono punti da verificare.", "No major factual claims need verification.", "Nothing to verify.", "Aucun point à vérifier."] {
    check(body("Da verificare", empty), nil, "dichiarata vuota: \(empty)")
}
check(VerifyPoints.section(in: "## 答え\na\n## 相違点\nb\n## 要確認\n- c [A]\n## 理由\nd")?.body, "- c [A]", "altra lingua: terza sezione")
check(VerifyPoints.section(in: "## 答え\na\n## 理由\nd"), nil, "altra lingua senza quattro sezioni")
check(VerifyPoints.section(in: "## Risposta\na\n## Extra\nb\n## Dove divergono\nc\n## Perché questa risposta\nd"), nil, "italiano senza sezione")
check(VerifyPoints.section(in: "## Risposta\n```\n## Da verificare\n- no\n```"), nil, "titolo nel codice")

check(VerifyPoints.points("- uno\n  segue\n  - sotto\n- due\n\nparagrafo"), ["- uno\n  segue\n  - sotto", "- due", "paragrafo"], "punti")
let fallback = (intro: "Intro:", answer: "R")
let q = VerifyPoints.question(section!, maxLength: 10_000, fallback: fallback)
check(q.text.hasSuffix(":\n\n- Il dato del 40% Risposta B.\n- La data Risposta A, Risposta C."), true, "domanda con le lettere a parole")
check([q.included, q.total], [2, 2], "tutti i punti")
let unknown = VerifyPoints.Section(body: "uno [A]\n\n- due", end: 0, language: nil)
check(VerifyPoints.question(unknown, maxLength: 100, fallback: fallback).text, "Intro:\n\n- uno R A\n- due", "frase dell'interfaccia")
let short = VerifyPoints.question(unknown, maxLength: 18, fallback: fallback)
check(short.text, "Intro:\n\n- uno R A", "punti interi entro il limite")
check([short.included, short.total], [1, 2], "punti esclusi contati")
let tiny = VerifyPoints.question(.init(body: "- " + String(repeating: "😀", count: 50), end: 0, language: nil), maxLength: 20, fallback: fallback)
check(tiny.text.utf16.count <= 20 && tiny.text.hasSuffix("…"), true, "primo punto accorciato entro il limite UTF-16")
check([tiny.cut, short.cut], [true, false], "accorciamento segnalato")

// MARK: RenameTitle

check(RenameTitle.clean("  Titolo  "), "Titolo", "spazi ai lati tolti")
check(RenameTitle.clean("riga uno\nriga due"), "riga uno riga due", "a capo diventa spazio")
check(RenameTitle.clean("a\r\nb\n\nc"), "a b c", "a capo di Windows e righe vuote")
check(RenameTitle.clean(" \n "), "", "solo spazi e a capo: vuoto")
check(RenameTitle.clean("\tTab\t"), "Tab", "tabulazioni ai lati tolte")
check(RenameTitle.clean("Città è già"), "Città è già", "accenti invariati")
check(RenameTitle.maxLength, 120, "limite uguale al motore")

// MARK: JudgeUsed

check(JudgeUsed(["id": "gemini", "label": "Gemini", "participated": true]),
      JudgeUsed(["id": "gemini", "label": "Gemini", "participated": true]), "campi letti")
check(JudgeUsed(["id": "gemini", "label": "Gemini 3.5 Flash", "participated": true])?.label, "Gemini 3.5 Flash", "etichetta")
check(JudgeUsed(["id": "gemini", "label": "Gemini", "participated": true])?.participated, true, "ha partecipato")
check(JudgeUsed(["id": "gpt-oss", "label": "GPT-OSS"])?.participated, false, "participated assente = false")
check(JudgeUsed(["id": "qwen"])?.label, "qwen", "senza etichetta: l'id")

let names = ["A": "Gemini", "B": "Qwen"]
check(VerdictNames.apply("[A] ha ragione, [A, B] concordano.", names: names), "Gemini ha ragione, Gemini, Qwen concordano.", "citazioni tra parentesi quadre")
check(VerdictNames.apply("La risposta B sbaglia. Risposte A e B: ok (A, B).", names: names), "La risposta di Qwen sbaglia. Risposte di Gemini e Qwen: ok (Gemini, Qwen).", "forme dei verdetti vecchi")
check(VerdictNames.apply("A differenza di prima, vitamina B. [A](https://x.it) [C] Risposta C, Risposta Al", names: names), "A differenza di prima, vitamina B. [A](https://x.it) [C] Risposta C, Risposta Al", "niente falsi positivi")
check(VerdictNames.apply("| Punto | [A] | B |\n|---|---|---|\n| x | A | no |", names: names), "| Punto | Gemini | Qwen |\n|---|---|---|\n| x | A | no |", "intestazione della tabella")
check(VerdictNames.apply("[Risposta A]: la risposta corretta è la (B), Risposta B.", names: names), "Gemini: la risposta corretta è la (B), Risposta B.", "scelta multipla nel formato attuale")
check(VerdictNames.apply("[A]", names: [:]), "[A]", "senza partecipanti")
check(JudgeUsed(["id": "", "label": " "]) == nil, true, "vuoto: nessun giudice")
check(JudgeUsed(nil) == nil, true, "assente (discussioni vecchie)")
check(JudgeUsed(NSNull()) == nil, true, "null")
check(JudgeUsed("gemini") == nil, true, "tipo sbagliato")

// MARK: formule

let taylor = "Definizione di serie di Taylor – Per una funzione \\(f\\) con derivate di tutti gli ordini in un punto \\(a\\), la serie di Taylor è\n\\[\nf(x)=\\sum_{n=0}^{\\infty}\\frac{f^{(n)}(a)}{n!}(x-a)^{n}.\n\\]\n(OpenStax, 2023-2024 edizione, sezione 6.3)"
check(parseMarkdownBlocks(taylor), [
    .paragraph("Definizione di serie di Taylor – Per una funzione \\(f\\) con derivate di tutti gli ordini in un punto \\(a\\), la serie di Taylor è"),
    .math("f(x)=\\sum_{n=0}^{\\infty}\\frac{f^{(n)}(a)}{n!}(x-a)^{n}."),
    .paragraph("(OpenStax, 2023-2024 edizione, sezione 6.3)"),
], "esempio di Taylor")
check(extractInlineMath("Definizione di serie di Taylor – Per una funzione \\(f\\) con derivate di tutti gli ordini in un punto \\(a\\), la serie di Taylor è").formulas.map(\.latex), ["f", "a"], "formule nel testo")
check(parseMarkdownBlocks("$$\na = 1\n- b\n$$"), [.math("a = 1\n- b")], "formula su più righe")
check(parseMarkdownBlocks("\\[ x^2 \\]."), [.math("x^2 .")], "formula su una riga con punto")
check(parseMarkdownBlocks("$$x$$ e poi"), [.paragraph("$$x$$ e poi")], "frase che continua: formula nel testo")
check(parseMarkdownBlocks("\\[\nx\n\\] dove"), [.math("x"), .paragraph("dove")], "testo dopo la chiusura")
check(parseMarkdownBlocks("testo\n\\[\nf(x)"), [.paragraph("testo\n\\[\nf(x)")], "formula non chiusa")
check(extractInlineMath("la \\(x + y").formulas.count, 0, "formula nel testo non chiusa")
check(extractInlineMath("sia $x \\to 0$ e $y=mx+q$, $2x$").formulas.map(\.latex), ["x \\to 0", "y=mx+q", "2x"], "dollaro singolo")
for money in ["costa $5 o $10", "da 5 $ a 10 $", "$5/$10", "US$ 3 e US$ 4", "$HOME/$USER", "prezzo: $5, sconto $2 \\$"] {
    check(extractInlineMath(money).formulas.count, 0, "valuta: \(money)")
}
check(extractInlineMath("usa `\\(x\\)` e `$y$`").formulas.count, 0, "dentro il codice")
check(parseMarkdownBlocks("```\n\\[\nx\n\\]\n```"), [.code(language: "", text: "\\[\nx\n\\]")], "blocco di codice")
check(extractInlineMath("fonte \\[1\\] citata").formulas.count, 0, "parentesi quadre con escape")
check(parseMarkdownBlocks("| A |\n|---|\n| \\(|x|\\) |"), [.table(header: ["A"], rows: [["\\(|x|\\)"]])], "formula in cella di tabella")
check(parseMarkdownBlocks("- serie:\n  \\[\n  - x\n  \\]\n- due"),
      [.list([MarkdownListItem(level: 0, marker: "•", ordered: false, text: "serie:\n\\[\n- x\n\\]"),
              MarkdownListItem(level: 0, marker: "•", ordered: false, text: "due")])], "formula in un punto di elenco")
check(parseMarkdownBlocks("1. \\[\nx\n\\]"),
      [.list([MarkdownListItem(level: 0, marker: "1.", ordered: true, text: "\\[\nx\n\\]")])], "punto che apre la formula")
check(latexToUnicode("\\frac{f^{(n)}(a)}{n!}(x-a)^{n}"), "(f⁽ⁿ⁾(a))/(n!)(x−a)ⁿ", "frazione in Unicode")
check(latexToUnicode("\\sum_{n=0}^{\\infty} \\alpha\\to\\sqrt{x+1}"), "∑ₙ₌₀^∞ α → √(x+1)", "sommatoria e radice")
check(latexToUnicode("\\left( \\foo \\right."), "( foo", "comando sconosciuto")
check(parseMarkdownBlocks("\\[1\\]"), [.paragraph("\\[1\\]")], "rimando alle fonti da solo su una riga")
check(extractInlineMath("\\(a senza chiusura\n\n\\(b\\) e \\(c\\)").formulas.map(\.latex), ["b", "c"], "chiusura mancante prima di una riga vuota")
for broken in ["\\frac", "{{{", "}", "x^", "\\", "\\sqrt[", String(repeating: "{", count: 5000), String(repeating: "^", count: 5000)] {
    check(latexToUnicode(broken).count >= 0, true, "mai in errore")
}

// MARK: Nomi nel verdetto: lettere nude dei verdetti vecchi, risposta rapida (accodate)

let vn = ["A": "Gemini", "B": "Qwen", "C": "Claude"]
check(VerdictNames.apply("- A e B: concordano\n**A, B e C**: no\n2. B e C: forse", names: vn),
      "- Gemini e Qwen: concordano\n**Gemini, Qwen e Claude**: no\n2. Qwen e Claude: forse", "verdetto vecchio, lettere nude a inizio riga")
check(VerdictNames.apply("Vitamine A e B: utili\nA: sì\nA e D: boh\nA e Bari: no", names: vn),
      "Vitamine A e B: utili\nA: sì\nA e D: boh\nA e Bari: no", "lettere nude: niente falsi positivi")
check(VerdictNames.apply("[A] ha ragione.\nA e B: ok", names: vn), "Gemini ha ragione.\nA e B: ok", "formato attuale: lettere nude intatte")
check(VerdictNames.apply("Come diceva [C], la (B) è giusta; Risposta A no.", names: vn, bracketsOnly: true),
      "Come diceva Claude, la (B) è giusta; Risposta A no.", "risposta rapida: solo le parentesi quadre")

// MARK: MachineLine: segni in coda al commento (accodate)

check(rewritten("a\nCAMBIAMENTI: minori, usato A*"), "a\n\n*<minori>* — usato A*", "asterisco del commento intatto")
check(rewritten("a\nFIDUCIA: alta — vedi MAX_", .trust), "a\n\n*<alta>* — vedi MAX_", "trattino basso del commento intatto")
check(rewritten("a\nFIDUCIA: media — i dati su p* sono *parziali*", .trust), "a\n\n*<media>* — i dati su p* sono *parziali*", "corsivo dopo un asterisco dispari")
check(rewritten("a\n**CAMBIAMENTI: minori, sì**"), "a\n\n*<minori>* — sì", "grassetto aperto prima della chiave")
check(rewritten("a\n*FIDUCIA: alta, **fonti solide***", .trust), "a\n\n*<alta>* — **fonti solide**", "corsivo esterno, grassetto interno")
check(rewritten("a\n**_FIDUCIA: alta, sì_**", .trust), "a\n\n*<alta>* — sì", "due segni annidati")
check(rewritten("a\nCAMBIAMENTI: **minori, sì**"), "a\n\n*<minori>* — sì", "grassetto aperto dopo i due punti")
check(rewritten("a\n**FIDUCIA:** alta — *nota*", .trust), "a\n\n*<alta>* — *nota*", "chiave in grassetto chiusa")

if failures.isEmpty {
    print("swift: \(total) prove, tutte passate")
} else {
    print("swift: \(failures.count) di \(total) prove fallite")
    for f in failures { print(f) }
    exit(1)
}
