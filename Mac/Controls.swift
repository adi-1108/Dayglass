import SwiftUI

extension Scene {
    var color: Color {
        [Color.peach, Color(red: 0.76, green: 0.71, blue: 1), Color(red: 1, green: 0.65, blue: 0.32), .seafoam][
            max(0, min(phase, 3))]
    }
    var icon: String { ["sun.max.fill", "camera.aperture", "book.fill", "moon.stars.fill"][max(0, min(phase, 3))] }
    func matches(_ screen: Screen) -> Bool {
        let available = levels.filter { screen.level($0.key) != nil }
        return !available.isEmpty && available.allSatisfy { screen.level($0.key) == $0.value }
    }
}

extension Color {
    static let lilac = Color(red: 0.76, green: 0.71, blue: 1)
    static let sky = Color(red: 0.52, green: 0.8, blue: 1)
    static let seafoam = Color(red: 0.48, green: 0.88, blue: 0.77)
}

private struct CompactLayout: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var compactDashboard: Bool {
        get { self[CompactLayout.self] }
        set { self[CompactLayout.self] = newValue }
    }
}

struct Controls: View {
    @ObservedObject var model: Model
    let screen: Screen

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 558
            let gap: CGFloat = compact ? 10 : 14
            let w = proxy.size.width
            let h = proxy.size.height - 2 * gap - (compact ? 13 : 22)
            let col = (w - 2 * gap) / 3
            let first = (w - gap) * 0.574
            let top = floor(h * 0.395)
            let middle = floor(h * 0.312)
            VStack(spacing: gap) {
                HStack(spacing: gap) {
                    LightCard(model: model, screen: screen).frame(width: first)
                    PictureCard(model: model, screen: screen)
                }.frame(height: top)
                DisplayCards(model: model, screen: screen).frame(height: middle)
                HStack(spacing: gap) {
                    SceneShelf(model: model, screen: screen)
                    ScheduleCard(model: model, screen: screen).frame(width: col)
                }.frame(height: h - top - middle)
            }.frame(width: w).environment(\.compactDashboard, compact)
        }.padding(.horizontal, 22)
    }
}

struct CardTitle: View {
    let text, symbol: String
    let color: Color

    init(_ text: String, _ symbol: String, _ color: Color) {
        self.text = text
        self.symbol = symbol
        self.color = color
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(color)
            Text(text).font(.system(size: 15, weight: .semibold))
        }.lineLimit(1).fixedSize()
    }
}

private struct CardPanel: ViewModifier {
    @Environment(\.compactDashboard) var compact
    let inset: CGFloat
    func body(content: Content) -> some View {
        content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, compact ? 13 : inset).padding(.vertical, compact ? 9 : inset).tile(18)
    }
}

extension View {
    func block(_ inset: CGFloat = 18) -> some View { modifier(CardPanel(inset: inset)) }
    func cardAction(_ tint: Color = .peach) -> some View {
        font(.system(size: 12, weight: .semibold)).foregroundStyle(tint)
            .lineLimit(1).padding(.horizontal, 6).frame(height: 25).contentShape(Rectangle())
    }
}

private struct LightCard: View {
    @Environment(\.compactDashboard) private var compact
    @ObservedObject var model: Model
    let screen: Screen
    private var phase: Int {
        if let scene = model.quickScenes.first(where: { $0.matches(screen) }) { return scene.phase }
        switch screen.level("brightness") ?? 65 {
        case 80...: return 0
        case 50...: return 1
        case 28...: return 2
        default: return 3
        }
    }
    var body: some View {
        ZStack {
            Landscape(phase: phase).equatable()
            LinearGradient(
                colors: [Color.canvas.opacity(0.85), Color.canvas.opacity(0.48), .clear], startPoint: .leading,
                endPoint: UnitPoint(x: 0.62, y: 0.5))
            LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: screen.isBuiltIn ? "laptopcomputer" : "display")
                    Text(model.linked ? "All displays  ·  \(screen.name)" : screen.name)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Spacer()
                    if screen.level("autoBrightness") != nil {
                        PictureSwitch(model: model, screen: screen, key: "autoBrightness", title: "Auto brightness")
                            .padding(.horizontal, 11).frame(height: 30).background(.black.opacity(0.3), in: Capsule())
                    }
                }.font(.system(size: 15, weight: .semibold))
                Spacer(minLength: 1)
                if let level = screen.level("brightness") {
                    Text(screen.raw["brightnessMethod"] == "Software" ? "Software brightness" : "Brightness")
                        .font(.system(size: 14, weight: .medium)).opacity(0.9)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(level)").font(.system(size: compact ? 44 : 57, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text("%").font(.system(size: 31, weight: .medium, design: .rounded)).opacity(0.84)
                        if let raw = screen.raw["brightnessNits"], let n = Double(raw), n.isFinite, n > 0 {
                            Text("\(n.formatted(.number.precision(.fractionLength(0)))) nits")
                                .font(.system(size: 14, weight: .medium, design: .monospaced))
                                .padding(.leading, 10).help("Last physical brightness reported by macOS.")
                        }
                    }.lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 1)
                    HStack(spacing: 13) {
                        nudge(-5, "sun.min.fill")
                        Track(
                            model: model, screen: screen, key: "brightness", title: "Brightness", range: 5...100,
                            tint: Color.peach, large: true)
                        nudge(5, "sun.max.fill")
                    }
                } else {
                    Text("Brightness unavailable").font(.title2.bold())
                    Button("Open Displays settings") { openDisplaySettings() }
                    Spacer()
                }
            }.padding(.horizontal, 23).padding(.vertical, compact ? 10 : 19).disabled(!model.canAdjust)
        }.clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.14)))
    }

    private func nudge(_ step: Int, _ icon: String) -> some View {
        Button {
            model.adjust("brightness", step, relative: true)
        } label: {
            Image(systemName: icon).font(.system(size: step > 0 ? 22 : 16)).frame(width: 28, height: 29)
        }.buttonStyle(Touch()).help(step > 0 ? "Brighter (⌘])" : "Dimmer (⌘[)")
    }
}

