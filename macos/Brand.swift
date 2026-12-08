// Identità visiva di Krites: colori del marchio, logo nativo e sfondo dell'app.
// Il logo è l'icona (AppIcon.icon): un sigillo di ceralacca arancio con l'impronta blu, la sentenza che chiude
// il dibattito. Geometria e colori vengono da scripts/icon/generate.mjs (BrandLogoGeometry.swift).
// Tutte le viste usano questi token, mai colori scritti a mano.

import AppKit
import SwiftUI

enum Brand {
    /// Colore d'accento dell'app (pulsanti principali, selezioni del marchio): blu vivo,
    /// più chiaro nello scuro (3 dic 2026, scelta dell'utente).
    static let accent = Color(nsColor: NSColor(name: "BrandAccent") { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0x8a / 255, green: 0xae / 255, blue: 0xff / 255, alpha: 1)
            : NSColor(srgbRed: 0x2f / 255, green: 0x6b / 255, blue: 0xf0 / 255, alpha: 1)
    })

    /// L'accento usato come **testo** (link del Markdown e pulsanti a link): più scuro in chiaro, dove
    /// `accent` arriva solo a ~3,4:1. ≥ 4,5:1 su tutti i fondi, ≥ 7:1 con "Aumenta contrasto"
    /// (tests/unit/contrast.test.mjs). Per riempimenti, bordi e spunte resta `accent`.
    static let accentText = status("BrandAccentText", light: 0x2456C8, lightMore: 0x1B3F94, dark: 0x9DBBEC, darkMore: 0xBCD1F2)

    // Colori di stato, pastello e in tinta col logo (mai i verdi/rossi accesi di sistema).
    /// Riuscito, funziona, gratuito.
    static let success = Color(nsColor: NSColor(name: "BrandSuccess") { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0x8c / 255, green: 0xd4 / 255, blue: 0xae / 255, alpha: 1)
            : NSColor(srgbRed: 0x3f / 255, green: 0x9a / 255, blue: 0x70 / 255, alpha: 1)
    })
    /// Avviso, attesa, a pagamento. Usato anche come colore del testo (avvisi, contatore della
    /// domanda): ≥ 4,5:1 su tutti i fondi, ≥ 7:1 con "Aumenta contrasto" (tests/unit/contrast.test.mjs).
    static let warning = status("BrandWarning", light: 0x8A5A12, lightMore: 0x6B4508, dark: 0xF0C980, darkMore: 0xF7DCA8)
    /// Errore, non riuscito. Stesse soglie di `warning`.
    static let danger = status("BrandDanger", light: 0xA23F3B, lightMore: 0x802E2B, dark: 0xF0A09C, darkMore: 0xF7C2BF)

    /// Colore di stato leggibile come testo: un tono per chiaro e scuro, più uno per "Aumenta contrasto".
    /// Formato letto dal test del contrasto: non cambiarlo senza aggiornare il test.
    private static func status(_ name: String, light: UInt32, lightMore: UInt32, dark: UInt32, darkMore: UInt32) -> Color {
        Color(nsColor: NSColor(name: name) { a in
            let more = DisplayOptions.increaseContrast
            let v = a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? (more ? darkMore : dark) : (more ? lightMore : light)
            return NSColor(srgbRed: CGFloat(v >> 16 & 0xff) / 255, green: CGFloat(v >> 8 & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
        })
    }

    /// Fondo del contenuto: bianco freddo in chiaro, grafite blu in scuro.
    static let canvas = Color(nsColor: NSColor(name: "BrandCanvas") { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0x1b / 255, green: 0x1c / 255, blue: 0x22 / 255, alpha: 1)
            : NSColor(srgbRed: 0xfa / 255, green: 0xf9 / 255, blue: 0xfc / 255, alpha: 1)
    })

    /// Velo freddo delle barre laterali sopra il vetro di sistema: un tono appena più scuro del fondo.
    /// Opaco con "Riduci trasparenza" o "Aumenta contrasto" (il vetro sotto non deve trasparire).
    static let sidebarTint = Color(nsColor: NSColor(name: "BrandSidebarTint") { a in
        let solid = DisplayOptions.opaque
        return a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0x15 / 255, green: 0x16 / 255, blue: 0x1b / 255, alpha: solid ? 1 : 0.85)
            : NSColor(srgbRed: 0xf0 / 255, green: 0xf0 / 255, blue: 0xf6 / 255, alpha: solid ? 1 : 0.9)
    })

    /// Lo stesso velo sempre opaco: fondo che la barra laterale si mette da sola quando "Riduci
    /// trasparenza" si accende ad app aperta (SwiftUI non rilegge `sidebarTint` per quel cambio).
    static let sidebarTintOpaque = Color(nsColor: NSColor(name: "BrandSidebarTintOpaque") { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0x15 / 255, green: 0x16 / 255, blue: 0x1b / 255, alpha: 1)
            : NSColor(srgbRed: 0xf0 / 255, green: 0xf0 / 255, blue: 0xf6 / 255, alpha: 1)
    })

    /// Superficie dei riquadri (composer, card, verdetto) sopra il fondo.
    static let surface = Color(nsColor: NSColor(name: "BrandSurface") { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0x26 / 255, green: 0x28 / 255, blue: 0x30 / 255, alpha: 1)
            : NSColor(srgbRed: 0xff / 255, green: 0xff / 255, blue: 0xff / 255, alpha: 1)
    })

    /// Fondo della riga selezionata (barra laterale, elenchi): blu tenue.
    static let selection = Color(nsColor: NSColor(name: "BrandSelection") { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0x7f / 255, green: 0xa6 / 255, blue: 0xff / 255, alpha: 0.14)
            : NSColor(srgbRed: 0x2f / 255, green: 0x6b / 255, blue: 0xf0 / 255, alpha: 0.12)
    })

    /// Riempimento del pulsante principale (Nuova discussione, invio): sfumatura blu, testo bianco ≥ 4,5:1.
    static let primaryFill = LinearGradient(colors: [Color(.sRGB, red: 0x3b / 255, green: 0x63 / 255, blue: 0xe6 / 255),
                                                     Color(.sRGB, red: 0x08 / 255, green: 0x6f / 255, blue: 0xcc / 255)],
                                            startPoint: .leading, endPoint: .trailing)

    /// Capsule dei menu sotto la domanda: superficie semitrasparente, lascia trasparire lo sfondo.
    static let pillFill = surface.opacity(0.55)

    /// Testo della chat e della barra laterale: nero al 90% (#000000e6), bianco al 90% nello scuro.
    static let text = Color(nsColor: NSColor(name: "BrandText") { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1, alpha: 0.9)
            : NSColor(white: 0, alpha: 0.9)
    })

    /// Testo secondario (intestazioni delle sezioni nelle barre laterali): nero al 60%, come Claude;
    /// al 78% con "Aumenta contrasto".
    static let secondaryText = Color(nsColor: NSColor(name: "BrandSecondaryText") { a in
        let more = DisplayOptions.increaseContrast
        return a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1, alpha: more ? 0.8 : 0.6)
            : NSColor(white: 0, alpha: more ? 0.78 : 0.6)
    })

    /// Fondo della riga sotto il puntatore (barra laterale), grigio neutro come in Claude.
    static let hover = Color(nsColor: NSColor(name: "BrandHover") { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1, alpha: 0.08)
            : NSColor(white: 0, alpha: 0.06)
    })

    /// Corpo del testo della chat e della barra laterale.
    static let bodySize: CGFloat = 14

    /// Testo terziario (orari, suggerimenti): nero al 55% e bianco al 50%, il minimo per 4,5:1 sul fondo
    /// (decisione del 28 nov 2026: il 47% di claude.ai dava ~3,5:1); al 66%/68% con "Aumenta contrasto".
    static let tertiaryText = Color(nsColor: NSColor(name: "BrandTertiaryText") { a in
        let more = DisplayOptions.increaseContrast
        return a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1, alpha: more ? 0.68 : 0.50)
            : NSColor(white: 0, alpha: more ? 0.66 : 0.55)
    })

    /// Colori vivi della chat (arancio, ambra, verde, rosso; mockup del 3 dic 2026): stati,
    /// partecipanti e verdetto. Solo per simboli e fondi tenui, mai per il testo; più chiari nello scuro.
    private static func warm(_ name: String, _ light: UInt32, _ dark: UInt32) -> Color {
        func c(_ v: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat(v >> 16 & 0xff) / 255, green: CGFloat(v >> 8 & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
        }
        return Color(nsColor: NSColor(name: name) { a in a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? c(dark) : c(light) })
    }
    /// Aloni dello sfondo e del logo.
    static let peach = warm("BrandPeach", 0xFFA36B, 0xE08A6A)
    static let sky = warm("BrandSky", 0x7EA2FF, 0x5B7FE0)
    static let clay = warm("BrandClay", 0xF26A21, 0xFF9660)
    /// Colori del logo, uguali alle varianti Default e Dark di AppIcon.icon (generati, 6 dic 2026): cera arancio,
    /// impronta blu, tile con gradiente chiarissimo (nello scuro tinta unita del marchio).
    static let logoWax = warm("BrandLogoWax", LogoGeometry.waxLight, LogoGeometry.waxDark)
    static let logoImprint = warm("BrandLogoImprint", LogoGeometry.imprintLight, LogoGeometry.imprintDark)
    static let logoTileTop = warm("BrandLogoTileTop", LogoGeometry.tileTop, LogoGeometry.tileDark)
    static let logoTileBottom = warm("BrandLogoTileBottom", LogoGeometry.tileBottom, LogoGeometry.tileDark)
    static let amberWarm = warm("BrandAmberWarm", 0xD98A0B, 0xF0BC5E)
    static let olive = warm("BrandOlive", 0x43A32B, 0x86D06C)
    static let rose = warm("BrandRose", 0xE0434A, 0xF58A8E)

    /// Colore del partecipante dalla sua lettera anonima (A, B, C…): sempre lo stesso per la stessa lettera.
    static func participant(_ letter: String) -> Color {
        let palette = [clay, amberWarm, olive, rose]
        let i = Int(letter.unicodeScalars.first?.value ?? 65) - 65
        return palette[((i % palette.count) + palette.count) % palette.count]
    }

    /// Scala tipografica unica (misurata su claude.ai): titolo di pagina 22, titolo di sezione 15,
    /// corpo 14, testi piccoli 12. Le viste usano questi, mai .caption/.callout/.headline di sistema.
    enum Fonts {
        static let pageTitle = Font.system(size: 22, weight: .semibold)
        static let section = Font.system(size: 15, weight: .semibold)
        static let body = Font.system(size: Brand.bodySize)
        static let bodyMedium = Font.system(size: Brand.bodySize, weight: .medium)
        static let small = Font.system(size: 12)
        static let smallMedium = Font.system(size: 12, weight: .medium)
        static let smallSemibold = Font.system(size: 12, weight: .semibold)
        /// Saluto del composer: l'unico testo più grande del titolo di pagina.
        static let hero = Font.system(size: 44, weight: .bold)
        /// Frase sotto il saluto e domanda del composer iniziale.
        static let subtitle = Font.system(size: 18)
        /// Testo in evidenza a 15 pt senza grassetto: campo della domanda di seguito.
        static let lead = Font.system(size: 15)

        // Gli stessi livelli ingranditi dallo zoom del testo (Vista ▸ ⌘+ ⌘-): a zoom 1 sono identici.
        static func body(zoom: CGFloat) -> Font { .system(size: Brand.bodySize * zoom) }
        static func bodySemibold(zoom: CGFloat) -> Font { .system(size: Brand.bodySize * zoom, weight: .semibold) }
        static func section(zoom: CGFloat) -> Font { .system(size: 15 * zoom, weight: .semibold) }
        static func smallSemibold(zoom: CGFloat) -> Font { .system(size: 12 * zoom, weight: .semibold) }
    }

    /// Fondo neutro al 10% (il vecchio `Color.primary.opacity(0.12)`: `primary` è già all'85%): pulsante
    /// premuto, pulsante d'invio spento.
    static let pressedFill = Color(nsColor: NSColor(name: "BrandPressedFill") { a in
        NSColor(white: a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? 1 : 0, alpha: 0.10)
    })
    /// Fondo neutro appena visibile (3,5%): chip dei partecipanti non scelti.
    static let chipFill = Color(nsColor: NSColor(name: "BrandChipFill") { a in
        NSColor(white: a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? 1 : 0, alpha: 0.035)
    })

    /// Fondo tenue del verdetto: superficie appena tinta dell'accento.
    static let verdictSurface = Color(nsColor: NSColor(name: "BrandVerdictSurface") { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0x29 / 255, green: 0x2c / 255, blue: 0x37 / 255, alpha: 1)
            : NSColor(srgbRed: 0xf7 / 255, green: 0xf8 / 255, blue: 0xfe / 255, alpha: 1)
    })

    /// Testo sul pulsante principale (`primaryFill`): bianco, 5,1:1 a riposo.
    static let onPrimary = Color.white
    /// Velo che scurisce il pulsante principale: metà al passaggio, intero premuto (testo bianco 5,8 e 6,6:1).
    static let primaryShade = Color(nsColor: NSColor(white: 0, alpha: 0.16))
    /// Fondo rosso tenue del pulsante distruttivo: a riposo, al passaggio, premuto. Testo `danger` ≥ 4,5:1 su
    /// tutti e tre (chiaro 5,3/5,0/4,6 sul fondo; scuro ≥ 5,2 anche sulla superficie).
    static let dangerFill: [Color] = [(0.10, 0.18), (0.15, 0.24), (0.20, 0.30)].enumerated().map { i, a in
        Color(nsColor: NSColor(name: "BrandDangerFill\(i)") { app in
            let dark = app.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(srgbRed: 0xe0 / 255, green: 0x43 / 255, blue: 0x4a / 255, alpha: dark ? a.1 : a.0)
        })
    }

    // Raggi comuni (pt).
    enum Radius {
        static let control: CGFloat = 8, card: CGFloat = 12, panel: CGFloat = 20, composer: CGFloat = 24
    }

    /// Bordo sottile dei riquadri.
    static let hairline = Color(nsColor: NSColor(name: "BrandHairline") { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1, alpha: 0.10)
            : NSColor(srgbRed: 0x2b / 255, green: 0x22 / 255, blue: 0x14 / 255, alpha: 0.10)
    })
}

