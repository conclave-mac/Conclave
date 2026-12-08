// Riduttore degli eventi del dibattito: applica un evento SSE del motore (o i messaggi salvati della cronologia)
// allo stato della discussione. Funzioni pure, solo Foundation: niente store, niente SwiftUI. I testi tradotti
// arrivano come parametro (`L` nell'app, l'identità nelle prove), così tests/swift/run.sh rigioca flussi veri del motore.

import Foundation

/// Round saltato: la voce non ha risposto in un round dopo quello iniziale, resta nel dibattito e rientra nel
/// successivo. Il motore lo segna col campo additivo `skipped: true` (evento `error` e messaggio salvato); le
/// discussioni salvate prima non l'hanno e si riconoscono dal testo "ha saltato questo round (<motivo>)".
enum SkippedRound {
    static func isSkipped(_ fields: [String: Any], error: String?) -> Bool {
        if let s = fields["skipped"] as? Bool { return s }
        return (error ?? "").hasPrefix("ha saltato")
    }

    /// L'errore del motore è "ha saltato questo round (<motivo>)": si mostra solo il motivo.
    static func reason(_ err: String) -> String {
        guard err.hasPrefix("ha saltato"), let open = err.firstIndex(of: "("), err.hasSuffix(")") else { return err }
        return String(err[err.index(after: open)..<err.index(before: err.endIndex)])
    }
}

/// Testo accumulato dei messaggi in corso (`delta`): ogni pezzo si aggiunge, `reset` sostituisce il testo.
/// Chiave: "discussione|turno|fase|modelId".
struct DeltaAccumulator {
    private(set) var texts: [String: String] = [:]

    static func key(_ debateId: Int, _ e: [String: Any]) -> String {
        "\(debateId)|\(e["turn"] as? Int ?? 0)|\(e["phase"] as? String ?? "")|\(e["modelId"] as? String ?? "")"
    }

    /// Aggiunge il pezzo e restituisce l'evento con `text` = tutto il testo arrivato finora.
    mutating func merge(_ e: [String: Any], debateId: Int) -> (key: String, event: [String: Any]) {
        let key = Self.key(debateId, e)
        let piece = e["text"] as? String ?? ""
        let text = (e["reset"] as? Bool == true) ? piece : (texts[key] ?? "") + piece
        texts[key] = text
        var merged = e
        merged["text"] = text
        return (key, merged)
    }

    /// Messaggio concluso (o fallito): il testo in corso non serve più. Restituisce la chiave.
    @discardableResult
    mutating func drop(_ e: [String: Any], debateId: Int) -> String {
        let key = Self.key(debateId, e)
        texts[key] = nil
        return key
    }

    mutating func removeAll() { texts = [:] }
}

struct DebateReducer {
    /// Fasi dei round: la posizione è il numero del round (0 = risposte iniziali).
    static let phaseOrder = ["initial", "critique", "revise", "final"]
    /// Ordine di visualizzazione: la ricerca sul web precede le risposte.
    static let phaseSort = ["research"] + phaseOrder
    static func sortIndex(_ phase: String) -> Int { phaseSort.firstIndex(of: phase) ?? 9 }

    static func phaseTitles(_ L: (String) -> String) -> [String: String] {
        [
            "research": L("Ricerca sul web"),
            "initial": L("Risposte iniziali"),
            "critique": L("Round 1 · Critica incrociata"),
            "revise": L("Round 2 · Revisione"),
            "final": L("Round 3 · Posizione finale"),
        ]
    }

    static func statusText(_ s: String, _ L: (String) -> String) -> String {
        switch s {
        case "done": return L("Concluso")
        case "failed": return L("Non riuscito")
        case "cancelled": return L("Annullato")
        case "interrupted": return L("Interrotto (motore riavviato)")
        case "running": return L("Dibattito in corso…")
        default: return s
        }
    }

