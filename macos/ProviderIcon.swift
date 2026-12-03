// Icone dei motori sulle chip dei partecipanti (SVG di lobe-icons in macos/ProviderIcons/).
// Decorative: il nome resta sempre scritto accanto.

import AppKit
import SwiftUI

struct ProviderIcon: View {
    /// Id e modello della voce: la prima regola che corrisponde sceglie l'icona.
    let key: String
    var size: CGFloat = 16

    /// L'ordine conta: "gpt-oss" prima di tutto il resto, "llama" dopo "nemotron".
    private static let rules: [(file: String, words: [String])] = [
        ("openai", ["gpt", "openai"]), ("claude", ["claude"]), ("google", ["gemini", "gemma"]),
        ("qwen", ["qwen", "qwq"]), ("nvidia", ["nemotron", "nvidia"]), ("mistral", ["mistral", "ministral", "magistral", "devstral"]),
        ("baidu", ["ernie", "baidu"]), ("meta", ["llama"]), ("deepseek", ["deepseek"]), ("cohere", ["cohere", "command"]),
        ("zhipu", ["glm", "zhipu", "z-ai"]), ("moonshot", ["kimi", "moonshot"]), ("minimax", ["minimax"]),
    ]
    /// SVG a un solo colore: si tingono col colore del testo, così si vedono anche nello scuro.
    private static let monochrome: Set<String> = ["openai", "moonshot"]
    private static var cache: [String: NSImage] = [:]

    private static func image(_ file: String) -> NSImage? {
        if let i = cache[file] { return i }
        guard let url = Bundle.main.url(forResource: file, withExtension: "svg", subdirectory: "ProviderIcons"),
              let i = NSImage(contentsOf: url) else { return nil }
        i.isTemplate = monochrome.contains(file)
        cache[file] = i
        return i
    }

    var body: some View {
        let k = key.lowercased()
        if let file = Self.rules.first(where: { $0.words.contains { k.contains($0) } })?.file, let image = Self.image(file) {
            Image(nsImage: image).resizable().scaledToFit()
                .frame(width: size, height: size)
                .foregroundStyle(Brand.text)
                .accessibilityHidden(true)
        }
    }
}
