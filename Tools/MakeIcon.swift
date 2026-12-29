// swift Tools/MakeIcon.swift .build/AppIcon.iconset
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let rgb = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    let channels = [16, 8, 0].map { CGFloat((hex >> $0) & 255) / 255 }
    return CGColor(colorSpace: rgb, components: channels + [alpha])!
}

// A continuous corner, repeated by quarter turns around the center of the tile.
func tile() -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 0, y: 412))
    for turn in 0..<4 {
        let t = CGAffineTransform(rotationAngle: -.pi / 2 * CGFloat(turn))
        path.addLine(to: CGPoint(x: 134, y: 412), transform: t)
        path.addCurve(to: CGPoint(x: 359, y: 359), control1: CGPoint(x: 266, y: 412),
                      control2: CGPoint(x: 320, y: 398), transform: t)
        path.addCurve(to: CGPoint(x: 412, y: 134), control1: CGPoint(x: 398, y: 320),
                      control2: CGPoint(x: 412, y: 266), transform: t)
    }
    path.closeSubpath()
    var center = CGAffineTransform(translationX: 512, y: 512)
    return path.copy(using: &center)!
}

// Coordinates are in the unflipped Quartz space. The two tails curl down and left.
func quotationMarks(small: Bool) -> CGPath {
    let path = CGMutablePath()
    for center: CGFloat in small ? [373, 651] : [380, 644] {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x + center, y: y) }
        path.move(to: p(-112, 584))
        path.addCurve(to: p(0, 698), control1: p(-112, 648), control2: p(-64, 698))
        path.addCurve(to: p(114, 563), control1: p(71, 698), control2: p(114, 642))
        path.addCurve(to: p(-29, 308), control1: p(114, 452), control2: p(62, 359))
        path.addCurve(to: p(-73, 320), control1: p(-44, 299), control2: p(-64, 305))
        path.addLine(to: p(-84, 338))
        path.addCurve(to: p(-74, 383), control1: p(-94, 354), control2: p(-89, 372))
        path.addCurve(to: p(-5, 472), control1: p(-37, 408), control2: p(-13, 440))
        path.addCurve(to: p(-112, 584), control1: p(-65, 475), control2: p(-112, 522))
        path.closeSubpath()
    }
    return path
}

func render(_ pixels: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                        bytesPerRow: 0, space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 1024
    ctx.scaleBy(x: scale, y: scale)
    let small = pixels <= 32
    let base = tile(), marks = quotationMarks(small: small)

    func shade(_ path: CGPath, _ colors: [CGColor], from: CGPoint, to: CGPoint) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let gradient = CGGradient(colorsSpace: rgb, colors: colors as CFArray, locations: nil)!
        ctx.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }

    func castShadow(_ path: CGPath, _ tint: CGColor, drop: CGFloat, blur: CGFloat) {
        ctx.saveGState()
        // Quartz shadow geometry is in device space, independent of the CTM.
        ctx.setShadow(offset: CGSize(width: 0, height: -drop * scale), blur: blur * scale, color: tint)
        ctx.setFillColor(tint)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()
    }

    castShadow(base, color(0x0c1538, 0.28), drop: 16, blur: 25)
    shade(base, [color(0x29d7ee), color(0x1485f5), color(0x5140d9)],
          from: CGPoint(x: 310, y: 948), to: CGPoint(x: 706, y: 90))
    if !small {
        ctx.saveGState()
        ctx.addPath(base)
        ctx.clip()
        let glint = CGMutablePath()
        glint.move(to: CGPoint(x: 70, y: 342))
        glint.addCurve(to: CGPoint(x: 975, y: 643), control1: CGPoint(x: 405, y: 598),
                       control2: CGPoint(x: 750, y: 390))
        glint.addLine(to: CGPoint(x: 975, y: 950))
        glint.addLine(to: CGPoint(x: 70, y: 950))
        glint.closeSubpath()
        shade(glint, [color(0xffffff, 0.17), color(0xffffff, 0)],
              from: CGPoint(x: 72, y: 480), to: CGPoint(x: 865, y: 848))
        shade(base.copy(strokingWithWidth: 15, lineCap: .round, lineJoin: .round, miterLimit: 1),
              [color(0xffffff, 0.62), color(0xffffff, 0.06), color(0x93baff, 0.48)],
              from: CGPoint(x: 450, y: 924), to: CGPoint(x: 559, y: 100))
        ctx.restoreGState()
    }
    castShadow(marks, color(0x08279b, 0.46), drop: 17, blur: 22)
    shade(marks, [color(0xffffff), color(0xf7fcff), color(0xc6e8ff)],
          from: CGPoint(x: 512, y: 676), to: CGPoint(x: 512, y: 296))
    return ctx.makeImage()!
}

guard CommandLine.arguments.count == 2 else { fatalError("Provide the output .iconset directory") }
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for density in [1, 2] {
        let suffix = density == 2 ? "@2x" : ""
        let url = directory.appendingPathComponent("icon_\(points)x\(points)\(suffix).png")
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, render(points * density), nil)
        guard CGImageDestinationFinalize(destination) else { fatalError("Failed to write \(url.path)") }
    }
}
