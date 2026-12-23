import AppKit

extension MenuBarResourceRenderer {
    static func accentColor(for tone: MenuBarResourceAccentTone, isDarkMenuBar: Bool, alpha: CGFloat = 1) -> NSColor? {
        switch (tone, isDarkMenuBar) {
        case (.normal, _):
            return nil
        case (.warning, true):
            return NSColor(srgbRed: 1.0, green: 0.78, blue: 0.22, alpha: alpha)
        case (.warning, false):
            return NSColor(srgbRed: 0.82, green: 0.45, blue: 0.0, alpha: alpha)
        case (.critical, true):
            return NSColor(srgbRed: 1.0, green: 0.36, blue: 0.34, alpha: alpha)
        case (.critical, false):
            return NSColor(srgbRed: 0.85, green: 0.14, blue: 0.14, alpha: alpha)
        }
    }

    static func drawStackedNetwork(_ speed: NetworkSpeed?, in rect: NSRect, ink: NSColor) {
        let rows = rect.divided(atDistance: rect.height / 2, from: .minYEdge)
        drawValue(speed?.compactUpload ?? "—", in: rows.slice, ink: ink)
        drawValue(speed?.compactDownload ?? "—", in: rows.remainder, ink: ink)
    }

    static func drawValue(_ value: String, in row: NSRect, ink: NSColor) {
        let font = stackedValueFont
        let text = NSAttributedString(string: value, attributes: [
            .font: font,
            .foregroundColor: ink
        ])
        let top = row.midY - font.ascender + font.capHeight / 2
        text.draw(at: NSPoint(x: row.midX - text.size().width / 2, y: top))
    }
}
