// Finestra delle novità di un aggiornamento (come Sparkle): icona, versione nuova e in uso, note della release in
// Markdown dentro uno ScrollView ad altezza fissa, pulsanti Salta questa versione / Più tardi / Installa.
// La apre `UpdateCheck.showNotes` (dal menu "Controlla aggiornamenti…" e dal clic su "Aggiorna a x" nella barra
// laterale); le risposte (scaricare, saltare la versione) restano in `UpdateCheck`.

import AppKit
import SwiftUI

/// Note della release per `MarkdownView`: tiene il Markdown (titoli, elenchi, link) e toglie solo le parti che
/// GitHub genera da sé con `--generate-notes` ("Full Changelog", "What's Changed", "by @utente in <link>").
enum ReleaseNotesMarkdown {
    static func clean(_ raw: String) -> String {
        var out: [String] = []
        for var line in raw.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let lower = line.trimmingCharacters(in: .whitespaces).lowercased()
            if lower.hasPrefix("**full changelog**") || lower.hasPrefix("full changelog") || lower.hasPrefix("## what's changed") || lower.hasPrefix("## new contributors")
                || lower.contains("made their first contribution") { continue }
            if let r = line.range(of: #" by @[\w-]+ in https?://\S+\s*$"#, options: .regularExpression) { line.removeSubrange(r) }
            // Al massimo una riga vuota di fila.
            if line.trimmingCharacters(in: .whitespaces).isEmpty, out.last?.isEmpty ?? true { continue }
            out.append(line.trimmingCharacters(in: .whitespaces).isEmpty ? "" : line)
        }
        while out.last?.isEmpty == true { out.removeLast() }
        return out.joined(separator: "\n")
    }
}

/// Finestra unica: un secondo controllo con la finestra aperta la porta davanti con i dati nuovi.
@MainActor
final class UpdateNotesWindow: NSObject, NSWindowDelegate {
    enum Choice { case install, later, skip }

    private static var current: UpdateNotesWindow?

    private let window: NSWindow
    private let answer: (Choice) -> Void
    private var answered = false

    static func show(version: String, current installed: String, notes: String, installable: Bool,
                     over parent: NSWindow?, answer: @escaping (Choice) -> Void) {
        current?.respond(.later)
        let controller = UpdateNotesWindow(version: version, installed: installed, notes: notes,
                                           installable: installable, answer: answer)
        current = controller
        controller.present(over: parent)
    }

    private init(version: String, installed: String, notes: String, installable: Bool, answer: @escaping (Choice) -> Void) {
        self.answer = answer
        window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        super.init()
        let view = UpdateNotesView(version: version, installed: installed, notes: notes, installable: installable) { [weak self] in
            self?.respond($0)
        }
        let host = NSHostingController(rootView: view.rebuildOnAppearanceChange())
        host.sizingOptions = [.preferredContentSize]
        window.contentViewController = host
        window.title = L("Aggiornamento software")
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(host.view.fittingSize)
    }

    private func present(over parent: NSWindow?) {
        if let parent, parent.isVisible {
            let p = parent.frame, s = window.frame.size
            window.setFrameOrigin(NSPoint(x: p.midX - s.width / 2, y: p.midY - s.height / 2 + p.height / 6))
        } else {
            window.center()
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func respond(_ choice: Choice, closing: Bool = true) {
        guard !answered else { return }
        answered = true
        // Dal delegate la finestra si sta già chiudendo: non richiamare close().
        if closing { window.close() }
        if Self.current === self { Self.current = nil }
        answer(choice)
    }

    /// Chiudere la finestra (pallino rosso, ⌘W) vale "Più tardi".
    func windowWillClose(_ notification: Notification) {
        respond(.later, closing: false)
    }
}

private struct UpdateNotesView: View {
    let version: String
    let installed: String
    let notes: String
    let installable: Bool
    let respond: (UpdateNotesWindow.Choice) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(format: L("È disponibile Krites %@"), version))
                        .font(Brand.Fonts.section)
                        .foregroundStyle(Brand.text)
                    Text(String(format: L("Hai la versione %@."), installed))
                        .font(Brand.Fonts.small)
                        .foregroundStyle(Brand.secondaryText)
                }
                if !notes.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("Novità"))
                            .font(Brand.Fonts.smallSemibold)
                            .foregroundStyle(Brand.secondaryText)
                        ScrollView {
                            MarkdownView(notes)
                                .padding(12)
                        }
                        .frame(height: 260)
                        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Brand.Radius.control, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Brand.Radius.control, style: .continuous).strokeBorder(Brand.hairline))
                    }
                }
                HStack(spacing: 8) {
                    Button(L("Salta questa versione")) { respond(.skip) }
                        .buttonStyle(.brand)
                        .fixedSize()
                    Spacer(minLength: 16)
                    Button(L("Più tardi")) { respond(.later) }
                        .buttonStyle(.brand)
                        .fixedSize()
                        .keyboardShortcut(.cancelAction)
                    Button(installable ? L("Installa l'aggiornamento") : L("Apri la pagina del download…")) { respond(.install) }
                        .buttonStyle(.brandProminent)
                        .keyboardShortcut(.defaultAction)
                        .fixedSize()
                }
                .padding(.top, 4)
            }
        }
        .padding(20)
        // Larga abbastanza per i tre pulsanti interi anche in tedesco e francese.
        .frame(width: 640)
        .background(Brand.canvas)
    }
}
