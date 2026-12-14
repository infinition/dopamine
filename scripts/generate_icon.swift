#!/usr/bin/env swift
import Foundation
import AppKit
import CoreGraphics

func drawIcon(pixelSize: Int) -> CGImage? {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let context = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        return nil
    }

    let scale = CGFloat(pixelSize) / 1024.0
    context.scaleBy(x: scale, y: scale)
    context.setAllowsAntialiasing(true)
    context.setShouldAntialias(true)

    let size: CGFloat = 1024

    // Squircle background
    let backgroundRect = CGRect(x: 52, y: 52, width: size - 104, height: size - 104)
    let backgroundPath = CGPath(
        roundedRect: backgroundRect,
        cornerWidth: 232,
        cornerHeight: 232,
        transform: nil
    )
    context.saveGState()
    context.addPath(backgroundPath)
    context.clip()
    let backgroundColors = [
        CGColor(red: 0.16, green: 0.21, blue: 0.37, alpha: 1.0),
        CGColor(red: 0.07, green: 0.10, blue: 0.19, alpha: 1.0)
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: backgroundColors, locations: [0.0, 1.0]) {
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: backgroundRect.minX, y: backgroundRect.maxY),
            end: CGPoint(x: backgroundRect.maxX, y: backgroundRect.minY),
            options: []
        )
    }
    context.restoreGState()

    // Subtle inner border
    context.saveGState()
    context.addPath(backgroundPath)
    context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.10))
    context.setLineWidth(10)
    context.strokePath()
    context.restoreGState()

    // Sticky note with shadow
    let noteRect = CGRect(x: 208, y: 244, width: 500, height: 500)
    let notePath = CGPath(roundedRect: noteRect, cornerWidth: 64, cornerHeight: 64, transform: nil)
    context.saveGState()
    context.setShadow(
        offset: CGSize(width: 0, height: -26),
        blur: 60,
        color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.45)
    )
    context.addPath(notePath)
    context.setFillColor(CGColor(red: 0.96, green: 0.70, blue: 0.26, alpha: 1.0))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(notePath)
    context.clip()
    let noteColors = [
        CGColor(red: 0.99, green: 0.80, blue: 0.40, alpha: 1.0),
        CGColor(red: 0.91, green: 0.61, blue: 0.18, alpha: 1.0)
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: noteColors, locations: [0.0, 1.0]) {
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: noteRect.minX, y: noteRect.maxY),
            end: CGPoint(x: noteRect.maxX, y: noteRect.minY),
            options: []
        )
    }
    context.restoreGState()

    // Folded corner
    context.saveGState()
    let fold = CGMutablePath()
    fold.move(to: CGPoint(x: noteRect.maxX - 118, y: noteRect.minY))
    fold.addLine(to: CGPoint(x: noteRect.maxX, y: noteRect.minY + 118))
    fold.addLine(to: CGPoint(x: noteRect.maxX, y: noteRect.minY))
    fold.closeSubpath()
    context.addPath(fold)
    context.setFillColor(CGColor(red: 0.82, green: 0.51, blue: 0.12, alpha: 1.0))
    context.fillPath()
    context.restoreGState()

    // Text lines
    let lineColor = CGColor(red: 0.12, green: 0.14, blue: 0.24, alpha: 0.86)
    let lines: [(CGFloat, CGFloat, CGFloat)] = [
        (318, 640, 300),
        (318, 528, 300),
        (318, 416, 190)
    ]
    for (x, y, width) in lines {
        let rect = CGRect(x: x, y: y, width: width, height: 48)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: 24, cornerHeight: 24, transform: nil))
        context.setFillColor(lineColor)
        context.fillPath()
    }

    // Edge tabs on the right
    let dots: [(CGFloat, CGColor)] = [
        (770, CGColor(red: 0.30, green: 0.58, blue: 0.99, alpha: 1.0)),
        (636, CGColor(red: 0.24, green: 0.80, blue: 0.58, alpha: 1.0)),
        (502, CGColor(red: 0.95, green: 0.44, blue: 0.38, alpha: 1.0))
    ]
    for (y, color) in dots {
        context.setFillColor(color)
        context.fillEllipse(in: CGRect(x: 786, y: y - 38, width: 76, height: 76))
    }

    return context.makeImage()
}

func writePNG(pixelSize: Int, to url: URL) throws {
    guard let image = drawIcon(pixelSize: pixelSize) else {
        throw NSError(domain: "DopamineIcon", code: 1)
    }
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "DopamineIcon", code: 2)
    }
    try data.write(to: url)
}

let args = CommandLine.arguments
let outputPath = args.count > 1 ? args[1] : "Resources/AppIcon.icns"
let outputURL = URL(fileURLWithPath: outputPath)

let fileManager = FileManager.default
let tempRoot = fileManager.temporaryDirectory.appendingPathComponent("DopamineIcon-\(UUID().uuidString)")
let iconsetURL = tempRoot.appendingPathComponent("AppIcon.iconset")
try fileManager.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let entries: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (name, size) in entries {
    try writePNG(pixelSize: size, to: iconsetURL.appendingPathComponent(name))
}

try fileManager.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconsetURL.path, "-o", outputURL.path]
try iconutil.run()
iconutil.waitUntilExit()

if iconutil.terminationStatus != 0 {
    fputs("iconutil failed with status \(iconutil.terminationStatus)\n", stderr)
    exit(1)
}

if args.count > 2 {
    let pngURL = URL(fileURLWithPath: args[2])
    try fileManager.createDirectory(at: pngURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try writePNG(pixelSize: 512, to: pngURL)
}

try? fileManager.removeItem(at: tempRoot)
print("Generated \(outputPath)")
