// File generato da scripts/icon/generate.mjs: non modificarlo a mano.
// Geometria e colori del sigillo, identici ai livelli di AppIcon.icon (griglia 1024).
import SwiftUI

enum LogoGeometry {
    static let canvas: CGFloat = 1024
    static let center: CGFloat = 512
    static let imprintScale: CGFloat = 0.6246
    static let imprintRotation: CGFloat = 0
    static let holeRadius: CGFloat = 100
    static let grooveWidth: CGFloat = 57
    static let tileCornerRadius: CGFloat = 266
    static let waxBase: CGFloat = 342
    /// Lobi della cera: angolo in gradi (y verso il basso), distanza dal centro, raggio.
    static let waxLobes: [(angle: CGFloat, distance: CGFloat, radius: CGFloat)] = [(-84, 236, 176), (-28, 255, 146), (30, 238, 171), (92, 260, 139), (146, 233, 179), (206, 253, 144), (262, 243, 159)]
    static let smoothing: CGFloat = 0.036
    static let samples = 1440

    static let waxLight: UInt32 = 0xF26A21
    static let waxDark: UInt32 = 0xFF8A4C
    static let imprintLight: UInt32 = 0x2F6BF0
    static let imprintDark: UInt32 = 0x8AAEFF
    static let tileTop: UInt32 = 0xFFFFFF
    static let tileBottom: UInt32 = 0xEEEEEF
    static let tileDark: UInt32 = 0x1B1C22

    /// Contorno a lobi sulla griglia 1024: smooth-max dei punti d'uscita del raggio dai cerchi della cera scalati,
    /// ruotati e allontanati lungo il raggio (come il generatore).
    static func lobedOutline(scale: CGFloat = 1, rotation: CGFloat = 0, offset: CGFloat = 0) -> [CGPoint] {
        var circles = [(x: CGFloat(0), y: CGFloat(0), r: waxBase * scale)]
        for l in waxLobes {
            let a = (l.angle + rotation) * .pi / 180
            circles.append((x: l.distance * scale * cos(a), y: l.distance * scale * sin(a), r: l.radius * scale))
        }
        let k = smoothing / scale
        return (0..<samples).map { i in
            let t = 2 * CGFloat.pi * CGFloat(i) / CGFloat(samples), ux = cos(t), uy = sin(t)
            let hits = circles.compactMap { c -> CGFloat? in
                let p = ux * c.x + uy * c.y, disc = c.r * c.r - (c.x * c.x + c.y * c.y) + p * p
                return disc >= 0 ? p + disc.squareRoot() : nil
            }
            let m = hits.max() ?? waxBase
            let r = m + log(hits.reduce(0) { $0 + exp(k * ($1 - m)) }) / k + offset
            return CGPoint(x: center + r * ux, y: center + r * uy)
        }
    }

    static let waxOutline = lobedOutline()
    static let grooveOutline = lobedOutline(scale: imprintScale, rotation: imprintRotation, offset: grooveWidth)
    static let imprintOutline = lobedOutline(scale: imprintScale, rotation: imprintRotation)

    /// Aggiunge un contorno della griglia 1024 scalato nel rettangolo.
    static func add(_ outline: [CGPoint], to p: inout Path, in rect: CGRect) {
        let s = rect.width / canvas
        p.addLines(outline.map { CGPoint(x: rect.minX + $0.x * s, y: rect.minY + $0.y * s) })
        p.closeSubpath()
    }
}

/// Cera del sigillo con la scanalatura vuota: riempire con FillStyle(eoFill: true).
struct LogoWaxShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        LogoGeometry.add(LogoGeometry.waxOutline, to: &p, in: rect)
        LogoGeometry.add(LogoGeometry.grooveOutline, to: &p, in: rect)
        return p
    }
}

/// Impronta blu al centro del sigillo, col foro vuoto: riempire con FillStyle(eoFill: true).
struct LogoImprintShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        LogoGeometry.add(LogoGeometry.imprintOutline, to: &p, in: rect)
        let s = rect.width / LogoGeometry.canvas, r = LogoGeometry.holeRadius * s
        let c = CGPoint(x: rect.minX + LogoGeometry.center * s, y: rect.minY + LogoGeometry.center * s)
        p.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        return p
    }
}
