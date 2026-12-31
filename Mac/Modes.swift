import SwiftUI

private enum SizeBand: String, CaseIterable {
    case all = "All"
    case common = "Common"
    case ultra = "4K+"
    case quad = "QHD+"
    case full = "Full HD+"
    case compact = "Compact"

    var help: String {
        switch self {
        case .all: "Every resolution"
        case .common: "Standard sizes, plus this display’s current and default sizes"
        case .ultra: "3840 points wide or more"
        case .quad: "2560 to 3839 points wide"
        case .full: "1920 to 2559 points wide"
        case .compact: "Less than 1920 points wide"
        }
    }
    func contains(_ size: String, pinned: Set<String>) -> Bool {
        let width = ModeText.dimensions(size).width
        switch self {
        case .all: return true
        case .common: return ModeText.names[size] != nil || pinned.contains(size)
        case .ultra: return width >= 3840
        case .quad: return (2560..<3840).contains(width)
        case .full: return (1920..<2560).contains(width)
        case .compact: return (1..<1920).contains(width)
        }
    }
}

private enum ScaleFilter: String, CaseIterable {
    case all = "All"
    case retina = "HiDPI"
    case standard = "1×"
}

private struct SizeGroup: Identifiable {
    let size: String
    let modes: [Mode]
    var id: String { size }
}

struct ModeBrowser: View {
    @ObservedObject var model: Model
    let screen: Screen
    @ViewState private var query = ""
    @ViewState private var scale = ScaleFilter.all
    @ViewState private var band = SizeBand.all
    @ViewState private var rate: String?
    @ViewState private var starredOnly = false
    @ViewState private var picked: String?

    private var favorites: [String] { model.library.favorites[screen.uid, default: []] }
    private var canSwitch: Bool { model.canAdjust && screen.stable && model.selected?.id == screen.id }
    private var canPreview: Bool { canSwitch && screen.mode != nil }
    private var filtering: Bool {
        !query.isEmpty || scale != .all || band != .all || rate != nil || starredOnly
    }
    /// A mode number is the only switch target, so list each number once.
    /// Keep the first entry, like the current mode and preview lookups do.
    private var modes: [Mode] {
        var seen = Set<Int>()
        return screen.modes.filter { seen.insert($0.number).inserted }
    }

