// Original local icon. Render every size independently on the macOS icon grid.
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func renderIcon(side: Int, url: URL) throws {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: bitmap) else { throw CocoaError(.fileWriteUnknown) }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    let scale = CGFloat(side) / 100
    context.cgContext.scaleBy(x: scale, y: scale)
    let tile = NSBezierPath(roundedRect: NSRect(x: 9, y: 9, width: 82, height: 82), xRadius: 19, yRadius: 19)
    let top = NSColor(srgbRed: 0.13, green: 0.25, blue: 0.39, alpha: 1)
    let bottom = NSColor(srgbRed: 0.025, green: 0.055, blue: 0.13, alpha: 1)
    NSGradient(starting: bottom, ending: top)?.draw(in: tile, angle: 90)
    let mint = NSColor(srgbRed: 0.36, green: 1, blue: 0.79, alpha: 1)
    let azure = NSColor(srgbRed: 0.15, green: 0.71, blue: 1, alpha: 1)
    let heights: [CGFloat] = [18, 34, 52, 26]
    for (index, height) in heights.enumerated() {
        let rect = NSRect(x: 22 + CGFloat(index) * 15, y: 25, width: 11, height: height)
        let bar = NSBezierPath(roundedRect: rect, xRadius: 5.5, yRadius: 5.5)
        NSGradient(starting: azure, ending: mint)?.draw(in: bar, angle: 90)
    }
    guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try png.write(to: url)
}

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 2 ? "@2x" : ""
        try renderIcon(side: points * scale, url: folder.appendingPathComponent("icon_\(points)x\(points)\(suffix).png"))
    }
}
