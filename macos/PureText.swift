// PureText.swift — funzioni pure sui testi (titoli, righe macchina, punti da verificare, note delle release).
// Solo Foundation: le compilano anche le prove in tests/swift/run.sh.

import Foundation

/// Titolo da mostrare per una discussione: quello scritto dal giudice o, finché manca
/// (dibattito in corso, discussioni vecchie), l'inizio della domanda in poche parole.
func debateTitle(_ title: String?, question: String) -> String {
    if let t = title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { return t }
    let q = question.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    // Prima frase, se basta; altrimenti le prime parole.
    let first = q.split(omittingEmptySubsequences: true, whereSeparator: { ".?!;:".contains($0) }).first.map(String.init) ?? q
    let words = first.split(separator: " ")
    let t = words.count <= 8 ? first + (first.count < q.count && q[q.index(q.startIndex, offsetBy: first.count)] == "?" ? "?" : "")
        : words.prefix(7).joined(separator: " ") + "…"
    return t.prefix(1).uppercased() + t.dropFirst()
}

/// Il giudice cita le risposte per lettera (non sa quale modello è quale): i nomi si mettono solo quando il
/// verdetto si mostra, si copia o si esporta. Il testo salvato resta con le lettere perché torna ai modelli
/// nei turni successivi.
enum VerdictNames {
    private static let letter = "[A-L]"
    /// Compilata una volta sola: serve a ogni sostituzione.
    private static let lettersRegex = try! NSRegularExpression(pattern: "\\b\(letter)\\b")
    private static let list = "\(letter)(?:(?:[ \\t]*,[ \\t]*|[ \\t]+(?:e|ed|and)[ \\t]+)\(letter)\\b)*"

    /// Sostituisce solo le citazioni riconoscibili (`[A]`, "Risposta A", "(A, C)", intestazioni di tabella):
    /// una "A" sola nel testo può essere la preposizione. Lettere sconosciute restano come sono.
    /// `bracketsOnly`: solo `[A]` (risposta rapida: un testo libero, dove "(B)" è più spesso un'opzione).
    static func apply(_ text: String, names: [String: String], bracketsOnly: Bool = false) -> String {
        guard !names.isEmpty else { return text }
        // Con le citazioni tra parentesi quadre il verdetto è nel formato attuale: "(B)" e "Risposta B" possono
        // essere le opzioni della domanda. Le altre forme valgono solo per i verdetti che non ne hanno.
        let quoted = "\\[(?:Risposta )?(\(list))\\](?!\\()"
        if bracketsOnly { return replace(text, quoted, names) { _, joined in joined } }
        let current = replace(text, quoted, names) { _, joined in joined } != text
        var lines = text.components(separatedBy: "\n")
        for i in lines.indices.dropLast() where isRow(lines[i]) && isSeparator(lines[i + 1]) {
            lines[i] = lines[i].components(separatedBy: "|").map { cell in
                let bare = cell.trimmingCharacters(in: CharacterSet(charactersIn: " \t*[]"))
                let key = bare.hasPrefix("Risposta ") ? String(bare.dropFirst(9)) : bare
                return names[key].map { " \($0) " } ?? cell
            }.joined(separator: "|")
        }
        var out = lines.joined(separator: "\n")
        out = replace(out, quoted, names) { _, joined in joined }
        if current { return out }
        // Verdetti vecchi: due o più lettere a inizio riga seguite dai due punti ("- **A e B**: concordano").
        // Una lettera sola no: "A: sì" può essere un'opzione della domanda.
        let atLineStart = "(?m)^([ \\t]*(?:[-+*][ \\t]+|\\d+[.)][ \\t]+)?(?:\\*\\*|__)?)"
            + "(\(letter)(?:(?:[ \\t]*,[ \\t]*|[ \\t]+(?:e|ed|and)[ \\t]+)\(letter)\\b)+)(?=(?:\\*\\*|__)?[ \\t]*:)"
        out = replace(out, atLineStart, names) { prefix, joined in prefix + joined }
        out = replace(out, "\\b([Rr]ispost[ae]|[Rr]esponses?)[ \\t]+(\(list))\\b(?![’'])", names) { word, joined in
            word.lowercased().hasPrefix("rispost") ? "\(word) di \(joined)" : joined
        }
        return replace(out, "\\((\(list))\\)", names) { _, joined in "(\(joined))" }
    }

