// Supporto allo scorrimento: aggancio in fondo, rotella e posizione di lettura.

import AppKit
import SwiftUI

// MARK: - Aggancio in fondo

/// Come il `ResizeObserver` della chat di Claude: agganciati, a ogni cambio di altezza del contenuto la
/// vista torna subito in fondo. Si fa sulla `NSScrollView`, nello stesso giro di layout: `scrollTo` e
/// l'ancora di sistema di SwiftUI, con la pila pigra, restavano indietro o lasciavano la vista vuota.
struct BottomFollower: NSViewRepresentable {
    let tracker: ReadingTracker
    /// Solo per far richiamare `updateNSView` quando ci si aggancia.
    let pinned: Bool
    let isPinned: () -> Bool

    final class Probe: NSView {
        var isPinned: () -> Bool = { false }
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in self?.observe() }
        }

        private func observe() {
            guard observers.isEmpty, let scroll = enclosingScrollView, let content = scroll.documentView else { return }
            content.postsFrameChangedNotifications = true
            scroll.contentView.postsFrameChangedNotifications = true
            for view in [content, scroll.contentView] {
                observers.append(NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification,
                                                                        object: view, queue: nil) { [weak self] _ in
                    MainActor.assumeIsolated { self?.follow() }
                })
            }
            follow()
        }

        /// Subito, nello stesso giro di layout: rimandata al giro successivo, con il testo in arrivo la
        /// correzione aspettava anche più di un secondo.
        func follow() {
            if isPinned() { snap() }
        }

        func snap() {
            guard let scroll = enclosingScrollView, let content = scroll.documentView else { return }
            let clip = scroll.contentView
            let end = max(content.frame.height + clip.contentInsets.bottom - clip.bounds.height, -clip.contentInsets.top)
            let y = content.isFlipped ? end : 0
            guard abs(clip.bounds.origin.y - y) > 0.5 else { return }
            clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: y))
            scroll.reflectScrolledClipView(clip)
        }

        func stop() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
        }
    }

    func makeNSView(context: Context) -> Probe {
        let v = Probe()
        v.isPinned = isPinned
        tracker.follower = v
        return v
    }

    func updateNSView(_ v: Probe, context: Context) {
        v.isPinned = isPinned
        tracker.follower = v
        if pinned { v.follow() }
    }

    static func dismantleNSView(_ v: Probe, coordinator: ()) { v.stop() }
}

// MARK: - Rotella

/// Scatti di rotella e trackpad sopra la vista a cui fa da sfondo: `true` verso l'alto (si rilegge).
struct WheelMonitor: NSViewRepresentable {
    let onScroll: (_ up: Bool) -> Void

    final class Probe: NSView {
        var onScroll: ((Bool) -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
                let dy = e.scrollingDeltaY
                if let self, e.window === self.window, abs(dy) > abs(e.scrollingDeltaX),
                   self.bounds.contains(self.convert(e.locationInWindow, from: nil)) {
                    self.onScroll?(dy > 0)
                }
                return e
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        isolated deinit { stop() }
    }

    func makeNSView(context: Context) -> Probe {
        let v = Probe()
        v.onScroll = onScroll
        return v
    }

    func updateNSView(_ v: Probe, context: Context) { v.onScroll = onScroll }

    static func dismantleNSView(_ v: Probe, coordinator: ()) { v.stop() }
}

// MARK: - Posizione di lettura

/// Righe visibili della discussione con la loro posizione rispetto al bordo superiore della vista.
/// Classe e non `@State` di valori: si aggiorna a ogni scatto senza ricalcolare la vista.
final class ReadingTracker {
    var rows: [String: (minY: CGFloat, height: CGFloat)] = [:]
    var owners: [String: UUID] = [:]
    var atBottom = false
    var atTop = true
    /// Vista AppKit dentro lo scorrimento che porta in fondo (vedi `BottomFollower`).
    weak var follower: BottomFollower.Probe?
    /// Altezza utile della vista (senza gli inset della toolbar): quella usata da `scrollTo(anchor:)`.
    var viewport: CGFloat = 0
    /// L'utente ha scorso: un ripristino ancora in corso si annulla (come `reader_scrolled` di Claude).
    var userMoved = false
    /// Ripristino in corso (salti ripetuti finché la riga resta al suo posto) e ora dell'ultimo salto.
    var restoreTask: Task<Void, Never>?
    var lastRestoreJump = Date.distantPast

    func cancelRestore() {
        restoreTask?.cancel()
        restoreTask = nil
        userMoved = true
    }
}

extension View {
    /// Registra la posizione della riga nella vista che scorre finché la pila pigra la tiene.
    func readingRow(_ id: String, _ tracker: ReadingTracker) -> some View {
        modifier(ReadingRow(id: id, tracker: tracker))
    }
}

/// Registra la riga nel tracker. Passando dalla coda alla pila pigra la riga viene ricreata, e la
/// vecchia copia può sparire dopo che la nuova si è registrata: toglie la voce solo chi l'ha scritta.
struct ReadingRow: ViewModifier {
    let id: String
    let tracker: ReadingTracker
    @State private var owner = UUID()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .scrollView) } action: { f in
                tracker.rows[id] = (f.minY, f.height)
                tracker.owners[id] = owner
            }
            .onDisappear { if tracker.owners[id] == owner { tracker.rows[id] = nil } }
    }
}

/// Posizioni di lettura delle discussioni in `UserDefaults`: le 32 aperte più di recente, come la
/// cache in memoria della chat di Claude (che però si perde al riavvio).
enum ReadingPositions {
    struct Snapshot: Codable {
        var pinned: Bool
        var key: String?
        /// Punto della riga (0 = bordo superiore, 1 = inferiore) allineato allo stesso punto della vista.
        var anchorY: CGFloat?
        var fallback: String?
    }

    /// Con `COUNCIL_DATA` (prove) una chiave a parte: gli id delle discussioni di prova coincidono
    /// con quelli reali e le preferenze sono le stesse dell'app installata.
    private static let key = ProcessInfo.processInfo.environment["COUNCIL_DATA"] == nil ? "ReadingPositions" : "ReadingPositionsTest"
    private static let cap = 32

    private static var all: [(id: Int, snap: Snapshot)] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        return list.map { ($0.id, $0.snap) }
    }

    private struct Entry: Codable { let id: Int; let snap: Snapshot }

    private static func write(_ list: [(id: Int, snap: Snapshot)]) {
        let entries = list.suffix(cap).map { Entry(id: $0.id, snap: $0.snap) }
        if let data = try? JSONEncoder().encode(entries) { UserDefaults.standard.set(data, forKey: key) }
    }

    static func load(_ id: Int) -> Snapshot? { all.last { $0.id == id }?.snap }

    static func save(_ id: Int, _ snap: Snapshot) { write(all.filter { $0.id != id } + [(id, snap)]) }

    static func forget(_ id: Int) {
        let list = all
        if list.contains(where: { $0.id == id }) { write(list.filter { $0.id != id }) }
    }
}
