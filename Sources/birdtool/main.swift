// swift run birdtool icon folder.iconset   draws the app icon in every size
// swift run birdtool logo file.png         draws the icon alone, 1024 pixels wide
// swift run birdtool frames sheet.png      draws frames of the animation, to look them over
// swift run birdtool song file.png         draws the whole performance as an animated PNG
import BirdKit
import CoreGraphics
import Foundation
import ImageIO

func canvas(_ width: Int, _ height: Int) -> CGContext {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: 1, y: -1)
    return context
}

/// Saves a PNG. With more than one image, an animated one: each image stays for its number of seconds.
func save(_ frames: [(image: CGImage, seconds: Double)], to url: URL) {
    let file = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, frames.count, nil)!
    for frame in frames {
        let timing = [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGDelayTime: frame.seconds]]
        CGImageDestinationAddImage(file, frame.image, frames.count > 1 ? timing as CFDictionary : nil)
    }
    guard CGImageDestinationFinalize(file) else { fatalError("could not write \(url.path)") }
}

func save(_ context: CGContext, to url: URL) { save([(context.makeImage()!, 0)], to: url) }

/// The app icon. The margin comes from Apple's template: the art takes 824 of 1024.
func appIcon(_ pixels: Int, pose: Pose = .rest) -> CGContext {
    let context = canvas(pixels, pixels)
    context.translateBy(x: Double(pixels) * 0.0977, y: Double(pixels) * 0.0977)
    BirdDrawing.icon(pose, in: context, side: Double(pixels) * 0.8047)
    return context
}

func iconset(in folder: URL) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for size in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            save(
                appIcon(size * scale), to: folder.appending(path: "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
        }
    }
}

func frameSheet(to url: URL) {
    let times = [0, 0.12, 0.3, 0.42, 0.6, 0.72, 0.95, 1.02, 1.15, 1.3, 1.5, 1.72, 1.9, 2.3]
    let cell = 190
    let context = canvas(7 * cell, 2 * cell)
    context.setFillColor(CGColor(gray: 0.87, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 7 * cell, height: 2 * cell))
    for (i, time) in times.enumerated() {
        let pose = Performance.pose(at: time)
        context.saveGState()
        context.translateBy(x: Double(i % 7 * cell) + 8, y: Double(i / 7 * cell) + 8)
        BirdDrawing.icon(pose, in: context, side: 130)
        context.translateBy(x: 136, y: 90)
        BirdDrawing.glyph(pose, in: context, side: 36, color: CGColor(gray: 0, alpha: 1))
        context.restoreGState()
    }
    save(context, to: url)
}

func song(to url: URL) {
    let rate = 25.0
    let moving = (0...Int(Performance.length * rate)).map { i in
        (image: appIcon(256, pose: Performance.pose(at: Double(i) / rate)).makeImage()!, seconds: 1 / rate)
    }
    // Looks at you for a while before singing again.
    save([(appIcon(256).makeImage()!, 2)] + moving, to: url)
}

let arguments = CommandLine.arguments
let target = URL(fileURLWithPath: arguments.last ?? "")
switch arguments.count == 3 ? arguments[1] : "" {
case "icon": try iconset(in: target)
case "logo": save(appIcon(1024), to: target)
case "frames": frameSheet(to: target)
case "song": song(to: target)
default:
    print("usage: birdtool icon|logo|frames|song <destination>")
    exit(2)
}
