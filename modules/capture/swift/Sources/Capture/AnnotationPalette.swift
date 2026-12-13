import AppKit

@MainActor
final class AnnotationPalette: NSVisualEffectView {
    private let grid = NSView()
    private let editor = NSView()
    private let fields = (0..<4).map { _ in NSTextField() }
    private let sliders = (0..<3).map { _ in NSSlider() }
    private var onPick: ((NSColor) -> Void)?

    static func show(at button: NSButton, color: NSColor, onPick: @escaping (NSColor) -> Void) {
        guard let surface = button.window?.contentView else { return }
        let picker = AnnotationPalette(frame: NSRect(x: 0, y: 0, width: 232, height: 244))
        picker.onPick = onPick
        picker.display(color)
        let anchor = button.convert(button.bounds, to: surface)
        let safe = surface.visibleRect.insetBy(dx: 8, dy: 8)
        let x = max(safe.minX, min(anchor.midX - picker.frame.width / 2, safe.maxX - picker.frame.width))
        let below = anchor.minY - 12 - picker.frame.height
        let y = below >= safe.minY ? below : min(anchor.maxY + 48, safe.maxY - picker.frame.height)
        picker.setFrameOrigin(CGPoint(x: x, y: y))
        surface.addSubview(picker)
    }

    required init?(coder: NSCoder) { nil }

    override init(frame: NSRect) {
        super.init(frame: frame)
        material = .hudWindow
        state = .active
        blendingMode = .withinWindow
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.masksToBounds = true
        for panel in [grid, editor] {
            panel.frame = NSRect(x: 8, y: 38, width: 216, height: 198)
            addSubview(panel)
        }
        editor.isHidden = true
        let modes = NSSegmentedControl(labels: ["颜色", "RGB"], trackingMode: .selectOne,
                                       target: self, action: #selector(changeMode(_:)))
        modes.frame = NSRect(x: 7, y: 6, width: 187, height: 26)
        modes.selectedSegment = 0
        addSubview(modes)
        let sample = NSButton(image: NSImage(systemSymbolName: "eyedropper", accessibilityDescription: "屏幕取色")!,
                              target: self, action: #selector(sampleColor))
        sample.frame = NSRect(x: 197, y: 6, width: 28, height: 26)
        sample.isBordered = false
        sample.toolTip = "屏幕取色"
        addSubview(sample)
        let favorites = [0xFF2600, 0xFF9301, 0xFFFB04, 0x08F900, 0x04FDFE, 0x0433FF,
                         0xFE42FF, 0x942193, 0xAA7A42, 0xFFFFFF, 0x919191, 0x000000]
        let hues = [195, 222, 253, 285, 340, 4, 19, 35, 44, 56, 70, 96]
        for row in 0...10 {
            for column in 0..<12 {
                let rgb: Int
                if row == 0 { rgb = favorites[column] }
                else if row == 1 { rgb = (255 - column * 255 / 11) * 0x010101 }
                else {
                    let level = CGFloat(row - 2)
                    let color = NSColor(hue: CGFloat(hues[column]) / 360,
                                        saturation: min(1, (9 - level) / 5),
                                        brightness: min(1, 0.3 + level * 0.16), alpha: 1)
                    rgb = Self.rgb(color)
                }
                let tile = NSButton(frame: NSRect(x: column * 18, y: (10 - row) * 18, width: 17, height: 17))
                tile.tag = rgb
                tile.title = ""
                tile.isBordered = false
                tile.wantsLayer = true
                tile.layer?.backgroundColor = Self.color(rgb).cgColor
                tile.setAccessibilityLabel(String(format: "#%06X", rgb))
                tile.target = self
                tile.action = #selector(selectTile(_:))
                grid.addSubview(tile)
            }
        }
        for (i, title) in ["红", "绿", "蓝", "Hex 颜色 #"].enumerated() {
            let y = 158 - i * 45
            let label = NSTextField(labelWithString: title)
            label.frame = NSRect(x: 4, y: y + 2, width: i == 3 ? 90 : 22, height: 20)
            editor.addSubview(label)
            let field = fields[i]
            field.frame = NSRect(x: i == 3 ? 96 : 165, y: y, width: i == 3 ? 116 : 47, height: 24)
            field.setAccessibilityLabel(title)
            field.tag = i
            field.target = self
            field.action = #selector(commit(_:))
            editor.addSubview(field)
            guard i < 3 else { continue }
            let slider = sliders[i]
            slider.frame = NSRect(x: 26, y: y, width: 133, height: 24)
            slider.maxValue = 255
            slider.isContinuous = false
            slider.target = self
            slider.action = #selector(commit(_:))
            slider.tag = i
            slider.setAccessibilityLabel(title)
            editor.addSubview(slider)
        }
    }

    private static func rgb(_ color: NSColor) -> Int {
        let c = color.usingColorSpace(.sRGB) ?? .black
        return [c.redComponent, c.greenComponent, c.blueComponent].reduce(0) {
            ($0 << 8) | Int((min(1, max(0, $1)) * 255).rounded())
        }
    }

    private static func color(_ rgb: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }

    private func display(_ color: NSColor) {
        let rgb = Self.rgb(color)
        for i in sliders.indices {
            sliders[i].integerValue = (rgb >> ((2 - i) * 8)) & 255
            fields[i].integerValue = sliders[i].integerValue
        }
        fields[3].stringValue = String(format: "%06X", rgb)
    }

    @objc private func changeMode(_ sender: NSSegmentedControl) {
        grid.isHidden = sender.selectedSegment == 1
        editor.isHidden = !grid.isHidden
        if grid.isHidden { fields[3].selectText(nil) }
    }

    @objc private func selectTile(_ sender: NSButton) {
        onPick?(Self.color(sender.tag))
        removeFromSuperview()
    }

    @objc private func commit(_ sender: NSControl) {
        let rgb: Int
        if sender.tag == 3 {
            let hex = sender.stringValue.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
            guard hex.count == 6, hex.allSatisfy({ $0.isHexDigit }), let value = Int(hex, radix: 16)
            else { NSSound.beep(); return }
            rgb = value
        } else {
            if sender is NSTextField {
                guard let value = Int(sender.stringValue), (0...255).contains(value) else { NSSound.beep(); return }
                sliders[sender.tag].integerValue = value
            }
            rgb = sliders.reduce(0) { ($0 << 8) | $1.integerValue }
        }
        let color = Self.color(rgb)
        display(color)
        onPick?(color)
    }

    @objc private func sampleColor() {
        let apply = onPick
        removeFromSuperview()
        NSColorSampler().show { if let color = $0 { apply?(color) } }
    }
}
