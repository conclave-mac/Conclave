// Added by Conclave: public entry point that typesets a LaTeX formula and returns its metrics.

import AppKit

public struct MathTypeset {
    /// Template image (draw color black), sharp at any scale.
    public let image: NSImage
    public let width: CGFloat
    /// Distance from the baseline to the top of the image.
    public let ascent: CGFloat
    /// Distance from the baseline to the bottom of the image.
    public let descent: CGFloat

    /// The parser and the typesetter are recursive and overflow the stack on pathological input
    /// (a few hundred nested groups): model output is untrusted, so such formulas are not typeset.
    static func isSafe(_ latex: String) -> Bool {
        guard latex.utf8.count <= 3000 else { return false }
        var depth = 0, commands = 0
        for ch in latex {
            switch ch {
            case "{": depth += 1
            case "}": depth = max(depth - 1, 0)
            case "\\", "^", "_": commands += 1
            default: break
            }
            // "\\left(" and "\\begin{…}" nest without braces: counted among the commands.
            if depth > 30 || commands > 250 { return false }
        }
        return latex.components(separatedBy: "\\left").count <= 30 && latex.components(separatedBy: "\\begin").count <= 20
    }

    /// nil when the formula is too complex, cannot be parsed or the font is missing.
    public static func make(latex: String, fontSize: CGFloat, display: Bool) -> MathTypeset? {
        guard fontSize > 0, isSafe(latex), let font = MTFontManager.fontManager.latinModernFont(withSize: fontSize) else { return nil }
        var error: NSError?
        guard let list = MTMathListBuilder.build(fromString: latex, error: &error), error == nil,
              let line = MTTypesetter.createLineForMathList(list, font: font, style: display ? .display : .text),
              line.width.isFinite, line.ascent.isFinite, line.descent.isFinite,
              line.width > 0, line.width < 8000, line.ascent + line.descent < 4000 else { return nil }
        // One point of margin on each side: italic glyphs overhang their advance width.
        let ascent = ceil(max(line.ascent, 0)) + 1
        let descent = ceil(max(line.descent, 0)) + 1
        let width = ceil(line.width) + 2
        line.textColor = NSColor.black
        line.position = CGPoint(x: 1, y: descent)
        let image = NSImage(size: NSSize(width: width, height: ascent + descent), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            line.draw(context)
            context.restoreGState()
            return true
        }
        image.isTemplate = true
        return MathTypeset(image: image, width: width, ascent: ascent, descent: descent)
    }
}
