import AppKit
import Foundation

let args = CommandLine.arguments
 guard args.count == 3 else { fatalError("usage: render-app-icon.swift input.svg output.icns") }
let input = URL(fileURLWithPath: args[1])
let output = URL(fileURLWithPath: args[2])
guard let image = NSImage(contentsOf: input), let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { fatalError("Unable to render SVG app icon: \(input.path)") }
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current?.imageInterpolation = .high
image.draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024), from: .zero, operation: .copy, fraction: 1)
NSGraphicsContext.restoreGraphicsState()
guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("Unable to encode app icon PNG") }
let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("hp1020-icon-\(UUID().uuidString).png")
try png.write(to: temp)
let iconset = temp.deletingPathExtension().appendingPathExtension("iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
let sizes: [(String, Int)] = [("icon_16x16.png",16),("icon_16x16@2x.png",32),("icon_32x32.png",32),("icon_32x32@2x.png",64),("icon_128x128.png",128),("icon_128x128@2x.png",256),("icon_256x256.png",256),("icon_256x256@2x.png",512),("icon_512x512.png",512),("icon_512x512@2x.png",1024)]
for (name, size) in sizes {
    let dest = iconset.appendingPathComponent(name)
    let process = Process(); process.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
    process.arguments = ["-z", "\(size)", "\(size)", temp.path, "--out", dest.path]
    try process.run(); process.waitUntilExit(); guard process.terminationStatus == 0 else { fatalError("sips failed for \(name)") }
}
let process = Process(); process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try process.run(); process.waitUntilExit(); guard process.terminationStatus == 0 else { fatalError("iconutil failed") }
try? FileManager.default.removeItem(at: temp); try? FileManager.default.removeItem(at: iconset)
print("Created \(output.path)")
