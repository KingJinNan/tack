import AppKit

@MainActor
final class ScrollPreview: NSPanel {
    private let thumbnail = NSImageView()
    private let status = NSTextField(labelWithString: "")
    private let dimensions = NSTextField(labelWithString: "")
    private let outline = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
    private let viewer = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
    private let area: CGRect
    private let region: CGRect
    private var outputButtons = [NSButton]()
    private var axes: [NSButton] = []
    private(set) var direction = ScrollDirection.down
    private(set) var automatic: Bool
    private(set) var menuVisible = false
    var onAction: ((ScrollAction) -> Void)?
    var onRestart: (() -> Void)?
    var onModeChange: (() -> Void)?
    var excludedWindows: Set<Int> { [windowNumber, viewer.windowNumber, outline.windowNumber] }

    init(rect: CGRect, screen: NSScreen, automatic: Bool) {
        self.automatic = automatic
        region = rect
        area = screen.visibleFrame.insetBy(dx: 8, dy: 8)
        let width: CGFloat = 268
        let y = rect.minY - 42 >= area.minY ? rect.minY - 42 :
            (rect.maxY + 42 <= area.maxY ? rect.maxY + 8 : area.minY)
        let frame = CGRect(x: min(max(area.minX, rect.maxX - width), area.maxX - width),
                           y: y, width: width, height: 34)
        super.init(contentRect: frame, styleMask: [.nonactivatingPanel, .borderless],
                   backing: .buffered, defer: false)
        for panel in [outline, viewer, self] {
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.animationBehavior = .none
            panel.ignoresMouseEvents = panel !== self
            panel.hasShadow = panel !== outline
            if panel !== outline {
                let glass = NSVisualEffectView()
                glass.material = .hudWindow
                glass.state = .active
                glass.wantsLayer = true
                glass.layer?.cornerRadius = 9
                glass.layer?.masksToBounds = true
                glass.layer?.borderWidth = 0.5
                glass.layer?.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor
                panel.contentView = glass
            }
        }
        outline.setFrame(rect.insetBy(dx: -2, dy: -2), display: false)
        outline.contentView?.wantsLayer = true
        outline.contentView?.layer?.borderWidth = 2
        outline.contentView?.layer?.borderColor = NSColor.systemGreen.cgColor
        thumbnail.imageScaling = .scaleProportionallyUpOrDown
        for label in [status, dimensions] {
            label.font = .systemFont(ofSize: 11, weight: .medium)
            label.alignment = .center
            label.textColor = .labelColor
            viewer.contentView?.addSubview(label)
        }
        dimensions.textColor = .secondaryLabelColor
        viewer.contentView?.addSubview(thumbnail)
        layoutViewer(nil)

        var x: CGFloat = 4
        func button(_ id: String, _ title: String, _ icon: String, width: CGFloat = 30) -> NSButton {
            let b = NSButton(frame: CGRect(x: x, y: 2, width: width, height: 30))
            b.title = ""
            b.identifier = NSUserInterfaceItemIdentifier(id)
            b.image = NSImage(systemSymbolName: icon, accessibilityDescription: title)
            b.imagePosition = .imageOnly
            b.symbolConfiguration = .init(pointSize: 15, weight: .semibold)
            b.isBordered = false
            b.focusRingType = .none
            b.bezelStyle = .toolbar
            b.showsBorderOnlyWhileMouseInside = true
            b.toolTip = title
            b.setAccessibilityLabel(title)
            b.target = self
            b.action = #selector(performAction(_:))
            contentView?.addSubview(b)
            x += width
            return b
        }
        axes = [button("vertical", "纵向滚动截图", "chevron.down.2"),
                button("horizontal", "横向滚动截图", "chevron.right.2")]
        for (index, axis) in axes.enumerated() {
            axis.image = Self.axisIcon(horizontal: index == 1)
        }
        axes[1].isEnabled = rect.width >= 32
        highlightAxis()
        outputButtons.append(button("edit", "标注", "scribble"))
        outputButtons.append(button("pin", "钉至桌面", "pin"))
        _ = button("restart", "重新截图", "arrow.counterclockwise")
        let divider = NSBox(frame: CGRect(x: x + 2, y: 7, width: 1, height: 20))
        divider.boxType = .separator
        contentView?.addSubview(divider)
        x += 5
        _ = button("more", "更多", "ellipsis")
        button("back", "返回", "arrow.left").contentTintColor = .systemRed
        outputButtons.append(button("finish", "完成", "checkmark"))
        let grip = ToolbarGrip(frame: CGRect(x: x, y: 2, width: 19, height: 30))
        grip.toolTip = "拖动工具条"
        contentView?.addSubview(grip)
    }