    private static func isRow(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespaces).hasPrefix("|") }
    private static func isSeparator(_ line: String) -> Bool {
        isRow(line) && line.contains("-") && line.allSatisfy { "|-: \t".contains($0) }
    }

    /// L'ultimo gruppo di `pattern` è l'elenco di lettere; l'eventuale primo è la parola che lo precede.
    private static func replace(_ text: String, _ pattern: String, _ names: [String: String],
                                _ make: (String, String) -> String) -> String {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return text }
        let letters = lettersRegex
        let out = NSMutableString(string: text)
        for m in re.matches(in: text, range: NSRange(location: 0, length: out.length)).reversed() {
            let group = out.substring(with: m.range(at: m.numberOfRanges - 1))
            let word = m.numberOfRanges > 2 ? out.substring(with: m.range(at: 1)) : ""
            let ns = group as NSString
            let found = letters.matches(in: group, range: NSRange(location: 0, length: ns.length))
            guard found.allSatisfy({ names[ns.substring(with: $0.range)] != nil }) else { continue }
            let joined = NSMutableString(string: group)
            for l in found.reversed() { joined.replaceCharacters(in: l.range, with: names[ns.substring(with: l.range)]!) }
            out.replaceCharacters(in: m.range, with: make(word, joined as String))
        }
        return out as String
    }
}

/// Righe macchina che i modelli scrivono in fondo alle risposte ("CAMBIAMENTI: minori", "FIDUCIA: alta").
enum MachineLine {
    /// Riga attesa in una fase: CAMBIAMENTI nella revisione, FIDUCIA nella posizione finale.
    enum Kind: Equatable {
        case changes, trust

        var keys: [String] { self == .changes ? ["CAMBIAMENTI", "CHANGES"] : ["FIDUCIA", "CONFIDENCE"] }
        /// Valori ammessi (anche tradotti in inglese) → forma italiana.
        var words: [String: String] {
            self == .changes
                ? ["nessuno": "nessuno", "minori": "minori", "sostanziali": "sostanziali",
                   "none": "nessuno", "minor": "minori", "substantial": "sostanziali"]
                : ["alta": "alta", "media": "media", "bassa": "bassa", "high": "alta", "medium": "media", "low": "bassa"]
        }
    }

    /// Sostituisce l'ultima riga macchina (una riga a sé, fuori dai blocchi di codice) con la frase di
    /// `sentence`, in un paragrafo suo; il commento scritto dal modello sulla stessa riga resta. Restituisce il
    /// testo da mostrare e il valore in italiano; nil se la riga non c'è (il testo resta com'è).
    static func rewrite(_ text: String, kind: Kind, sentence: (String) -> String) -> (text: String, value: String)? {
        let words = kind.words.keys.joined(separator: "|")
        // Gruppi: 1 e 2 i segni prima e dopo la chiave, 3 il valore, 4 il resto della riga.
        let pattern = "^[ \\t]*(?:(?:[-+>]|\\*(?=[ \\t])|#{1,6})[ \\t]*)?([*_` \\t]*)(?:\(kind.keys.joined(separator: "|")))"
            + "([ \\t]*[*_]*[ \\t]*:[ \\t]*[*_` \\t]*)(\(words))(?!\\p{L})(.*)$"
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let lines = text.components(separatedBy: "\n")
        var found: (line: Int, value: String, rest: String)?
        var fence = false
        for (i, raw) in lines.enumerated() {
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("```") || t.hasPrefix("~~~") { fence.toggle(); continue }
            if fence { continue }
            let ns = line as NSString
            guard let m = re.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
                  let value = kind.words[ns.substring(with: m.range(at: 3)).lowercased()] else { continue }
            let rest = comment(ns.substring(with: m.range(at: 4)),
                               opening: ns.substring(with: m.range(at: 1)) + ns.substring(with: m.range(at: 2)))
            // "nessuno | minori | sostanziali": il modello ha ricopiato le istruzioni, non ha scelto.
            if rest.hasPrefix("|") { continue }
            found = (i, value, rest)
        }
        guard let f = found else { return nil }
        var note = "*" + sentence(f.value) + "*"
        if !f.rest.isEmpty { note += (f.rest.hasPrefix("(") ? " " : " — ") + f.rest }
        // Solo le righe vuote attorno: il rientro della prima riga può aprire un blocco di codice.
        let before = trimmingBlankLines(lines[..<f.line])
        let after = trimmingBlankLines(lines[(f.line + 1)...])
        return ([before, note, after].filter { !$0.isEmpty }.joined(separator: "\n\n"), f.value)
    }

