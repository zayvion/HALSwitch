import AppKit

/// Draw at Finder's logical size. Only Finder supplies the two draggable icons.
func drawInstaller(scale: Int, directory: URL) throws {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 640 * scale, pixelsHigh: 400 * scale,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    bitmap.size = NSSize(width: 640, height: 400)
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let canvas = NSRect(origin: .zero, size: bitmap.size)
    let ink = NSColor(srgbRed: 0.06, green: 0.16, blue: 0.32, alpha: 1)
    let blue = NSColor(srgbRed: 0.04, green: 0.39, blue: 0.92, alpha: 1)
    NSGradient(starting: .white, ending: NSColor(srgbRed: 0.85, green: 0.93, blue: 1, alpha: 1))!
        .draw(in: canvas, angle: -90)

    /// Center each language independently so both instructions fit on one line.
    func label(_ text: String, y: CGFloat, size: CGFloat, weight: NSFont.Weight, color: NSColor) {
        let line = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color
        ])
        line.draw(at: NSPoint(x: (640 - line.size().width) / 2, y: y))
    }

    label("HALSwitch", y: 328, size: 32, weight: .bold, color: ink)
    label("将 HALSwitch 拖到右侧的“应用程序”文件夹", y: 293, size: 17, weight: .medium, color: ink)
    label("Drag HALSwitch to the Applications folder on the right.", y: 270, size: 15, weight: .regular, color: ink.withAlphaComponent(0.76))

    // Finder measures down from the top. The icon centers are at y = 212.
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 273, y: 188))
    arrow.line(to: NSPoint(x: 367, y: 188))
    arrow.move(to: NSPoint(x: 348, y: 207))
    arrow.line(to: NSPoint(x: 367, y: 188))
    arrow.line(to: NSPoint(x: 348, y: 169))
    arrow.lineWidth = 6
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    blue.setStroke()
    arrow.stroke()

    // Keep the bilingual exception path below Finder's labels, on an uncluttered background.
    label("若 Apple 无法验证，请点“完成”。仅在确认来源可信后继续", y: 69, size: 13, weight: .medium, color: ink)
    label("系统设置 → 隐私与安全性 → 找到 HALSwitch → 仍要打开", y: 49, size: 14, weight: .semibold, color: ink)
    label("If Apple can’t verify the app, click Done. Continue only if you trust the source.", y: 27, size: 12, weight: .regular, color: ink)
    label("System Settings → Privacy & Security → HALSwitch → Open Anyway", y: 8, size: 13, weight: .semibold, color: ink)
    let name = scale == 1 ? "Install.png" : "Install@2x.png"
    try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
}

for scale in 1...2 {
    try drawInstaller(scale: scale, directory: URL(fileURLWithPath: CommandLine.arguments[1]))
}
