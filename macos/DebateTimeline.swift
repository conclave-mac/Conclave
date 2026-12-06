// Cronologia del dibattito: intestazioni di fase, passi, righe e card dei modelli.

import AppKit
import SwiftUI

// MARK: - Intestazione di una fase

/// Fondo leggero al passaggio del mouse sull'intestazione cliccabile di una fase.
struct PhaseHeaderStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { HeaderBody(configuration: configuration) }

    struct HeaderBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var hover = false
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: Brand.Radius.card, style: .continuous)
                    .fill(Brand.hover.opacity(!enabled ? 0 : configuration.isPressed ? 1 : hover ? 0.7 : 0)))
                // Il fondo sporge solo verso il percorso, a destra resta allineato alle card.
                .padding(.leading, -10)
                .contentShape(Rectangle())
                .onHover { hover = $0 }
        }
    }
}

/// Tappa nel percorso: pieno se completata, contornato se in corso, tenue se saltata.
/// Nei round il numero è quello del round ("2" accanto a "Round 2 di 3"); preparazione e apertura,
/// che non sono round, hanno un simbolo: un numero progressivo diverso da quello del round confondeva.
struct StepMarker: View {
    let phaseID: String
    let state: StepState
    let reduceMotion: Bool

    @ViewBuilder private var mark: some View {
        if let i = CouncilStore.phaseOrder.firstIndex(of: phaseID), i > 0 {
            Text(verbatim: "\(i)")
                // Il numero è testo: sempre nel colore del testo (l'arancio su fondo chiaro non basta).
                .foregroundStyle(Brand.text)
        } else {
            Image(systemName: phaseID == "research" ? "globe" : "text.bubble")
                .font(.system(size: 12))
        }
    }

    var body: some View {
        ZStack {
            switch state {
            case .done:
                Circle().fill(Brand.clay.opacity(0.14))
                mark.foregroundStyle(Brand.clay)
            case .current:
                Circle().fill(Brand.surface)
                Circle().strokeBorder(Brand.clay, lineWidth: 1.5)
                mark.foregroundStyle(Brand.clay)
            case .stopped:
                Circle().fill(Brand.surface)
                Circle().strokeBorder(Brand.warning, lineWidth: 1.5)
                mark.foregroundStyle(Brand.warning)
            default:
                Circle().fill(Brand.surface)
                Circle().strokeBorder(Brand.hairline, lineWidth: 1.5)
                mark.foregroundStyle(Brand.secondaryText)
            }
        }
        .font(Brand.Fonts.smallMedium.monospacedDigit())
        .frame(width: 28, height: 28)
        .padding(.top, 6)
        .symbolEffect(.pulse, isActive: state == .current && !reduceMotion)
        .accessibilityHidden(true)
    }
}

struct PhaseHeader: View {
    let eyebrow: String
    let name: String
    let description: String?
    let note: String?
    let state: StepState
    let meta: String?
    let expanded: Bool
    let canExpand: Bool
    let reduceMotion: Bool
    /// Fase compressa: titolo e riassunto in una riga al posto dell'intestazione completa.
    var compact: (title: String, summary: String?)? = nil
    /// Colonna del contenuto stretta (finestra piccola): stato e conteggi vanno sotto il nome.
    var narrow = false

    var body: some View {
        if let compact { compactBody(compact) } else { fullBody }
    }

