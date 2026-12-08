import SwiftUI
import AppKit

// DebateView: logica di scorrimento, posizione di lettura, rotore di accessibilità e schede con risposta.

extension DebateView {
    static let endID = "debate-end"

    /// Card con una risposta arrivata, con una chiave unica nella discussione (turno, fase, voce).
    struct AnsweredCard: Equatable {
        let key: String
        let title: String
    }

    var answeredCards: [AnsweredCard] {
        func cards(_ phases: [PhaseState], _ prefix: String) -> [AnsweredCard] {
            phases.flatMap { p in
                p.cards.filter { $0.text != nil && !p.id.hasPrefix("research") }
                    .map { AnsweredCard(key: "\(prefix)\(p.id)/\($0.id)", title: $0.title) }
            }
        }
        var all = cards(debate.phases, "")
        for t in debate.turns {
            all += cards(t.phases, "turn-\(t.turn)-")
            if let a = t.answer, a.text != nil { all.append(AnsweredCard(key: "turn-\(t.turn)-answer", title: a.title)) }
        }
        return all
    }

    /// Voci del rotore "Fasi": id della riga nella pila pigra ed etichetta letta da VoiceOver.
    var rotorTargets: [(id: String, label: String)] {
        var all = debate.phases.map { (id: "phase-\($0.id)", label: rotorTitle($0)) }
        if debate.verdict != nil || (debate.isRunning && debate.judging) { all.append((id: "phase-verdict", label: L("Verdetto"))) }
        for t in debate.turns {
            let n = t.turn
            all.append((id: "turn-\(n)-question", label: String(format: L("Domanda di seguito %d"), n)))
            all += t.phases.map { (id: "turn-\(n)-phase-\($0.id)", label: rotorTitle($0)) }
            if t.answer != nil { all.append((id: "turn-\(n)-answer", label: String(format: L("Risposta alla domanda di seguito %d"), n))) }
            if t.verdict != nil || (t.isRunning && t.judging) {
                all.append((id: "turn-\(n)-verdict", label: String(format: L("Verdetto della domanda di seguito %d"), n)))
            }
        }
        return all
    }

    func rotorTitle(_ p: PhaseState) -> String {
        p.id == "research" ? (CouncilStore.phaseNames[p.id] ?? p.title) : compactTitle(p)
    }

    struct ScrollMetrics: Equatable {
        var offset: CGFloat
        var distance: CGFloat
        var height: CGFloat
        /// La parte visibile va oltre la fine del contenuto.
        var overshoot: Bool
        var viewport: CGFloat
        var atTop: Bool
    }

    // MARK: Posizione di lettura

    /// Come lo snapshot della chat di Claude: agganciati in fondo, oppure la riga che attraversa il
    /// bordo superiore e di quanto è già scorsa (`anchorKey`, `anchorOffsetPx`).
    func saveReading() {
        // Ripristino non ancora finito: la posizione salvata resta quella di prima (le metriche e le
        // righe registrate non dicono ancora dove si è davvero).
        if reading.restoreTask != nil { reading.cancelRestore(); return }
        guard debate.verdict != nil || !debate.phases.isEmpty, !reading.rows.isEmpty else { return }
        if reading.atBottom {
            ReadingPositions.save(debate.id, ReadingPositions.Snapshot(pinned: true))
            return
        }
        // `scrollTo(id, anchor: y)` allinea il punto `y` della riga allo stesso punto della vista: la
        // riga torna dov'era se y = minY / (vista − altezza). Si prende la riga più in alto per cui y
        // cade tra 0 e 1 (quella che attraversa il bordo se è più alta della vista, altrimenti la prima
        // tutta visibile): equivale ad `anchorKey` + `anchorOffsetPx` di Claude.
        let v = reading.viewport
        let anchor = reading.rows.sorted { $0.value.minY < $1.value.minY }.lazy.compactMap { row -> (String, CGFloat)? in
            let span = v - row.value.height
            guard abs(span) > 1 else { return row.value.minY.magnitude <= 1 ? (row.key, 0) : nil }
            let y = row.value.minY / span
            return (0...1).contains(y) ? (row.key, y) : nil
        }.first
        guard !reading.atTop, let (key, y) = anchor else {
            ReadingPositions.forget(debate.id)   // in cima: si riapre come sempre, dall'inizio
            return
        }
        ReadingPositions.save(debate.id, ReadingPositions.Snapshot(pinned: false, key: key, anchorY: y,
                                                                    fallback: phaseRowID(of: key)))
    }

