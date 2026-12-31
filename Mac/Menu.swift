import AppKit
import Combine

/// Materialize the native menu only while it is tracking. In particular a
/// menu-bar-only session never initializes a SwiftUI hosting view or popover.
/// Controls in the card act in place, so the menu stays open while adjusting.
@MainActor final class QuickMenu: NSObject {
    private let model: Model
    private let open: () -> Void
    private var updates: AnyCancellable?

    private var titles: [String: NSTextField] = [:]
    private var values: [String: NSTextField] = [:]
    private var sliders: [String: NSSlider] = [:]
    private var steppers: [MenuTile] = []
    private var switches: [MenuTile] = []
    private var tiles: [MenuTile] = []
    private var panels: [MenuTile] = []
    private var heading: NSTextField?
    private var headingIcon: NSImageView?
    private var linkTile: MenuTile?
    private var resetTile: MenuTile?
    private var undoTile: MenuTile?
    private var sceneRows: [NSMenuItem] = []
    private var displayRows: [NSMenuItem] = []
    private var linkRow: NSMenuItem?
    private var undoRow: NSMenuItem?
    private var warningRow: NSMenuItem?
    private var warningText: String?

    private static let width: CGFloat = 324
    private static let inner: CGFloat = 280
    private static let ranges: [(key: String, title: String, symbol: String, range: ClosedRange<Double>)] = [
        ("brightness", "Brightness", "sun.max.fill", 5...100),
        ("softwareBrightness", "Extra dim", "moon.fill", 0...80),
        ("contrast", "Contrast", "circle.lefthalf.filled", -90...90),
    ]
    private static let toggles = [
        ("autoBrightness", "Auto brightness", "sparkles"),
        ("inverted", "Invert colors", "circle.righthalf.filled.inverse"),
        ("suspendImageAdjustments", "Bypass filters", "eye.slash"),
    ]

    init(model: Model, open: @escaping () -> Void) {
        self.model = model
        self.open = open
    }