    /// Traduzione dei testi mostrati (`L` nell'app; nelle prove l'identità, quindi i testi restano in italiano).
    let L: (String) -> String
    /// Testo di un errore dal codice stabile (`ErrorText.text` nell'app; nelle prove il testo del motore).
    let errorText: (_ code: String?, _ raw: String) -> String
    /// Nome di una voce del catalogo per id (nil se non è nota): ripiego per chi non è tra i partecipanti.
    let voiceLabel: (String) -> String?
    let phaseTitles: [String: String]
    private let changeNames: [String: String]
    private let trustNames: [String: String]

    init(L: @escaping (String) -> String = { $0 },
         errorText: @escaping (_ code: String?, _ raw: String) -> String = { _, raw in raw },
         voiceLabel: @escaping (String) -> String? = { _ in nil }) {
        self.L = L
        self.errorText = errorText
        self.voiceLabel = voiceLabel
        phaseTitles = Self.phaseTitles(L)
        changeNames = ["nessuno": L("nessun cambiamento"), "minori": L("cambiamenti minori"), "sostanziali": L("cambiamenti sostanziali")]
        trustNames = ["alta": L("fiducia alta"), "media": L("fiducia media"), "bassa": L("fiducia bassa")]
    }

    func statusText(_ s: String) -> String { Self.statusText(s, L) }

    // MARK: Eventi del flusso

    /// Esito di un evento per chi lo applica.
    struct Outcome: Equatable {
        /// Lo stato è cambiato e va pubblicato; false: evento ignorato, lo stato è rimasto com'era.
        var applied = false
        /// Fine del dibattito o di un turno (`done`): la cronologia va ricaricata.
        var finished = false
        /// `done` riuscito: titolo per l'avviso "verdetto pronto".
        var verdictReady: String?
    }

    /// Applica un evento del flusso (`delta` con il testo già accumulato, vedi `DeltaAccumulator`) alla discussione:
    /// al dibattito originale o al turno di seguito indicato da `turn`. `customTitle`: titolo dato dall'utente,
    /// che il titolo del `done` non sostituisce. Un evento ignorato lascia `d` com'era.
    func apply(_ e: [String: Any], to d: inout DebateState, customTitle: String? = nil, now: Date = .now) -> Outcome {
        guard let type = e["type"] as? String else { return Outcome() }
        var x = d
        let n = e["turn"] as? Int ?? 0
        var out = Outcome(applied: true)
        if type == "turn" {
            // Inizio di una domanda di seguito: di solito il turno c'è già (aggiunto all'invio).
            guard n > 0, !x.turns.contains(where: { $0.turn == n }) else { return Outcome() }
            x.turns.append(newTurn(x, n: n, question: e["question"] as? String ?? "",
                                   mode: e["mode"] as? String == "council" ? "council" : "quick", now: now))
            x.turns.sort { $0.turn < $1.turn }
        } else if n == 0 {
            // Eventi ripetuti di un dibattito originale già concluso: niente da aggiornare (né notifiche doppie).
            guard x.isRunning else { return Outcome() }
            applyEvent(type, e, to: &x, now: now)
            if type == "done" {
                if let t = e["title"] as? String { x.title = customTitle ?? t }
                out.finished = true
                if x.status == "done" { out.verdictReady = x.displayTitle }
            }
        } else {
            if !x.turns.contains(where: { $0.turn == n }) {
                // Evento "turn" perso: il turno si ricostruisce dagli eventi che seguono.
                x.turns.append(newTurn(x, n: n, question: "", mode: e["phase"] as? String == "answer" ? "quick" : "council", now: now))
                x.turns.sort { $0.turn < $1.turn }
            }
            guard let i = x.turns.firstIndex(where: { $0.turn == n }), x.turns[i].isRunning else { return Outcome() }
            applyEvent(type, e, to: &x.turns[i], now: now)
            if type == "done" {
                out.finished = true
                if x.turns[i].status == "done" { out.verdictReady = x.displayTitle }
            }
        }
        d = x
        return out
    }

