import SwiftUI

// Use the property wrapper on standalone Command Line Tools, which ship
// without the optional SwiftUI State compiler plug-in.
typealias ViewState<Value> = SwiftUI.State<Value>

extension Color {
    static let canvas = Color(red: 0.083, green: 0.082, blue: 0.105)
    static let rail = Color(red: 0.108, green: 0.106, blue: 0.133)
    static let panel = Color.white.opacity(0.048)
    static let line = Color.white.opacity(0.082)
    static let muted = Color(red: 0.66, green: 0.65, blue: 0.71)
    static let peach = Color(red: 1, green: 0.716, blue: 0.53)
}

extension View {
    func tile(_ radius: CGFloat = 14) -> some View {
        background(Color.panel, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Color.line, lineWidth: 1))
    }
    func eyebrow() -> some View {
        font(.system(size: 10, weight: .bold)).tracking(1.25).foregroundStyle(Color.muted)
    }
}

struct Touch: ButtonStyle {
    var active = false
    func makeBody(configuration: Configuration) -> some View {
        HoverButton(content: configuration.label, active: active, pressed: configuration.isPressed)
    }
    private struct HoverButton<Content: View>: View {
        let content: Content
        let active, pressed: Bool
        @ViewState private var hover = false
        @Environment(\.isEnabled) var enabled
        var body: some View {
            content.contentShape(Rectangle())
                .background(
                    active ? Color.peach.opacity(0.13) : .white.opacity(pressed ? 0.13 : (hover ? 0.064 : 0)),
                    in: RoundedRectangle(cornerRadius: 10)
                )
                .onHover { hover = $0 }
                .opacity(enabled ? 1 : 0.4)
        }
    }
}

struct Dashboard: View {
    @ObservedObject var model: Model
    @ViewState private var sceneName = ""
    @ViewState private var pin = true

    var body: some View {
        VStack(spacing: 0) {
            header.disabled(model.busy)
            if let screen = model.selected {
                Group {
                    switch model.page {
                    case .controls: Controls(model: model, screen: screen)
                    case .modes: ModeBrowser(model: model, screen: screen).id(screen.id)
                    case .scenes: SceneLibrary(model: model, screen: screen)
                    case .schedule: SchedulePage(model: model)
                    }
                }.disabled(model.busy)
            } else {
                unavailable
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.canvas)
        .overlay(alignment: .top) {
            if let message = model.issue, model.trial == nil {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.peach)
                    Text(message).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Dismiss") { model.issue = nil }
                }.padding(14).frame(maxWidth: 620)
                    .background(Color.rail, in: RoundedRectangle(cornerRadius: 14)).tile()
                    .shadow(color: .black.opacity(0.46), radius: 14, y: 5).padding(.top, 72)
            }
        }
        .overlay { if let trial = model.trial { Confirmation(model: model, trial: trial) } }
        .tint(Color.peach)
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $model.addingScene) { editor }
        .sheet(item: $model.editingRule) { rule in RuleEditor(model: model, rule: rule) }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                model.page = .controls
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "sun.horizon.fill").font(.system(size: 24, weight: .medium))
                        .foregroundStyle(Color.peach)
                    Text("Dayglass").font(.system(size: 21, weight: .bold, design: .rounded))
                }.fixedSize()
            }.buttonStyle(.plain).help("Overview (⌘0)")
            Spacer(minLength: 0)
            HStack(spacing: 3) {
                ForEach(Page.allCases, id: \.self) { page in
                    let active = model.page == page
                    Button {
                        model.page = page
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: page.symbol).font(.system(size: 13, weight: .medium))
                            Text(page.rawValue).font(.system(size: 13, weight: .semibold))
                        }.padding(.horizontal, 12).frame(height: 33).fixedSize()
                            .foregroundStyle(active ? Color.peach : Color.white.opacity(0.78))
                    }.buttonStyle(Touch(active: active))
                        .accessibilityAddTraits(active ? .isSelected : [])
                        .help("\(page.rawValue) (⌥⌘\((Page.allCases.firstIndex(of: page) ?? 0) + 1))")
                }
            }.padding(4).tile(14)
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                if model.screens.count > 1 {
                    Menu {
                        ForEach(model.screens) { screen in
                            Button {
                                model.selectedID = screen.id
                            } label: {
                                if screen.id == model.selectedID {
                                    Label(screen.name, systemImage: "checkmark")
                                } else {
                                    Text(screen.name)
                                }
                            }
                        }
                    } label: {
                        Label(model.selected?.name ?? "Display", systemImage: "display.2").lineLimit(1)
                    }.menuStyle(.borderlessButton).frame(maxWidth: 136).help("Choose a display")
                    Button {
                        model.linked.toggle()
                    } label: {
                        Image(systemName: "link").frame(width: 32, height: 32)
                            .foregroundStyle(model.linked ? Color.peach : .white)
                    }.buttonStyle(Touch(active: model.linked))
                        .help(model.linked ? "Unlink picture controls" : "Link picture controls across displays")
                }
                Button {
                    model.undo()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.uturn.backward")
                        if model.screens.count == 1 { Text("Undo") }
                    }.frame(height: 32).padding(.horizontal, 9)
                }.buttonStyle(Touch()).disabled(!model.canUndo || !model.canAdjust).help("Undo picture change (⌘Z)")
                Button {
                    model.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 32, height: 32)
                }.buttonStyle(Touch()).disabled(model.loading).help("Refresh displays (⌘R)")
                Button {
                    openDisplaySettings()
                } label: {
                    Image(systemName: "gearshape").frame(width: 32, height: 32)
                }.buttonStyle(Touch()).help("Open macOS Displays settings")
            }.font(.system(size: 14, weight: .medium))
        }.padding(.horizontal, 23).padding(.top, 27).padding(.bottom, 15)
    }

    private var unavailable: some View {
        VStack(spacing: 12) {
            if model.loading {
                ProgressView("Reading displays…")
            } else {
                Image(systemName: "display.trianglebadge.exclamationmark").font(.system(size: 42))
                    .foregroundStyle(Color.peach)
                Text("No active displays").font(.title2.bold())
                Text("Connect or wake a display, then try again.").foregroundStyle(Color.muted)
                HStack {
                    Button("Displays settings") { openDisplaySettings() }
                    Button("Retry") { model.refresh() }.buttonStyle(.borderedProminent)
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Save scene").font(.title2.bold())
            Text("Save brightness, extra dim and contrast where supported on \(model.selected?.name ?? "this screen").")
                .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
            TextField("Scene name", text: $sceneName).textFieldStyle(.roundedBorder)
            Toggle("Pin to Overview", isOn: $pin)
            if let message = model.issue { Text(message).foregroundStyle(Color.peach) }
            HStack {
                Spacer()
                Button("Cancel") { model.addingScene = false }.keyboardShortcut(.cancelAction)
                Button("Save scene") {
                    if model.saveScene(sceneName, pin: pin) { model.addingScene = false }
                }.keyboardShortcut(.defaultAction).disabled(
                    sceneName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !model.canAdjust)
            }
        }.padding(26).frame(width: 390).onAppear {
            sceneName = ""
            pin = true
        }
    }
}

@MainActor func openDisplaySettings() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
        NSWorkspace.shared.open(url)
    }
}

extension Screen {
    var isBuiltIn: Bool { CGDisplayIsBuiltin(UInt32(id) ?? 0) != 0 }
    var isMain: Bool { CGMainDisplayID() == UInt32(id) }
}
