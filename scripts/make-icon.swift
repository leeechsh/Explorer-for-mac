#!/usr/bin/env swift
// Draws the app icon on the macOS icon grid (1024 canvas, 824 body, continuous-curvature corners):
// light from above, a shadow, and a yellow folder holding paper on a light off-white tile.
// The tile stays light like other apps in the Dock. So the outline still shows at small sizes and on light backgrounds,
// the bottom of the tile is pale gray and the folder edges are darker.
// Usage: swift scripts/make-icon.swift OUT.png [size]
// make-icon.sh draws it at several sizes to make Resources/AppIcon.icns.
import AppKit
import CoreGraphics

let args = CommandLine.arguments
guard args.count >= 2 else { print("usage: make-icon.swift OUT.png [size]"); exit(1) }
let outPath = args[1]
let pixels = args.count >= 3 ? Int(args[2]) ?? 1024 : 1024

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!
guard let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
// All coordinates below are on the 1024 canvas (origin at bottom left).
ctx.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
ctx.interpolationQuality = .high

/// Apple icon shape: straight sides with continuous-curvature corners. Only the corners are drawn as superellipse quadrants (n = 5).
func squircle(_ rect: CGRect, radius: CGFloat = 236, n: CGFloat = 5) -> CGPath {
    let path = CGMutablePath()
    let corners: [(CGPoint, CGFloat)] = [
        (CGPoint(x: rect.maxX - radius, y: rect.maxY - radius), 0),
        (CGPoint(x: rect.minX + radius, y: rect.maxY - radius), .pi / 2),
        (CGPoint(x: rect.minX + radius, y: rect.minY + radius), .pi),
        (CGPoint(x: rect.maxX - radius, y: rect.minY + radius), 3 * .pi / 2),
    ]
    let steps = 90
    for (corner, (center, start)) in corners.enumerated() {
        for i in 0...steps {
            let t = start + CGFloat(i) / CGFloat(steps) * .pi / 2
            let c = cos(t), s = sin(t)
            let x = center.x + radius * (c < 0 ? -1 : 1) * pow(abs(c), 2 / n)
            let y = center.y + radius * (s < 0 ? -1 : 1) * pow(abs(s), 2 / n)
            corner == 0 && i == 0 ? path.move(to: CGPoint(x: x, y: y)) : path.addLine(to: CGPoint(x: x, y: y))
        }
    }
    path.closeSubpath()
    return path
}

func linear(_ colors: [CGColor], from start: CGPoint, to end: CGPoint, locations: [CGFloat]? = nil) {
    let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
    ctx.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func fill(_ path: CGPath, shadow: (blur: CGFloat, y: CGFloat, color: CGColor)? = nil,
          gradient: ([CGColor], CGFloat, CGFloat)) {
    if let shadow {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: shadow.y), blur: shadow.blur, color: shadow.color)
        ctx.addPath(path)
        ctx.setFillColor(gradient.0.last!)
        ctx.fillPath()
        ctx.restoreGState()
    }
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let box = path.boundingBox
    linear(gradient.0, from: CGPoint(x: box.midX, y: gradient.1), to: CGPoint(x: box.midX, y: gradient.2))
    ctx.restoreGState()
}

// MARK: Body

let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = squircle(body)
// Soft shadow falling below the body (macOS icon grid).
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0x000000, 0.28))
ctx.addPath(bodyPath)
ctx.setFillColor(rgb(0xE9ECF1))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(bodyPath)
ctx.clip()
// White at the top, fading to pale gray toward the bottom: the tile edge shows even on light backgrounds.
linear([rgb(0xFFFFFF), rgb(0xF6F7F9), rgb(0xE6E9EE)], from: CGPoint(x: 512, y: 924), to: CGPoint(x: 512, y: 100),
       locations: [0, 0.5, 1])
ctx.restoreGState()

// Hairline just inside the edge: keeps the white tile from vanishing into a white background.
ctx.saveGState()
ctx.addPath(bodyPath)
ctx.setLineWidth(4)
ctx.replacePathWithStrokedPath()
ctx.clip()
ctx.addPath(bodyPath)
ctx.clip()
linear([rgb(0x000000, 0.05), rgb(0x000000, 0.12)], from: CGPoint(x: 512, y: 924), to: CGPoint(x: 512, y: 100))
ctx.restoreGState()

/// Draws a thin line just inside the panel edge so the yellow panel keeps its outline at small sizes.
func outline(_ path: CGPath, _ color: CGColor, width: CGFloat = 6) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.addPath(path)
    ctx.setLineWidth(width)
    ctx.setStrokeColor(color)
    ctx.strokePath()
    ctx.restoreGState()
}

// MARK: Folder

let left: CGFloat = 236, right: CGFloat = 788
let bottom: CGFloat = 290

