// MathView.swift — formule in vera notazione matematica (SwiftMath, in macos/vendor): immagini
// "template" composte dal font Latin Modern, nel testo (sulla linea di base) o in evidenza.
// Se la composizione non riesce si mostra la resa Unicode di MathText.swift.

import AppKit
import SwiftMath
import SwiftUI

enum MathRenderer {
    private final class Box { let value: MathTypeset?; init(_ v: MathTypeset?) { value = v } }
    private final class Cache: @unchecked Sendable {
        static let shared = Cache()
        let formulas: NSCache<NSString, Box> = { let c = NSCache<NSString, Box>(); c.countLimit = 2000; return c }()
    }

    /// Latin Modern ha le minuscole più basse del font di sistema: un po' più grande, per pareggiarle.
    private static let opticalScale: CGFloat = 1.15

    /// `textSize` è il corpo del testo attorno, zoom compreso.
    static func typeset(_ latex: String, textSize: CGFloat, display: Bool) -> MathTypeset? {
        let key = "\(display ? 1 : 0)|\(textSize)|\(latex)" as NSString
        if let hit = Cache.shared.formulas.object(forKey: key) { return hit.value }
        let value = MathTypeset.make(latex: latex, fontSize: textSize * opticalScale, display: display)
        Cache.shared.formulas.setObject(Box(value), forKey: key)
        return value
    }

    /// Nel testo una formula non va a capo: oltre questa larghezza si usa la resa Unicode, che va a capo.
    static func inline(_ latex: String, textSize: CGFloat) -> MathTypeset? {
        guard let t = typeset(latex, textSize: textSize, display: false), t.width <= 34 * textSize else { return nil }
        return t
    }
}

/// Testo di un paragrafo, di una cella o di un punto di elenco, con le formule composte.
struct InlineMarkdownText: View {
    let raw: String
    /// Corpo del testo attorno: le formule lo seguono.
    let size: CGFloat

    var body: some View {
        let pieces = inlineMarkdownPieces(raw)
        if pieces.count == 1, case let .text(s) = pieces[0] {
            Text(s)
        } else {
            composed(pieces)
                .accessibilityLabel(Text(verbatim: String(renderInlineMarkdown(raw).characters)))
        }
    }

    private func composed(_ pieces: [InlinePiece]) -> Text {
        pieces.reduce(Text(verbatim: "")) { result, piece in
            let next: Text
            switch piece {
            case let .text(s):
                next = Text(s)
            case let .math(latex, fallback):
                if let t = MathRenderer.inline(latex, textSize: size) {
                    next = Text(Image(nsImage: t.image).renderingMode(.template)).baselineOffset(-t.descent)
                } else {
                    next = Text(fallback)
                }
            }
            return Text("\(result)\(next)")
        }
    }
}

/// Formula in evidenza: centrata; se è più larga dello spazio scorre in orizzontale.
struct DisplayMathView: View {
    let latex: String
    let size: CGFloat

    var body: some View {
        Group {
            if let t = MathRenderer.typeset(latex, textSize: size, display: true) {
                // Altezze fisse in entrambi i casi: dentro la pila pigra del dibattito non cambiano.
                ViewThatFits(in: .horizontal) {
                    image(t).frame(maxWidth: .infinity)
                    ScrollView(.horizontal) { image(t).padding(.bottom, 10) }
                        .frame(height: t.ascent + t.descent + 10)
                        .scrollIndicators(.visible)
                }
            } else {
                Text(verbatim: latexToUnicode(latex))
                    .font(.system(size: size))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .contextMenu {
            Button(L("Copia formula")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(latex, forType: .string)
            }
        }
    }

    private func image(_ t: MathTypeset) -> some View {
        Image(nsImage: t.image)
            .renderingMode(.template)
            .accessibilityLabel(Text(verbatim: latexToUnicode(latex)))
    }
}
