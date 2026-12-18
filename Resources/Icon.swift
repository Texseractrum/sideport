import AppKit

let base = CommandLine.arguments[1]
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = size * scale
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let s = CGFloat(px) / 1024
        NSGraphicsContext.current!.cgContext.scaleBy(x: s, y: s)
        let body = NSBezierPath(
            roundedRect: NSRect(x: 83, y: 83, width: 858, height: 858), xRadius: 200, yRadius: 200)
        NSGradient(
            starting: NSColor(srgbRed: 0.14, green: 0.34, blue: 0.92, alpha: 1),
            ending: NSColor(srgbRed: 0.13, green: 0.78, blue: 0.9, alpha: 1))!.draw(in: body, angle: 64)
        NSColor.white.setStroke()
        let frame = NSBezierPath(
            roundedRect: NSRect(x: 218, y: 348, width: 588, height: 374), xRadius: 53, yRadius: 53)
        frame.lineWidth = 45
        frame.stroke()
        let baseLine = NSBezierPath()
        baseLine.move(to: NSPoint(x: 400, y: 270))
        baseLine.line(to: NSPoint(x: 622, y: 270))
        baseLine.lineCapStyle = .round
        baseLine.lineWidth = 45
        baseLine.stroke()
        let cursor = NSBezierPath()
        cursor.move(to: NSPoint(x: 490, y: 560))
        for (x, y) in [(563, 247), (622, 348), (741, 211), (801, 268), (677, 404), (789, 439)] {
            cursor.line(to: NSPoint(x: x, y: y))
        }
        cursor.close()
        cursor.lineWidth = 42
        cursor.lineJoinStyle = .round
        NSColor(srgbRed: 0.1, green: 0.42, blue: 0.86, alpha: 1).setStroke()
        cursor.stroke()
        NSColor.white.setFill()
        cursor.fill()
        NSGraphicsContext.restoreGraphicsState()
        try rep.representation(using: .png, properties: [:])!.write(
            to: URL(fileURLWithPath: "\(base)/icon_\(size)x\(size)\(scale == 2 ? "@2x":"").png"))
    }
}
func be(_ n: Int) -> Data {
    var v = UInt32(n).bigEndian
    return withUnsafeBytes(of: &v) { Data($0) }
}
func part(_ name: String, _ content: Data) -> Data { Data(name.utf8) + be(content.count + 8) + content }
var all = Data()
for (key, file) in [
    ("icp4", "16x16"), ("icp5", "32x32"), ("icp6", "32x32@2x"), ("ic07", "128x128"), ("ic08", "256x256"),
    ("ic09", "512x512"), ("ic10", "512x512@2x"), ("ic11", "16x16@2x"), ("ic12", "32x32@2x"),
    ("ic13", "128x128@2x"), ("ic14", "256x256@2x"),
] {
    all.append(part(key, try Data(contentsOf: URL(fileURLWithPath: "\(base)/icon_\(file).png"))))
}
try part("icns", all).write(
    to: URL(fileURLWithPath: base).deletingPathExtension().appendingPathExtension("icns"))
