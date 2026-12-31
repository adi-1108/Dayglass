// swift Tools/Icon.swift build/Dayglass.iconset
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum IconError: Error {
    case render
    case write(URL)
}

private func drawIcon(size: Int) throws -> CGImage {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
        let c = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8,
            bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw IconError.render }
    let scale = CGFloat(size) / 1024
    c.translateBy(x: 0, y: CGFloat(size))
    c.scaleBy(x: scale, y: -scale)
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    func color(_ rgb: UInt32, _ opacity: CGFloat = 1) -> CGColor {
        CGColor(
            srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: opacity)
    }
    func fill(_ path: CGPath, _ colors: [UInt32], _ a: CGPoint, _ b: CGPoint) throws {
        guard
            let gradient = CGGradient(
                colorsSpace: space, colors: colors.map { color($0) } as CFArray,
                locations: nil)
        else { throw IconError.render }
        c.saveGState()
        c.addPath(path)
        c.clip()
        c.drawLinearGradient(gradient, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.restoreGState()
    }

    // One continuous corner repeated around the centre of the macOS icon grid.
    let tile = CGMutablePath()
    tile.move(to: p(400, 100))
    for i in 0..<4 {
        let transform = CGAffineTransform(translationX: 512, y: 512)
            .rotated(by: CGFloat(i) * .pi / 2).translatedBy(x: -512, y: -512)
        tile.addLine(to: p(624, 100), transform: transform)
        tile.addCurve(to: p(799, 114), control1: p(724, 100), control2: p(758, 100), transform: transform)
        tile.addCurve(to: p(910, 225), control1: p(852, 131), control2: p(893, 172), transform: transform)
        tile.addCurve(to: p(924, 400), control1: p(924, 266), control2: p(924, 300), transform: transform)
    }
    tile.closeSubpath()
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -13 * scale), blur: 20 * scale, color: color(0x171032, 0.32))
    c.addPath(tile)
    c.setFillColor(color(0x2C1D54))
    c.fillPath()
    c.restoreGState()
    c.addPath(tile)
    c.clip()
    try fill(tile, [0x392F7B, 0x9C66AD, 0xFF9073, 0xFFC376], p(420, 92), p(555, 690))
    let sun = CGPath(ellipseIn: CGRect(x: 308, y: 264, width: 408, height: 408), transform: nil)
    c.saveGState()
    c.setShadow(offset: .zero, blur: 99 * scale, color: color(0xFFE77B, 0.84))
    c.addPath(sun)
    c.setFillColor(color(0xFFEDC0))
    c.fillPath()
    c.restoreGState()
    try fill(sun, [0xFFFBE6, 0xFFE1A3], p(512, 264), p(512, 586))
    if size >= 64 {
        c.setFillColor(color(0xFFF2DE))
        c.fillEllipse(in: CGRect(x: 282, y: 275, width: 16, height: 16))
        c.fillEllipse(in: CGRect(x: 769, y: 358, width: 11, height: 11))
        let star = CGMutablePath()
        star.move(to: p(703, 184))
        star.addQuadCurve(to: p(737, 227), control: p(707, 222))
        star.addQuadCurve(to: p(703, 270), control: p(707, 232))
        star.addQuadCurve(to: p(669, 227), control: p(699, 232))
        star.addQuadCurve(to: p(703, 184), control: p(699, 222))
        c.addPath(star)
        c.fillPath()
    }

    func hill(
        _ y: CGFloat, _ end: CGFloat, _ a: CGPoint, _ b: CGPoint,
        _ colors: [UInt32], _ startColor: CGPoint, _ endColor: CGPoint
    ) throws {
        let edge = CGMutablePath()
        edge.move(to: p(84, y))
        edge.addCurve(to: p(940, end), control1: a, control2: b)
        edge.addLine(to: p(940, 940))
        edge.addLine(to: p(84, 940))
        edge.closeSubpath()
        try fill(edge, colors, startColor, endColor)
        c.setStrokeColor(color(0xFFDDC3, 0.33))
        c.setLineWidth(5)
        c.addPath(edge)
        c.strokePath()
    }
    try hill(739, 425, p(544, 767), p(612, 429), [0xFF8260, 0xA43F87], p(592, 474), p(806, 657))
    try hill(423, 757, p(450, 413), p(552, 777), [0xBE79E2, 0x733BA2, 0x40216F], p(306, 430), p(549, 745))
    try hill(796, 568, p(544, 862), p(591, 631), [0x755BD1, 0x333078, 0x181642], p(807, 597), p(681, 915))
    try hill(607, 916, p(415, 597), p(570, 934), [0x493D9C, 0x211C55], p(208, 628), p(279, 925))
    c.addPath(tile)
    c.setLineWidth(10)
    c.setStrokeColor(color(0xFFFAF9, 0.2))
    c.strokePath()
    guard let image = c.makeImage() else { throw IconError.render }
    return image
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("Usage: swift Tools/Icon.swift <output.iconset>\n".utf8))
    exit(64)
}
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for n in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 2 ? "@2x" : ""
        let path = output.appendingPathComponent("icon_\(n)x\(n)\(suffix).png")
        guard let dest = CGImageDestinationCreateWithURL(path as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw IconError.write(path) }
        CGImageDestinationAddImage(dest, try drawIcon(size: n * scale), nil)
        guard CGImageDestinationFinalize(dest) else { throw IconError.write(path) }
    }
}