    /// Riapertura: in fondo se si era in fondo, altrimenti sulla riga salvata. Le righe di card
    /// dipendono dalle colonne e dalle fasi aperte (in memoria): se la riga non c'è più si va
    /// all'intestazione della sua fase. Come Claude, si rinuncia se l'utente scorre nel frattempo.
    func restoreReading(_ proxy: ScrollViewProxy) {
        let saved = ReadingPositions.load(debate.id)
        // Discussione in corso senza una posizione salvata più in alto: si apre in fondo e si segue.
        // Vale anche per una domanda di seguito in corso: `debate.isRunning` è lo stato del dibattito originale.
        guard let snap = saved ?? (debate.isRunning || runningTurn != nil ? ReadingPositions.Snapshot(pinned: true) : nil) else { return }
        reading.userMoved = false
        if snap.pinned {
            pinned = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                jumpToEnd(proxy)
            }
            return
        }
        pinned = false
        reading.restoreTask = Task { @MainActor in
            defer { reading.restoreTask = nil }
            // Serve la larghezza della colonna: decide le card per riga e quindi gli id delle righe.
            for _ in 0..<20 where contentWidth == 0 { try? await Task.sleep(for: .milliseconds(25)) }
            guard !Task.isCancelled else { return }
            // Gli spostamenti dell'assestamento iniziale non sono dell'utente: non annullano il ripristino.
            programmaticUntil = Date().addingTimeInterval(2)
            reading.userMoved = false
            let ids = rowIDs()
            guard let key = snap.key,
                  let target = ids.contains(key) ? key : snap.fallback.flatMap({ ids.contains($0) ? $0 : nil }) else { return }
            // Sulla riga salvata, nello stesso punto (vedi `saveReading`); sull'intestazione di ripiego, in cima.
            let y: CGFloat = target == key ? (snap.anchorY ?? 0) : 0
            // Come l'attesa della riga in Claude: la pila pigra stima le righe non ancora costruite e
            // si assesta dopo il primo salto, che può non restare. Si controlla dove è finita la riga e
            // si riprova finché è al suo posto (al massimo ~1,5 s), poi una verifica finale.
            var settled = 0
            for _ in 0..<15 {
                guard !reading.userMoved, !Task.isCancelled else { return }
                if let r = reading.rows[target], reading.viewport > 0,
                   abs(r.minY - y * (reading.viewport - r.height)) < 2 {
                    settled += 1
                    if settled >= 2 { return }
                } else {
                    settled = 0
                    reading.lastRestoreJump = Date()
                    proxy.scrollTo(target, anchor: UnitPoint(x: 0, y: y))
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    /// Id delle righe che la pila ha in questo momento (stessa logica di `phaseRows`).
    func rowIDs() -> Set<String> {
        var ids: Set<String> = ["debate-header", "phase-verdict"]
        func add(_ phases: [PhaseState], _ prefix: String, _ t: DebateState?) {
            for p in phases {
                ids.insert("\(prefix)phase-\(p.id)")
                guard isExpanded(prefix + p.id, in: t), !p.cards.isEmpty else { continue }
                let cols = p.id != "research" && contentWidth >= 652 ? 2 : 1
                for i in 0..<((p.cards.count + cols - 1) / cols) { ids.insert("\(prefix)\(p.id)-\(cols)-\(i)") }
            }
        }
        add(debate.phases, "", nil)
        for t in debate.turns {
            let n = t.turn
            ids.formUnion(["turn-\(n)-question", "turn-\(n)-answer", "turn-\(n)-verdict", "turn-\(n)-status"])
            add(t.phases, "turn-\(n)-", t)
        }
        return ids
    }

    /// Intestazione della fase di una riga di card ("turn-2-critique-2-0" → "turn-2-phase-critique").
    func phaseRowID(of key: String) -> String? {
        let all = debate.phases.map { ("", $0.id) } + debate.turns.flatMap { t in t.phases.map { ("turn-\(t.turn)-", $0.id) } }
        for (prefix, id) in all where key.hasPrefix(prefix + id + "-") && !key.hasPrefix(prefix + "phase-") {
            return prefix + "phase-" + id
        }
        return nil
    }

    /// Salto immediato in fondo, segnato come scorrimento del programma: non sgancia dal fondo
    /// anche se la vista sale (correzione di una posizione oltre la fine del contenuto).
    func jumpToEnd(_ proxy: ScrollViewProxy) {
        programmaticUntil = Date().addingTimeInterval(0.3)
        if let follower = reading.follower { follower.snap() }
        else { proxy.scrollTo(Self.endID, anchor: .bottom) }
    }


    /// Fasi compattate all'arrivo del risultato: si tolgono le scelte di apertura, così vale il
    /// predefinito (chiuse quando c'è il risultato).
    func collapsePhases(_ phases: [PhaseState], prefix: String) {
        let apply = {
            for p in phases {
                expanded[prefix + p.id] = nil
                store.expandedPhases[debate.id]?[prefix + p.id] = nil
            }
        }
        if reduceMotion { apply() } else { withAnimation(.easeOut(duration: 0.25)) { apply() } }
    }

    /// Dopo la compattazione delle fasi, all'inizio del risultato (verdetto e sintesi).
    /// Frecce, Pagina su e giù, Inizio e Fine.
    static let scrollKeys: Set<UInt16> = [115, 116, 119, 121, 125, 126]

    func scrollToResult(_ id: String, _ proxy: ScrollViewProxy) {
        Task { @MainActor in
            // Si attende il layout delle fasi compresse prima di scorrere.
            try? await Task.sleep(for: .milliseconds(320))
            programmaticUntil = Date().addingTimeInterval(0.6)
            // Uno scatto di rotella nell'attesa può aver riagganciato: si tornerebbe subito in fondo.
            pinned = false
            if reduceMotion { proxy.scrollTo(id, anchor: .top) }
            else { withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(id, anchor: .top) } }
        }
    }
}
