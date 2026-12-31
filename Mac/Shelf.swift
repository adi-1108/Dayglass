import SwiftUI

struct SceneShelf: View {
    @Environment(\.compactDashboard) private var compact
    @ObservedObject var model: Model
    let screen: Screen
    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 11) {
            HStack {
                CardTitle("Scenes", "square.grid.2x2.fill", .peach)
                Spacer()
                Button {
                    model.addingScene = true
                } label: {
                    Label("Save current", systemImage: "plus").cardAction()
                }.buttonStyle(Touch()).disabled(screen.picture.isEmpty || !model.canAdjust)
                Button {
                    model.page = .scenes
                } label: {
                    HStack(spacing: 5) {
                        Text("Library")
                        Image(systemName: "chevron.right").font(.caption2.bold())
                    }.cardAction(.muted)
                }.buttonStyle(Touch())
            }
            HStack(spacing: 10) {
                ForEach(Array(model.quickScenes.enumerated()), id: \.element.id) { index, scene in
                    let selected = scene.matches(screen)
                    Button {
                        model.applyScene(scene)
                    } label: {
                        ZStack {
                            Landscape(phase: scene.phase).equatable()
                            LinearGradient(
                                colors: [.black.opacity(0.38), .clear, .black.opacity(0.15), .black.opacity(0.83)],
                                startPoint: .top, endPoint: .bottom)
                            LinearGradient(
                                colors: [.black.opacity(0.72), .clear], startPoint: UnitPoint(x: 0, y: 0.72),
                                endPoint: UnitPoint(x: 0.64, y: 0.72))
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Image(systemName: scene.icon).font(.system(size: 15))
                                    Spacer()
                                    if selected {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.mint)
                                    } else if index < 4 {
                                        Text("⌘\(index + 1)").font(.system(size: 11, weight: .semibold))
                                            .padding(.horizontal, 5).padding(.vertical, 2).background(
                                                .black.opacity(0.42), in: Capsule())
                                    } else {
                                        Image(systemName: "pin.fill").font(.system(size: 10))
                                    }
                                }
                                Spacer(minLength: 0)
                                Text(scene.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                                if let value = scene.brightness {
                                    Text("\(value)%").font(.system(size: 12, weight: .medium, design: .monospaced))
                                        .foregroundStyle(.white.opacity(0.83))
                                }
                            }.padding(.horizontal, compact ? 9 : 12).padding(.vertical, compact ? 6 : 10)
                        }.clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .strokeBorder(selected ? scene.color : Color.line, lineWidth: selected ? 2 : 1))
                    }.buttonStyle(ScenePress()).accessibilityAddTraits(selected ? .isSelected : []).help(
                        "Apply \(scene.name)"
                    ).disabled(
                        screen.picture.isEmpty || !model.canAdjust)
                }
            }
        }.block()
    }
}

private struct ScenePress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SceneFeedback(content: configuration.label, pressed: configuration.isPressed)
    }

    private struct SceneFeedback<Content: View>: View {
        let content: Content
        let pressed: Bool
        @ViewState private var hover = false
        var body: some View {
            content.overlay(
                RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(hover ? 0.62 : 0), lineWidth: 1.5)
            )
            .scaleEffect(pressed ? 0.975 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 12))
            .onHover { hover = $0 }
        }
    }
}

struct ScheduleCard: View {
    @ObservedObject var model: Model
    let screen: Screen
    private var next: Rule? {
        for item in model.upcoming {
            if let rule = model.library.rules.first(where: { $0.uid == screen.uid && $0.id == item.id }) {
                return rule
            }
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                CardTitle("Schedule", "clock", .peach)
                Spacer()
                Button {
                    model.page = .schedule
                } label: {
                    HStack(spacing: 5) {
                        Text("Manage")
                        Image(systemName: "chevron.right").font(.caption2.bold())
                    }.cardAction(.muted)
                }.buttonStyle(Touch())
            }
            Spacer(minLength: 0)
            if let rule = next, let scene = model.scenes.first(where: { $0.id == rule.sceneID }) {
                Button {
                    model.editingRule = rule
                } label: {
                    HStack {
                        Image(systemName: scene.icon).foregroundStyle(scene.color)
                        Text(scene.name).lineLimit(1)
                        Spacer()
                        Text(rule.time).monospacedDigit()
                    }.font(.system(size: 16, weight: .semibold))
                }.buttonStyle(Touch()).help("Edit next schedule")
                Text("Next  ·  \(rule.repeatText)").secondaryDetail()
            } else {
                Text("No upcoming scenes").font(.system(size: 16, weight: .semibold))
                Text("Change scenes at a set time.").secondaryDetail()
            }
            Spacer(minLength: 0)
            Button {
                model.editingRule = Rule(sceneID: "night", uid: screen.uid, minute: 21 * 60, days: Array(0...6))
            } label: {
                Label("New schedule", systemImage: "plus").chip(.peach, active: true)
            }.buttonStyle(Touch()).disabled(!screen.stable || screen.picture.isEmpty)
        }.block()
    }
}
