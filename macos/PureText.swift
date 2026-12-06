// PureText.swift — funzioni pure sui testi (titoli, righe macchina, note delle release).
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
    private static let list = "\(letter)(?:(?:[ \\t]*,[ \\t]*|[ \\t]+(?:e|ed|and)[ \\t]+)\(letter)\\b)*"

    /// Sostituisce solo le citazioni riconoscibili (`[A]`, "Risposta A", "(A, C)", intestazioni di tabella):
    /// una "A" sola nel testo può essere la preposizione. Lettere sconosciute restano come sono.
    static func apply(_ text: String, names: [String: String]) -> String {
        guard !names.isEmpty else { return text }
        // Con le citazioni tra parentesi quadre il verdetto è nel formato attuale: "(B)" e "Risposta B" possono
        // essere le opzioni della domanda. Le altre forme valgono solo per i verdetti che non ne hanno.
        let quoted = "\\[(?:Risposta )?(\(list))\\](?!\\()"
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
        guard let re = try? NSRegularExpression(pattern: pattern),
              let letters = try? NSRegularExpression(pattern: "\\b\(letter)\\b") else { return text }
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
        let pattern = "^[ \\t]*(?:(?:[-+>]|\\*(?=[ \\t])|#{1,6})[ \\t]*)?[*_` \\t]*(?:\(kind.keys.joined(separator: "|")))"
            + "[ \\t]*[*_]*[ \\t]*:[ \\t]*[*_` \\t]*(\(words))(?!\\p{L})(.*)$"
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
                  let value = kind.words[ns.substring(with: m.range(at: 1)).lowercased()] else { continue }
            let rest = ns.substring(with: m.range(at: 2))
                .trimmingCharacters(in: CharacterSet(charactersIn: " \t*_`.;,:—–-"))
            // "nessuno | minori | sostanziali": il modello ha ricopiato le istruzioni, non ha scelto.
            if rest.hasPrefix("|") { continue }
            found = (i, value, rest)
        }
        guard let f = found else { return nil }
        var note = "*" + sentence(f.value) + "*"
        if !f.rest.isEmpty { note += (f.rest.hasPrefix("(") ? " " : " — ") + f.rest }
        let before = lines[..<f.line].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let after = lines[(f.line + 1)...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return ([before, note, after].filter { !$0.isEmpty }.joined(separator: "\n\n"), f.value)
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
