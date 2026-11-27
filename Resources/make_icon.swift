import AppKit
import Foundation

// Генератор иконки VideoGrabber.icns.
// Запуск: swiftc -O Resources/make_icon.swift -o /tmp/make_icon && /tmp/make_icon
// Затем: iconutil -c icns Resources/AppIcon.iconset -o Resources/AppIcon.icns

let outputDir = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "Resources/AppIcon.iconset"

let fm = FileManager.default
try? fm.createDirectory(atPath: outputDir, withIntermediateDirectories: true)
for file in (try? fm.contentsOfDirectory(atPath: outputDir)) ?? [] {
    if file.hasSuffix(".png") {
        try? fm.removeItem(atPath: outputDir + "/" + file)
    }
}

let sizes: [(name: String, pixels: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

func render(_ pixels: Int) -> Data? {
    let side = CGFloat(pixels)
    let rect = NSRect(x: 0, y: 0, width: side, height: side)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high

    // Фон: скруглённый квадрат с градиентом.
    let radius = side * 0.225
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    let gradient = NSGradient(starting: NSColor(red: 0.31, green: 0.65, blue: 1.0, alpha: 1),
                              ending: NSColor(red: 0.03, green: 0.35, blue: 0.85, alpha: 1))!
    gradient.draw(in: path, angle: -90)

    // Мягкая внутренняя обводка.
    NSColor.white.withAlphaComponent(0.28).setStroke()
    let inset = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1),
                             xRadius: radius - 1, yRadius: radius - 1)
    inset.lineWidth = max(1, side / 256)
    inset.stroke()

    // Стрелка загрузки из SF Symbols.
    let pointSize = side * 0.60
    let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .bold)
        .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
    if let tinted = NSImage(systemSymbolName: "arrow.down.circle",
                            accessibilityDescription: nil)?
        .withSymbolConfiguration(config) {
        let imageSide = side * 0.72
        let imageRect = NSRect(
            x: (side - imageSide) / 2,
            y: (side - imageSide) / 2,
            width: imageSide,
            height: imageSide
        )
        tinted.draw(in: imageRect)
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for item in sizes {
    guard let data = render(item.pixels) else {
        FileHandle.standardError.write("Не удалось отрисовать \(item.name)\n".data(using: .utf8)!)
        continue
    }
    let url = URL(fileURLWithPath: outputDir).appendingPathComponent(item.name)
    try? data.write(to: url)
    print("\(item.name): \(data.count) bytes")
}