    var body: some View {
        let modes = modes
        let pinned = Set([screen.mode?.size, modes.first(where: \.preferred)?.size].compactMap { $0 })
        let matching = groups(modes.filter(matches))
        let visible = matching.filter { band.contains($0.size, pinned: pinned) }
        let chosen =
            visible.first { $0.size == picked } ?? visible.first { $0.size == screen.mode?.size } ?? visible.first
        let repeated = Set(Dictionary(grouping: modes, by: \.title).filter { $0.value.count > 1 }.keys)
        VStack(alignment: .leading, spacing: 10) {
            header
            HStack(spacing: 10) {
                currentTile
                VStack(spacing: 8) {
                    defaultTile(modes)
                    if let current = screen.raw["xdrPreset"], screen.presets.contains(current) {
                        presetTile(current)
                    }
                }.frame(width: 274)
                videoTile(modes).frame(width: 260)
            }.frame(height: 124)
            favoriteStrip(modes, repeated: repeated)
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 9) {
                    filters(modes)
                    bands(modes, matching: matching, pinned: pinned)
                    resolutionGrid(visible, chosen: chosen?.size)
                }
                options(chosen, repeated: repeated).frame(width: 326)
            }.frame(maxHeight: .infinity)
        }.padding(.horizontal, 24).padding(.vertical, 18)
    }

    // MARK: Overview

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("Display modes").font(.system(size: 24, weight: .bold, design: .rounded))
            Text(screen.name).font(.callout).foregroundStyle(Color.muted).lineLimit(1)
            Spacer()
            Label(
                screen.stable
                    ? "Previews revert after 15 seconds" : "Previews need a display with a stable ID",
                systemImage: screen.stable ? "arrow.uturn.backward" : "exclamationmark.triangle"
            ).font(.callout).foregroundStyle(Color.muted).lineLimit(1).fixedSize()
        }
    }

    private var currentTile: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("CURRENT").eyebrow()
                Spacer()
                if let mode = screen.mode { star(mode) }
            }.frame(height: 24)
            Spacer(minLength: 0)
            Text(screen.mode?.resolution ?? "Mode unavailable")
                .font(.system(size: 28, weight: .semibold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(screen.mode.map(ModeText.detail) ?? "macOS didn’t report the active mode.")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.peach).lineLimit(1)
        }
        .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color.peach.opacity(0.07), in: RoundedRectangle(cornerRadius: 14)).tile()
    }

    @ViewBuilder private func defaultTile(_ modes: [Mode]) -> some View {
        let active = screen.mode?.preferred == true
        let mode = active ? screen.mode : modes.first(where: \.preferred)
        let content = HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text("DEFAULT").eyebrow()
                Text(mode?.resolution ?? "Not reported").font(.system(size: 14, weight: .semibold)).monospacedDigit()
                if let mode {
                    Text(ModeText.detail(mode)).font(.system(size: 11)).foregroundStyle(Color.muted)
                }
            }.lineLimit(1)
            Spacer(minLength: 0)
            if active {
                Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.mint)
                    .accessibilityLabel("In use")
            } else if mode != nil {
                Image(systemName: "arrow.right").font(.caption.bold()).foregroundStyle(Color.peach)
            }
        }.padding(.horizontal, 12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        if let mode, !active {
            Button {
                preview(mode)
            } label: {
                content
            }.buttonStyle(Touch()).tile().disabled(!canPreview).help("Preview the default mode")
        } else {
            content.tile()
        }
    }

    private func presetTile(_ current: String) -> some View {
        var seen = Set<String>()
        let presets = screen.presets.filter { seen.insert($0).inserted }
        return VStack(alignment: .leading, spacing: 3) {
            Text("REFERENCE PRESET").eyebrow()
            Menu {
                ForEach(presets, id: \.self) { preset in
                    Button {
                        Task { await model.preview("xdrPreset", preset) }
                    } label: {
                        if preset == current { Label(preset, systemImage: "checkmark") } else { Text(preset) }
                    }.disabled(preset == current)
                }
            } label: {
                Text(current).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            }.menuStyle(.borderlessButton).disabled(!canSwitch).help(current)
        }.padding(.horizontal, 12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).tile()
    }

    private func videoTile(_ modes: [Mode]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("MATCH VIDEO").eyebrow()
                Spacer()
                Text("fps → refresh").font(.system(size: 10)).foregroundStyle(Color.muted)
            }
            if screen.rates.isEmpty {
                Text("No fixed refresh rate at this size repeats video frames evenly.")
                    .font(.callout).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 4), spacing: 5) {
                    ForEach(screen.rates, id: \.fps) { match in
                        videoChip(match, mode: modes.first { $0.number == match.number })
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12).frame(maxHeight: .infinity).tile()
        .help("Keeps this resolution, scale and depth. Picks a refresh rate that repeats each video frame evenly.")
    }

    @ViewBuilder private func videoChip(_ match: RateMatch, mode: Mode?) -> some View {
        let active = match.number == screen.mode?.number
        let content = VStack(spacing: 1) {
            Text(match.fps).font(.system(size: 12, weight: .semibold)).foregroundStyle(active ? .mint : .white)
            Text(ModeText.rate(match.rate)).font(.system(size: 9)).foregroundStyle(Color.muted)
        }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity).frame(height: 35)
        if active {
            content.tile(8).accessibilityElement(children: .combine).accessibilityValue("In use")
        } else {
            Button {
                if let mode { preview(mode) }
            } label: {
                content
            }
            .buttonStyle(Touch()).tile(8).disabled(!canPreview || mode == nil)
            .accessibilityLabel("Match \(match.fps) fps at \(ModeText.rate(match.rate))")
        }
    }

    private func favoriteStrip(_ modes: [Mode], repeated: Set<String>) -> some View {
        let saved = favorites.flatMap { title in modes.filter { $0.title == title } }
        let missing = favorites.filter { title in !modes.contains { $0.title == title } }
        return HStack(spacing: 10) {
            Label("Favorites", systemImage: "star.fill").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.peach).fixedSize()
            if favorites.isEmpty {
                Text("Star any mode to keep it here for one-click access.")
                    .font(.callout).foregroundStyle(Color.muted).lineLimit(1)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(saved) { favoriteChip($0, repeated: repeated.contains($0.title)) }
                    }
                }.scrollIndicators(.hidden)
            }
            Spacer(minLength: 0)
            if !missing.isEmpty && !modes.isEmpty {
                Text("\(missing.count) unavailable").font(.caption).foregroundStyle(Color.muted).fixedSize()
                    .help(missing.joined(separator: "\n"))
            }
        }.padding(.horizontal, 12).frame(height: 40).tile(12)
    }

    @ViewBuilder private func favoriteChip(_ mode: Mode, repeated: Bool) -> some View {
        let active = mode.id == screen.mode?.id
        let content = HStack(spacing: 6) {
            if active { Image(systemName: "checkmark").font(.caption2.bold()).foregroundStyle(.mint) }
            Text(mode.resolution).fontWeight(.semibold)
            Text(ModeText.detail(mode) + (repeated ? " · ID \(mode.number)" : "")).foregroundStyle(Color.muted)
        }.font(.system(size: 11)).monospacedDigit().fixedSize().padding(.horizontal, 10).frame(height: 28)
        Group {
            if active {
                content.tile(8).accessibilityElement(children: .combine).accessibilityValue("In use")
            } else {
                Button {
                    preview(mode)
                } label: {
                    content
                }.buttonStyle(Touch()).tile(8).disabled(!canPreview).help("Preview this favorite")
            }
        }.contextMenu {
            Button("Remove favorite") { model.toggleFavorite(mode, screen: screen) }.disabled(!screen.stable)
        }
    }

    // MARK: Browser

    private func filters(_ modes: [Mode]) -> some View {
        HStack(spacing: 8) {
            TextField("Find size or rate", text: $query).textFieldStyle(.roundedBorder).frame(minWidth: 110)
            Picker("Scaling", selection: $scale) {
                ForEach(ScaleFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().pickerStyle(.segmented).fixedSize().help("Filter by scaling")
            Picker("Refresh rate", selection: $rate) {
                Text("Any rate").tag(String?.none)
                ForEach(rates(modes), id: \.self) { Text(ModeText.rate($0)).tag(String?.some($0)) }
            }.labelsHidden().frame(width: 112).help("Filter by refresh rate")
            Button {
                starredOnly.toggle()
            } label: {
                Image(systemName: starredOnly ? "star.fill" : "star").foregroundStyle(Color.peach)
                    .frame(width: 28, height: 26)
            }
            .buttonStyle(Touch(active: starredOnly)).help("Show favorites only")
            .accessibilityLabel("Favorites only").accessibilityAddTraits(starredOnly ? .isSelected : [])
            Button(action: clear) {
                Image(systemName: "xmark.circle.fill").foregroundStyle(Color.muted).frame(width: 26, height: 26)
            }
            .buttonStyle(Touch()).opacity(filtering ? 1 : 0).disabled(!filtering).accessibilityHidden(!filtering)
            .help("Clear filters").accessibilityLabel("Clear filters")
        }
    }

    private func bands(_ modes: [Mode], matching: [SizeGroup], pinned: Set<String>) -> some View {
        let sizes = Set(modes.map(\.size))
        let available = SizeBand.allCases.filter { item in
            item == .all || sizes.contains { item.contains($0, pinned: pinned) }
        }
        return HStack(spacing: 5) {
            ForEach(available, id: \.self) { item in
                let count = matching.filter { item.contains($0.size, pinned: pinned) }.count
                let active = band == item
                Button {
                    band = item
                } label: {
                    HStack(spacing: 5) {
                        Text(item.rawValue).fontWeight(.semibold).foregroundStyle(active ? Color.peach : .white)
                        Text("\(count)").foregroundStyle(Color.muted).monospacedDigit()
                    }.font(.system(size: 11)).fixedSize().padding(.horizontal, 9).frame(height: 26)
                }
                .buttonStyle(Touch(active: active)).tile(10).help(item.help)
                .accessibilityLabel("\(item.rawValue), \(count) resolutions")
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }

    private func resolutionGrid(_ groups: [SizeGroup], chosen: String?) -> some View {
        ScrollView {
            if groups.isEmpty {
                emptyState
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 158), spacing: 8)], spacing: 6) {
                    ForEach(groups) { resolutionTile($0, active: $0.size == chosen) }
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            if !screen.modes.isEmpty {
                Text("No matching modes").font(.headline)
                Button("Clear filters", action: clear)
            } else if model.loading {
                ProgressView("Reading modes…")
            } else {
                Text("macOS didn’t report any modes for this screen.")
            }
        }.foregroundStyle(Color.muted).frame(maxWidth: .infinity).padding(.vertical, 40)
    }

    private func resolutionTile(_ group: SizeGroup, active: Bool) -> some View {
        let current = screen.mode?.size == group.size
        let scales = Set(group.modes.map(\.retina))
        let scaling = scales.count > 1 ? "HiDPI + 1×" : scales.contains(true) ? "HiDPI" : "1×"
        let count = group.modes.count == 1 ? "1 mode" : "\(group.modes.count) modes"
        return Button {
            picked = group.size
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(ModeText.resolution(group.size)).font(.system(size: 14, weight: .semibold)).monospacedDigit()
                    if let name = ModeText.names[group.size] {
                        Text(name).font(.system(size: 10, weight: .bold)).foregroundStyle(Color.peach)
                    }
                    Spacer(minLength: 0)
                    if current {
                        Image(systemName: "checkmark").font(.caption2.bold()).foregroundStyle(.mint)
                            .accessibilityLabel("Current resolution")
                    }
                }
                HStack(spacing: 4) {
                    Text("\(scaling) · \(count)")
                    Spacer(minLength: 0)
                    if group.modes.contains(where: \.preferred) { Text("Default").foregroundStyle(Color.peach) }
                }.font(.system(size: 10)).foregroundStyle(Color.muted)
            }.lineLimit(1).padding(.horizontal, 10).frame(maxWidth: .infinity).frame(height: 47)
        }
        .buttonStyle(Touch(active: active)).tile(10)
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(active ? Color.peach.opacity(0.7) : .clear))
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func options(_ group: SizeGroup?, repeated: Set<String>) -> some View {
        GeometryReader { area in
            let compact = area.size.height < 274
            VStack(alignment: .leading, spacing: compact ? 6 : 10) {
                if let group {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ModeText.resolution(group.size))
                            .font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit()
                        if !compact {
                            Text("Choose a refresh rate to preview it.").font(.callout).foregroundStyle(Color.muted)
                        }
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach([true, false], id: \.self) { retina in
                                let modes = group.modes.filter { $0.retina == retina }
                                if !modes.isEmpty {
                                    scaleSection(retina, modes: modes, repeated: repeated, compact: compact)
                                }
                            }
                        }
                    }.id(group.size)
                } else {
                    Text("Select a resolution to see its refresh rates.").font(.callout).foregroundStyle(Color.muted)
                }
            }.padding(compact ? 10 : 14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).tile()
        }
    }

    private func scaleSection(_ retina: Bool, modes: [Mode], repeated: Set<String>, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Text(retina ? "HiDPI" : "1×").font(.system(size: 12, weight: .semibold))
                Text(retina ? "Sharper text and UI" : "One pixel per point").font(.system(size: 11))
                    .foregroundStyle(Color.muted)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) {
                ForEach(modes) { rateCard($0, repeated: repeated.contains($0.title), compact: compact) }
            }
        }
    }

    private func rateCard(_ mode: Mode, repeated: Bool, compact: Bool) -> some View {
        let active = mode.id == screen.mode?.id
        let details = [
            active ? "Current" : "", mode.preferred ? "Default" : "", ModeText.depth(mode),
            repeated ? "ID \(mode.number)" : "",
        ].filter { !$0.isEmpty }
        let content = VStack(alignment: .leading, spacing: 3) {
            Text(ModeText.rate(mode.rate)).font(.system(size: 14, weight: .semibold)).monospacedDigit()
                .minimumScaleFactor(0.75).padding(.trailing, 24)
            Text(details.isEmpty ? "Depth not reported" : details.joined(separator: " · ")).font(.system(size: 10))
                .foregroundStyle(active ? .mint : Color.muted).minimumScaleFactor(0.8)
        }.lineLimit(1).padding(.horizontal, 10).frame(maxWidth: .infinity, alignment: .leading).frame(
            height: compact ? 40 : 50)
        return Group {
            if active {
                content.background(Color.mint.opacity(0.07), in: RoundedRectangle(cornerRadius: 10)).tile(10)
                    .accessibilityElement(children: .combine)
            } else {
                Button {
                    preview(mode)
                } label: {
                    content
                }
                .buttonStyle(Touch()).tile(10).disabled(!canPreview)
                .help("Preview \(mode.title)").accessibilityHint("Previews this mode for 15 seconds")
            }
        }.overlay(alignment: .topTrailing) { star(mode).padding(3) }
    }

    private func star(_ mode: Mode) -> some View {
        let saved = favorites.contains(mode.title)
        return Button {
            model.toggleFavorite(mode, screen: screen)
        } label: {
            Image(systemName: saved ? "star.fill" : "star").font(.system(size: 11))
                .foregroundStyle(saved ? Color.peach : .muted).frame(width: 24, height: 24)
        }
        .buttonStyle(Touch()).disabled(!screen.stable).help(saved ? "Remove favorite" : "Add favorite")
        .accessibilityLabel(saved ? "Remove \(mode.title) from favorites" : "Add \(mode.title) to favorites")
    }

    // MARK: Data

    private func matches(_ mode: Mode) -> Bool {
        guard scale == .all || mode.retina == (scale == .retina), rate == nil || mode.rate == rate,
            !starredOnly || favorites.contains(mode.title)
        else { return false }
        let words = query.lowercased().replacingOccurrences(of: "×", with: "x").split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        let text = [
            mode.size, ModeText.names[mode.size] ?? "", ModeText.scale(mode), mode.rate, mode.depth,
            ModeText.depth(mode), mode.preferred ? "default" : "",
        ].joined(separator: " ").lowercased().replacingOccurrences(of: "×", with: "x")
        return words.allSatisfy { text.contains($0) }
    }

    private func groups(_ modes: [Mode]) -> [SizeGroup] {
        Dictionary(grouping: modes, by: \.size).map { size, modes in
            SizeGroup(
                size: size,
                modes: modes.sorted {
                    let left = ModeText.order($0.rate)
                    let right = ModeText.order($1.rate)
                    if left != right { return left > right }
                    return $0.depth == $1.depth
                        ? $0.number < $1.number : $0.depth.localizedStandardCompare($1.depth) == .orderedDescending
                })
        }.sorted {
            // A stable first tile keeps the active resolution visible at all window sizes.
            let current = screen.mode?.size
            if ($0.size == current) != ($1.size == current) { return $0.size == current }
            let left = ModeText.dimensions($0.size)
            let right = ModeText.dimensions($1.size)
            return left == right ? $0.size < $1.size : left > right
        }
    }

    private func rates(_ modes: [Mode]) -> [String] {
        Set(modes.map(\.rate)).sorted {
            let left = ModeText.order($0)
            let right = ModeText.order($1)
            return left == right ? $0 < $1 : left > right
        }
    }

    private func clear() {
        query = ""
        scale = .all
        band = .all
        rate = nil
        starredOnly = false
    }

    private func preview(_ mode: Mode) {
        guard canPreview, mode.id != screen.mode?.id else { return }
        picked = mode.size
        Task { await model.preview("displayModeNumber", String(mode.number)) }
    }
}

