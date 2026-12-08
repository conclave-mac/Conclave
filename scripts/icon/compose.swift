// Compone le immagini pubbliche del marchio dalla tile resa da ictool (vedi render.sh).
// Uso: xcrun swift scripts/icon/compose.swift <tile.png> <cartella>
// Scrive icon.png (256 px, margine delle icone di macOS) e og.png (1280×640), in sRGB a 8 bit (per il web).
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count == 3 else {
    FileHandle.standardError.write("uso: compose.swift <tile.png> <cartella>\n".data(using: .utf8)!)
    exit(2)
}
let outDir = URL(fileURLWithPath: args[2])

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write("compose.swift: \(msg)\n".data(using: .utf8)!)
    exit(1)
}

guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[1]) as CFURL, nil),
      let tile = CGImageSourceCreateImageAtIndex(src, 0, nil) else { fail("tile non leggibile: \(args[1])") }

let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

func canvas(_ w: Int, _ h: Int) -> CGContext {
    guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: srgb,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fail("contesto grafico") }
    c.interpolationQuality = .high
    return c
}

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// Tile con l'ombra leggera delle icone del Dock (y verso l'alto: l'ombra scende).
func drawTile(_ c: CGContext, _ rect: CGRect) {
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -rect.height * 0.012), blur: rect.height * 0.035, color: color(0x000000, 0.28))
    c.draw(tile, in: rect)
    c.restoreGState()
}

func save(_ c: CGContext, _ name: String) {
    guard let img = c.makeImage() else { fail("immagine \(name)") }
    let url = outDir.appendingPathComponent(name)
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { fail("scrittura \(name)") }
    CGImageDestinationAddImage(dest, img, nil)
    guard CGImageDestinationFinalize(dest) else { fail("scrittura \(name)") }
    print("scritto: \(url.path) (\(img.width)×\(img.height))")
}

// icon.png: le icone di macOS occupano 104/128 del riquadro (tile di 208 px su 256).
do {
    let c = canvas(256, 256)
    drawTile(c, CGRect(x: 24, y: 24, width: 208, height: 208))
    save(c, "icon.png")
}

// og.png: fondo chiaro della tile, icona a sinistra, nome e sottotitolo a destra.
do {
    let w = 1280, h = 640
    let c = canvas(w, h)
    let bg = CGGradient(colorsSpace: srgb, colors: [color(0xFFFFFF), color(0xEEEEEF)] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(bg, start: CGPoint(x: 0, y: CGFloat(h)), end: CGPoint(x: 0, y: 0), options: [])
    let side: CGFloat = 360
    let tileRect = CGRect(x: 130, y: (CGFloat(h) - side) / 2, width: side, height: side)
    drawTile(c, tileRect)

    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    let left = tileRect.maxX + 80, width = CGFloat(w) - left - 90
    let title = NSAttributedString(string: "Krites", attributes: [
        .font: NSFont.systemFont(ofSize: 120, weight: .bold),
        .foregroundColor: NSColor(cgColor: color(0x1B1C22))!,
        .kern: -2,
    ])
    let para = NSMutableParagraphStyle()
    para.lineSpacing = 6
    let subtitle = NSAttributedString(string: "AI models debate your question.\nA judge gives the verdict.", attributes: [
        .font: NSFont.systemFont(ofSize: 40, weight: .regular),
        .foregroundColor: NSColor(cgColor: color(0x55575F))!,
        .paragraphStyle: para,
    ])
    let opts: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
    let tSize = title.boundingRect(with: CGSize(width: width, height: 400), options: opts).size
    let sSize = subtitle.boundingRect(with: CGSize(width: width, height: 400), options: opts).size
    let gap: CGFloat = 18
    let top = (CGFloat(h) + tSize.height + gap + sSize.height) / 2
    title.draw(with: CGRect(x: left, y: top - tSize.height, width: width, height: tSize.height), options: opts)
    subtitle.draw(with: CGRect(x: left, y: top - tSize.height - gap - sSize.height, width: width, height: sSize.height), options: opts)
    NSGraphicsContext.current = nil
    save(c, "og.png")
}
