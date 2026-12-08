#!/usr/bin/env node
// Fonte unica del marchio di Krites: il sigillo di ceralacca con l'impronta blu.
// Dalla stessa geometria scrive i livelli SVG e icon.json di macos/AppIcon.icon, macos/BrandLogoGeometry.swift
// (forme e colori di CouncilLogo) e docs/screenshots/favicon.svg (sito). Uso: node scripts/icon/generate.mjs [--check]
// Le immagini PNG pubbliche (icon.png, og.png) le fa scripts/icon/render.sh, che serve macOS.
//   --check: non scrive nulla, esce con 1 se i file generati non corrispondono alla geometria.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const ICON = path.join(ROOT, 'macos/AppIcon.icon');
const SWIFT = path.join(ROOT, 'macos/BrandLogoGeometry.swift');
const FAVICON = path.join(ROOT, 'docs/screenshots/favicon.svg');
const LAYERS = ['01-impronta.svg', '02-cera.svg'];

// Geometria sulla griglia 1024 di Icon Composer, centro (512, 512). Il sigillo occupa la tile come il cerchio
// di Safari e Chrome (raggio medio ~390, massimo ~424). Scanalatura 57 > 1/24 del canvas: regge a 16 px.
export const G = {
  canvas: 1024,
  center: 512,
  // Impronta blu: la stessa forma a lobi della cera in scala (raggio medio 243), con le gobbe allineate a quelle della
  // cera e un foro vuoto al centro (scelta dell'utente del 7 dic 2026).
  imprintScale: 0.6246,
  imprintRotation: 0,
  holeRadius: 100, // foro vuoto al centro dell'impronta
  grooveWidth: 57, // scanalatura vuota tra impronta e cera, misurata lungo il raggio (segue le onde dell'impronta)
  // Cera: unione morbida di cerchi che contengono il centro [angolo in gradi (y verso il basso), distanza, raggio].
  waxBase: 342,
  waxLobes: [[-84, 236, 176], [-28, 255, 146], [30, 238, 171], [92, 260, 139], [146, 233, 179], [206, 253, 144], [262, 243, 159]],
  // Maschera della tile in CouncilLogo: rettangolo a curvatura continua con raggio 266/1024, misurato sui render di
  // ictool (coincide riga per riga con la maschera di macOS 26).
  tileCornerRadius: 266,
  smoothing: 0.036, // durezza dello smooth-max (1/px): più basso = raccordi più morbidi
  samples: 1440,
};

// Colori: chiaro, scuro, tinto (nelle tinte il sistema usa la luminanza: impronta bianca, cera grigia).
export const PALETTE = {
  wax: { light: 0xf26a21, dark: 0xff8a4c, tinted: 0xc8c8c8 },
  imprint: { light: 0x2f6bf0, dark: 0x8aaeff, tinted: 0xffffff },
  // Fondo: gradiente chiarissimo dall'alto (come System Light, ma esplicito perché CouncilLogo lo riproduca)
  // e fondo scuro del marchio.
  tileTop: 0xffffff,
  tileBottom: 0xeeeeef,
  tileDark: 0x1b1c22,
};

const rad = (a) => (a * Math.PI) / 180;
const fmt = (n) => String(+n.toFixed(2));

/** Contorno a lobi: per ogni direzione, smooth-max (log-sum-exp) dei punti d'uscita del raggio dai cerchi della cera,
 *  scalati di `scale`, ruotati di `rotation` gradi e allontanati di `offset` lungo il raggio. */
export function lobedOutline(scale = 1, rotation = 0, offset = 0) {
  const circles = [{ x: 0, y: 0, r: G.waxBase * scale }, ...G.waxLobes.map(([a, d, r]) => ({ x: d * scale * Math.cos(rad(a + rotation)), y: d * scale * Math.sin(rad(a + rotation)), r: r * scale }))];
  const k = G.smoothing / scale;
  const pts = [];
  for (let i = 0; i < G.samples; i++) {
    const t = (2 * Math.PI * i) / G.samples, ux = Math.cos(t), uy = Math.sin(t);
    const hits = [];
    for (const c of circles) {
      const p = ux * c.x + uy * c.y, disc = c.r * c.r - (c.x * c.x + c.y * c.y) + p * p;
      if (disc >= 0) hits.push(p + Math.sqrt(disc));
    }
    const m = Math.max(...hits);
    const r = m + Math.log(hits.reduce((s, h) => s + Math.exp(k * (h - m)), 0)) / k + offset;
    pts.push([G.center + r * ux, G.center + r * uy]);
  }
  return pts;
}
export const waxOutline = () => lobedOutline();
export const imprintOutline = (offset = 0) => lobedOutline(G.imprintScale, G.imprintRotation, offset);

