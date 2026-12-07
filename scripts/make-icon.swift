#!/usr/bin/env swift
// 앱 아이콘을 그린다: macOS 아이콘 격자 (1024 캔버스, 824 몸체, 연속 곡률 모서리)에
// 위에서 비치는 빛, 그림자, 종이가 든 노란 폴더.
// 사용법: swift scripts/make-icon.swift OUT.png [크기]
// make-icon.sh 가 여러 크기로 그려 Resources/AppIcon.icns 를 만든다.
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
// 아래 좌표는 모두 1024 캔버스 기준이다 (원점은 왼쪽 아래).
ctx.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
ctx.interpolationQuality = .high

/// Apple 아이콘 모양: 곧은 변에 연속 곡률 모서리. 모서리 영역만 초타원 사분면 (n = 5)으로 그린다.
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

// MARK: 몸체

let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = squircle(body)
// 몸체 아래로 떨어지는 부드러운 그림자 (macOS 아이콘 격자).
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0x000000, 0.30))
ctx.addPath(bodyPath)
ctx.setFillColor(rgb(0x1F6FD9))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(bodyPath)
ctx.clip()
linear([rgb(0x63B6FF), rgb(0x2C86F0), rgb(0x1A62D0)], from: CGPoint(x: 512, y: 924), to: CGPoint(x: 512, y: 100),
       locations: [0, 0.55, 1])
// 위쪽에서 비치는 빛.
let glow = CGGradient(colorsSpace: space, colors: [rgb(0xFFFFFF, 0.28), rgb(0xFFFFFF, 0)] as CFArray, locations: nil)!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 1000), startRadius: 0,
                       endCenter: CGPoint(x: 512, y: 1000), endRadius: 620, options: [])
ctx.restoreGState()

// 가장자리의 얇은 빛 테두리: 위는 밝게, 아래는 사라지게.
ctx.saveGState()
ctx.addPath(bodyPath)
ctx.setLineWidth(4)
ctx.replacePathWithStrokedPath()
ctx.clip()
ctx.addPath(bodyPath)
ctx.clip()
linear([rgb(0xFFFFFF, 0.45), rgb(0xFFFFFF, 0.0)], from: CGPoint(x: 512, y: 924), to: CGPoint(x: 512, y: 560))
ctx.restoreGState()

// MARK: 폴더

let left: CGFloat = 236, right: CGFloat = 788
let bottom: CGFloat = 290

/// 뒤판: 왼쪽 위에 탭이 달린 둥근 판.
func backPanel() -> CGPath {
    let top: CGFloat = 672, tabTop: CGFloat = 718, tabRight: CGFloat = 446
    let r: CGFloat = 36, tr: CGFloat = 24
    let p = CGMutablePath()
    p.move(to: CGPoint(x: left + r, y: bottom))
    p.addLine(to: CGPoint(x: right - r, y: bottom))
    p.addArc(tangent1End: CGPoint(x: right, y: bottom), tangent2End: CGPoint(x: right, y: bottom + r), radius: r)
    p.addLine(to: CGPoint(x: right, y: top - r))
    p.addArc(tangent1End: CGPoint(x: right, y: top), tangent2End: CGPoint(x: right - r, y: top), radius: r)
    // 탭 오른쪽은 비스듬히 내려온다.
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
fill(back, shadow: (24, -14, rgb(0x0A2A66, 0.35)), gradient: ([rgb(0xF7B733), rgb(0xE9961B)], 718, bottom))

// 폴더 안의 종이 두 장.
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

// 앞판: 살짝 짧고 밝은 판. 위 가장자리에 빛.
let frontTop: CGFloat = 616
let frontRect = CGRect(x: left, y: bottom, width: right - left, height: frontTop - bottom)
let front = CGPath(roundedRect: frontRect, cornerWidth: 36, cornerHeight: 36, transform: nil)
fill(front, shadow: (18, 6, rgb(0x8A5200, 0.35)), gradient: ([rgb(0xFFE27D), rgb(0xFFCF4A), rgb(0xF9B92E)], frontTop, bottom))
ctx.saveGState()
ctx.addPath(front)
ctx.clip()
// 위 가장자리 하이라이트.
linear([rgb(0xFFFFFF, 0.65), rgb(0xFFFFFF, 0)], from: CGPoint(x: 512, y: frontTop), to: CGPoint(x: 512, y: frontTop - 14))
// 아래쪽을 조금 어둡게 해 두께를 준다.
linear([rgb(0x000000, 0), rgb(0xA05A00, 0.18)], from: CGPoint(x: 512, y: bottom + 90), to: CGPoint(x: 512, y: bottom))
ctx.restoreGState()

guard let image = ctx.makeImage() else { exit(1) }
let rep = NSBitmapImageRep(cgImage: image)
guard let data = rep.representation(using: .png, properties: [:]) else { exit(1) }
try data.write(to: URL(fileURLWithPath: outPath))