    /// Commento scritto dopo il valore: si tolgono i segni che chiudono il grassetto del valore e i
    /// separatori, non il Markdown del commento. `opening`: i segni scritti prima del valore.
    private static func comment(_ tail: String, opening: String) -> String {
        let lead = Substring(tail).prefix { "*_`".contains($0) }
        var s = Substring(tail).dropFirst(lead.count).drop { " \t.;,:—–-".contains($0) }
        while let c = s.last, " \t\r.;,:—–-".contains(c) { s = s.dropLast() }
        // Si toglie in coda solo la chiusura di un segno aperto prima del valore e non ancora chiuso
        // ("**CAMBIAMENTI: minori, sì**"); un `*` o `_` dispari del commento stesso ("max_", "p*") resta.
        // Il primo aperto è l'ultimo a chiudersi, cioè il più esterno in coda.
        for run in openRuns(opening + lead) where s.hasSuffix(run) {
            s = s.dropLast(run.count)
        }
        return s.trimmingCharacters(in: .whitespaces)
    }

    /// Sequenze di `*`, `_` o `` ` `` rimaste aperte in `marks` (una uguale alla precedente aperta la chiude),
    /// nell'ordine in cui sono state aperte.
    private static func openRuns<S: StringProtocol>(_ marks: S) -> [String] {
        var stack: [String] = []
        var i = marks.startIndex
        while i < marks.endIndex {
            let c = marks[i]
            var j = marks.index(after: i)
            guard "*_`".contains(c) else { i = j; continue }
            while j < marks.endIndex, marks[j] == c { j = marks.index(after: j) }
            let run = String(marks[i..<j])
            if stack.last == run { stack.removeLast() } else { stack.append(run) }
            i = j
        }
        return stack
    }

    private static func trimmingBlankLines(_ lines: ArraySlice<String>) -> String {
        var l = lines
        while let first = l.first, first.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { l = l.dropFirst() }
        while let last = l.last, last.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { l = l.dropLast() }
        return l.joined(separator: "\n")
    }

    /// Testo in arrivo senza la riga macchina in coda, anche scritta a metà ("CAMBIAM"): comparirebbe
    /// grezza per poi trasformarsi nella frase a risposta conclusa.
    static func hidingTrailing(_ partial: String, kind: Kind) -> String {
        var lines = partial.components(separatedBy: "\n")
        guard let i = lines.lastIndex(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return partial }
        let bare = lines[i].trimmingCharacters(in: CharacterSet(charactersIn: " \t\r*_#>`-+"))
        let upper = bare.uppercased()
        let hide = kind.keys.contains { key in
            if upper.hasPrefix(key) {
                return upper.dropFirst(key.count).drop { " \t*_".contains($0) }.first.map { $0 == ":" } ?? true
            }
            // A metà parola solo se tutto maiuscolo, per non togliere l'inizio di una frase ("Camb…").
            return bare.count >= 4 && bare == upper && key.hasPrefix(upper)
        }
        guard hide else { return partial }
        lines.removeSubrange(i...)
        return lines.joined(separator: "\n")
    }

    /// Ultimo valore di una riga macchina nel testo, anche con ** intorno o nella forma inglese;
    /// restituito in italiano (valori di `map`).
    static func value(_ text: String, keys: String, map: [String: String]) -> String? {
        let words = map.keys.joined(separator: "|")
        guard let re = try? NSRegularExpression(pattern: "(?:\(keys))[ \\t]*\\**[ \\t]*:[ \\t]*\\**[ \\t]*(\(words))\\b",
                                                options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        guard let m = re.matches(in: text, range: NSRange(location: 0, length: ns.length)).last else { return nil }
        return map[ns.substring(with: m.range(at: 1)).lowercased()]
    }
}

/// Sezione "Da verificare" del verdetto e domanda di seguito che la riprende ("Verifica questi punti").
enum VerifyPoints {
    struct Section: Equatable {
        /// Testo sotto il titolo (Markdown).
        let body: String
        /// Indice della prima riga dopo la sezione, nelle righe del testo analizzato.
        let end: Int
        /// Lingua del titolo ("it", "en", …); nil se il titolo è in una lingua non riconosciuta.
        let language: String?
    }