const circlePath = (r) => {
  const c = G.center;
  return 'M' + fmt(c - r) + ' ' + c + ' A' + r + ' ' + r + ' 0 1 0 ' + fmt(c + r) + ' ' + c + ' A' + r + ' ' + r + ' 0 1 0 ' + fmt(c - r) + ' ' + c + ' Z';
};
const hex = (v) => '#' + v.toString(16).padStart(6, '0');
const comps = (v) => [16, 8, 0].map((s) => (((v >> s) & 0xff) / 255).toFixed(5));
const srgb = (v) => 'srgb:' + comps(v).join(',') + ',1.00000';
const swiftHex = (v) => '0x' + v.toString(16).toUpperCase().padStart(6, '0');
const svg = (d, color, evenodd) =>
  '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024"><path d="' + d + '"' + (evenodd ? ' fill-rule="evenodd"' : '') + ' fill="' + hex(color) + '"/></svg>\n';

const polyPath = (pts) => pts.map((p, i) => (i ? 'L' : 'M') + fmt(p[0]) + ' ' + fmt(p[1])).join(' ') + ' Z';

/** Favicon del sito: tile, cera e impronta come l'icona (stessa geometria), con l'aspetto scuro per i browser in
 *  modalità scura. Un punto su due e un decimale: a 16–64 px non si vede differenza e il file resta piccolo. */
function favicon() {
  const light = (pts) => pts.filter((_, i) => i % 2 === 0).map((p, i) => (i ? 'L' : 'M') + p[0].toFixed(1) + ' ' + p[1].toFixed(1)).join(' ') + ' Z';
  const wax = light(waxOutline()) + ' ' + light(imprintOutline(G.grooveWidth));
  const imprint = light(imprintOutline()) + ' ' + circlePath(G.holeRadius);
  return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">\n'
    + '<!-- File generato da scripts/icon/generate.mjs: non modificarlo a mano. -->\n'
    + '<style>@media (prefers-color-scheme: dark) { .t { fill: ' + hex(PALETTE.tileDark) + ' } .w { fill: ' + hex(PALETTE.wax.dark)
    + ' } .i { fill: ' + hex(PALETTE.imprint.dark) + ' } }</style>\n'
    + '<defs><linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="' + hex(PALETTE.tileTop)
    + '"/><stop offset="1" stop-color="' + hex(PALETTE.tileBottom) + '"/></linearGradient></defs>\n'
    + '<rect class="t" width="1024" height="1024" rx="' + G.tileCornerRadius + '" fill="url(#g)"/>\n'
    + '<path class="w" fill-rule="evenodd" fill="' + hex(PALETTE.wax.light) + '" d="' + wax + '"/>\n'
    + '<path class="i" fill-rule="evenodd" fill="' + hex(PALETTE.imprint.light) + '" d="' + imprint + '"/>\n'
    + '</svg>\n';
}

