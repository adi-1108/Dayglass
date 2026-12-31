import SwiftUI

struct DisplayCards: View {
    @Environment(\.compactDashboard) private var compact
    @ObservedObject var model: Model
    let screen: Screen
    private var shortcuts: ModeShortcuts { screen.shortcuts }
    private var canPreview: Bool { model.canAdjust && screen.stable && model.selected?.id == screen.id }
    private var mode: Mode? { screen.mode }

    var body: some View {
        HStack(spacing: compact ? 10 : 14) {
            resolution
            refresh
            reference
        }
    }

    private func preview(_ number: Int) {
        guard canPreview else { return }
        Task { await model.preview("displayModeNumber", String(number)) }
    }

    private var resolution: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 2) {
                CardTitle("Resolution", "display", .sky)
                Spacer()
                if let mode {
                    let starred = model.library.favorites[screen.uid]?.contains(mode.title) == true
                    Button {
                        model.toggleFavorite(mode, screen: screen)
                    } label: {
                        Image(systemName: starred ? "star.fill" : "star")
                            .frame(width: 26, height: 26).foregroundStyle(starred ? Color.peach : .muted)
                    }.buttonStyle(Touch()).disabled(!screen.stable)
                        .help(starred ? "Remove from favorite modes" : "Add to favorite modes")
                }
                Button {
                    model.page = .modes
                } label: {
                    HStack(spacing: 4) {
                        Text("All modes")
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                    }.cardAction(.sky)
                }.buttonStyle(Touch())
            }
            Spacer(minLength: 0)
            value(mode?.resolution ?? screen.raw["resolution"].map(ModeText.resolution) ?? "Unavailable")
            if let mode {
                Text(
                    [ModeText.scale(mode), ModeText.depth(mode), mode.preferred ? "Default" : ""]
                        .filter { !$0.isEmpty }.joined(separator: "  ·  ")
                ).secondaryDetail()
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                scaleButton("Larger text", "textformat.size.larger", shortcuts.largerText)
                scaleButton("More space", "arrow.up.left.and.arrow.down.right", shortcuts.moreSpace)
            }
        }.block()
    }

    private func scaleButton(_ title: String, _ icon: String, _ target: Mode?) -> some View {
        Button {
            if let target { preview(target.number) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(title)
            }.chip()
        }.buttonStyle(Touch()).disabled(!canPreview || target == nil)
            .help(target.map { "Preview \($0.title)" } ?? "No further step at this refresh rate and scale.")
    }

    private var refresh: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 3) {
                CardTitle("Refresh rate", "waveform.path.ecg", .seafoam)
                Spacer()
                Menu {
                    ForEach(shortcuts.refresh) { item in
                        Button {
                            preview(item.number)
                        } label: {
                            let label = ModeText.rate(item.rate)
                            if item.number == mode?.number {
                                Label(label, systemImage: "checkmark")
                            } else {
                                Text(label)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text("Change")
                        Image(systemName: "chevron.down").font(.caption2.bold())
                    }.cardAction(.seafoam)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tint(.seafoam)
                    .disabled(!canPreview || shortcuts.refresh.count < 2)
            }.frame(height: 26)
            Spacer(minLength: 0)
            value(ModeText.rate(mode?.rate ?? screen.raw["refreshRate"] ?? ""))
            if screen.rates.isEmpty {
                Text(shortcuts.refresh.count > 1 ? "At this resolution" : "No fixed video rate available")
                    .secondaryDetail()
            } else {
                Text("Match video  ·  fps").secondaryDetail()
            }
            Spacer(minLength: 0)
            if screen.rates.isEmpty {
                Button {
                    model.page = .modes
                } label: {
                    Text("Browse refresh rates").chip()
                }.buttonStyle(Touch())
            } else {
                HStack(spacing: 5) {
                    ForEach(screen.rates.prefix(5), id: \.fps) { match in
                        let active = mode?.number == match.number
                        Button {
                            preview(match.number)
                        } label: {
                            Text(match.fps).chip(active ? .seafoam : .white, active: active)
                                .frame(minWidth: match.fps.count == 6 ? 52 : match.fps.count > 3 ? 44 : 30)
                        }.buttonStyle(Touch()).disabled(!canPreview)
                            .help("\(match.fps) fps  →  \(ModeText.rate(match.rate))")
                            .accessibilityLabel("Match \(match.fps) frames per second at \(ModeText.rate(match.rate))")
                    }
                    if screen.rates.count > 5 {
                        Button {
                            model.page = .modes
                        } label: {
                            Text("+\(screen.rates.count - 5)").chip()
                        }.buttonStyle(Touch()).frame(width: 30).help("All video rates")
                    }
                }
            }
        }.block()
    }

    private var reference: some View {
        let name = screen.raw["xdrPreset"]
        let parts = name?.split(separator: "(", maxSplits: 1).map(String.init) ?? []
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                CardTitle("Color preset", "circle.hexagongrid.fill", .lilac)
                Spacer()
                if name != nil, !screen.presets.isEmpty {
                    Menu {
                        ForEach(screen.presets, id: \.self) { preset in
                            Button {
                                switchProfile(preset)
                            } label: {
                                if name == preset { Label(preset, systemImage: "checkmark") } else { Text(preset) }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text("All \(screen.presets.count)")
                            Image(systemName: "chevron.down").font(.caption2.bold())
                        }.cardAction(.lilac)
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tint(.lilac).disabled(!canPreview)
                }
            }.frame(height: 26)
            Spacer(minLength: 0)
            if let name, let title = parts.first {
                value(title.trimmingCharacters(in: .whitespaces)).help(name)
                Text(
                    parts.count > 1
                        ? parts[1].trimmingCharacters(in: CharacterSet(charactersIn: ")")) : "Reference mode"
                ).secondaryDetail()
            } else {
                Text("macOS manages color on this display.").foregroundStyle(Color.muted)
            }
            Spacer(minLength: 0)
            if name != nil && !shortcuts.profiles.isEmpty {
                HStack(spacing: 7) {
                    ForEach(shortcuts.profiles.prefix(3), id: \.self) { profile in
                        let active = profile == name
                        Button {
                            switchProfile(profile)
                        } label: {
                            Text(shortName(profile)).chip(active ? .lilac : .white, active: active)
                        }.buttonStyle(Touch()).help(profile).disabled(!canPreview)
                    }
                }
            } else {
                Button {
                    openDisplaySettings()
                } label: {
                    Text("Display settings").chip()
                }.buttonStyle(Touch())
            }
        }.block()
    }

    private func shortName(_ name: String) -> String {
        for title in ["XDR", "BT.709", "sRGB", "HDR Video", "P3-D65"] where name.localizedCaseInsensitiveContains(title)
        {
            return title
        }
        return name
    }

    private func switchProfile(_ name: String) {
        guard name != screen.raw["xdrPreset"], canPreview else { return }
        Task { await model.preview("xdrPreset", name) }
    }

    private func value(_ text: String) -> some View {
        Text(text).font(.system(size: 25, weight: .semibold, design: .rounded))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.62)
    }
}

extension View {
    func secondaryDetail() -> some View {
        font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
            .foregroundStyle(Color.muted)
    }
    func chip(_ color: Color = .white, active: Bool = false) -> some View {
        font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.74)
            .foregroundStyle(color).padding(.horizontal, 4).frame(maxWidth: .infinity).frame(height: 32)
            .background(color.opacity(active ? 0.14 : 0.062), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(color.opacity(active ? 0.34 : 0.065)))
            .contentShape(Rectangle())
    }
}