    private func compactBody(_ c: (title: String, summary: String?)) -> some View {
        var line = AttributedString(c.title)
        line.font = Brand.Fonts.body
        if let s = c.summary, !s.isEmpty {
            var rest = AttributedString(": " + s)
            rest.font = Brand.Fonts.body
            rest.foregroundColor = Brand.secondaryText
            line += rest
        }
        return HStack(alignment: .center, spacing: 12) {
            Text(line)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
            // Il segno di completato è implicito; gli altri stati restano scritti.
            if state != .done {
                PhaseStatusLabel(state: state, reduceMotion: reduceMotion).fixedSize()
            }
            if canExpand {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12))
                    .foregroundStyle(Brand.tertiaryText)
                    .frame(width: 16, height: 22)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 28)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityLabel([c.title, state == .done ? nil : PhaseStatusLabel.text(state), c.summary].compactMap { $0 }.joined(separator: ", "))
    }

    private var fullBody: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(eyebrow)
                    .font(Brand.Fonts.small)
                    .foregroundStyle(Brand.secondaryText)
                Text(name)
                    .font(Brand.Fonts.bodyMedium)
                    .foregroundStyle(Brand.text)
                    .fixedSize(horizontal: false, vertical: true)
                // Colonna stretta: stato e conteggi sotto il nome, così la descrizione non resta in pochi punti.
                if narrow {
                    FlowLayout(spacing: 10, lineSpacing: 4) {
                        PhaseStatusLabel(state: state, reduceMotion: reduceMotion)
                        if let meta {
                            Text(meta)
                                .font(Brand.Fonts.small)
                                .foregroundStyle(Brand.secondaryText)
                                .monospacedDigit()
                        }
                    }
                    .padding(.vertical, 2)
                }
                if let description {
                    Text(description)
                        .font(Brand.Fonts.body)
                        .foregroundStyle(Brand.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let note {
                    Label(note, systemImage: "info.circle")
                        .font(Brand.Fonts.body)
                        .foregroundStyle(Brand.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .multilineTextAlignment(.leading)

            if !narrow {
                VStack(alignment: .trailing, spacing: 4) {
                    PhaseStatusLabel(state: state, reduceMotion: reduceMotion)
                    if let meta {
                        Text(meta)
                            .font(Brand.Fonts.small)
                            .foregroundStyle(Brand.secondaryText)
                            .monospacedDigit()
                    }
                }
                .fixedSize()
                .padding(.top, 2)
            }

            if canExpand {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12))
                    .foregroundStyle(Brand.tertiaryText)
                    .rotationEffect(.degrees(expanded ? 90 : 0))
                    .frame(width: 16, height: 22)
                    .padding(.top, 2)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityLabel([eyebrow, name, PhaseStatusLabel.text(state), meta].compactMap { $0 }.joined(separator: ", "))
    }
}

/// Stato di un round a parole con simbolo: il colore è solo una seconda codifica.
struct PhaseStatusLabel: View {
    let state: StepState
    let reduceMotion: Bool

    static func text(_ s: StepState) -> String {
        switch s {
        case .done: return L("Completato")
        case .current: return L("In corso")
        case .pending: return L("In attesa")
        case .skipped: return L("Saltato")
        case .notRun: return L("Non svolto")
        case .stopped: return L("Interrotto")
        }
    }

    static func symbol(_ s: StepState) -> String {
        switch s {
        case .done: return "checkmark.circle.fill"
        case .current: return "ellipsis.circle"
        case .pending: return "circle.dashed"
        case .skipped: return "forward.circle"
        case .notRun: return "minus.circle"
        case .stopped: return "stop.circle"
        }
    }

    var body: some View {
        Label {
            Text(Self.text(state))
        } icon: {
            Image(systemName: Self.symbol(state))
                .foregroundStyle(state == .done ? AnyShapeStyle(Brand.olive)
                                 : state == .current ? AnyShapeStyle(Brand.amberWarm) : AnyShapeStyle(Brand.secondaryText))
                .symbolEffect(.pulse, isActive: state == .current && !reduceMotion)
        }
        .font(Brand.Fonts.small)
    }
}

/// Esito del dibattito in una capsula: simbolo colorato e testo, fondo appena tinto.
struct StatusBadge: View {
    let text: String
    let symbol: String
    let tint: Color
    var pulse = false

    var body: some View {
        Label {
            Text(text).foregroundStyle(Brand.text)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .symbolEffect(.pulse, isActive: pulse)
        }
        .font(Brand.Fonts.small)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        // Fondo appena tinto del colore (caldo) dello stato.
        .background(Capsule().fill(tint.opacity(0.12)))
    }
}

/// Partecipante nell'intestazione: lettera anonima e nome del modello.
struct ParticipantTag: View {
    let letter: String
    let label: String

    var body: some View {
        HStack(spacing: 5) {
            Text(letter)
                .font(Brand.Fonts.smallSemibold)
                .foregroundStyle(Brand.text)
                .frame(width: 21, height: 21)
                .background(Circle().fill(Brand.participant(letter).opacity(0.32)))
            Text(label)
                .font(Brand.Fonts.small)
                .foregroundStyle(Brand.secondaryText)
                .lineLimit(1)
        }
        .padding(.leading, 3)
        .padding(.trailing, 12)
        .frame(height: 28)
        .background(Capsule().fill(Brand.hover.opacity(0.7)))
        .overlay(Capsule().strokeBorder(Brand.hairline, lineWidth: 1).allowsHitTesting(false))
    }
}

// MARK: - Riga dei passi (Risposte › Critica › … › Verdetto)

struct StepsRow: View {
    let steps: [DebateStep]
    let reduceMotion: Bool
    let go: (String) -> Void

    private var currentIndex: Int {
        steps.firstIndex { $0.state == .current }
            ?? steps.lastIndex { $0.state == .done || $0.state == .skipped }
            ?? 0
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            full
            compact
        }
    }

    private var full: some View {
        HStack(spacing: 8) {
            ForEach(Array(steps.enumerated()), id: \.element.id) { i, s in
                if i > 0 {
                    Image(systemName: "chevron.right")
                        .imageScale(.small)
                        .foregroundStyle(Brand.tertiaryText)
                        .accessibilityHidden(true)
                }
                stepButton(s)
            }
        }
        .fixedSize()
    }

    private var compact: some View {
        let s = steps.isEmpty ? nil : steps[min(currentIndex, steps.count - 1)]
        return Group {
            if let s {
                Button { go(s.id) } label: {
                    Label(String(format: L("Fase %d di %d · %@"), currentIndex + 1, steps.count, s.short), systemImage: symbol(s.state))
                }
                .buttonStyle(.plain)
                .font(Brand.Fonts.body)
                .help(L("Vai alla fase"))
            }
        }
    }

    @ViewBuilder private func stepButton(_ s: DebateStep) -> some View {
        let reachable = s.state != .pending && s.state != .notRun && !(s.id == "verdict" && s.state != .done)
        // Testo grigio (nero se in corso); l'icona prende il colore caldo dello stato.
        let label = Label {
            Text(s.short)
                .foregroundStyle(s.state == .current ? AnyShapeStyle(Brand.text) : AnyShapeStyle(Brand.secondaryText))
        } icon: {
            Image(systemName: symbol(s.state))
                .foregroundStyle(s.state == .done ? AnyShapeStyle(Brand.olive)
                                 : s.state == .current ? AnyShapeStyle(Brand.amberWarm) : AnyShapeStyle(Brand.secondaryText))
        }
            .font(Brand.Fonts.body)
            .accessibilityLabel("\(s.short), \(PhaseStatusLabel.text(s.state))")
        if reachable {
            Button { go(s.id) } label: { label }
                .buttonStyle(.plain)
                .help(String(format: L("Vai a: %@"), s.heading))
        } else {
            label
        }
    }

    private func symbol(_ s: StepState) -> String {
        switch s {
        case .done: return "checkmark.circle.fill"
        case .current: return "circle.inset.filled"
        case .pending: return "circle"
        case .skipped: return "forward.circle"
        case .notRun: return "minus.circle"
        case .stopped: return "stop.circle"
        }
    }
}