    func content() -> NSMenu {
        let menu = NSMenu(title: "Dayglass")
        menu.autoenablesItems = false
        menu.appearance = NSAppearance(named: .darkAqua)
        sceneRows = []
        displayRows = []
        linkRow = nil
        undoRow = nil
        let screen = model.connected ? model.selected : nil
        if let screen {
            let card = NSMenuItem()
            card.view = controls(screen)
            menu.addItem(card)
        }
        let warning = NSMenuItem()
        menu.addItem(warning)
        warning.isHidden = true
        warningRow = warning
        warningText = nil
        if screen != nil {
            menu.addItem(.separator())
            // Native rows keep every scene and display reachable by keyboard.
            let scenes = submenu("All scenes", symbol: "square.grid.2x2", in: menu)
            for (index, scene) in model.scenes.enumerated() {
                let row = add(scene.name, symbol: scene.icon, action: #selector(applyRow(_:)), to: scenes)
                row.representedObject = scene.id
                if index < 4 { row.keyEquivalent = String(index + 1) }
                sceneRows.append(row)
            }
            if model.screens.count > 1 {
                let displays = submenu("Displays", symbol: "display.2", in: menu)
                for panel in model.screens {
                    let row = add(panel.name, symbol: symbol(panel), action: #selector(chooseRow(_:)), to: displays)
                    row.representedObject = panel.id
                    displayRows.append(row)
                }
                displays.addItem(.separator())
                linkRow = add("Link picture controls", symbol: "link", action: #selector(link), to: displays)
            }
            // The card has the visible button. This row only supplies its shortcut.
            let undo = add("Undo picture change", action: #selector(undo), to: menu)
            undo.keyEquivalent = "z"
            undo.isHidden = true
            undo.allowsKeyEquivalentWhenHidden = true
            undoRow = undo
        } else if model.issue == nil {
            menu.addItem(withTitle: "Looking for displays…", action: nil, keyEquivalent: "").isEnabled = false
        }
        _ = add("Open Dayglass", symbol: "macwindow", action: #selector(show), to: menu)
        menu.addItem(.separator())
        add("Quit Dayglass", symbol: "power", action: #selector(quit), to: menu).keyEquivalent = "q"
        sync()
        // Dispatch also runs during menu tracking. A default-mode run loop
        // scheduler would leave the values stale until the menu closes.
        updates = model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.sync() }
        }
        return menu
    }

    /// The complete control card, sized to fit. Rows cover every connected
    /// screen so choosing another display never changes the menu's height.
    func controls(_ screen: Screen) -> NSView {
        (titles, values, sliders) = ([:], [:], [:])
        (steppers, switches, tiles, panels) = ([], [], [], [])
        (heading, headingIcon, linkTile, resetTile, undoTile) = (nil, nil, nil, nil, nil)
        let all = model.screens.isEmpty ? [screen] : model.screens
        func available(_ key: String) -> Bool { all.contains { $0.level(key) != nil } }

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        if (2...4).contains(all.count) {
            panels = all.map { panel in
                let button = tile(
                    panel.name, symbol: symbol(panel), action: #selector(chooseTile(_:)), role: .radioButton)
                button.identifier = NSUserInterfaceItemIdentifier(panel.id)
                button.toolTip = panel.name
                return button
            }
            stack.addArrangedSubview(grid(panels, columns: all.count == 4 ? 2 : all.count, height: 30))
        } else {
            stack.addArrangedSubview(header(screen))
        }

        let ranges = Self.ranges.filter { available($0.key) }
        for item in ranges {
            stack.addArrangedSubview(sliderRow(item.key, item.title, symbol: item.symbol, range: item.range))
        }
        if ranges.isEmpty {
            let empty = label("No picture controls in this display mode.", size: 12, color: .menuMuted)
            stack.addArrangedSubview(empty)
        } else {
            let reset = tile("Reset filters", symbol: "arrow.counterclockwise", action: #selector(reset))
            reset.toolTip = "Clear software filters"
            let undo = tile("Undo", symbol: "arrow.uturn.backward", action: #selector(undo))
            undo.toolTip = "Undo picture change (⌘Z)"
            resetTile = reset
            undoTile = undo
            stack.addArrangedSubview(grid([reset, undo], columns: 2, height: 28))
        }

        switches = Self.toggles.filter { available($0.0) }.map { key, title, symbol in
            let button = tile(title, symbol: symbol, action: #selector(toggle(_:)), role: .checkBox)
            button.identifier = NSUserInterfaceItemIdentifier(key)
            return button
        }
        var options = switches
        if all.count > 1 {
            let link = tile("Link displays", symbol: "link", action: #selector(link), role: .checkBox)
            link.toolTip = "Apply picture changes to every connected display"
            linkTile = link
            options.append(link)
        }
        if !options.isEmpty {
            stack.addArrangedSubview(caption("Options"))
            stack.addArrangedSubview(grid(options, columns: 2, height: 28))
        }

        if all.contains(where: { !$0.picture.isEmpty }) {
            tiles = model.scenes.prefix(4).map { scene in
                let button = tile(
                    scene.name, symbol: scene.icon, action: #selector(applyTile(_:)), role: .radioButton)
                button.identifier = NSUserInterfaceItemIdentifier(scene.id)
                button.imagePosition = .imageAbove
                button.font = .systemFont(ofSize: 11, weight: .medium)
                button.toolTip = scene.name
                return button
            }
            if !tiles.isEmpty {
                stack.addArrangedSubview(caption("Scenes"))
                stack.addArrangedSubview(grid(tiles, columns: 4, height: 50))
                if let pinned = model.library.scenes.first(where: { $0.id == model.library.pinned }) {
                    let pin = tile(
                        pinned.name, symbol: "pin.fill", action: #selector(applyTile(_:)), role: .radioButton)
                    pin.identifier = NSUserInterfaceItemIdentifier(pinned.id)
                    pin.toolTip = "Apply " + pinned.name
                    tiles.append(pin)
                    stack.addArrangedSubview(grid([pin], columns: 1, height: 28))
                }
            }
        }
        let card = package(stack)
        update(screen)
        return card
    }

    // MARK: Building blocks

    private func add(_ name: String, symbol: String? = nil, action: Selector, to menu: NSMenu) -> NSMenuItem {
        let row = menu.addItem(withTitle: name, action: action, keyEquivalent: "")
        row.target = self
        if let symbol { row.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        return row
    }

    private func submenu(_ name: String, symbol: String, in menu: NSMenu) -> NSMenu {
        let row = menu.addItem(withTitle: name, action: nil, keyEquivalent: "")
        row.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        let child = NSMenu(title: name)
        child.autoenablesItems = false
        row.submenu = child
        return child
    }

    private func symbol(_ screen: Screen) -> String { screen.isBuiltIn ? "laptopcomputer" : "display" }

    private func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor)
        -> NSTextField
    {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = color
        field.lineBreakMode = .byTruncatingTail
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    private func caption(_ text: String) -> NSView {
        label(text, size: 11, weight: .semibold, color: .menuMuted)
    }

    private func icon(_ name: String) -> NSImageView {
        let view = NSImageView()
        view.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        view.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        view.contentTintColor = .menuPeach
        view.setAccessibilityElement(false)
        view.widthAnchor.constraint(equalToConstant: 20).isActive = true
        return view
    }

    private func line(_ views: [NSView]) -> NSStackView {
        let row = NSStackView(views: views)
        row.distribution = .fill
        row.spacing = 7
        row.alignment = .centerY
        row.widthAnchor.constraint(equalToConstant: Self.inner).isActive = true
        return row
    }

    private func tile(
        _ title: String, symbol: String, action: Selector, role: NSAccessibility.Role = .button
    ) -> MenuTile {
        let button = MenuTile(title: title, target: self, action: action)
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        button.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        button.isBordered = false
        button.focusRingType = .none
        button.font = .systemFont(ofSize: 12, weight: .medium)
        button.setAccessibilityRole(role)
        button.reportsState = role != .button
        return button
    }

    private func grid(_ buttons: [NSView], columns: Int, height: CGFloat) -> NSView {
        let gap: CGFloat = 6
        let width = (Self.inner - CGFloat(columns - 1) * gap) / CGFloat(columns)
        let rows = stride(from: 0, to: buttons.count, by: columns).map { start in
            let row = NSStackView(views: Array(buttons[start..<min(start + columns, buttons.count)]))
            row.spacing = gap
            return row
        }
        for button in buttons {
            button.widthAnchor.constraint(equalToConstant: width).isActive = true
            button.heightAnchor.constraint(equalToConstant: height).isActive = true
        }
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = gap
        return stack
    }

    private func header(_ screen: Screen) -> NSView {
        let name = label(screen.name, size: 14, weight: .semibold, color: .menuText)
        name.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let mark = icon(symbol(screen))
        heading = name
        headingIcon = mark
        return line([mark, name])
    }

    private func sliderRow(_ key: String, _ title: String, symbol: String, range: ClosedRange<Double>) -> NSView {
        let name = label(title, size: 12.5, weight: .medium, color: .menuText)
        name.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let value = label("—", size: 12.5, color: .menuText)
        value.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .semibold)
        value.alignment = .center
        value.widthAnchor.constraint(equalToConstant: 44).isActive = true
        value.setAccessibilityElement(false)  // The slider reports the same value.
        let buttons = [("minus", "Decrease", -1), ("plus", "Increase", 1)].map { symbol, verb, step in
            let button = tile("", symbol: symbol, action: #selector(nudge(_:)))
            button.identifier = NSUserInterfaceItemIdentifier(key)
            button.tag = step
            button.isContinuous = true
            button.setPeriodicDelay(0.4, interval: 0.07)
            button.toolTip = "\(verb) by 1%. Hold to repeat."
            button.setAccessibilityLabel("\(verb) \(title.lowercased())")
            button.widthAnchor.constraint(equalToConstant: 26).isActive = true
            button.heightAnchor.constraint(equalToConstant: 22).isActive = true
            return button
        }
        steppers += buttons
        let slider = MenuSlider()
        slider.minValue = range.lowerBound
        slider.maxValue = range.upperBound
        slider.target = self
        slider.action = #selector(adjust(_:))
        slider.identifier = NSUserInterfaceItemIdentifier(key)
        slider.isContinuous = true
        slider.setAccessibilityLabel(title)
        slider.widthAnchor.constraint(equalToConstant: Self.inner).isActive = true
        titles[key] = name
        values[key] = value
        sliders[key] = slider
        let stack = NSStackView(views: [line([icon(symbol), name, buttons[0], value, buttons[1]]), slider])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 3
        return stack
    }

    private func package(_ stack: NSStackView) -> NSView {
        let view = NSView()
        view.appearance = NSAppearance(named: .darkAqua)
        let card = NSBox()
        card.boxType = .custom
        card.titlePosition = .noTitle
        card.fillColor = .menuCard
        card.borderColor = NSColor.white.withAlphaComponent(0.08)
        card.cornerRadius = 12
        card.contentViewMargins = .zero
        for child in [card, stack] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
        }
        let side = (Self.width - Self.inner) / 2
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            card.widthAnchor.constraint(equalToConstant: Self.width - 16),
            card.topAnchor.constraint(equalTo: view.topAnchor, constant: 4),
            card.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -4),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: side),
            stack.widthAnchor.constraint(equalToConstant: Self.inner),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 13),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14),
        ])
        view.frame = NSRect(x: 0, y: 0, width: Self.width, height: ceil(view.fittingSize.height))
        view.layoutSubtreeIfNeeded()
        return view
    }

    private func warning(_ text: String) -> NSView {
        let view = NSView()
        let mark = icon("exclamationmark.triangle.fill")
        let message = NSTextField(wrappingLabelWithString: text)
        message.font = .systemFont(ofSize: 12)
        message.textColor = .menuText
        message.isSelectable = false
        message.maximumNumberOfLines = 4
        message.cell?.truncatesLastVisibleLine = true
        message.toolTip = text
        let width = Self.inner - 27
        let height = ceil(message.sizeThatFits(NSSize(width: width, height: 1000)).height)
        let side = (Self.width - Self.inner) / 2
        view.frame = NSRect(x: 0, y: 0, width: Self.width, height: height + 14)
        mark.frame = NSRect(x: side, y: height - 11, width: 20, height: 18)
        message.frame = NSRect(x: side + 27, y: 7, width: width, height: height)
        view.addSubview(mark)
        view.addSubview(message)
        return view
    }

    // MARK: Live state

    private func sync() {
        if let screen = model.selected { update(screen) }
        if let row = warningRow {
            let issue = model.issue
            if warningText != issue {
                warningText = issue
                row.view = issue.map(warning)
            }
            row.isHidden = issue == nil
        }
    }

    private func update(_ screen: Screen) {
        let ready = model.canAdjust
        heading?.stringValue = model.linked ? "All displays" : screen.name
        headingIcon?.image = NSImage(systemSymbolName: symbol(screen), accessibilityDescription: nil)
        for (key, slider) in sliders {
            let level = screen.level(key)
            slider.isEnabled = ready && level != nil
            // Leave a dragged knob between whole percentages undisturbed.
            if let level, Int(slider.doubleValue.rounded()) != level { slider.doubleValue = Double(level) }
            let text = level.map { (key == "contrast" && $0 > 0 ? "+" : "") + "\($0)%" } ?? "—"
            values[key]?.stringValue = text
            slider.setAccessibilityValueDescription(level == nil ? "Unavailable" : text)
        }
        let software = screen.raw["brightnessMethod"] == "Software"
        titles["brightness"]?.stringValue = software ? "Software light" : "Brightness"
        for button in steppers {
            guard let key = button.identifier?.rawValue, let slider = sliders[key] else { continue }
            let level = Double(screen.level(key) ?? 0)
            // Linked displays can still have room when the selected one does not.
            let room = button.tag < 0 ? level > slider.minValue : level < slider.maxValue
            button.isEnabled = slider.isEnabled && (room || model.linked)
        }
        for button in switches {
            let level = button.identifier.flatMap { screen.level($0.rawValue) }
            button.isEnabled = ready && level != nil
            button.on = level == 1
        }
        linkTile?.on = model.linked
        linkTile?.isEnabled = ready
        linkRow?.state = model.linked ? .on : .off
        linkRow?.isEnabled = ready

        resetTile?.isEnabled = ready && model.hasFilters
        undoTile?.isEnabled = ready && model.canUndo
        undoRow?.isEnabled = ready && model.canUndo

        let usable = ready && !screen.picture.isEmpty
        for button in tiles {
            let scene = model.scenes.first { $0.id == button.identifier?.rawValue }
            button.on = scene?.matches(screen) == true
            button.isEnabled = usable && scene != nil
        }
        for row in sceneRows {
            let scene = model.scenes.first { $0.id == row.representedObject as? String }
            row.state = scene?.matches(screen) == true ? .on : .off
            row.isEnabled = usable && scene != nil
        }
        for button in panels {
            button.on = button.identifier?.rawValue == screen.id
            button.isEnabled = ready
        }
        for row in displayRows {
            row.state = row.representedObject as? String == screen.id ? .on : .off
            row.isEnabled = ready
        }
    }

    // MARK: Actions

    private func choose(_ id: String?) {
        guard let id, model.screens.contains(where: { $0.id == id }) else { return }
        model.selectedID = id
        sync()
    }

    private func applyScene(_ id: String?) {
        guard let scene = model.scenes.first(where: { $0.id == id }) else { return }
        model.applyScene(scene)
        sync()
    }

    @objc private func adjust(_ slider: NSSlider) {
        guard let key = slider.identifier?.rawValue else { return }
        let value = Int(slider.doubleValue.rounded())
        // Subpixel drag events do not need another engine call.
        guard model.linked || model.selected?.level(key) != value else { return }
        model.adjust(key, value)
        sync()
    }

    @objc private func nudge(_ button: NSButton) {
        guard let key = button.identifier?.rawValue else { return }
        model.adjust(key, button.tag, relative: true)
        sync()
    }

    @objc private func toggle(_ button: NSButton) {
        guard let key = button.identifier?.rawValue, let level = model.selected?.level(key) else { return }
        model.adjust(key, level == 1 ? 0 : 1)
        sync()
    }

    @objc private func chooseTile(_ button: NSButton) { choose(button.identifier?.rawValue) }
    @objc private func chooseRow(_ row: NSMenuItem) { choose(row.representedObject as? String) }
    @objc private func applyTile(_ button: NSButton) { applyScene(button.identifier?.rawValue) }
    @objc private func applyRow(_ row: NSMenuItem) { applyScene(row.representedObject as? String) }
    @objc private func reset() {
        model.resetFilters()
        sync()
    }
    @objc private func undo() {
        model.undo()
        sync()
    }
    @objc private func link() {
        model.linked.toggle()
        sync()
    }
    @objc private func show() { open() }
    @objc private func quit() { NSApp.terminate(nil) }
}

/// Draws the accent explicitly. System controls turn gray in windows that are
/// not key, which includes menus opened from the status bar.
private final class MenuSlider: NSSlider {
    override class var cellClass: AnyClass? {
        get { MenuSliderCell.self }
        set {}
    }
}

private final class MenuSliderCell: NSSliderCell {
    override func drawBar(inside rect: NSRect, flipped: Bool) {
        let bar = NSRect(x: rect.minX, y: rect.midY - 2.5, width: rect.width, height: 5)
        NSColor.white.withAlphaComponent(isEnabled ? 0.15 : 0.07).setFill()
        NSBezierPath(roundedRect: bar, xRadius: 2.5, yRadius: 2.5).fill()
        guard isEnabled else { return }
        // Contrast fills from its zero point rather than from the left edge.
        let knob = knobRect(flipped: flipped).midX
        let origin = minValue < 0 ? bar.midX : bar.minX
        let fill = NSRect(x: min(origin, knob), y: bar.minY, width: abs(knob - origin), height: bar.height)
        NSColor.menuPeach.setFill()
        NSBezierPath(roundedRect: fill, xRadius: 2.5, yRadius: 2.5).fill()
        if minValue < 0 {
            NSColor.white.withAlphaComponent(0.55).setFill()
            NSRect(x: bar.midX - 0.5, y: bar.midY - 5.5, width: 1, height: 11).fill()
        }
    }

    override func drawKnob(_ knobRect: NSRect) {
        let dot = NSRect(x: knobRect.midX - 7.5, y: knobRect.midY - 7.5, width: 15, height: 15)
        (isEnabled ? NSColor.white : NSColor(white: 0.42, alpha: 1)).setFill()
        NSBezierPath(ovalIn: dot).fill()
    }
}

/// A compact button with a warm selected state, drawn without backing layers.
private final class MenuTile: NSButton {
    var reportsState = false
    var on = false {
        didSet {
            guard on != oldValue else { return }
            needsDisplay = true
            NSAccessibility.post(element: self, notification: .valueChanged)
        }
    }
    private var hovering = false { didSet { if hovering != oldValue { needsDisplay = true } } }

    // Symbols otherwise shift each button's baseline and edges by a pixel.
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 7, yRadius: 7)
        let strength: CGFloat = !isEnabled ? 0.035 : isHighlighted ? 0.2 : hovering ? 0.13 : 0.075
        (on ? NSColor.menuPeach.withAlphaComponent(strength + 0.1) : NSColor.white.withAlphaComponent(strength))
            .setFill()
        shape.fill()
        if on {
            NSColor.menuPeach.withAlphaComponent(isEnabled ? 0.6 : 0.25).setStroke()
            shape.stroke()
        }

        let color = (on ? NSColor.menuPeach : .menuText).withAlphaComponent(isEnabled ? 1 : 0.35)
        let above = imagePosition == .imageAbove
        let style = NSImage.SymbolConfiguration(pointSize: above ? 15 : 12, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        let symbol = image?.withSymbolConfiguration(style)
        let mark = symbol?.size ?? .zero
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        paragraph.alignment = above ? .center : .natural
        let text = NSAttributedString(
            string: title,
            attributes: [
                .font: font ?? .systemFont(ofSize: 12), .foregroundColor: color, .paragraphStyle: paragraph,
            ])
        let size = text.size()
        if above {
            symbol?.draw(in: centered(mark, x: bounds.midX, y: bounds.minY + 18))
            text.draw(
                in: NSRect(x: 4, y: bounds.maxY - 8 - ceil(size.height), width: bounds.width - 8, height: size.height))
            return
        }
        let gap: CGFloat = title.isEmpty ? 0 : 6
        let width = min(ceil(size.width), bounds.width - 16 - mark.width - gap)
        let left = bounds.midX - (mark.width + gap + width) / 2
        symbol?.draw(in: centered(mark, x: left + mark.width / 2, y: bounds.midY))
        text.draw(
            in: NSRect(
                x: left + mark.width + gap, y: bounds.midY - size.height / 2, width: width, height: size.height))
    }

    private func centered(_ size: NSSize, x: CGFloat, y: CGFloat) -> NSRect {
        NSRect(x: x - size.width / 2, y: y - size.height / 2, width: size.width, height: size.height)
    }

    override func accessibilityValue() -> Any? { reportsState ? NSNumber(value: on ? 1 : 0) : nil }
}

extension NSColor {
    fileprivate static let menuCard = NSColor(srgbRed: 0.135, green: 0.122, blue: 0.113, alpha: 1)
    fileprivate static let menuText = NSColor(srgbRed: 0.96, green: 0.94, blue: 0.92, alpha: 1)
    fileprivate static let menuMuted = NSColor(srgbRed: 0.7, green: 0.665, blue: 0.635, alpha: 1)
    fileprivate static let menuPeach = NSColor(srgbRed: 1, green: 0.716, blue: 0.53, alpha: 1)
}
