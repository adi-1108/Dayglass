import SwiftUI

extension Scene {
    func suggestedRule(for screen: Screen) -> Rule {
        let hour = [8, 10, 18, 21][min(3, max(0, phase))]
        return Rule(sceneID: id, uid: screen.uid, minute: hour * 60, days: phase == 1 ? Array(1...5) : Array(0...6))
    }
}

struct SceneLibrary: View {
    @ObservedObject var model: Model
    let screen: Screen
    @ViewState private var deleting: Scene?
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Scenes").font(.system(size: 26, weight: .bold, design: .rounded))
                Spacer()
                Button {
                    model.addingScene = true
                } label: {
                    Label("Save current", systemImage: "plus")
                }
                .disabled(screen.picture.isEmpty || !model.canAdjust)
            }
            Text("Apply picture settings to \(model.linked ? "all connected displays" : screen.name).")
                .foregroundStyle(Color.muted)
            GeometryReader { area in
                let artHeight = max(78, min(210, floor((area.size.height - 16) / 2) - 82))
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
                        ForEach(model.scenes) { scene in
                            VStack(alignment: .leading, spacing: 0) {
                                Landscape(phase: scene.phase).equatable().frame(height: artHeight)
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack {
                                        Label(scene.name, systemImage: scene.icon).lineLimit(1).font(.headline)
                                            .foregroundStyle(scene.color)
                                        Spacer()
                                        if scene.matches(screen) {
                                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.mint).help(
                                                "Matches current picture")
                                        }
                                        if model.library.scenes.contains(scene) {
                                            let pinned = model.library.pinned == scene.id
                                            Button {
                                                model.togglePin(scene)
                                            } label: {
                                                Image(systemName: pinned ? "pin.fill" : "pin")
                                                    .foregroundStyle(pinned ? Color.peach : Color.muted)
                                            }.buttonStyle(.plain).help(
                                                pinned ? "Unpin from Overview" : "Pin to Overview")
                                            Button {
                                                deleting = scene
                                            } label: {
                                                Image(systemName: "trash")
                                            }.buttonStyle(.plain)
                                                .help("Remove scene")
                                        }
                                    }
                                    HStack(spacing: 10) {
                                        ForEach(scene.levels, id: \.key) { level in
                                            Label(
                                                "\(level.value)%",
                                                systemImage: level.key == "brightness"
                                                    ? "sun.max"
                                                    : level.key == "softwareBrightness"
                                                        ? "moon" : "circle.lefthalf.filled"
                                            )
                                            .font(.callout).foregroundStyle(Color.muted)
                                        }
                                        Spacer()
                                        Button("Schedule") { model.editingRule = scene.suggestedRule(for: screen) }
                                            .disabled(!screen.stable || screen.picture.isEmpty)
                                        Button("Apply") { model.applyScene(scene) }.disabled(
                                            screen.picture.isEmpty || !model.canAdjust)
                                    }
                                }.padding(.horizontal, 14).frame(height: 82)
                            }.tile().clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                    }
                }
            }
        }.padding(.horizontal, 24).padding(.vertical, 16)
            .confirmationDialog(
                "Remove \(deleting?.name ?? "this scene")?",
                isPresented: Binding(
                    get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible,
                presenting: deleting
            ) { scene in
                Button("Remove scene", role: .destructive) { model.removeScene(scene) }
            }
    }
}

