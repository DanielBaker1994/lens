// text-image.swift: render TEXT large, black on white, to a PNG. Usage: swift text-image.swift OUT.png "LENS SHOT 4721"
import AppKit
let a = CommandLine.arguments
guard a.count == 3 else { FileHandle.standardError.write(Data("usage: text-image OUT.png TEXT\n".utf8)); exit(2) }
let font = NSFont.systemFont(ofSize: 64, weight: .bold)
let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
let s = NSAttributedString(string: a[2], attributes: attrs)
let size = NSSize(width: ceil(s.size().width) + 80, height: ceil(s.size().height) + 80)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor.white.setFill(); NSRect(origin: .zero, size: size).fill()
s.draw(at: NSPoint(x: 40, y: 40))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[1]))
