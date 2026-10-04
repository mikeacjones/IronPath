#!/usr/bin/env swift
// Renders IronPath's app icon: a barbell end loaded with four plates that grow and warm in
// color left to right, echoing a mesocycle's four building weeks of rising effort.
//
//   swift scripts/render-app-icon.swift [output-directory]
//
// Writes AppIcon-1024.png (opaque), AppIcon-Dark-1024.png and AppIcon-Tinted-1024.png
// (transparent backgrounds, as iOS expects for those appearances).

import AppKit
import CoreGraphics

let size = 1024.0
let outputDirectory = CommandLine.arguments.count > 1
    ? URL(fileURLWithPath: CommandLine.arguments[1])
    : URL(fileURLWithPath: "IronPath/Assets.xcassets/AppIcon.appiconset")

enum Variant { case standard, dark, tinted }

func rgb(_ hex: UInt32, _ alpha: Double = 1) -> CGColor {
    CGColor(
        srgbRed: Double((hex >> 16) & 0xFF) / 255,
        green: Double((hex >> 8) & 0xFF) / 255,
        blue: Double(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func gray(_ white: Double, _ alpha: Double = 1) -> CGColor {
    CGColor(srgbRed: white, green: white, blue: white, alpha: alpha)
}

func linearGradient(_ context: CGContext, in rect: CGRect, colors: [CGColor], from start: CGPoint, to end: CGPoint) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
    context.saveGState()
    context.clip(to: rect)
    context.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.restoreGState()
}

/// Fills a rounded rect with a vertical gradient (lighter at the top) and a soft left-edge highlight.
func drawSolid(_ context: CGContext, _ rect: CGRect, radius: Double, top: CGColor, bottom: CGColor, highlight: CGColor?) {
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    context.saveGState()
    context.addPath(path)
    context.clip()
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let gradient = CGGradient(colorsSpace: space, colors: [top, bottom] as CFArray, locations: nil)!
    context.drawLinearGradient(gradient, start: CGPoint(x: rect.midX, y: rect.minY), end: CGPoint(x: rect.midX, y: rect.maxY), options: [])
    if let highlight {
        let band = CGRect(x: rect.minX + rect.width * 0.14, y: rect.minY + radius, width: rect.width * 0.16, height: rect.height - radius * 2)
        context.addPath(CGPath(roundedRect: band, cornerWidth: band.width / 2, cornerHeight: band.width / 2, transform: nil))
        context.setFillColor(highlight)
        context.fillPath()
    }
    context.restoreGState()
}

func render(_ variant: Variant) -> Data {
    let opaque = variant == .standard
    let context = CGContext(
        data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: (opaque ? CGImageAlphaInfo.noneSkipLast : CGImageAlphaInfo.premultipliedLast).rawValue
    )!
    // Draw in top-left coordinates.
    context.translateBy(x: 0, y: size)
    context.scaleBy(x: 1, y: -1)
    let canvas = CGRect(x: 0, y: 0, width: size, height: size)

    if variant == .standard {
        linearGradient(context, in: canvas, colors: [rgb(0x2B2F37), rgb(0x0D0E11)], from: .zero, to: CGPoint(x: size, y: size))
        // Warm glow behind the heaviest plates.
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let glow = CGGradient(colorsSpace: space, colors: [rgb(0xE8343B, 0.20), rgb(0xE8343B, 0)] as CFArray, locations: [0, 1])!
        context.drawRadialGradient(glow, startCenter: CGPoint(x: 560, y: 512), startRadius: 0, endCenter: CGPoint(x: 560, y: 512), endRadius: 540, options: [])
    }

    let barY = 512.0
    let plateWidth = 92.0
    let gap = 18.0
    let heights = [300.0, 420.0, 540.0, 660.0]
    let plateColors: [(top: UInt32, bottom: UInt32)] = [
        (0xFFC85A, 0xF29A2E),
        (0xFF9A45, 0xEB6A2A),
        (0xFF6A45, 0xDD3F2F),
        (0xF8464A, 0xC4203A),
    ]
    let tintedWhites = [0.55, 0.70, 0.85, 1.0]

    let sleeveTipWidth = 64.0
    let collarWidth = 46.0
    let groupWidth = sleeveTipWidth + Double(heights.count) * plateWidth + Double(heights.count) * gap + collarWidth
    let startX = 512.0 - groupWidth / 2 - 40

    let steelTop: CGColor
    let steelBottom: CGColor
    switch variant {
    case .standard, .dark:
        steelTop = rgb(0xF1F3F5)
        steelBottom = rgb(0x8E959E)
    case .tinted:
        steelTop = gray(0.80)
        steelBottom = gray(0.62)
    }

    // Bar: from the sleeve tip through the plates and off the right edge.
    let barHeight = 58.0
    drawSolid(context, CGRect(x: startX, y: barY - barHeight / 2, width: size - startX + 80, height: barHeight),
              radius: barHeight / 2, top: steelTop, bottom: steelBottom, highlight: nil)

    var x = startX + sleeveTipWidth
    for (index, height) in heights.enumerated() {
        let rect = CGRect(x: x, y: barY - height / 2, width: plateWidth, height: height)
        let shadow = CGRect(x: rect.minX + 8, y: rect.minY + 10, width: rect.width, height: rect.height)
        if variant != .tinted {
            context.addPath(CGPath(roundedRect: shadow, cornerWidth: 26, cornerHeight: 26, transform: nil))
            context.setFillColor(gray(0, variant == .standard ? 0.35 : 0.25))
            context.fillPath()
        }
        switch variant {
        case .standard, .dark:
            drawSolid(context, rect, radius: 26, top: rgb(plateColors[index].top), bottom: rgb(plateColors[index].bottom), highlight: gray(1, 0.14))
        case .tinted:
            let white = tintedWhites[index]
            drawSolid(context, rect, radius: 26, top: gray(white), bottom: gray(white * 0.86), highlight: gray(1, 0.12))
        }
        x += plateWidth + gap
    }

    // Collar locking the plates on.
    let collar = CGRect(x: x, y: barY - 82, width: collarWidth, height: 164)
    drawSolid(context, collar, radius: 14, top: steelTop, bottom: steelBottom, highlight: gray(1, 0.35))

    let image = context.makeImage()!
    let bitmap = NSBitmapImageRep(cgImage: image)
    return bitmap.representation(using: .png, properties: [:])!
}

try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
for (variant, name) in [(Variant.standard, "AppIcon-1024.png"), (.dark, "AppIcon-Dark-1024.png"), (.tinted, "AppIcon-Tinted-1024.png")] {
    let url = outputDirectory.appendingPathComponent(name)
    try render(variant).write(to: url)
    print("Wrote \(url.path)")
}