    /// Il giudice traduce i titoli nella lingua della domanda: si riconoscono dalla parola "verificare".
    /// L'ordine conta ("da verificare" contiene lo spagnolo "verificar").
    private static let titles: [(language: String, pattern: String)] = [
        ("it", "da (?:ri)?verificare|da controllare"),
        ("de", "überprüf|zu prüfen|nachzuprüfen"),
        ("nl", "te controleren|te verifiëren|te checken"),
        ("fr", "[àa] vérifier|points? [àa] confirmer"),
        ("en", "\\b(?:verify|verified|verification|double[- ]check)\\b|\\b(?:to|needs?) check"),
        ("es", "(?:por|para|a) (?:verificar|comprobar|confirmar)"),
    ]

    private struct Heading { let line: Int; let level: Int; let title: String }

    private static func headings(_ lines: [String]) -> [Heading] {
        var out: [Heading] = []
        var fence = false
        for (i, line) in lines.enumerated() {
            let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.hasPrefix("```") || t.hasPrefix("~~~") { fence.toggle(); continue }
            let level = t.prefix { $0 == "#" }.count
            guard !fence, (1...6).contains(level), t.dropFirst(level).first == " " else { continue }
            let title = t.dropFirst(level).trimmingCharacters(in: CharacterSet(charactersIn: " \t#*_:"))
            out.append(Heading(line: i, level: level, title: title.lowercased().precomposedStringWithCanonicalMapping))
        }
        return out
    }

    private static func language(of title: String) -> String? {
        titles.first { title.range(of: $0.pattern, options: .regularExpression) != nil }?.language
    }

    /// La sezione da verificare di un verdetto (senza la sintesi del dibattito); nil se manca o è vuota,
    /// anche nella forma "Nessun punto da verificare".
    static func section(in verdict: String) -> Section? {
        let lines = verdict.components(separatedBy: "\n")
        let all = headings(lines)
        let known = all.filter { language(of: $0.title) != nil }
        var pick = known.last { $0.level <= 2 } ?? known.last { $0.level == 3 }
        var lang = pick.flatMap { language(of: $0.title) }
        if pick == nil {
            // Lingua senza parola riconosciuta: il formato del giudice ha quattro sezioni e questa è la terza.
            let main = all.filter { $0.level == 2 }
            let italian = ["risposta", "dove divergono", "perché questa risposta"]
            guard main.count == 4, !main.contains(where: { italian.contains($0.title) }) else { return nil }
            pick = main[2]
        }
        guard let h = pick else { return nil }
        let end = all.first { $0.line > h.line && $0.level <= h.level }?.line ?? lines.count
        let body = lines[(h.line + 1)..<end].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, !saysNothing(body) else { return nil }
        // Spagnolo e portoghese condividono il titolo: li distinguono le lettere.
        if lang == "es", (h.title + body).range(of: "[ãõ]|ção|\\bnão\\b", options: .regularExpression) != nil { lang = "pt" }
        return Section(body: body, end: end, language: lang)
    }

