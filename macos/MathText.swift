// MathText.swift — formule nel testo dei modelli: riconoscimento dei delimitatori LaTeX e resa
// in testo Unicode (accessibilità e ripiego quando la composizione tipografica non riesce, vedi
// MathView.swift). Solo Foundation: lo compilano anche le prove in tests/swift/run.sh.

import Foundation

// MARK: - Formule dentro il testo

struct InlineMath: Equatable {
    var latex: String    // senza delimitatori
    var raw: String      // com'era scritta
}

/// Primo carattere (area privata) usato come segnaposto: la formula i-esima è `mathPlaceholderBase + i`.
let mathPlaceholderBase: UInt32 = 0xF0000

/// Toglie dal testo le formule `\(…\)`, `$…$`, `\[…\]` e `$$…$$` (mai dentro il codice) e mette al loro
/// posto un segnaposto: così `AttributedString(markdown:)` non le scambia per sequenze di escape.
/// Un delimitatore non chiuso (risposta in arrivo) resta testo.
func extractInlineMath(_ source: String) -> (text: String, formulas: [InlineMath]) {
    guard source.contains("$") || source.contains("\\") else { return (source, []) }
    let c = Array(source)
    var out = ""
    var formulas: [InlineMath] = []
    var i = 0
    // Chiusure già cercate e non trovate: senza, un testo pieno di aperture sarebbe quadratico.
    var missing: Set<String> = []

    // Lo stesso per `\)` e `\]`: fin dove si è già cercato senza trovarle.
    var scanned: [Character: Int] = [:]

    func add(_ latex: String, _ range: Range<Int>) -> Bool {
        let body = latex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, body.count <= 2000, formulas.count < 2000,
              let mark = Unicode.Scalar(mathPlaceholderBase + UInt32(formulas.count)) else { return false }
        formulas.append(InlineMath(latex: body, raw: String(c[range])))
        out.unicodeScalars.append(mark)
        i = range.upperBound
        return true
    }
    func copy(_ n: Int) {
        let end = min(i + n, c.count)
        out += String(c[i..<end])
        i = end
    }
    /// Posizione di `\)` o `\]`; si ferma a una riga vuota.
    func closing(_ ch: Character, from: Int) -> Int? {
        var j = max(from, scanned[ch] ?? 0)
        while j + 1 < c.count, j - from <= 2000 {
            if c[j] == "\\" {
                if c[j + 1] == ch { return j }
                j += 2
                continue
            }
            if c[j] == "\n", c[j + 1] == "\n" { break }
            j += 1
        }
        // Il paragrafo successivo si cerca da capo: ci si ferma prima della riga vuota.
        scanned[ch] = j
        return nil
    }
    func closingDoubleDollar(from: Int) -> Int? {
        var j = from
        while j + 1 < c.count, j - from <= 2000 {
            if c[j] == "\\" { j += 2; continue }
            if c[j] == "$", c[j + 1] == "$" { return j }
            if c[j] == "\n", c[j + 1] == "\n" { return nil }
            j += 1
        }
        return nil
    }
    /// Regola rigida per il dollaro singolo, perché la valuta ("$5", "5 $") non diventi formula.
    func closingDollar(open: Int) -> Int? {
        let start = open + 1
        if open > 0, c[open - 1].isLetter || c[open - 1].isNumber { return nil }
        guard start < c.count, !c[start].isWhitespace, c[start] != "$" else { return nil }
        var j = start
        while j < c.count, j - start <= 300 {
            if c[j] == "\n" || c[j] == "`" { return nil }
            if c[j] == "\\" { j += 2; continue }
            if c[j] == "$" { break }
            j += 1
        }
        guard j < c.count, c[j] == "$", j > start, !c[j - 1].isWhitespace else { return nil }
        if j + 1 < c.count, c[j + 1].isLetter || c[j + 1].isNumber || c[j + 1] == "$" { return nil }
        // Se comincia con una cifra vale solo se è chiaramente una formula ("$2x$", "$2 \\pi$").
        if c[start].isNumber {
            let body = c[start..<j]
            if body.contains(where: \.isWhitespace), !body.contains(where: { $0 == "\\" || $0 == "^" || $0 == "_" }) { return nil }
        }
        return j
    }

    while i < c.count {
        switch c[i] {
        case "`":
            var n = 0
            while i + n < c.count, c[i + n] == "`" { n += 1 }
            var j = i + n
            var end: Int?
            if !missing.contains("`\(n)") {
                while j < c.count {
                    if c[j] != "`" { j += 1; continue }
                    var m = 0
                    while j + m < c.count, c[j + m] == "`" { m += 1 }
                    if m == n { end = j + m; break }
                    j += m
                }
                if end == nil { missing.insert("`\(n)") }
            }
            copy((end ?? i + n) - i)
        case "\\":
            let next: Character? = i + 1 < c.count ? c[i + 1] : nil
            if next == "(" || next == "[" {
                let close: Character = next == "(" ? ")" : "]"
                if let j = closing(close, from: i + 2) {
                    let body = String(c[(i + 2)..<j])
                    // "\[1\]" in mezzo a una frase è un rimando tra parentesi quadre, non una formula.
                    if next == "(" || looksLikeMath(body), add(body, i..<(j + 2)) { continue }
                }
            }
            copy(2)
        case "$":
            if i + 1 < c.count, c[i + 1] == "$" {
                if let j = closingDoubleDollar(from: i + 2), add(String(c[(i + 2)..<j]), i..<(j + 2)) { continue }
                copy(2)
            } else if let j = closingDollar(open: i), add(String(c[(i + 1)..<j]), i..<(j + 1)) {
                continue
            } else {
                copy(1)
            }
        default:
            copy(1)
        }
    }
    return (out, formulas)
}