    /// Turno n di una discussione, appena iniziato.
    func newTurn(_ d: DebateState, n: Int, question: String, mode: String, now: Date = .now) -> DebateState {
        var t = DebateState(id: d.id, question: question, rounds: mode == "council" ? d.rounds : nil,
                            judgeLabel: mode == "council" ? d.judgeLabel : nil, status: "running",
                            statusText: mode == "quick" ? L("Risposta in corso…") : statusText("running"), startedAt: now)
        t.turn = n
        t.mode = mode
        // Dal dibattito originale solo nomi e lettere: i ruoli del turno arrivano dal suo `start`/`_meta`.
        if mode == "council" { t.participants = d.participants.mapValues { ($0.label, $0.letter, nil) } }
        // Lettere già citate nella discussione: dibattito originale, poi i turni precedenti (il più recente vince).
        t.letterNames = d.names
        for p in d.turns where p.turn < n { t.letterNames.merge(p.names) { _, newer in newer } }
        return t
    }

    /// Applica un evento del flusso al dibattito originale o a un turno di seguito.
    func applyEvent(_ type: String, _ e: [String: Any], to d: inout DebateState, now: Date = .now) {
        switch type {
        case "start":
            Self.readParticipants(e["participants"], into: &d)
            if let r = e["rounds"] as? Int { d.rounds = r }
            if let j = e["judge"] as? String { d.judgeLabel = j }
            if let p = e["judgeParticipated"] as? Bool { d.judgeParticipated = p }
            d.statusText = statusText("running")
        case "phase":
            let phase = e["phase"] as? String ?? ""
            let note = (e["note"] as? String).map { noteText(e["note_code"] as? String, $0) }
            if phase == "verdict" { d.statusText = L("Il giudice sta valutando…"); d.judging = true; break }
            if phase == "answer" {
                if d.answer == nil { d.answer = CardState(id: "answer", title: L("Risposta rapida")) }
                d.statusText = L("Risposta in corso…")
                break
            }
            if let i = d.phases.firstIndex(where: { $0.id == phase }) {
                if let note { d.phases[i].note = note }
            } else {
                // Le voci ancora in gioco ricevono una card in attesa; la ricerca ne ha una sola.
                let active = note != nil ? [] : phase == "research" ? ["research"] : activeIds(d)
                d.phases.append(PhaseState(id: phase, title: phaseTitles[phase] ?? phase, note: note,
                                           cards: active.map { CardState(id: $0, title: title(for: $0, in: d)) },
                                           startedAt: now))
                d.phases.sort { Self.sortIndex($0.id) < Self.sortIndex($1.id) }
            }
            d.statusText = "\(phaseTitles[phase] ?? phase)…"
        case "delta":
            let phase = e["phase"] as? String ?? ""
            let modelId = e["modelId"] as? String ?? ""
            let text = e["text"] as? String ?? ""
            let model = e["model"] as? String
            if phase == "verdict" {
                if d.verdict == nil { d.verdictDraft = text.firstIndex { !$0.isWhitespace }.map { String(text[$0...]) } }
            } else if phase == "answer" {
                guard d.answer?.text == nil else { break }
                setAnswer(&d, modelId: modelId) {
                    $0.partial = text.isEmpty ? nil : text
                    $0.partialModel = model
                    // Scrive una riserva: l'errore del modello precedente non vale più.
                    if !text.isEmpty { $0.error = nil; $0.errorCode = nil }
                }
            } else {
                // Compresa la ricerca sul web, di cui arrivano i passi. Solo card ancora in attesa: un pezzo in ritardo non riapre una risposta già arrivata.
                guard let p = d.phases.first(where: { $0.id == phase }),
                      p.cards.first(where: { $0.id == modelId })?.waiting ?? true else { break }
                let shown = phase == "research" ? localizedResearchProgress(text) : text
                upsert(&d, phase: phase, modelId: modelId) { $0.partial = shown.isEmpty ? nil : shown; $0.partialModel = model }
            }
        case "message":
            let phase = e["phase"] as? String ?? ""
            let modelId = e["modelId"] as? String ?? ""
            let text = localized(e["text"] as? String ?? "")
            if phase == "verdict" {
                d.verdictDraft = nil
                d.verdict = text
                d.verdictBy = judgeName(modelId.replacingOccurrences(of: "judge:", with: ""), in: d)
                Self.applyJudgeUsed(e["judge_used"], into: &d)
                if let c = e["confidence"] as? String { d.confidence = c }
            } else if phase == "answer" {
                setAnswer(&d, modelId: modelId) {
                    $0.text = text
                    $0.partial = nil
                    $0.partialModel = nil
                    $0.error = nil
                    $0.errorCode = nil
                    $0.seconds = (e["ms"] as? Double).map { $0 / 1000 }
                    $0.usedModel = e["model"] as? String
                    $0.replaced = e["replaced"] as? String
                }
            } else {
                upsert(&d, phase: phase, modelId: modelId) {
                    $0.text = text
                    $0.partial = nil
                    $0.partialModel = nil
                    $0.error = nil
                    $0.errorCode = nil
                    $0.seconds = (e["ms"] as? Double).map { $0 / 1000 }
                    $0.usedModel = e["model"] as? String
                    $0.replaced = e["replaced"] as? String
                }
            }
        case "error":
            let phase = e["phase"] as? String ?? ""
            let modelId = e["modelId"] as? String ?? ""
            let error = e["error"] as? String ?? L("errore")
            let code = e["error_code"] as? String
            if phase == "verdict" {
                d.verdictDraft = nil
                d.statusText = L("Giudice non disponibile, provo un altro modello…")
            } else if phase == "answer" {
                setAnswer(&d, modelId: modelId) { $0.error = error; $0.errorCode = code; $0.partial = nil; $0.partialModel = nil }
            } else {
                upsert(&d, phase: phase, modelId: modelId) {
                    $0.error = error
                    $0.errorCode = code
                    $0.skipped = SkippedRound.isSkipped(e, error: error)
                    $0.partial = nil
                    $0.partialModel = nil
                }
            }
        case "done":
            let status = e["status"] as? String ?? "done"
            d.status = status
            d.judging = false
            d.finishedAt = now
            if let c = e["confidence"] as? String { d.confidence = c }
            Self.applyJudgeUsed(e["judge_used"], into: &d)
            Self.clearPartials(&d)
            let failure = (e["error"] as? String).map { errorText(e["error_code"] as? String, $0) }
            d.statusText = status == "done" ? statusText("done") : (failure ?? statusText(status))
        default:
            break
        }
    }

