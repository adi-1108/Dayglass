import SwiftUI

/// Each scene uses a fixed-height artboard. Panoramic banners extend the
/// environment on both sides instead of stretching the featured objects.
struct Landscape: View, Equatable {
    let phase: Int

    var body: some View {
        Canvas(opaque: true) { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let scale = size.height / 140
            let width = size.width / scale
            context.scaleBy(x: scale, y: scale)
            let art = SceneArt(ctx: context, width: width)
            switch phase {
            case 0: art.daylight()
            case 1: art.studio()
            case 2: art.reading()
            default: art.night()
            }
        }.clipped().accessibilityHidden(true)
    }
}

private struct SceneArt {
    let ctx: GraphicsContext
    let width: CGFloat
    private var frame: Path { Path(CGRect(x: 0, y: 0, width: width, height: 140)) }
    private var focus: CGFloat { width * (width > 300 ? 0.69 : 0.64) }
    private func color(_ hex: Int, _ alpha: Double = 1) -> Color {
        Color(
            .sRGB, red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255,
            blue: Double(hex & 255) / 255, opacity: alpha)
    }
    private func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    private func gradient(_ path: Path, _ colors: [Int], _ top: CGFloat, _ bottom: CGFloat) {
        ctx.fill(
            path,
            with: .linearGradient(
                Gradient(colors: colors.map { color($0) }),
                startPoint: point(0, top), endPoint: point(0, bottom)))
    }
    private func glow(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ hue: Int, _ a: Double) {
        ctx.fill(
            frame,
            with: .radialGradient(
                Gradient(colors: [color(hue, a), color(hue, 0)]),
                center: point(x, y), startRadius: 0, endRadius: r))
    }
    private func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ hue: Int, _ a: Double = 1) {
        ctx.fill(
            Path(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2)), with: .color(color(hue, a)))
    }
    private func rect(
        _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ hue: Int, _ radius: CGFloat = 0, _ a: Double = 1
    ) {
        ctx.fill(
            Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: radius),
            with: .color(color(hue, a)))
    }
    private func shape(_ coordinates: [CGFloat]) -> Path {
        Path { path in
            path.move(to: point(coordinates[0], coordinates[1]))
            for i in stride(from: 2, to: coordinates.count, by: 2) {
                path.addLine(to: point(coordinates[i], coordinates[i + 1]))
            }
        }
    }
    private func polygon(_ xy: [CGFloat], _ hue: Int, _ a: Double = 1) {
        ctx.fill(shape(xy), with: .color(color(hue, a)))
    }
    private func line(_ xy: [CGFloat], _ hue: Int, _ thickness: CGFloat = 1, _ a: Double = 1) {
        ctx.stroke(
            shape(xy), with: .color(color(hue, a)),
            style: StrokeStyle(lineWidth: thickness, lineCap: .round, lineJoin: .round))
    }
    private func fir(_ x: CGFloat, _ y: CGFloat, _ h: CGFloat, _ ink: Int) {
        rect(x - h * 0.018, y - h * 0.64, h * 0.036, h * 0.65, ink)
        for i in 0...3 {
            let s = CGFloat(i)
            let r = h * (0.08 + 0.035 * s)
            let top = y - h + s * h * 0.16
            polygon([x, top, x + r, top + h * 0.37, x, top + h * 0.33, x - r, top + h * 0.37], ink)
        }
    }
    private func woods(_ y: CGFloat, _ ink: Int, _ step: CGFloat, _ height: CGFloat) {
        for i in 0...Int(width / step) + 1 {
            let x = CGFloat(i) * step
            let ratio = CGFloat((i * 17 + i * i * 3) % 29) / 29
            fir(x, y, height * (0.3 + ratio) * (0.48 + abs(x - focus) / width), ink)
        }
    }

    func daylight() {
        let x = focus
        gradient(frame, [0x4289BD, 0xAADCE7, 0xFFDA9B, 0xFFAA5B], 0, 92)
        glow(x, 48, 103, 0xFFE59D, 0.86)
        glow(x, 48, 39, 0xFFF6BC, 1)
        oval(x, 48, 16, 16, 0xFFFFE2)
        for i in 0...3 {
            let left = CGFloat(i) * width / 3 - 24
            let y: CGFloat = [24, 37, 18, 29][i]
            oval(left + 19, y, 28, 1.4, 0xFFF6DF, 0.55)
            oval(left + 36, y - 2, 16, 1.1, 0xFFF6DF, 0.48)
        }
        let peak = x - 42
        polygon(
            [0, 55, peak - 57, 68, peak - 22, 46, peak + 18, 68, x + 21, 54, width, 31, width, 110, 0, 110], 0x97A4B7)
        polygon(
            [0, 62, peak - 60, 74, peak - 14, 44, peak, 31, peak + 25, 62, x + 14, 82, width, 50, width, 105, 0, 105],
            0x527497)
        polygon([peak, 31, peak - 5, 57, peak + 5, 52, peak + 10, 68, peak + 33, 73], 0xE4A46C)
        polygon(
            [
                peak - 25, 52, peak, 31, peak + 16, 51, peak + 5, 45, peak + 1, 50, peak - 3, 41, peak - 13, 53,
                peak - 12, 46,
            ], 0xFFF4DC)
        polygon([0, 48, x - 45, 76, x + 8, 89, width, 56, width, 96, 0, 96], 0x406A72)
        gradient(Path(CGRect(x: 0, y: 88, width: width, height: 52)), [0xFFE5A3, 0x6FAFB0, 0x2B6E88], 88, 132)
        for i in 0..<11 {
            let r = CGFloat(7 + (i * 17) % 22)
            oval(x + CGFloat(i % 3) * 3, 90 + CGFloat(i) * 3, r, 0.9, 0xFFEFA9, 0.86)
        }
        woods(92, 0x245965, 5, 22)
        polygon([0, 78, x - 43, 110, x + 5, 140, 0, 140], 0x193F4B)
        polygon([width, 83, x + 35, 107, x + 15, 140, width, 140], 0x153B47)
        for i in 0..<8 {
            let d = CGFloat(i) * 10
            fir(d, 108 + d * 0.25, CGFloat(74 - (i * 13) % 37), 0x102F3D)
            fir(width - d * 0.6, 119, CGFloat(51 - (i * 7) % 37), 0x102F3D)
        }
        for i in 0...2 {
            let b = x + 20 + CGFloat(i) * 9
            let y: CGFloat = [35, 29, 32][i]
            line([b - 3, y - 1, b, y + 1, b + 3, y - 1], 0x45516B, 1.2)
        }
    }

    func studio() {
        let x = focus
        gradient(frame, [0x15142E, 0x3B2763, 0xA94DB7, 0x211633], 0, 130)
        glow(x - 58, 72, 102, 0x6C57FF, 0.95)
        glow(x + 41, 74, 84, 0xDA70F5, 0.9)
        for i in 0...Int(width / 9) {
            let dx = CGFloat(i) * 9
            if abs(dx - x) > 60 { rect(dx, 0, 6, 99, 0x100C28, 1, 0.58) }
        }
        line([x - 60, 87, width, 87], 0xDD74FF, 2)
        for offset: CGFloat in [-60, 60] {
            let a = x + offset
            line([a, 13, a, 58], offset < 0 ? 0x71DFFF : 0xFF95FC, 2.1)
            rect(a - 9, 60, 18, 38, 0x15142E, 2)
            for y: CGFloat in [68, 84] {
                let r: CGFloat = y == 68 ? 4 : 7
                oval(a, y, r, r, 0x6457AC)
                oval(a, y, r - 1, r - 1, 0x090C23)
                oval(a, y, r * 0.55, r * 0.55, 0x35335A)
            }
        }
        gradient(Path(CGRect(x: 0, y: 98, width: width, height: 42)), [0x814EA2, 0x34245C, 0x100D23], 98, 132)
        oval(x, 102, 55, 5, 0x140B2C, 0.65)
        rect(x - 5, 75, 10, 24, 0x221B39)
        rect(x - 19, 97, 38, 3, 0x110E28, 1)
        rect(x - 45, 30, 90, 56, 0xBC9BFF, 4)
        rect(x - 45, 31, 90, 56, 0x0E0B20, 4)
        let display = Path(roundedRect: CGRect(x: x - 42, y: 34, width: 84, height: 48), cornerRadius: 2)
        gradient(display, [0x17133D, 0x503FA1, 0x201447], 34, 82)
        for i in 0..<24 {
            let a = CGFloat(i)
            let amp = 3 + 9 * abs(sin(a * 0.71)) + 5 * cos(a * 1.57)
            let d = max(1, amp)
            let c = [0x63DDEF, 0xA6B7FF, 0xE4A4FF, 0xFF91C3][i / 6]
            rect(x - 36 + a * 3.1, 56 - d, 1.9, 2 * d, c, 0.9)
        }
        line([x - 37, 76, x + 37, 76], 0xACA1EF, 0.7)
        line([x - 37, 76, x - 7, 76], 0x72F0F1, 1.3)
        oval(x - 7, 76, 1.6, 1.6, 0xFFFFFF)
        polygon([x - 29, 105, x + 24, 105, x + 33, 119, x - 39, 119], 0x130C2B)
        for i in 0..<13 {
            let a = x - 31 + CGFloat(i) * 4.7
            polygon([a, 107, a + 4, 107, a + 5, 117, a, 117], 0xD3BDF9, 0.9)
            if ![2, 6, 9, 12].contains(i) { rect(a + 3, 107, 2, 6, 0x24163D) }
        }
        rect(0, 124, width, 16, 0x100D25)
        line([x - 56, 124, x + 56, 124], 0x815DD0, 0.9, 0.38)
    }

    func reading() {
        let x = focus
        gradient(frame, [0x3B182B, 0x8D3E30, 0xB46337], 0, 118)
        for row in 0...1 {
            let y = CGFloat(row) * 49 + 42
            var left: CGFloat = -4
            for i in 0...Int(width / 6) {
                let h = CGFloat(22 + (i * 17 + row * 7) % 23)
                let w = CGFloat(5 + i * 11 % 8)
                let book = [0x40182B, 0x552336, 0x9D453B, 0x713135, 0x443246][(i + row) % 5]
                rect(left, y - h, w, h, book, 1)
                rect(left + 1, y - h + 5, w - 2, 1, 0xE5AA68, 0, 0.5)
                rect(left + 1, y - 5, w - 2, 2, 0xE5AA68, 0, 0.38)
                left += w + 1
                if left > width { break }
            }
            rect(0, y, width, 5, 0x2F1627)
            line([0, y, width, y], 0xA85133)
        }
        glow(x, 60, 100, 0xFF8F35, 0.92)
        rect(0, 96, width, 44, 0x703529)
        glow(x, 97, 75, 0xFFB445, 0.9)
        oval(x, 115, 55, 7, 0x321928, 0.64)
        // Brass task lamp.
        oval(x + 42, 95, 16, 4, 0x48202A)
        line([x + 42, 94, x + 53, 45, x + 17, 22, x + 9, 35], 0x381A2E, 5)
        line([x + 40, 94, x + 51, 45, x + 17, 22, x + 9, 35], 0xF99853, 1.5)
        for (a, b): (CGFloat, CGFloat) in [(53, 45), (17, 22)] {
            oval(x + a, b, 4, 4, 0x4F1925)
            oval(x + a, b, 2, 2, 0xF8A25B)
        }
        let beam = shape([x - 19, 50, x + 24, 50, x + 45, 107, x - 62, 107])
        ctx.fill(
            beam,
            with: .linearGradient(
                Gradient(colors: [color(0xFFED89, 0.68), color(0xFFAA38, 0.05)]),
                startPoint: point(x, 50), endPoint: point(x, 107)))
        glow(x, 55, 43, 0xFFBB47, 1)
        oval(x + 2, 51, 7, 7, 0xFFFFCF)
        let shade = Path { p in
            p.move(to: point(x - 20, 51))
            p.addQuadCurve(to: point(x + 24, 51), control: point(x + 2, 6))
        }
        gradient(shade, [0xFFB457, 0xE45A27, 0xAE341F], 27, 51)
        rect(x - 21, 49, 46, 3, 0xFFE593, 1.5)
        for i in 0...14 {
            oval(x + CGFloat(i * 23 % 57) - 29, CGFloat(55 + i * 17 % 32), 0.72, 0.72, 0xFFE9A5, 0.88)
        }
        // Fan of pages, lit along the spine.
        for side: CGFloat in [-1, 1] {
            for i in 0...3 {
                let lift = CGFloat(i) * 2
                let page = Path { p in
                    p.move(to: point(x, 95))
                    p.addQuadCurve(to: point(x + side * 34, 87 - lift), control: point(x + side * 11, 84 - lift))
                    p.addLine(to: point(x + side * 46, 113 - lift))
                    p.addQuadCurve(to: point(x, 119 - lift), control: point(x + side * 22, 109 - lift))
                    p.closeSubpath()
                }
                gradient(page, i == 0 ? [0x992F29, 0x551831] : [0xFFFBC7, 0xFFCD74, 0xD37C41], 80, 119 - lift)
                ctx.stroke(page, with: .color(color(0xA45128)), lineWidth: 0.65)
            }
            for i in 0..<5 {
                let y = 89 + CGFloat(i) * 3.4
                line(
                    [x + side * 6, y + 3, x + side * 18, y - 1, x + side * CGFloat(30 + i), y - 1], 0xB36A35, 0.8, 0.72)
            }
        }
        polygon([x + 14, 103, x + 19, 102, x + 22, 124, x + 19, 121, x + 16, 124], 0xBC352E)
    }

    func night() {
        let x = focus
        gradient(frame, [0x080F32, 0x242A74, 0x534EAC, 0x75C5D5], 0, 104)
        for j in 0...2 {
            let n = CGFloat(j)
            var ribbon = Path()
            ribbon.move(to: point(0, 40 + n * 14))
            ribbon.addCurve(
                to: point(width, 7 + n * 10), control1: point(width * 0.35, 120 - n * 8),
                control2: point(width * 0.56, 14 + n * 23))
            ribbon.addLine(to: point(width, 0))
            ribbon.addLine(to: .zero)
            ctx.fill(
                ribbon,
                with: .linearGradient(
                    Gradient(colors: [color(0x65EFCC, 0), color(0x58EDDB, 0.44)]),
                    startPoint: point(0, 8), endPoint: point(0, 72)))
        }
        for i in 0..<Int(width * 0.41) {
            let px = CGFloat(i * 53 % 997) / 997 * width
            let py = CGFloat((i * 79 + i * i * 13) % 83)
            let r = CGFloat(3 + i % 6) / 10
            oval(px, py, r, r, 0xD4F8FF, 0.84)
            if i % 13 == 0 {
                line([px - 2, py, px + 2, py], 0xD4F8FF, 0.7)
                line([px, py - 3, px, py + 3], 0xD4F8FF, 0.7)
            }
        }
        glow(x, 48, 49, 0x89D9FF, 0.62)
        var moon = Path()
        moon.addArc(
            center: point(x, 48), radius: 19, startAngle: .degrees(10), endAngle: .degrees(255), clockwise: false)
        moon.addCurve(to: point(x + 18.7, 51.3), control1: point(x - 9, 46), control2: point(x + 4, 57))
        ctx.fill(moon, with: .color(color(0xFFF9D5)))
        line([x - 63, 50, x - 39, 32], 0xA4E8FE, 0.9)
        line([x - 63, 50, x - 57, 45.5], 0xFFFFFF, 1.3)
        polygon([0, 68, x - 45, 86, x - 18, 70, x + 28, 93, width, 60, width, 113, 0, 113], 0x344D82)
        polygon([0, 95, x - 45, 77, x - 6, 99, x + 60, 73, width, 78, width, 119, 0, 119], 0x162C56)
        woods(113, 0x102443, 5, 44)
        rect(0, 110, width, 30, 0x0A1736)
        let hut = x + 19
        rect(hut - 13, 87, 26, 25, 0x211B39)
        polygon([hut - 19, 90, hut, 72, hut + 20, 90], 0x111733)
        line([hut - 18, 89, hut, 72, hut + 19, 89], 0x85B4CF, 1.5)
        glow(hut, 98, 22, 0xFBA55A, 0.6)
        for i in [-1, 1] { rect(hut + CGFloat(i) * 5 - 3, 94, 6, 8, 0xFFCE76) }
        fir(x - 9, 119, 45, 0x091733)
        fir(x + 50, 119, 63, 0x091733)
        fir(x + 65, 119, 80, 0x091733)
        fir(21, 118, 55, 0x091733)
    }
}