    static func axisIcon(horizontal: Bool) -> NSImage {
        let icon = NSImage(size: NSSize(width: 20, height: 20), flipped: false) { _ in
            NSColor.black.setStroke()
            let frame = horizontal ? NSRect(x: 2, y: 3.5, width: 16, height: 13)
                                   : NSRect(x: 3.5, y: 2, width: 13, height: 16)
            let path = NSBezierPath(roundedRect: frame, xRadius: 2.5, yRadius: 2.5)
            path.lineWidth = 1.5
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            for start: CGFloat in [6, 10] {
                func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
                    horizontal ? NSPoint(x: x, y: y) : NSPoint(x: y, y: 20 - x)
                }
                path.move(to: point(start, 7))
                path.line(to: point(start + 3, 10))
                path.line(to: point(start, 13))
            }
            path.stroke()
            return true
        }
        icon.isTemplate = true
        return icon
    }

    private func highlightAxis() {
        for (index, button) in axes.enumerated() {
            let active = (index == 1) == direction.horizontal
            button.wantsLayer = true
            button.layer?.cornerRadius = 5
            button.layer?.backgroundColor = active ? NSColor.systemGreen.withAlphaComponent(0.2).cgColor : NSColor.clear.cgColor
            button.setAccessibilityValue(active as NSNumber)
            button.contentTintColor = active ? .systemGreen : .labelColor
        }
    }

    private func layoutViewer(_ image: CGImage?) {
        let ratio = image.map { min(174 / CGFloat($0.width), min(480, area.height - 52) / CGFloat($0.height)) }
        let h = round((ratio ?? 0) * CGFloat(image?.height ?? 0))
        let w: CGFloat = 186
        let height = h + 48
        let right = region.maxX + 8
        let left = region.minX - w - 8
        let x = right + w <= area.maxX ? right : (left >= area.minX ? left : area.minX)
        var y = min(area.maxY - height, max(area.minY, region.maxY - height))
        if frame.intersects(CGRect(x: x, y: y, width: w, height: height)) {
            y = frame.minY - height - 8 >= area.minY ? frame.minY - height - 8 : frame.maxY + 8
        }
        viewer.setFrame(CGRect(x: x, y: y, width: w, height: height), display: true)
        thumbnail.frame = CGRect(x: 6, y: 24, width: 174, height: h)
        status.frame = CGRect(x: 3, y: height - 20, width: w - 6, height: 16)
        dimensions.frame = CGRect(x: 3, y: 4, width: w - 6, height: 16)
    }

    func showPanels() {
        for panel in [outline, viewer, self] { panel.orderFrontRegardless() }
    }

    func hidePanels() {
        for panel in [self, viewer, outline] { panel.orderOut(nil) }
    }

    func prepare() {
        thumbnail.image = nil
        dimensions.stringValue = ""
        layoutViewer(nil)
        outputButtons.forEach { $0.isEnabled = false }
        update("正在准备滚动截图…")
    }

    func pauseAutomatic() {
        automatic = false
        update("自动滚动已暂停，请手动回滚")
    }

    func update(_ text: String, image: CGImage? = nil, size: String = "") {
        status.stringValue = text
        if let image {
            dimensions.stringValue = size
            layoutViewer(image)
            thumbnail.image = NSImage(cgImage: image, size: .zero)
            outputButtons.forEach { $0.isEnabled = true }
        }
    }

    @objc private func performAction(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        if let action = ScrollAction(rawValue: id) { onAction?(action); return }
        if id == "restart" { onRestart?(); return }
        if id == "horizontal" || id == "vertical" {
            guard direction.horizontal != (id == "horizontal") else { return }
            direction = id == "horizontal" ? .right : .down
            highlightAxis()
            onRestart?()
            return
        }
        let menu = NSMenu()
        menu.autoenablesItems = false
        func item(_ id: String, _ title: String) -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: #selector(choose(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = id
            return item
        }
        if id == "more" {
            for d in ScrollDirection.allCases {
                let entry = item(d.rawValue, d.rawValue)
                entry.image = NSImage(systemSymbolName: d.symbol, accessibilityDescription: nil)
                entry.state = direction == d ? .on : .off
                entry.isEnabled = !d.horizontal || region.width >= 32
            }
            menu.addItem(.separator())
            item("copy", "拷贝").isEnabled = thumbnail.image != nil
            item("save", "保存").isEnabled = thumbnail.image != nil
            menu.addItem(.separator())
            item("auto", "自动滚动").state = automatic ? .on : .off
            menu.addItem(.separator())
            _ = item("cancel", "取消截图")
        }
        menuVisible = true
        defer { menuVisible = false }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: sender)
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        if let action = ScrollAction(rawValue: id) { onAction?(action); return }
        if let d = ScrollDirection(rawValue: id) {
            guard direction != d else { return }
            direction = d
            highlightAxis()
        } else if id == "auto" {
            automatic.toggle()
            onModeChange?()
            return
        }
        onRestart?()
    }
}

final class ToolbarGrip: NSView {
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.85).setFill()
        for x in [-2.5, 2.5] {
            for y in [-5, 0, 5] {
                NSBezierPath(ovalIn: NSRect(x: bounds.midX + x - 1.5, y: bounds.midY + CGFloat(y) - 1.5,
                                            width: 3, height: 3)).fill()
            }
        }
    }
}