// MARK: - Pulsanti

/// Pulsante del marchio, ricavato dal componente Button di Claude desktop (8 dic 2026, cache di claude.ai, design
/// system "cds"): rettangolo arrotondato senza bordo (raggio 8, altezza 30, margini 12; piccolo 24/6/10), varianti
/// principale (pieno, testo medio), secondaria (fondo neutro tenue, testo normale), ghost (solo fondo al passaggio) e
/// distruttiva (fondo rosso tenue, testo rosso medio). Hover e pressione aggiungono un velo, 60 ms come in Claude.
/// Differenze volute: il principale resta blu (`primaryFill`, accento del marchio) invece del nero di Claude, e al
/// passaggio si scurisce invece di schiarirsi, così il testo bianco resta ≥ 4,5:1 (5,1 → 5,8 → 6,6).
/// La variante distruttiva viene dal ruolo (`Button(role: .destructive)`), mai dal nome dello stile; il pulsante
/// di default resta `.keyboardShortcut(.defaultAction)` (Invio) e la cornice di fuoco della tastiera è di sistema.
struct BrandButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, ghost }
    var kind: Kind = .secondary

    func makeBody(configuration: Configuration) -> some View { Styled(configuration: configuration, kind: kind) }

    struct Styled: View {
        let configuration: ButtonStyleConfiguration
        let kind: Kind
        @State private var hover = false
        @Environment(\.isEnabled) private var enabled
        @Environment(\.controlSize) private var size
        @Environment(\.colorSchemeContrast) private var contrast

        private var small: Bool { size == .small || size == .mini }
        private var destructive: Bool { configuration.role == .destructive && kind != .primary }
        /// 0 a riposo, 1 al passaggio, 2 premuto.
        private var step: Int { !enabled ? 0 : configuration.isPressed ? 2 : hover ? 1 : 0 }

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: small ? 6 : Brand.Radius.control, style: .continuous)
            configuration.label
                .font(font)
                .lineLimit(1)
                .foregroundStyle(foreground)
                .padding(.horizontal, small ? 10 : 12)
                .frame(minHeight: small ? 24 : 30)
                .background(shape.fill(fill))
                .overlay(shape.fill(veil).allowsHitTesting(false))
                // "Aumenta contrasto": i fondi tenui da soli non bastano a vedere il pulsante.
                .overlay(shape.strokeBorder(contrast == .increased && kind != .primary && enabled ? Brand.secondaryText : .clear, lineWidth: 1)
                    .allowsHitTesting(false))
                .contentShape(shape)
                .onHover { hover = $0 }
                .animation(.easeOut(duration: 0.06), value: step)
        }

        private var font: Font {
            let medium = kind == .primary || destructive
            return small ? (medium ? Brand.Fonts.smallMedium : Brand.Fonts.small) : (medium ? Brand.Fonts.bodyMedium : Brand.Fonts.body)
        }

        private var foreground: AnyShapeStyle {
            if !enabled { return AnyShapeStyle(Brand.tertiaryText) }
            if kind == .primary { return AnyShapeStyle(Brand.onPrimary) }
            return AnyShapeStyle(destructive ? Brand.danger : Brand.text)
        }

        private var fill: AnyShapeStyle {
            if !enabled { return AnyShapeStyle(kind == .ghost ? Color.clear : Brand.chipFill) }
            if destructive { return AnyShapeStyle(Brand.dangerFill[step]) }
            switch kind {
            case .primary: return AnyShapeStyle(Brand.primaryFill)
            case .secondary: return AnyShapeStyle(Brand.hover)
            case .ghost: return AnyShapeStyle(Color.clear)
            }
        }

        /// Velo dello stato sopra il fondo (la variante distruttiva cambia già il fondo).
        private var veil: AnyShapeStyle {
            guard step > 0, !destructive else { return AnyShapeStyle(Color.clear) }
            if kind == .primary { return AnyShapeStyle(Brand.primaryShade.opacity(step == 2 ? 1 : 0.5)) }
            return AnyShapeStyle(step == 2 ? Brand.pressedFill : Brand.hover)
        }
    }
}