    /// Toglie i testi a metà (fine del turno: annullato o fallito).
    static func clearPartials(_ d: inout DebateState) {
        d.verdictDraft = nil
        for i in d.phases.indices { for j in d.phases[i].cards.indices { d.phases[i].cards[j].partial = nil; d.phases[i].cards[j].partialModel = nil } }
        d.answer?.partial = nil
        d.answer?.partialModel = nil
    }

    /// Aggiorna la risposta rapida del turno; il titolo dice chi ha risposto.
    func setAnswer(_ d: inout DebateState, modelId: String, _ change: (inout CardState) -> Void) {
        let id = modelId.replacingOccurrences(of: "judge:", with: "")
        var card = d.answer ?? CardState(id: "answer", title: L("Risposta rapida"))
        if !id.isEmpty { card.title = String(format: L("Risposta rapida · %@"), judgeName(id, in: d)) }
        change(&card)
        // Il risponditore cita i membri come il verdetto, [A]: il nome lo mette l'app (il testo non torna al motore).
        if let text = card.text { card.text = VerdictNames.apply(text, names: d.letterNames, bracketsOnly: true) }
        d.answer = card
    }

    /// Nome leggibile del giudice: "Claude", oppure il nome della voce.
    func judgeName(_ id: String, in d: DebateState) -> String {
        if id == "claude" { return "Claude" }
        return d.participants[id]?.label ?? voiceLabel(id) ?? id
    }

    /// Nome del giudice nell'intestazione: "Claude Sonnet" (o solo "Claude" senza modello), altrimenti la voce.
    func judgeLabel(_ id: String, claudeModel: String?) -> String {
        if id == "claude" { return claudeModel.map { "Claude \($0.capitalized)" } ?? "Claude" }
        return voiceLabel(id) ?? id
    }