private struct PictureCard: View {
    @ObservedObject var model: Model
    let screen: Screen
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                CardTitle("Picture", "slider.horizontal.3", .peach)
                Spacer()
                Button {
                    model.resetFilters()
                } label: {
                    Label("Reset filters", systemImage: "arrow.counterclockwise").cardAction(.white)
                }.buttonStyle(Touch()).disabled(!model.hasFilters)
            }
            Spacer(minLength: 0)
            if screen.level("softwareBrightness") != nil || screen.level("contrast") != nil {
                row("softwareBrightness", "Extra dim", "moon.fill", 0...80, .lilac)
                Spacer(minLength: 0)
                row("contrast", "Contrast", "circle.lefthalf.filled", -90...90, .sky)
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    PictureSwitch(model: model, screen: screen, key: "inverted", title: "Invert colors")
                    Spacer()
                    PictureSwitch(model: model, screen: screen, key: "suspendImageAdjustments", title: "Bypass filters")
                }.padding(.top, 3)
            } else {
                Text("This display doesn’t expose software color controls.").foregroundStyle(Color.muted)
                Spacer()
            }
        }.block(19).disabled(!model.canAdjust)
    }

    @ViewBuilder private func row(
        _ key: String, _ name: String, _ icon: String, _ range: ClosedRange<Int>, _ tint: Color
    ) -> some View {
        if let value = screen.level(key) {
            VStack(spacing: 0) {
                HStack(spacing: 7) {
                    Image(systemName: icon).foregroundStyle(tint).frame(width: 15)
                    Text(name).font(.system(size: 13, weight: .medium))
                    Spacer()
                    Text("\(value)%").font(.system(size: 13, weight: .medium, design: .monospaced))
                }
                Track(model: model, screen: screen, key: key, title: name, range: range, tint: tint)
            }.opacity(screen.level("suspendImageAdjustments") == 1 ? 0.6 : 1)
        }
    }
}

private struct PictureSwitch: View {
    @ObservedObject var model: Model
    let screen: Screen
    let key, title: String
    var body: some View {
        if let state = screen.level(key) {
            Toggle(title, isOn: Binding(get: { state == 1 }, set: { model.adjust(key, $0 ? 1 : 0) }))
                .toggleStyle(.switch).controlSize(.small).font(.system(size: 12, weight: .medium)).fixedSize()
        }
    }
}

private struct Track: View {
    @ObservedObject var model: Model
    let screen: Screen
    let key, title: String
    let range: ClosedRange<Int>
    let tint: Color
    var large = false
    private var value: Int { screen.level(key) ?? range.lowerBound }
    private func set(_ newValue: Int) {
        let next = max(range.lowerBound, min(range.upperBound, newValue))
        if next != model.selected?.level(key) { model.adjust(key, next) }
    }
    var body: some View {
        GeometryReader { geo in
            let handle: CGFloat = large ? 20 : 14
            let height: CGFloat = large ? 9 : 5
            let length = max(1, geo.size.width - handle)
            let scale = CGFloat(range.upperBound - range.lowerBound)
            let progress = min(1, max(0, CGFloat(value - range.lowerBound) / scale))
            let x = length * progress + handle / 2
            let zero = range.lowerBound < 0 ? geo.size.width / 2 : 0
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(large ? 0.27 : 0.15)).frame(height: height)
                Capsule().fill(tint).frame(width: abs(x - zero), height: height).offset(x: min(x, zero))
                if zero > 0 {
                    Capsule().fill(.white.opacity(0.65)).frame(width: 1, height: 12).offset(x: zero)
                }
                Circle().fill(.white).shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                    .frame(width: handle, height: handle).offset(x: x - handle / 2)
            }.frame(maxHeight: .infinity).contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { event in
                        let ratio = max(0, min(1, (event.location.x - handle / 2) / length))
                        set(range.lowerBound + Int((ratio * scale).rounded()))
                    })
        }.frame(height: large ? 30 : 24)
            .focusable()
            .onKeyPress(.leftArrow) {
                set(value - 1)
                return .handled
            }
            .onKeyPress(.rightArrow) {
                set(value + 1)
                return .handled
            }
            .accessibilityRepresentation {
                Slider(
                    value: Binding(get: { Double(value) }, set: { set(Int($0)) }),
                    in: Double(range.lowerBound)...Double(range.upperBound), step: 1
                ) { Text(title) }
            }
    }
}