    /// Una riga sola che dice che non c'è niente: senza citazioni né numeri, altrimenti è un punto vero.
    private static func saysNothing(_ body: String) -> Bool {
        let t = body.trimmingCharacters(in: CharacterSet(charactersIn: " \t-*_•.()—–")).lowercased()
        if t.isEmpty { return true }
        guard !t.contains("\n"), t.count <= 100, !t.contains("["), !t.contains(where: \.isNumber) else { return false }
        // "Nessuna fonte indipendente conferma…" è un punto vero: dopo "nessun" serve la parola "punto" o simili.
        let point = "(?:punt|afferma|element|afirma|ponto|point|claim|item|affirmation|élément|punkt|bewering)"
        let empty = [
            "(?:nessun[oa]?|niente|nulla|none|nothing|n/a|ningun[oa]|ningún|nada|nenhum[a]?|aucune?|rien|keine?|nichts|geen|niets)$",
            // "Nulla conferma il dato" è un punto vero: dopo queste parole serve "da verificare" o simili.
            "(?:niente|nulla|nothing|nada|rien|nichts|niets|none|n/a)(?: (?:di (?:rilevante|particolare)|significant|major|particular|specific))?(?: (?:da |to |à |zu |te |que |por |para |a )(?:verificare|segnalare|controllare|verify|report|check|flag|vérifier|signaler|prüfen|verifiëren|verificar|reportar))?\\s*(?:[.!:;,]|$)",
            "(?:non (?:ci sono|c'è|vi sono|risultano)|no hay|não há)(?: \\p{L}+){0,2}? \(point)",
            "(?:nessun[oa]?|nessun'|no|there (?:are|is) no|ningun[oa]|ningún|nenhum[a]?|aucune?|keine?|geen)(?: \\p{L}+){0,2}? ?\(point)",
        ]
        return empty.contains { t.range(of: "^(?:\($0))", options: .regularExpression) != nil }
    }

    private static let intros: [String: (intro: String, answer: String)] = [
        "it": ("Verifica questi punti del verdetto. Per ciascuno di' se è confermato, smentito o ancora incerto, e perché:", "Risposta"),
        "en": ("Check these points from the verdict. For each one, say whether it is confirmed, refuted or still uncertain, and why:", "Answer"),
        "es": ("Verifica estos puntos del veredicto. Para cada uno, indica si está confirmado, desmentido o sigue siendo incierto, y por qué:", "Respuesta"),
        "pt": ("Verifique estes pontos do veredito. Para cada um, diga se está confirmado, refutado ou ainda incerto, e porquê:", "Resposta"),
        "fr": ("Vérifie ces points du verdict. Pour chacun, indique s'il est confirmé, démenti ou encore incertain, et pourquoi :", "Réponse"),
        "de": ("Überprüfe diese Punkte aus dem Urteil. Gib für jeden an, ob er bestätigt, widerlegt oder noch unsicher ist, und warum:", "Antwort"),
        "nl": ("Controleer deze punten uit het oordeel. Geef voor elk aan of het bevestigd, weerlegd of nog onzeker is, en waarom:", "Antwoord"),
    ]

    /// Punti della sezione: voci di elenco (con le righe che le continuano) o paragrafi.
    static func points(_ body: String) -> [String] {
        var out: [String] = []
        var open = false
        for line in body.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { open = false; continue }
            // Solo le voci non rientrate aprono un punto: le sottovoci restano col loro.
            let item = line.range(of: "^(?:[-*+•]|\\d{1,2}[.)])[ \\t]+", options: .regularExpression) != nil
            if item || !open { out.append(t) } else { out[out.count - 1] += "\n" + line.trimmingCharacters(in: .newlines) }
            open = true
        }
        return out
    }

    /// Testo da mettere nel campo della domanda di seguito. Le citazioni restano per lettera (i nomi non
    /// tornano ai modelli, vedi `VerdictNames`), scritte a parole. Entra nel limite `maxLength` (UTF-16) tenendo
    /// punti interi; solo se non ci sta neanche il primo lo si accorcia. `fallback`: frase e parola per
    /// "Risposta" nella lingua dell'interfaccia, quando quella del verdetto non è riconosciuta.
    static func question(_ section: Section, maxLength: Int,
                         fallback: (intro: String, answer: String)) -> (text: String, included: Int, total: Int, cut: Bool) {
        let words = section.language.flatMap { intros[$0] } ?? fallback
        let all = points(section.body).map { clean($0, answer: words.answer) }
        var text = words.intro + "\n"
        var included = 0
        for p in all {
            let next = text + "\n" + p
            if next.utf16.count > maxLength { break }
            text = next
            included += 1
        }
        var cut = false
        if included == 0, let first = all.first {
            cut = true
            text += "\n"
            var room = maxLength - text.utf16.count - 1
            for c in first {
                room -= String(c).utf16.count
                if room < 0 { break }
                text.append(c)
            }
            text += "…"
            included = 1
        }
        return (text, included, all.count, cut)
    }