private func looksLikeMath(_ s: String) -> Bool {
    s.contains { "\\^_=+<>".contains($0) }
}

// MARK: - LaTeX → testo Unicode

/// Resa leggibile di una formula senza tipografia: lettere greche e operatori Unicode, apici e
/// pedici quando esistono. I comandi sconosciuti restano col loro nome. Mai in errore.
func latexToUnicode(_ latex: String) -> String {
    var parser = LatexText(chars: Array(latex.prefix(4000)))
    let out = parser.sequence(until: nil, depth: 0)
    return out.split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

private struct LatexText {
    let chars: [Character]
    var i = 0

    init(chars: [Character]) { self.chars = chars }

    mutating func sequence(until end: Character?, depth: Int) -> String {
        var out = ""
        while i < chars.count {
            let ch = chars[i]
            if ch == end { i += 1; break }
            switch ch {
            case "^", "_":
                i += 1
                let arg = argument(depth: depth)
                while out.last == " " { out.removeLast() }
                out += Self.script(arg, superscript: ch == "^")
            default:
                out += atom(depth: depth)
            }
        }
        return out
    }

    /// Un carattere, un gruppo `{…}` o un comando con i suoi argomenti.
    private mutating func atom(depth: Int) -> String {
        guard i < chars.count else { return "" }
        let ch = chars[i]
        i += 1
        switch ch {
        case "{": return depth < 30 ? sequence(until: "}", depth: depth + 1) : ""
        case "}": return ""
        case "\\": return command(depth: depth)
        case "~", "&": return " "
        case "'": return "′"
        case "-": return "−"
        default: return String(ch)
        }
    }

    private mutating func argument(depth: Int) -> String {
        while i < chars.count, chars[i].isWhitespace { i += 1 }
        guard depth < 30 else { i = chars.count; return "" }
        return atom(depth: depth + 1)
    }

    /// Testo di `{…}` così com'è (`\text{…}`, nomi di ambienti).
    private mutating func verbatim() -> String {
        while i < chars.count, chars[i] == " " { i += 1 }
        guard i < chars.count, chars[i] == "{" else { return "" }
        i += 1
        var out = "", level = 0
        while i < chars.count {
            let ch = chars[i]
            i += 1
            if ch == "{" { level += 1; continue }
            if ch == "}" { if level == 0 { break }; level -= 1; continue }
            if ch == "\\" || ch == "$" { continue }
            out.append(ch)
        }
        return out
    }

    private mutating func command(depth: Int) -> String {
        guard i < chars.count else { return "" }
        var name = ""
        while i < chars.count, chars[i].isASCII, chars[i].isLetter { name.append(chars[i]); i += 1 }
        if name.isEmpty {
            let ch = chars[i]
            i += 1
            switch ch {
            case "\\": return "; "
            case ",", ";", ":", " ": return " "
            case "!": return ""
            case "|": return "‖"
            default: return String(ch)
            }
        }
        if let symbol = Self.symbols[name] {
            // Gli operatori restano staccati anche se scritti attaccati ("x\\to0").
            return Self.spaced.contains(name) ? " \(symbol) " : symbol
        }
        switch name {
        case "frac", "dfrac", "tfrac", "cfrac":
            let a = argument(depth: depth), b = argument(depth: depth)
            return Self.grouped(a) + "/" + Self.grouped(b)
        case "binom":
            let a = argument(depth: depth), b = argument(depth: depth)
            return "C(\(a), \(b))"
        case "sqrt":
            var index = ""
            if i < chars.count, chars[i] == "[" { i += 1; index = sequence(until: "]", depth: depth + 1) }
            let radicand = Self.grouped(argument(depth: depth))
            if index.isEmpty { return "√" + radicand }
            return Self.script(index, superscript: true) + "√" + radicand
        case "text", "textrm", "textbf", "textit", "mathrm", "mathbf", "mathit", "mathsf", "mathtt", "operatorname", "mbox", "boldsymbol":
            return verbatim()
        case "mathbb":
            return String(argument(depth: depth).map { Self.blackboard[$0] ?? $0 })
        case "mathcal", "boxed":
            return argument(depth: depth)
        case "vec", "hat", "bar", "overline", "tilde", "dot", "ddot":
            let marks = ["vec": "\u{20D7}", "hat": "\u{0302}", "bar": "\u{0304}", "overline": "\u{0305}",
                         "tilde": "\u{0303}", "dot": "\u{0307}", "ddot": "\u{0308}"]
            let mark = marks[name] ?? ""
            return argument(depth: depth).map { String($0) + mark }.joined()
        case "left", "right", "big", "Big", "bigg", "Bigg", "bigl", "bigr", "Bigl", "Bigr":
            // Il delimitatore segue da sé; "\\left." è un delimitatore invisibile.
            if i < chars.count, chars[i] == "." { i += 1 }
            return ""
        case "begin", "end":
            let environment = verbatim()
            if environment == "array", name == "begin" { _ = verbatim() }
            return " "
        case "quad", "qquad": return "  "
        case "displaystyle", "textstyle", "limits", "nolimits": return ""
        default: return name
        }
    }

    /// Numeratori, denominatori e radicandi composti tra parentesi.
    private static func grouped(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespaces)
        let simple = t.allSatisfy { $0.isLetter || $0.isNumber || $0 == "." || $0 == "′" || superscripts.values.contains($0) }
        return simple || (t.hasPrefix("(") && t.hasSuffix(")")) ? t : "(\(t))"
    }

    private static func script(_ arg: String, superscript: Bool) -> String {
        let t = arg.filter { !$0.isWhitespace }
        if t.isEmpty { return "" }
        if superscript, t.allSatisfy({ $0 == "′" || $0 == "∘" }) { return t.replacingOccurrences(of: "∘", with: "°") }
        let table = superscript ? superscripts : subscripts
        let mapped = t.compactMap { table[$0] }
        if mapped.count == t.count { return String(mapped) }
        let mark = superscript ? "^" : "_"
        let full = arg.trimmingCharacters(in: .whitespaces)
        if full.count == 1 || (full.hasPrefix("(") && full.hasSuffix(")")) { return mark + full }
        return "\(mark)(\(full))"
    }

    private static let superscripts: [Character: Character] = [
        "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹",
        "+": "⁺", "−": "⁻", "-": "⁻", "=": "⁼", "(": "⁽", ")": "⁾",
        "a": "ᵃ", "b": "ᵇ", "c": "ᶜ", "d": "ᵈ", "e": "ᵉ", "k": "ᵏ", "m": "ᵐ", "n": "ⁿ", "i": "ⁱ", "x": "ˣ", "y": "ʸ", "t": "ᵗ", "T": "ᵀ",
    ]

    private static let subscripts: [Character: Character] = [
        "0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄", "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉",
        "+": "₊", "−": "₋", "-": "₋", "=": "₌", "(": "₍", ")": "₎",
        "a": "ₐ", "e": "ₑ", "i": "ᵢ", "j": "ⱼ", "k": "ₖ", "m": "ₘ", "n": "ₙ", "o": "ₒ", "r": "ᵣ", "t": "ₜ", "x": "ₓ",
    ]

    private static let blackboard: [Character: Character] = ["R": "ℝ", "N": "ℕ", "Z": "ℤ", "Q": "ℚ", "C": "ℂ", "P": "ℙ", "E": "𝔼"]

    private static let spaced: Set<String> = [
        "to", "rightarrow", "leftarrow", "Rightarrow", "Leftrightarrow", "implies", "iff", "mapsto", "longrightarrow",
        "le", "leq", "ge", "geq", "ne", "neq", "approx", "equiv", "sim", "simeq", "propto", "in", "notin",
        "subset", "subseteq", "pm", "mp", "times", "div", "cdot", "cup", "cap", "setminus", "land", "lor",
    ]

    private static let symbols: [String: String] = [
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ε", "varepsilon": "ε", "zeta": "ζ",
        "eta": "η", "theta": "θ", "vartheta": "ϑ", "iota": "ι", "kappa": "κ", "lambda": "λ", "mu": "μ", "nu": "ν",
        "xi": "ξ", "pi": "π", "rho": "ρ", "sigma": "σ", "tau": "τ", "upsilon": "υ", "phi": "φ", "varphi": "φ",
        "chi": "χ", "psi": "ψ", "omega": "ω",
        "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ", "Xi": "Ξ", "Pi": "Π", "Sigma": "Σ",
        "Upsilon": "Υ", "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω",
        "sum": "∑", "prod": "∏", "int": "∫", "iint": "∬", "oint": "∮", "partial": "∂", "nabla": "∇",
        "infty": "∞", "to": "→", "rightarrow": "→", "longrightarrow": "⟶", "leftarrow": "←", "Rightarrow": "⇒",
        "Leftrightarrow": "⇔", "implies": "⟹", "iff": "⟺", "mapsto": "↦",
        "le": "≤", "leq": "≤", "ge": "≥", "geq": "≥", "ne": "≠", "neq": "≠", "approx": "≈", "equiv": "≡",
        "sim": "∼", "simeq": "≃", "propto": "∝", "ll": "≪", "gg": "≫",
        "pm": "±", "mp": "∓", "times": "×", "div": "÷", "cdot": "·", "ast": "∗", "circ": "∘", "bullet": "•",
        "oplus": "⊕", "otimes": "⊗",
        "in": "∈", "notin": "∉", "ni": "∋", "subset": "⊂", "subseteq": "⊆", "supset": "⊃", "supseteq": "⊇",
        "cup": "∪", "cap": "∩", "setminus": "∖", "emptyset": "∅", "varnothing": "∅", "forall": "∀",
        "exists": "∃", "neg": "¬", "land": "∧", "wedge": "∧", "lor": "∨", "vee": "∨",
        "dots": "…", "ldots": "…", "cdots": "⋯", "vdots": "⋮", "ddots": "⋱",
        "prime": "′", "degree": "°", "angle": "∠", "perp": "⊥", "parallel": "∥", "hbar": "ℏ", "ell": "ℓ",
        "Re": "ℜ", "Im": "ℑ", "aleph": "ℵ",
        "langle": "⟨", "rangle": "⟩", "lfloor": "⌊", "rfloor": "⌋", "lceil": "⌈", "rceil": "⌉",
        "lvert": "|", "rvert": "|", "mid": "|", "vert": "|", "lVert": "‖", "rVert": "‖", "Vert": "‖",
        "lbrace": "{", "rbrace": "}",
    ]
}