// MARK: - Card di un modello

/// Riga del percorso: colonna con numero (o vuota) e linea verticale, contenuto a destra.
/// La linea copre anche i margini della riga, così le righe di una fase la rendono continua.
struct TimelineRow<Marker: View, Content: View>: View {
    let line: Bool
    let lineTop: CGFloat
    var top: CGFloat = 0
    var bottom: CGFloat = 0
    @ViewBuilder var marker: Marker
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            marker
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                // Altezza piena del contenuto: le card non devono finire sopra l'intestazione.
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, top)
        .padding(.bottom, bottom)
        .background(alignment: .topLeading) {
            if line {
                Rectangle()
                    .fill(Brand.hairline)
                    .frame(width: 2)
                    .padding(.top, lineTop)
                    .padding(.leading, 13)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Una riga di card (due colonne, una se la finestra è stretta). Le card della stessa riga
/// hanno la stessa altezza: niente vuoti sotto la più corta.
struct CardsRow: View {
    let cards: [CardState]
    let cols: Int
    let running: Bool
    let since: Date?
    /// Ruoli scelti (solo nella fase di critica, dove agiscono): id voce → "devil"/"checker".
    var roles: [String: String] = [:]

    var body: some View {
        // Grid e non HStack: misura il testo alla larghezza finale della colonna, mentre l'HStack
        // con fixedSize poteva stimare un'altezza più bassa e far uscire il testo dalla card.
        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 0) {
            GridRow {
                ForEach(cards) { c in
                    CardView(card: c, running: running, since: since, role: roles[c.id])
                }
                if cards.count < cols {
                    Color.clear
                        .frame(minWidth: 0, maxWidth: .infinity)
                        .gridCellUnsizedAxes(.vertical)
                }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }
}

struct CardView: View {
    let card: CardState
    let running: Bool
    let since: Date?
    var role: String? = nil

    /// Card della ricerca sul web ("research", poi "research:<id>"): mostra i passi mentre cerca.
    private var isResearch: Bool { card.id.hasPrefix("research") }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    // Pallino nel colore del partecipante, lo stesso delle etichette in testa alla discussione.
                    if let letter = card.title.split(separator: " ").last.map(String.init), letter.count == 1 {
                        Circle().fill(Brand.participant(letter)).frame(width: 8, height: 8)
                    }
                    Text(card.title).font(Brand.Fonts.bodyMedium)
                    if let role {
                        // Ruolo a parole, come nell'intestazione della discussione.
                        Text(role == "devil" ? L("Avvocato del diavolo") : L("Verificatore di fatti"))
                            .font(Brand.Fonts.small)
                            .foregroundStyle(Brand.secondaryText)
                    }
                    Spacer(minLength: 6)
                    if let s = card.seconds {
                        Text(String(format: "%.1f s", locale: AppLanguage.locale, s))
                            .font(Brand.Fonts.small)
                            .foregroundStyle(Brand.secondaryText)
                            .monospacedDigit()
                    }
                }
                if let m = card.usedModel {
                    Text(m).font(Brand.Fonts.small).foregroundStyle(Brand.secondaryText).textSelection(.enabled)
                }
            }

            if let r = card.replaced {
                Label {
                    Text(String(format: L("Ha risposto %@ al posto di %@, che non ha risposto in tempo."), card.usedModel ?? L("un modello di riserva"), r))
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(Brand.secondaryText)
                }
                .font(Brand.Fonts.small)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Brand.hover))
            }

            if let text = card.text {
                MarkdownView(text)
            } else if let err = card.error {
                // Testo tradotto per codice (ErrorText); quello del motore resta nel tooltip.
                let info = ErrorText.info(card.errorCode)
                if card.skipped {
                    Label {
                        Text(String(format: L("Ha saltato questo round e rientra nel prossimo: %@"), info?.message ?? Self.reason(err)))
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "forward")
                    }
                    .font(Brand.Fonts.body)
                    .foregroundStyle(Brand.secondaryText)
                    .textSelection(.enabled)
                } else if isResearch {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ricerca sul web non riuscita")
                            Text(err).foregroundStyle(Brand.secondaryText)
                            Text("Il dibattito continua senza i risultati della ricerca.").foregroundStyle(Brand.secondaryText)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(Brand.warning)
                    }
                    .font(Brand.Fonts.body)
                    .textSelection(.enabled)
                } else {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Non ha risposto")
                            Text(info?.message ?? err).foregroundStyle(Brand.secondaryText)
                            if let action = info?.action { Text(action).foregroundStyle(Brand.secondaryText) }
                            Text("Il dibattito continua senza questo modello.").foregroundStyle(Brand.secondaryText)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "xmark.octagon").foregroundStyle(Brand.danger)
                    }
                    .font(Brand.Fonts.body)
                    .textSelection(.enabled)
                    .help(info == nil ? "" : err)
                }
            } else if let partial = card.visiblePartial {
                // Risposta in arrivo (streaming): il testo cresce; la card conta come "risposta" solo con `text`.
                VStack(alignment: .leading, spacing: 8) {
                    MarkdownView(partial)
                    if running {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(isResearch ? L("Sta cercando…") : L("Sta scrivendo…")).foregroundStyle(Brand.secondaryText)
                        }
                        .font(Brand.Fonts.small)
                        .accessibilityHidden(true)
                    }
                }
            } else if running {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let secs = since.map { max(0, Int(ctx.date.timeIntervalSince($0))) }
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text(secs.map { String(format: L("In attesa · %d s"), $0) } ?? L("In attesa"))
                            .foregroundStyle(Brand.secondaryText)
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(secs.map { String(format: L("%@, in attesa da %d secondi"), card.title, $0) } ?? String(format: L("%@, in attesa"), card.title))
                }
            } else {
                Label("Nessuna risposta: il dibattito si è fermato prima.", systemImage: "stop.circle")
                    .foregroundStyle(Brand.secondaryText)
            }
        }
        // Corpo e colore del marchio anche per i testi senza un carattere proprio (attesa, fermato, titolo).
        .font(Brand.Fonts.body)
        .foregroundStyle(Brand.text)
        .padding(14)
        // maxHeight: nella griglia le card della stessa riga hanno la stessa altezza.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .surfaceBox(radius: 12)
        // Per VoiceOver la card è un solo elemento: chi ha risposto e lo stato nell'etichetta, il testo
        // della risposta (o il motivo dell'errore) nel valore. Con `.combine` l'etichetta esplicita
        // sostituisce quelle dei figli: senza il valore il testo della risposta sparirebbe.
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityStatus)
        .accessibilityValue(card.text.map(Self.spokenText) ?? card.errorText ?? card.visiblePartial.map(Self.spokenText) ?? "")
        .contextMenu {
            if let text = card.text {
                Button("Copia risposta") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
            }
        }
    }

    /// Chi ha risposto e come: "Gemini · Risposta B, ha risposto in 3,2 s", "…, non ha risposto".
    private var accessibilityStatus: String {
        var parts = [card.title]
        if let role { parts.append(role == "devil" ? L("Avvocato del diavolo") : L("Verificatore di fatti")) }
        if card.text != nil {
            parts.append(card.seconds.map { String(format: L("ha risposto in %@ s"), String(format: "%.1f", locale: AppLanguage.locale, $0)) } ?? L("ha risposto"))
            if let m = card.usedModel { parts.append(m) }
            if let r = card.replaced { parts.append(String(format: L("al posto di %@"), r)) }
        } else if card.error != nil {
            parts.append(card.skipped ? L("ha saltato questo round")
                         : isResearch ? L("Ricerca sul web non riuscita") : L("Non ha risposto"))
        } else if card.visiblePartial != nil, running {
            parts.append(isResearch ? L("sta cercando") : L("sta scrivendo"))
        } else {
            parts.append(running ? L("In attesa") : L("Nessuna risposta"))
        }
        return parts.joined(separator: ", ")
    }

    /// Testo della risposta da leggere ad alta voce: senza i segni del Markdown (asterischi,
    /// cancelletti, barre delle tabelle, apici inversi) che VoiceOver pronuncerebbe.
    static func spokenText(_ md: String) -> String {
        md.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            var l = String(line).trimmingCharacters(in: .whitespaces)
            while l.hasPrefix("#") || l.hasPrefix(">") { l = String(l.dropFirst()).trimmingCharacters(in: .whitespaces) }
            // Righe di separazione delle tabelle ("|---|:--:|").
            if !l.isEmpty, l.allSatisfy({ "|-: ".contains($0) }) { return "" }
            for mark in ["**", "__", "`", "|"] { l = l.replacingOccurrences(of: mark, with: mark == "|" ? ", " : "") }
            return l
        }
        .filter { !$0.isEmpty }
        .joined(separator: "\n")
    }

    /// L'errore del motore è "ha saltato questo round (<motivo>)": si mostra solo il motivo.
    static func reason(_ err: String) -> String {
        guard err.hasPrefix("ha saltato"), let open = err.firstIndex(of: "("), err.hasSuffix(")") else { return err }
        return String(err[err.index(after: open)..<err.index(before: err.endIndex)])
    }
}