    func activeIds(_ d: DebateState) -> [String] {
        // In gioco = partecipanti che non sono stati esclusi (errore definitivo nella fase iniziale).
        let excluded = Set(d.phases.first { $0.id == "initial" }?.cards.filter { $0.error != nil }.map(\.id) ?? [])
        return d.participants.keys.sorted { (d.participants[$0]?.letter ?? "") < (d.participants[$1]?.letter ?? "") }
            .filter { !excluded.contains($0) }
    }

    func title(for modelId: String, in d: DebateState) -> String {
        if modelId == "research" { return L("Ricerca sul web") }
        if modelId.hasPrefix("research:") {
            let id = String(modelId.dropFirst(9))
            let name = id == "claude" ? "Claude" : d.participants[id]?.label ?? voiceLabel(id) ?? id
            return String(format: L("Ricerca sul web · %@"), name)
        }
        if let p = d.participants[modelId] { return p.letter.isEmpty ? p.label : String(format: L("%@ · Risposta %@"), p.label, p.letter) }
        return voiceLabel(modelId) ?? modelId
    }

    func upsert(_ d: inout DebateState, phase: String, modelId: String, _ change: (inout CardState) -> Void) {
        var pi = d.phases.firstIndex { $0.id == phase }
        if pi == nil {
            d.phases.append(PhaseState(id: phase, title: phaseTitles[phase] ?? phase, note: nil, cards: []))
            pi = d.phases.count - 1
        }
        var ci = d.phases[pi!].cards.firstIndex { $0.id == modelId }
        if ci == nil, phase == "research" {
            // La card in attesa della ricerca ("research") lascia il posto all'esito di chi l'ha fatta.
            d.phases[pi!].cards.removeAll { $0.waiting }
        }
        if ci == nil {
            d.phases[pi!].cards.append(CardState(id: modelId, title: title(for: modelId, in: d)))
            ci = d.phases[pi!].cards.count - 1
        }
        let before = d.phases[pi!].cards[ci!].text
        change(&d.phases[pi!].cards[ci!])
        if let kind: MachineLine.Kind = phase == "revise" ? .changes : phase == "final" ? .trust : nil {
            readMachineLine(&d.phases[pi!].cards[ci!], kind: kind, previous: before)
        }
        d.phases.sort { Self.sortIndex($0.id) < Self.sortIndex($1.id) }
    }

    /// Riga macchina di una risposta appena arrivata: nella card diventa una frase (anche in copia,
    /// esportazione e VoiceOver, che leggono `text`) e il valore resta a parte per il riassunto.
    func readMachineLine(_ card: inout CardState, kind: MachineLine.Kind, previous: String?) {
        card.machineKind = kind
        guard card.text != previous, let text = card.text else { return }
        let r = MachineLine.rewrite(text, kind: kind) { value in
            kind == .changes ? String(format: L("Dopo le critiche: %@"), changeNames[value] ?? value)
                : String(format: L("Il modello dichiara %@"), trustNames[value] ?? value)
        }
        card.machineValue = r?.value ?? MachineLine.value(text, keys: kind.keys.joined(separator: "|"), map: kind.words)
        if let r { card.text = r.text }
    }

    /// Partecipanti `[{id, label, letter, role?}]` dell'evento `start` e del messaggio `_meta`.
    /// Il ruolo si riscrive sempre: un turno del consiglio non eredita quelli della discussione.
    static func readParticipants(_ value: Any?, into d: inout DebateState) {
        let list = value as? [[String: Any]] ?? []
        // Un turno del consiglio parte con i nomi del dibattito originale: chi non vi partecipa va tolto,
        // altrimenti la sua vecchia lettera si sovrappone a quelle nuove.
        if !list.isEmpty { d.participants = [:] }
        for p in list {
            guard let id = p["id"] as? String else { continue }
            let role = (p["role"] as? String).flatMap { ["devil", "checker"].contains($0) ? $0 : nil }
            d.participants[id] = (p["label"] as? String ?? id, p["letter"] as? String ?? "", role)
            if p["judge"] as? Bool == true { d.judgeParticipated = true }
        }
    }

