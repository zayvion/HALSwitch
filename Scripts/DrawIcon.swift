import AppKit

/// Generate the original blue waveform directly at each macOS asset size.
/// Run from the project root with "swift Scripts/DrawIcon.swift".
enum AppIcon {
    static let assets = URL(fileURLWithPath: "App/Assets.xcassets")
    static let output = assets.appendingPathComponent("AppIcon.appiconset")
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    /// Use a fixed sRGB palette instead of inheriting the build machine's accent.
    static func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
        let rgb = [16, 8, 0].map { CGFloat((hex >> $0) & 255) / 255 }
        return CGColor(colorSpace: space, components: rgb + [alpha])!
    }

    /// Soft continuous corners, centered in the traditional macOS icon safe area.
    static func tile(inset: CGFloat) -> CGPath {
        let shape = CGMutablePath()
        let radius = 512 - inset
        for i in 0..<512 {
            let angle = CGFloat(i) * .pi / 256
            let x = cos(angle)
            let y = sin(angle)
            let point = CGPoint(x: 512 + radius * copysign(pow(abs(x), 0.43), x),
                                y: 512 + radius * copysign(pow(abs(y), 0.43), y))
            if i == 0 {
                shape.move(to: point)
            } else {
                shape.addLine(to: point)
            }
        }
        shape.closeSubpath()
        return shape
    }

    /// Two staggered crests form an asymmetric audio wave. Simplify the smallest
    /// rendition so the spaces between the capsules stay legible at 16 pixels.
    static func wave(small: Bool) -> CGPath {
        let path = CGMutablePath()
        let heights: [CGFloat] = small ? [150, 352, 550, 280, 430, 245, 128] : [116, 288, 516, 268, 410, 226, 102]
        let offsets: [CGFloat] = small ? [0, 20, 34, 0, -44, -16, 0] : [-8, 32, 36, -12, -54, -28, 4]
        let pitch: CGFloat = small ? 96 : 88
        let width: CGFloat = small ? 64 : 58
        for i in heights.indices {
            let center = 512 + CGFloat(i - 3) * pitch
            let rect = CGRect(x: center - width / 2, y: 512 + offsets[i] - heights[i] / 2,
                              width: width, height: heights[i])
            path.addRoundedRect(in: rect, cornerWidth: width / 2, cornerHeight: width / 2)
        }
        return path
    }

    /// Clip the two gradients to their own paths, keeping the outer canvas transparent.
    static func render(_ pixels: Int) throws -> Data {
        let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let scale = CGFloat(pixels) / 1024
        context.scaleBy(x: scale, y: scale)
        let small = pixels <= 32
        let base = tile(inset: small ? 66 : 100)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -12 * scale), blur: 24 * scale, color: color(0x071228, 0.32))
        context.setFillColor(color(0x122242))
        context.addPath(base)
        context.fillPath()
        context.restoreGState()

        context.saveGState()
        context.addPath(base)
        context.clip()
        let backdrop = CGGradient(colorsSpace: space, colors: [color(0x30486b), color(0x152542), color(0x091425)] as CFArray,
                                  locations: [0, 0.49, 1])!
        context.drawLinearGradient(backdrop, start: CGPoint(x: 450, y: 930), end: CGPoint(x: 560, y: 96),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.setStrokeColor(color(0xc9e4ff, 0.28))
        context.setLineWidth(7)
        context.addPath(base)
        context.strokePath()
        context.restoreGState()

        let mark = wave(small: small)
        context.saveGState()
        context.setShadow(offset: .zero, blur: 36 * scale, color: color(0x067aff, 0.48))
        context.setFillColor(color(0x167bff))
        context.addPath(mark)
        context.fillPath()
        context.restoreGState()
        context.addPath(mark)
        context.clip()
        let blue = CGGradient(colorsSpace: space, colors: [color(0x90eaff), color(0x35adff), color(0x147aff), color(0x4054ff)] as CFArray,
                              locations: [0, 0.38, 0.72, 1])!
        context.drawLinearGradient(blue, start: CGPoint(x: 435, y: 800), end: CGPoint(x: 562, y: 233),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.addPath(mark)
        context.setStrokeColor(color(0xffffff, 0.22))
        context.setLineWidth(4)
        context.strokePath()
        let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
        return bitmap.representation(using: .png, properties: [:])!
    }

    /// Export all ten 1x/2x slots along with a reproducible Xcode catalog.
    static func write() throws {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let info: [String: Any] = ["author": "xcode", "version": 1]
        let format: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys]
        try JSONSerialization.data(withJSONObject: ["info": info], options: format)
            .write(to: assets.appendingPathComponent("Contents.json"))
        var slots: [[String: String]] = []
        for size in [16, 32, 128, 256, 512] {
            for density in [1, 2] {
                let file = "icon_\(size)x\(size)@\(density)x.png"
                try render(size * density).write(to: output.appendingPathComponent(file))
                slots.append(["idiom": "mac", "size": "\(size)x\(size)", "scale": "\(density)x", "filename": file])
            }
        }
        try JSONSerialization.data(withJSONObject: ["info": info, "images": slots], options: format)
            .write(to: output.appendingPathComponent("Contents.json"))
    }
}

try AppIcon.write()