struct SchedulePage: View {
    @ObservedObject var model: Model
    @ViewState private var deleting: Rule?
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Schedule").font(.system(size: 26, weight: .bold, design: .rounded))
                Spacer()
                Button {
                    guard let screen = model.selected else { return }
                    model.editingRule = Rule(sceneID: "night", uid: screen.uid, minute: 21 * 60, days: Array(0...6))
                } label: {
                    Label("New schedule", systemImage: "plus")
                }
                .disabled(model.selected?.stable != true || model.selected?.picture.isEmpty != false)
            }
            Text(
                "Scenes run at local time while Dayglass is open and the display is connected. You can close the window."
            )
            .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            if model.library.rules.isEmpty {
                if let screen = model.selected {
                    Text("Start with a routine").font(.system(size: 18, weight: .semibold)).padding(.top, 16)
                    Text("Choose a scene, then adjust its time and days before saving.").foregroundStyle(Color.muted)
                    HStack(spacing: 14) {
                        ForEach(model.scenes.prefix(4)) { scene in
                            let rule = scene.suggestedRule(for: screen)
                            Button {
                                model.editingRule = rule
                            } label: {
                                VStack(alignment: .leading, spacing: 0) {
                                    Landscape(phase: scene.phase).equatable().frame(height: 116).clipped()
                                    VStack(alignment: .leading, spacing: 10) {
                                        HStack {
                                            Label(scene.name, systemImage: scene.icon).foregroundStyle(scene.color)
                                            Spacer()
                                            Image(systemName: "plus.circle").foregroundStyle(Color.muted)
                                        }.font(.system(size: 14, weight: .semibold))
                                        Text(rule.time).font(.system(size: 24, weight: .semibold, design: .rounded))
                                        Text(rule.repeatText).secondaryDetail()
                                    }.padding(16)
                                }.tile(16).clipShape(RoundedRectangle(cornerRadius: 16))
                            }.buttonStyle(Touch()).disabled(!screen.stable || screen.picture.isEmpty)
                        }
                    }
                }
                Spacer()
            } else {
                ScrollView {
                    ForEach(model.library.rules) { rule in
                        let scene = model.scenes.first { $0.id == rule.sceneID }
                        HStack(spacing: 15) {
                            Landscape(phase: scene?.phase ?? 0).frame(width: 75, height: 54).clipShape(
                                RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 5) {
                                Text(rule.time).font(.system(size: 19, weight: .semibold, design: .rounded))
                                Text(rule.repeatText).lineLimit(2).font(.caption).foregroundStyle(Color.muted)
                            }.frame(width: 135, alignment: .leading)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(scene?.name ?? "Unknown scene").font(.headline)
                                Text(model.screens.first { $0.uid == rule.uid }?.name ?? "Disconnected").font(.callout)
                                    .foregroundStyle(Color.muted)
                            }
                            Spacer()
                            Toggle(
                                "Enabled",
                                isOn: Binding(
                                    get: { rule.enabled },
                                    set: { value in
                                        var changed = rule
                                        changed.enabled = value
                                        model.saveRule(changed)
                                    })
                            ).toggleStyle(.switch).labelsHidden()
                            Button("Edit") { model.editingRule = rule }
                            Button {
                                deleting = rule
                            } label: {
                                Image(systemName: "trash")
                            }.buttonStyle(.plain).help("Remove schedule")
                        }.padding(16).tile()
                    }
                }
            }
        }.padding(28)
            .confirmationDialog(
                "Remove this schedule?",
                isPresented: Binding(
                    get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible,
                presenting: deleting
            ) { rule in
                Button("Remove schedule", role: .destructive) { model.removeRule(rule) }
            }
    }
}

struct RuleEditor: View {
    @ObservedObject var model: Model
    @ViewState var rule: Rule
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Schedule a scene").font(.title2.bold())
            Picker("Scene", selection: $rule.sceneID) { ForEach(model.scenes) { Text($0.name).tag($0.id) } }
            Picker("Display", selection: $rule.uid) {
                ForEach(model.screens.filter { $0.stable && !$0.picture.isEmpty }) { Text($0.name).tag($0.uid) }
            }
            DatePicker(
                "Time",
                selection: Binding(
                    get: {
                        Calendar.current.date(from: DateComponents(hour: rule.minute / 60, minute: rule.minute % 60))
                            ?? Date()
                    },
                    set: { date in
                        rule.minute =
                            Calendar.current.component(.hour, from: date) * 60
                            + Calendar.current.component(.minute, from: date)
                    }), displayedComponents: .hourAndMinute)
            HStack {
                ForEach(0..<7, id: \.self) { day in
                    Button {
                        if rule.days.contains(day) { rule.days.removeAll { $0 == day } } else { rule.days.append(day) }
                    } label: {
                        Text(Calendar.current.shortWeekdaySymbols[day]).frame(width: 40, height: 31)
                            .foregroundStyle(rule.days.contains(day) ? .peach : Color.muted)
                    }.buttonStyle(Touch(active: rule.days.contains(day)))
                }
            }
            if let issue = model.issue { Text(issue).foregroundStyle(Color.peach) }
            HStack {
                Button("Weekdays") { rule.days = Array(1...5) }
                Button("Weekends") { rule.days = [0, 6] }
                Button("Daily") { rule.days = Array(0...6) }
                Spacer()
                Button("Cancel") {
                    model.editingRule = nil
                }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    if model.saveRule(rule) { model.editingRule = nil }
                }.keyboardShortcut(.defaultAction)
                    .disabled(rule.days.isEmpty || !model.screens.contains(where: { $0.uid == rule.uid && $0.stable }))
            }
        }.padding(26).frame(width: 480)
    }
}