    /// `judge_used` del verdetto (messaggio o evento `done`): il nome nell'intestazione diventa quello del
    /// giudice che ha scritto davvero, anche se è una riserva. Assente: resta il comportamento di prima.
    static func applyJudgeUsed(_ value: Any?, into d: inout DebateState) {
        guard let j = JudgeUsed(value) else { return }
        d.verdictJudge = j
        d.verdictBy = j.label
    }

    // MARK: Cronologia (GET /api/debates/:id)

    /// true se il turno ha almeno una risposta o un verdetto.
    static func hasResult(_ msgs: [[String: Any]]) -> Bool {
        msgs.contains { m in
            let mid = m["model_id"] as? String ?? ""
            return !mid.hasPrefix("_") && (m["content"] as? String).map { !$0.isEmpty } == true
        }
    }

    /// Partecipanti, opzioni del turno e allegati dai messaggi tecnici (`_meta`, `_attachments`, `_user`).
    /// `attachments`: lettura dei metadati degli allegati (dipende dai tipi dell'app; nil = si ignorano).
    func readMeta(_ msgs: [[String: Any]], into d: inout DebateState, attachments: (([[String: Any]]) -> [AttachmentMeta])? = nil) {
        for m in msgs {
            let mid = m["model_id"] as? String ?? ""
            let content = m["content"] as? String ?? ""
            switch mid {
            case "_user":
                d.question = content
            case "_meta":
                guard let c = content.data(using: .utf8), let v = try? JSONSerialization.jsonObject(with: c) else { continue }
                if v is [Any] {
                    Self.readParticipants(v, into: &d)
                } else if let o = v as? [String: Any], d.turn > 0 {
                    // Opzioni della domanda di seguito: {"mode","rounds","judge","webSearch"}.
                    d.mode = o["mode"] as? String == "council" ? "council" : "quick"
                    d.webSearch = o["webSearch"] as? Bool ?? false
                    if d.mode == "council" {
                        if d.isRunning { d.statusText = statusText("running") }
                        if let r = o["rounds"] as? Int { d.rounds = r }
                        if let jid = o["judge"] as? String { d.judgeLabel = judgeLabel(jid, claudeModel: nil) }
                    } else {
                        d.rounds = nil
                        d.judgeLabel = nil
                        d.statusText = d.isRunning ? L("Risposta in corso…") : d.statusText
                    }
                }
            case "_attachments":
                guard let attachments, let c = content.data(using: .utf8),
                      let list = try? JSONSerialization.jsonObject(with: c) as? [[String: Any]] else { continue }
                d.attachments = attachments(list)
            default:
                break
            }
        }
    }

    /// Riempie un turno (o il dibattito originale) con i messaggi salvati.
    func fill(_ d: inout DebateState, _ msgs: [[String: Any]], onlyHeader: Bool = false,
              attachments: (([[String: Any]]) -> [AttachmentMeta])? = nil) {
        readMeta(msgs, into: &d, attachments: attachments)
        if onlyHeader { return }
        for m in msgs {
            let mid = m["model_id"] as? String ?? ""
            let phase = m["phase"] as? String ?? ""
            if ["_meta", "_attachments", "_user"].contains(mid) { continue }
            if mid == "_note" {
                // Il codice della nota sta in `error_code` della riga `_note` (vedi `orchestrator.ts`).
                let note = (m["content"] as? String).map { noteText(m["error_code"] as? String, $0) }
                if let i = d.phases.firstIndex(where: { $0.id == phase }) { d.phases[i].note = note }
                else { d.phases.append(PhaseState(id: phase, title: phaseTitles[phase] ?? phase, note: note, cards: [])) }
                continue
            }
            let change: (inout CardState) -> Void = {
                $0.text = (m["content"] as? String).map(localized)
                $0.error = m["error"] as? String
                $0.errorCode = m["error_code"] as? String
                $0.skipped = SkippedRound.isSkipped(m, error: $0.error)
                $0.seconds = (m["ms"] as? Double).map { $0 / 1000 }
                $0.usedModel = m["model_used"] as? String
                $0.replaced = m["replaced"] as? String
            }
            if phase == "verdict" {
                if let v = m["content"] as? String {
                    d.verdictBy = judgeName(mid.replacingOccurrences(of: "judge:", with: ""), in: d)
                    Self.applyJudgeUsed(m["judge_used"], into: &d)
                    // Il verdetto del dibattito originale arriva da `debates.verdict`.
                    if d.turn > 0 { d.verdict = localized(v) }
                    if let c = m["confidence"] as? String { d.confidence = c }
                }
                continue
            }
            if phase == "answer" {
                setAnswer(&d, modelId: mid, change)
                continue
            }
            upsert(&d, phase: phase, modelId: mid, change)
        }
        d.phases.sort { Self.sortIndex($0.id) < Self.sortIndex($1.id) }
    }
}

