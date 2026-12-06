// File generato da scripts/icon/generate.mjs: non modificarlo a mano.
// Geometria e colori del sigillo, identici ai livelli di AppIcon.icon (griglia 1024).
import SwiftUI

enum LogoGeometry {
    static let canvas: CGFloat = 1024
    static let center: CGFloat = 512
    static let imprintRadius: CGFloat = 243
    static let grooveRadius: CGFloat = 300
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

    /// Contorno della cera sulla griglia 1024: smooth-max dei punti d'uscita del raggio dai cerchi (come il generatore).
    static let waxOutline: [CGPoint] = {
        var circles = [(x: CGFloat(0), y: CGFloat(0), r: waxBase)]
        for l in waxLobes {
            let a = l.angle * .pi / 180
            circles.append((x: l.distance * cos(a), y: l.distance * sin(a), r: l.radius))
        }
        return (0..<samples).map { i in
            let t = 2 * CGFloat.pi * CGFloat(i) / CGFloat(samples), ux = cos(t), uy = sin(t)
            let hits = circles.compactMap { c -> CGFloat? in
                let p = ux * c.x + uy * c.y, disc = c.r * c.r - (c.x * c.x + c.y * c.y) + p * p
                return disc >= 0 ? p + disc.squareRoot() : nil
            }
            let m = hits.max() ?? waxBase
            let r = m + log(hits.reduce(0) { $0 + exp(smoothing * ($1 - m)) }) / smoothing
            return CGPoint(x: center + r * ux, y: center + r * uy)
        }
    }()
}

/// Cera del sigillo con la scanalatura vuota: riempire con FillStyle(eoFill: true).
struct LogoWaxShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / LogoGeometry.canvas
        var p = Path()
        p.addLines(LogoGeometry.waxOutline.map { CGPoint(x: rect.minX + $0.x * s, y: rect.minY + $0.y * s) })
        p.closeSubpath()
        let g = LogoGeometry.grooveRadius * s
        let c = CGPoint(x: rect.minX + LogoGeometry.center * s, y: rect.minY + LogoGeometry.center * s)
        p.addEllipse(in: CGRect(x: c.x - g, y: c.y - g, width: g * 2, height: g * 2))
        return p
    }
}

/// Impronta blu al centro del sigillo.
struct LogoImprintShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / LogoGeometry.canvas, r = LogoGeometry.imprintRadius * s
        let c = CGPoint(x: rect.minX + LogoGeometry.center * s, y: rect.minY + LogoGeometry.center * s)
        return Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    }
}