extension ButtonStyle where Self == BrandButtonStyle {
    /// Pulsante secondario del marchio (Annulla, Mostra nel Finder, Verifica…); distruttivo col ruolo.
    static var brand: BrandButtonStyle { BrandButtonStyle() }
    /// Pulsante principale (uno per vista, di solito anche `.defaultAction`).
    static var brandProminent: BrandButtonStyle { BrandButtonStyle(kind: .primary) }
    /// Solo testo, fondo al passaggio (azioni minori dentro una riga).
    static var brandGhost: BrandButtonStyle { BrandButtonStyle(kind: .ghost) }
}

/// Opzioni di visualizzazione di Accessibilità ("Aumenta contrasto", "Riduci trasparenza"), lette
/// dai colori del marchio a ogni risoluzione: mai una copia statica, così l'ordine tra la notifica
/// di sistema e il ridisegno non conta. Al cambio di "Aumenta contrasto" SwiftUI rilegge da solo
/// tutti i colori (cambia `colorSchemeContrast`); per "Riduci trasparenza" no: la barra laterale
/// lo segue con `accessibilityReduceTransparency` (vedi `SidebarView`).
///
/// Prove senza toccare le impostazioni di sistema: `COUNCIL_A11Y_DISPLAY=contrast,transparency`
/// (anche una sola delle due), valida solo insieme a `COUNCIL_DATA` come le altre variabili di prova.
enum DisplayOptions {
    private static let forced: Set<String> = {
        let env = ProcessInfo.processInfo.environment
        guard env["COUNCIL_DATA"] != nil, let v = env["COUNCIL_A11Y_DISPLAY"] else { return [] }
        return Set(v.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
    }()

    static var increaseContrast: Bool {
        forced.contains("contrast") || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    }

    static var reduceTransparency: Bool {
        forced.contains("transparency") || NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }

    /// Velo delle barre laterali opaco: con uno qualsiasi dei due flag (macOS accende "Riduci
    /// trasparenza" insieme ad "Aumenta contrasto").
    static var opaque: Bool { increaseContrast || reduceTransparency }
}

/// Logo di Krites disegnato in SwiftUI (nitido a ogni dimensione, segue chiaro/scuro): il sigillo dell'icona,
/// identico ai render Default e Dark di AppIcon.icon. Con `tile` anche il fondo e la maschera dell'icona
/// (onboarding, Informazioni); senza, solo il sigillo sullo sfondo dell'app (schermata principale, scelta
/// dell'utente del 6 dic 2026).
struct CouncilLogo: View {
    var size: CGFloat = 40
    var tile = true