// MARK: Testi del motore con codici o formati fissi
extension DebateReducer {
    /// Nota di fase dal suo codice (`note_code`, oppure `error_code` della riga `_note`); senza codice noto, il testo del motore.
    func noteText(_ code: String?, _ raw: String) -> String {
        switch code {
        case "research_unavailable": return L("Ricerca sul web non disponibile: serve Claude oppure una chiave Groq con GPT-OSS.")
        case "rounds_skipped_single": return L("Round saltati: ha risposto un solo modello, non c'è nessuno con cui discutere.")
        case "round3_skipped": return L("Round 3 saltato: nessun partecipante ha cambiato posizione.")
        default: return raw
        }
    }

    static let truncationMark = "[…risposta troncata dal limite di lunghezza]"

    /// Testi fissi che il motore aggiunge alle risposte e al verdetto (avviso di troncatura, titoli "Fonti"):
    /// si traducono solo se sono righe intere identiche, il resto del testo non si tocca.
    func localized(_ text: String) -> String {
        guard text.contains(Self.truncationMark) || text.contains("## Fonti") else { return text }
        return text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            switch line {
            case Substring(Self.truncationMark): return L(Self.truncationMark)
            case "## Fonti": return "## " + L("Fonti")
            case "## Fonti del dossier": return "## " + L("Fonti del dossier")
            default: return String(line)
            }
        }.joined(separator: "\n")
    }

    /// Passi della ricerca sul web (testo mostrato mentre lavora, scritto da `research.ts`: `progressText`).
    /// Si traducono le parti fisse di ogni riga; una riga dal formato inatteso resta com'è.
    func localizedResearchProgress(_ text: String) -> String {
        guard text.contains("**Passi della ricerca**") else { return text }
        let failed = " — non riuscita"
        return text.split(separator: "\n", omittingEmptySubsequences: false).map { sub -> String in
            var line = String(sub)
            if line == "**Passi della ricerca**" { return "**" + L("Passi della ricerca") + "**" }
            if line.hasPrefix("- …altri "), line.hasSuffix(" passi prima"),
               let n = Int(line.dropFirst("- …altri ".count).dropLast(" passi prima".count)) {
                return String(format: L("- …altri %d passi prima"), n)
            }
            var fail = ""
            if line.hasSuffix(failed) { line.removeLast(failed.count); fail = " — " + L("non riuscita") }
            if line.hasPrefix("- Pagina aperta: ") { return L("- Pagina aperta: ") + line.dropFirst("- Pagina aperta: ".count) + fail }
            if line.hasPrefix("- Ricerca: «"), let close = line.range(of: "»", options: .backwards) {
                let query = line[line.index(line.startIndex, offsetBy: "- Ricerca: «".count)..<close.lowerBound]
                var rest = String(line[close.upperBound...])
                if rest.hasPrefix(" — 1 fonte: ") { rest = " — " + L("1 fonte") + ": " + rest.dropFirst(" — 1 fonte: ".count) }
                else if rest.hasPrefix(" — "), let r = rest.range(of: " fonti: "), let n = Int(rest[rest.index(rest.startIndex, offsetBy: 3)..<r.lowerBound]) {
                    rest = " — " + String(format: L("%d fonti"), n) + ": " + rest[r.upperBound...]
                }
                return L("- Ricerca: ") + "«" + query + "»" + rest + fail
            }
            return String(sub)
        }.joined(separator: "\n")
    }
}