struct Confirmation: View {
    @ObservedObject var model: Model
    let trial: Trial
    private var isMode: Bool { trial.key == "displayModeNumber" }
    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: isMode ? "display" : "paintpalette").font(.largeTitle).foregroundStyle(Color.peach)
                Text(isMode ? "Keep this display mode?" : "Keep this reference preset?").font(.title2.bold())
                proposal
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let time = max(0, Int(ceil(trial.deadline.timeIntervalSince(context.date))))
                    Text(
                        time > 0
                            ? "Restoring the previous setting in \(time)s"
                            : "Restore the previous setting or keep this change."
                    )
                    .monospacedDigit().foregroundStyle(Color.muted)
                }
                if let issue = model.issue {
                    Text(issue).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Button("Revert") { Task { await model.revert() } }.keyboardShortcut(.cancelAction)
                    Button("Keep changes") { model.keep() }.buttonStyle(.borderedProminent)
                }.disabled(model.switching)
            }.padding(30).frame(width: 430).background(Color.rail, in: RoundedRectangle(cornerRadius: 20))
        }
    }

    private var proposal: some View {
        let next = describe(trial.proposed)
        let old = describe(trial.original)
        return VStack(spacing: 5) {
            Text(trial.device.name).font(.caption).foregroundStyle(Color.muted).lineLimit(1)
            Text(next.title).font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
            if !next.detail.isEmpty {
                Text(next.detail).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.peach)
            }
            Text("Previously " + [old.title, old.detail].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.caption).foregroundStyle(Color.muted).padding(.top, 3)
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        .padding(14).frame(maxWidth: .infinity).tile()
    }

    /// The mode list is released when the window closes, so fall back to the number.
    private func describe(_ value: String) -> (title: String, detail: String) {
        guard isMode else { return (value, "") }
        let screen = model.screens.first { $0.uid == trial.device.uid }
        guard let mode = screen?.modes.first(where: { String($0.number) == value }) else {
            return ("Display mode \(value)", "")
        }
        return (mode.resolution, ModeText.detail(mode))
    }
}