    var body: some View {
        // Forme generate (BrandLogoGeometry.swift) sulla griglia 1024 dei livelli dell'icona; nessun effetto.
        ZStack {
            if tile {
                LinearGradient(colors: [Brand.logoTileTop, Brand.logoTileBottom], startPoint: .top, endPoint: .bottom)
            }
            LogoWaxShape().fill(Brand.logoWax, style: FillStyle(eoFill: true))
            LogoImprintShape().fill(Brand.logoImprint, style: FillStyle(eoFill: true))
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: tile ? size * LogoGeometry.tileCornerRadius / LogoGeometry.canvas : 0, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Sfondo dell'app: in chiaro l'immagine a onde scelta dall'utente (macos/Background.jpg); nello scuro (e se
/// l'immagine manca) aloni pesca e blu con tre onde disegnate. Con "Aumenta contrasto" niente immagine né
/// onde ("Riduci trasparenza" non c'entra: qui non c'è vetro). Statico (nessuna animazione) e senza vetro: resta nel livello del contenuto.
struct BrandBackground: View {
    /// false nelle Impostazioni: testo fitto, nel chiaro bastano gli aloni.
    var pictured = true
    @Environment(\.colorScheme) private var scheme
    private static let lightPicture = picture("Background")
    private static let darkPicture = picture("BackgroundDark")
    private static func picture(_ name: String) -> NSImage? {
        Bundle.main.url(forResource: name, withExtension: "jpg").flatMap(NSImage.init(contentsOf:))
    }

    var body: some View {
        let o = pictured ? 0.22 : 0.10
        GeometryReader { g in
            let r = max(g.size.width, g.size.height)
            ZStack {
                Brand.canvas
                if pictured, !DisplayOptions.increaseContrast,
                   let picture = scheme == .dark ? Self.darkPicture : Self.lightPicture {
                    Image(nsImage: picture).resizable().scaledToFill()
                        .frame(width: g.size.width, height: g.size.height).clipped()
                } else if scheme == .light {
                    // Nello scuro senza immagine resta il fondo pieno, senza aloni (scelta dell'utente, 3 dic 2026).
                    RadialGradient(colors: [Brand.peach.opacity(o), .clear], center: UnitPoint(x: 0.92, y: 0), startRadius: 0, endRadius: r * 0.55)
                    RadialGradient(colors: [Brand.sky.opacity(o), .clear], center: UnitPoint(x: 0.1, y: 1.05), startRadius: 0, endRadius: r * 0.6)
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Tema scelto nelle Impostazioni (Sistema / Chiaro / Scuro), salvato in UserDefaults.
enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    static let key = "AppAppearance"

    var title: String {
        switch self {
        case .system: L("Sistema")
        case .light: L("Chiaro")
        case .dark: L("Scuro")
        }
    }

    static var current: AppAppearance {
        AppAppearance(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .system
    }

    /// Applica il tema a tutta l'app; da chiamare all'avvio e a ogni cambio.
    /// `@MainActor` solo qui (non sull'enum): sull'intero tipo la conformità a `Identifiable` finirebbe isolata al main actor.
    @MainActor
    static func apply(_ a: AppAppearance = current) {
        UserDefaults.standard.set(a.rawValue, forKey: key)
        switch a {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

/// Misure della barra laterale secondo Impostazioni di Sistema ▸ Aspetto ▸ "Dimensione icone della barra
/// laterale" (`EnvironmentValues.sidebarRowSize`, che SwiftUI aggiorna da solo se l'impostazione cambia ad app
/// aperta). Media = le misure di sempre (testo 14 pt, righe a passo 34); Piccola e Grande scalano testo, icone e
/// margini nello stesso rapporto delle barre laterali di sistema (testo 11 / 13 / 15 pt).
struct SidebarMetrics: Equatable {
    let scale: CGFloat

    init(_ size: SidebarRowSize) {
        switch size {
        case .small: scale = 11.0 / 13.0
        case .large: scale = 15.0 / 13.0
        default: scale = 1
        }
    }

    /// Valore di Media scalato e arrotondato al punto (Media lo lascia identico).
    func value(_ medium: CGFloat) -> CGFloat { scale == 1 ? medium : (medium * scale).rounded() }

    /// Testo delle righe: 12 / 14 / 16 pt.
    var bodySize: CGFloat { value(Brand.bodySize) }
    var body: Font { .system(size: bodySize) }
    /// Seconda riga ("In corso", "Affidabilità bassa"): 11 / 12 / 14 pt (mai sotto 11, si leggerebbe a fatica).
    var small: Font { .system(size: max(11, value(12))) }
}