    /// Compilata una volta sola: serve a ogni punto elaborato.
    private static let citationRegex = try? NSRegularExpression(pattern: "\\[(?:(?:Risposta|Answer) )?([A-L](?:[ \\t]*,[ \\t]*[A-L])*)\\](?!\\()")

    private static func clean(_ point: String, answer: String) -> String {
        var p = point.replacingOccurrences(of: "\\*\\*|__", with: "", options: .regularExpression)
        if let re = citationRegex {
            let out = NSMutableString(string: p)
            for m in re.matches(in: p, range: NSRange(location: 0, length: out.length)).reversed() {
                let letters = out.substring(with: m.range(at: 1)).split(separator: ",")
                    .map { "\(answer) \($0.trimmingCharacters(in: .whitespaces))" }
                out.replaceCharacters(in: m.range, with: letters.joined(separator: ", "))
            }
            p = out as String
        }
        let marked = p.range(of: "^(?:[-*+•|]|\\d{1,2}[.)][ \\t])", options: .regularExpression) != nil
        return marked ? p : "- " + p
    }
}

/// Versioni e note delle release di GitHub (usate da `UpdateCheck`).
enum ReleaseText {
    /// Confronto numerico per componenti ("0.10.0" > "0.9.1"); i suffissi come "-beta" si ignorano.
    static func isNewer(_ a: String, than b: String) -> Bool {
        let parts = { (s: String) in
            s.split(separator: "-")[0].split(separator: ".").map { Int($0.filter(\.isNumber)) ?? 0 }
        }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    /// Note della release in testo semplice per l'avviso. Toglie le parti che GitHub genera da sé
    /// (`--generate-notes`: "Full Changelog", "What's Changed", "by @utente in <link>") e i segni
    /// Markdown, che `NSAlert` mostrerebbe così come sono. Vuoto se non resta niente di utile.
    static func readableNotes(_ raw: String) -> String {
        var out: [String] = []
        for var line in raw.components(separatedBy: .newlines) {
            line = line.trimmingCharacters(in: .whitespaces)
            let lower = line.lowercased()
            if line.isEmpty || lower.contains("full changelog") || lower.hasPrefix("## what's changed")
                || lower.hasPrefix("## new contributors") || lower.contains("made their first contribution") { continue }
            // "* fix qualcosa by @utente in https://github.com/…/pull/12" → "fix qualcosa"
            if let r = line.range(of: #" by @[\w-]+ in https?://\S+$"#, options: .regularExpression) {
                line.removeSubrange(r)
            }
            line = line.replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
            line = line.replacingOccurrences(of: #"https?://\S+"#, with: "", options: .regularExpression)
            line = line.replacingOccurrences(of: #"\*\*|__|`"#, with: "", options: .regularExpression)
            line = line.replacingOccurrences(of: #"^#+\s*"#, with: "", options: .regularExpression)
            line = line.replacingOccurrences(of: #"^[*-]\s+"#, with: "• ", options: .regularExpression)
            line = line.trimmingCharacters(in: .whitespaces)
            if !line.isEmpty, line != "•" { out.append(line) }
        }
        return out.joined(separator: "\n")
    }
}

/// Regole del titolo scelto dall'utente, le stesse del motore (`PATCH /api/debates/:id`): spazi tolti ai
/// lati, niente a capo (diventano spazi), al massimo 120 caratteri UTF-16.
enum RenameTitle {
    static let maxLength = 120

    static func clean(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }
}

/// Giudice che ha davvero scritto il verdetto (`judge_used` sul messaggio del verdetto e sull'evento
/// `done`): anche una riserva della catena. Assente nelle discussioni vecchie: allora vale il giudice scelto.
struct JudgeUsed: Equatable {
    let id: String
    let label: String
    /// È anche uno dei partecipanti del dibattito.
    let participated: Bool

    /// `{id, label, participated}`; nil se manca o se id ed etichetta sono vuoti.
    init?(_ value: Any?) {
        guard let o = value as? [String: Any] else { return nil }
        let id = (o["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let label = (o["label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !id.isEmpty || !label.isEmpty else { return nil }
        self.id = id
        self.label = label.isEmpty ? id : label
        participated = o["participated"] as? Bool ?? false
    }
}
