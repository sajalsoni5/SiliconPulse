import AppKit

// Finder uses points for both the background size and the icon positions.
let size = NSSize(width: 1024, height: 640)
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2048, pixelsHigh: 1280,
                              bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                              isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
bitmap.size = size
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
let bounds = NSRect(origin: .zero, size: size)
let gradient = NSGradient(starting: NSColor(srgbRed: 0.046, green: 0.015, blue: 0.18, alpha: 1),
                          ending: NSColor(srgbRed: 0.006, green: 0.004, blue: 0.035, alpha: 1))!
gradient.draw(in: bounds, relativeCenterPosition: NSPoint(x: 0, y: -0.85))

let glow = NSShadow()
glow.shadowOffset = .zero
glow.shadowBlurRadius = 34
glow.shadowColor = NSColor.white.withAlphaComponent(0.25)
glow.set()
let title = "Drag SiliconPulse into Applications" as NSString
let style: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 51, weight: .bold),
                                            .foregroundColor: NSColor(white: 0.94, alpha: 1)]
let textSize = title.size(withAttributes: style)
precondition(textSize.width < 980)
title.draw(at: NSPoint(x: (1024 - textSize.width) / 2, y: 524 - textSize.height / 2), withAttributes: style)
NSColor(white: 0.91, alpha: 1).setFill()
for x in [223, 801] {
    let label = NSRect(x: x - 96, y: 112, width: 192, height: 50)
    NSBezierPath(roundedRect: label, xRadius: 25, yRadius: 25).fill()
}

NSShadow().set()
let arrow = NSBezierPath()
arrow.lineWidth = 9
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
arrow.move(to: NSPoint(x: 412, y: 272))
arrow.curve(to: NSPoint(x: 611, y: 312), controlPoint1: NSPoint(x: 525, y: 235), controlPoint2: NSPoint(x: 500, y: 360))
arrow.move(to: NSPoint(x: 594, y: 340))
arrow.curve(to: NSPoint(x: 611, y: 312), controlPoint1: NSPoint(x: 592, y: 327), controlPoint2: NSPoint(x: 600, y: 317))
arrow.curve(to: NSPoint(x: 579, y: 302), controlPoint1: NSPoint(x: 600, y: 318), controlPoint2: NSPoint(x: 587, y: 312))
NSColor(srgbRed: 0.65, green: 0.64, blue: 0.73, alpha: 1).setStroke()
arrow.stroke()
try bitmap.representation(using: .tiff, properties: [.compressionMethod: NSBitmapImageRep.TIFFCompression.lzw.rawValue])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
