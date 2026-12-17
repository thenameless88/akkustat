// Draws the AkkuStat icon: swift icon/make-icon.swift <out.png>
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(deviceRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

// macOS icon grid: 824×824 rounded square, 100 px margin
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)

// shadow
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
rgb(20, 28, 48).setFill(); tilePath.fill()
ctx.restoreGState()

// background: dark blue gradient
ctx.saveGState()
tilePath.addClip()
NSGradient(colors: [rgb(38, 52, 96), rgb(16, 20, 38)])!.draw(in: tile, angle: -90)
// soft highlight on top
NSGradient(colors: [NSColor.white.withAlphaComponent(0.10), NSColor.white.withAlphaComponent(0)])!
    .draw(in: CGRect(x: tile.minX, y: tile.midY, width: tile.width, height: tile.height / 2), angle: -90)

// faint grid lines (chart look)
NSColor.white.withAlphaComponent(0.06).setStroke()
for i in 1..<5 {
    let y = tile.minY + CGFloat(i) * tile.height / 5
    let p = NSBezierPath(); p.move(to: CGPoint(x: tile.minX, y: y)); p.line(to: CGPoint(x: tile.maxX, y: y))
    p.lineWidth = 4; p.stroke()
}

// battery
let body = CGRect(x: 230, y: 380, width: 520, height: 270)
let bodyPath = NSBezierPath(roundedRect: body, xRadius: 62, yRadius: 62)
bodyPath.lineWidth = 34
NSColor.white.withAlphaComponent(0.92).setStroke()
bodyPath.stroke()
let tip = NSBezierPath(roundedRect: CGRect(x: body.maxX + 26, y: body.midY - 55, width: 44, height: 110),
                       xRadius: 20, yRadius: 20)
NSColor.white.withAlphaComponent(0.92).setFill(); tip.fill()

// charge level: green → yellow
let inner = body.insetBy(dx: 42, dy: 42)
let fill = CGRect(x: inner.minX, y: inner.minY, width: inner.width * 0.62, height: inner.height)
let fillPath = NSBezierPath(roundedRect: fill, xRadius: 26, yRadius: 26)
NSGradient(colors: [rgb(52, 211, 120), rgb(170, 225, 70)])!.draw(in: fillPath, angle: 0)

// discharge curve: orange line across the icon
let pts: [CGPoint] = [
    CGPoint(x: 195, y: 770), CGPoint(x: 330, y: 735), CGPoint(x: 430, y: 700),
    CGPoint(x: 530, y: 585), CGPoint(x: 630, y: 545), CGPoint(x: 735, y: 395), CGPoint(x: 820, y: 320),
]
let line = NSBezierPath()
line.move(to: pts[0])
for p in pts.dropFirst() { line.line(to: p) }
line.lineCapStyle = .round
line.lineJoinStyle = .round
// dark outline so it stands out from the battery
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 18, color: rgb(255, 140, 40, 0.7).cgColor)
line.lineWidth = 56; rgb(16, 20, 38).setStroke(); line.stroke()
ctx.restoreGState()
line.lineWidth = 30
rgb(255, 150, 45).setStroke(); line.stroke()

// end point
let end = pts.last!
let dot = NSBezierPath(ovalIn: CGRect(x: end.x - 34, y: end.y - 34, width: 68, height: 68))
rgb(16, 20, 38).setFill(); NSBezierPath(ovalIn: CGRect(x: end.x - 46, y: end.y - 46, width: 92, height: 92)).fill()
rgb(255, 196, 70).setFill(); dot.fill()

ctx.restoreGState()

// border
NSColor.white.withAlphaComponent(0.10).setStroke()
tilePath.lineWidth = 3; tilePath.stroke()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("ikon: \(out)")
