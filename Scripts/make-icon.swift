// Draws the iOS app icon (1024 px, full bleed: iOS rounds the corners) from the Mindmill logo.
// Usage: swift Scripts/make-icon.swift art/mindmill-logo.svg Mindmill/Assets.xcassets/AppIcon.appiconset/icon.png
import AppKit

let logo = NSImage(contentsOfFile: CommandLine.arguments[1])!
let size: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = ctx
let top = NSColor(srgbRed: 1.00, green: 0.97, blue: 0.93, alpha: 1)
let bottom = NSColor(srgbRed: 0.96, green: 0.90, blue: 0.84, alpha: 1)
NSGradient(colors: [top, bottom])!.draw(in: NSRect(x: 0, y: 0, width: size, height: size), angle: -90)
let side = size * 0.82
ctx.imageInterpolation = .high
logo.draw(in: NSRect(x: (size - side) / 2, y: (size - side) / 2, width: side, height: side))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