function files() {
  const waxPath = polyPath(waxOutline()) + ' ' + polyPath(imprintOutline(G.grooveWidth));
  const imprintPath = polyPath(imprintOutline()) + ' ' + circlePath(G.holeRadius);
  const fillSpec = (k) => [
    { value: { solid: srgb(PALETTE[k].light) } },
    { appearance: 'dark', value: { solid: srgb(PALETTE[k].dark) } },
    { appearance: 'tinted', value: { solid: srgb(PALETTE[k].tinted) } },
  ];
  const group = (name, file, k) => ({
    name,
    layers: [{ name, 'image-name': file, glass: false, 'fill-specializations': fillSpec(k) }],
    // Nessun effetto (vetro, riflessi, ombra): il logo in-app deve restare identico all'icona.
    specular: false,
    shadow: { kind: 'neutral', opacity: 0 },
    translucency: { enabled: false, value: 0.5 },
    lighting: 'individual',
  });
  const json = {
    'color-space-for-untagged-svg-colors': 'display-p3', // ictool rifiuta 'srgb' qui
    'fill-specializations': [
      { value: { 'linear-gradient': [srgb(PALETTE.tileTop), srgb(PALETTE.tileBottom)], orientation: { start: { x: 0.5, y: 0 }, stop: { x: 0.5, y: 1 } } } },
      { appearance: 'dark', value: { solid: srgb(PALETTE.tileDark) } },
    ],
    groups: [group('impronta', LAYERS[0], 'imprint'), group('cera', LAYERS[1], 'wax')],
    'supported-platforms': { squares: 'shared' },
  };
  const lobes = G.waxLobes.map(([a, d, r]) => '(' + a + ', ' + d + ', ' + r + ')').join(', ');
  const swift = `// File generato da scripts/icon/generate.mjs: non modificarlo a mano.
// Geometria e colori del sigillo, identici ai livelli di AppIcon.icon (griglia 1024).
import SwiftUI

enum LogoGeometry {
    static let canvas: CGFloat = ${G.canvas}
    static let center: CGFloat = ${G.center}
    static let imprintScale: CGFloat = ${G.imprintScale}
    static let imprintRotation: CGFloat = ${G.imprintRotation}
    static let holeRadius: CGFloat = ${G.holeRadius}
    static let grooveWidth: CGFloat = ${G.grooveWidth}
    static let tileCornerRadius: CGFloat = ${G.tileCornerRadius}
    static let waxBase: CGFloat = ${G.waxBase}
    /// Lobi della cera: angolo in gradi (y verso il basso), distanza dal centro, raggio.
    static let waxLobes: [(angle: CGFloat, distance: CGFloat, radius: CGFloat)] = [${lobes}]
    static let smoothing: CGFloat = ${G.smoothing}
    static let samples = ${G.samples}

    static let waxLight: UInt32 = ${swiftHex(PALETTE.wax.light)}
    static let waxDark: UInt32 = ${swiftHex(PALETTE.wax.dark)}
    static let imprintLight: UInt32 = ${swiftHex(PALETTE.imprint.light)}
    static let imprintDark: UInt32 = ${swiftHex(PALETTE.imprint.dark)}
    static let tileTop: UInt32 = ${swiftHex(PALETTE.tileTop)}
    static let tileBottom: UInt32 = ${swiftHex(PALETTE.tileBottom)}
    static let tileDark: UInt32 = ${swiftHex(PALETTE.tileDark)}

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
`;
  return {
    [path.join(ICON, 'Assets', LAYERS[0])]: svg(imprintPath, PALETTE.imprint.light, true),
    [path.join(ICON, 'Assets', LAYERS[1])]: svg(waxPath, PALETTE.wax.light, true),
    [path.join(ICON, 'icon.json')]: JSON.stringify(json, null, 2) + '\n',
    [SWIFT]: swift,
    [FAVICON]: favicon(),
  };
}

const out = files();
const assets = path.join(ICON, 'Assets');
if (process.argv.includes('--check')) {
  const stale = Object.entries(out).filter(([p, c]) => !fs.existsSync(p) || fs.readFileSync(p, 'utf8') !== c).map(([p]) => path.relative(ROOT, p));
  // I file nascosti (.DS_Store di Finder o Icon Composer) non contano.
  const extra = fs.readdirSync(assets).filter((f) => !f.startsWith('.') && !LAYERS.includes(f)).map((f) => 'in più: ' + f);
  if (stale.length || extra.length) {
    console.error('icona non aggiornata: ' + [...stale, ...extra].join(', ') + ' (esegui node scripts/icon/generate.mjs)');
    process.exit(1);
  }
  console.log('icona aggiornata');
} else {
  fs.mkdirSync(assets, { recursive: true });
  for (const f of fs.readdirSync(assets)) if (!f.startsWith('.') && !LAYERS.includes(f)) fs.rmSync(path.join(assets, f));
  for (const [p, c] of Object.entries(out)) { fs.mkdirSync(path.dirname(p), { recursive: true }); fs.writeFileSync(p, c); }
  console.log('scritti: ' + Object.keys(out).map((p) => path.relative(ROOT, p)).join(', '));
}