/// Back panel: a rounded panel with a tab at the top left.
func backPanel() -> CGPath {
    let top: CGFloat = 672, tabTop: CGFloat = 718, tabRight: CGFloat = 446
    let r: CGFloat = 36, tr: CGFloat = 24
    let p = CGMutablePath()
    p.move(to: CGPoint(x: left + r, y: bottom))
    p.addLine(to: CGPoint(x: right - r, y: bottom))
    p.addArc(tangent1End: CGPoint(x: right, y: bottom), tangent2End: CGPoint(x: right, y: bottom + r), radius: r)
    p.addLine(to: CGPoint(x: right, y: top - r))
    p.addArc(tangent1End: CGPoint(x: right, y: top), tangent2End: CGPoint(x: right - r, y: top), radius: r)
    // The right side of the tab slopes down.
    p.addLine(to: CGPoint(x: tabRight + 44, y: top))
    p.addCurve(to: CGPoint(x: tabRight, y: tabTop - 6),
               control1: CGPoint(x: tabRight + 20, y: top), control2: CGPoint(x: tabRight + 18, y: tabTop - 6))
    p.addLine(to: CGPoint(x: left + tr, y: tabTop))
    p.addArc(tangent1End: CGPoint(x: left, y: tabTop), tangent2End: CGPoint(x: left, y: tabTop - tr), radius: tr)
    p.addLine(to: CGPoint(x: left, y: bottom + r))
    p.addArc(tangent1End: CGPoint(x: left, y: bottom), tangent2End: CGPoint(x: left + r, y: bottom), radius: r)
    p.closeSubpath()
    return p
}

let back = backPanel()
fill(back, shadow: (24, -14, rgb(0x5A3A00, 0.24)), gradient: ([rgb(0xF2A62A), rgb(0xDB8414)], 718, bottom))
outline(back, rgb(0xA85F00, 0.35))

// Two sheets of paper inside the folder.
func paper(_ rect: CGRect, angle: CGFloat, color: CGColor, lines: Bool) {
    ctx.saveGState()
    ctx.translateBy(x: rect.midX, y: rect.midY)
    ctx.rotate(by: angle * .pi / 180)
    let local = CGRect(x: -rect.width / 2, y: -rect.height / 2, width: rect.width, height: rect.height)
    let path = CGPath(roundedRect: local, cornerWidth: 14, cornerHeight: 14, transform: nil)
    ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 10, color: rgb(0x7A4A00, 0.25))
    ctx.addPath(path)
    ctx.setFillColor(color)
    ctx.fillPath()
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    if lines {
        ctx.setFillColor(rgb(0xC9D3E0))
        for (index, width) in [260, 320, 220].enumerated() {
            let y = local.maxY - 46 - CGFloat(index) * 30
            let bar = CGRect(x: local.minX + 44, y: y, width: CGFloat(width), height: 12)
            ctx.addPath(CGPath(roundedRect: bar, cornerWidth: 6, cornerHeight: 6, transform: nil))
            ctx.fillPath()
        }
    }
    ctx.restoreGState()
}

paper(CGRect(x: 300, y: 400, width: 430, height: 296), angle: 4, color: rgb(0xE8EDF4), lines: false)
paper(CGRect(x: 288, y: 392, width: 440, height: 296), angle: -3, color: rgb(0xFFFFFF), lines: true)

// Front panel: a slightly shorter, lighter panel with light on its top edge.
let frontTop: CGFloat = 616
let frontRect = CGRect(x: left, y: bottom, width: right - left, height: frontTop - bottom)
let front = CGPath(roundedRect: frontRect, cornerWidth: 36, cornerHeight: 36, transform: nil)
fill(front, shadow: (18, 6, rgb(0x8A5200, 0.35)), gradient: ([rgb(0xFFE27D), rgb(0xFFCF4A), rgb(0xF9B92E)], frontTop, bottom))
ctx.saveGState()
ctx.addPath(front)
ctx.clip()
// Highlight on the top edge.
linear([rgb(0xFFFFFF, 0.65), rgb(0xFFFFFF, 0)], from: CGPoint(x: 512, y: frontTop), to: CGPoint(x: 512, y: frontTop - 14))
// Darken the bottom a little to give it thickness.
linear([rgb(0x000000, 0), rgb(0xA05A00, 0.26)], from: CGPoint(x: 512, y: bottom + 90), to: CGPoint(x: 512, y: bottom))
ctx.restoreGState()
outline(front, rgb(0xC07A00, 0.40))

guard let image = ctx.makeImage() else { exit(1) }
let rep = NSBitmapImageRep(cgImage: image)
guard let data = rep.representation(using: .png, properties: [:]) else { exit(1) }
try data.write(to: URL(fileURLWithPath: outPath))
