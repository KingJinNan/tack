import AppKit

private func bytes(_ value: Double, unit: Double = 1024) -> String {
    let units = ["B", "KB", "MB", "GB", "TB"]
    var number = value, index = 0
    while number >= unit && index < units.count - 1 {
        number /= unit
        index += 1
    }
    return String(format: number >= 100 || index == 0 ? "%.0f " : "%.1f ", number) + units[index]
}

@MainActor
private func label(_ parent: NSView, _ frame: NSRect, _ size: CGFloat,
                   right: Bool = false, secondary: Bool = false) -> NSTextField {
    let field = NSTextField(labelWithString: "")
    field.frame = frame
    field.font = .monospacedDigitSystemFont(ofSize: size, weight: secondary ? .regular : .semibold)
    field.textColor = secondary ? NSColor.labelColor.withAlphaComponent(0.78) : .labelColor
    field.alignment = right ? .right : .left
    field.lineBreakMode = .byTruncatingTail
    parent.addSubview(field)
    return field
}

private final class Meter: NSView {
    var tint = NSColor.systemBlue
    var bars = false
    var progress = false
    private var values: [Double] = []

    func set(_ data: [Double]) {
        if values != data { values = data; needsDisplay = true }
    }

    func append(_ value: Double?) {
        guard let value else { set([]); return }
        set(Array(values.suffix(59)) + [value])
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !values.isEmpty else { return }
        tint.set()
        if progress {
            let track = NSRect(x: 0, y: 3, width: bounds.width, height: 6)
            NSColor.quaternaryLabelColor.setFill()
            NSBezierPath(roundedRect: track, xRadius: 3, yRadius: 3).fill()
            tint.setFill()
            var fill = track
            fill.size.width *= values[0] / 100
            NSBezierPath(roundedRect: fill, xRadius: 3, yRadius: 3).fill()
        } else if bars {
            let step = bounds.width / CGFloat(values.count)
            for (i, value) in values.enumerated() {
                let rect = NSRect(x: CGFloat(i) * step, y: 0, width: max(1, step - 2),
                                  height: max(1, bounds.height * value / 100))
                NSBezierPath(roundedRect: rect, xRadius: 1, yRadius: 1).fill()
            }
        } else {
            let path = NSBezierPath()
            path.lineWidth = 1.5
            for (index, value) in values.enumerated() {
                let x = bounds.width * CGFloat(index) / CGFloat(max(1, values.count - 1))
                let point = NSPoint(x: x, y: 1 + (bounds.height - 2) * value / 100)
                if index == 0 { path.move(to: point) } else { path.line(to: point) }
            }
            path.stroke()
        }
    }
}

@MainActor
private final class Metric {
    let view = CCThemedCardView(frame: NSRect(x: 0, y: 0, width: 144, height: 88))
    let value, badge, detail: NSTextField
    let meter = Meter(frame: NSRect(x: 10, y: 23, width: 124, height: 12))

    init(_ title: String, _ color: NSColor) {
        let name = label(view, NSRect(x: 10, y: 63, width: 58, height: 17), 12)
        name.stringValue = title
        name.textColor = color
        badge = label(view, NSRect(x: 68, y: 63, width: 66, height: 16), 11, right: true, secondary: true)
        value = label(view, NSRect(x: 10, y: 36, width: 126, height: 26), 19)
        detail = label(view, NSRect(x: 10, y: 5, width: 126, height: 16), 11, secondary: true)
        meter.tint = color
        view.addSubview(meter)
    }

    func update(_ main: String, _ status: String, _ note: String) {
        for (field, text) in [(value, main), (badge, status), (detail, note)] where field.stringValue != text {
            field.stringValue = text
            field.toolTip = text
        }
    }
}

@MainActor
final class SystemMonitorView: NSView {
    private let cpu = Metric("CPU", .systemGreen)
    private let gpu = Metric("GPU", .systemOrange)
    private let ram = Metric("内存", .systemYellow)
    private let disk = Metric("可用空间", .systemBlue)
    private let network = Metric("网络", .systemTeal)
    private let fan = Metric("风扇", .systemPurple)
    private let battery = CCThemedCardView(frame: NSRect(x: 0, y: 148, width: 296, height: 54))
    private let processes = CCThemedCardView(frame: NSRect(x: 0, y: 0, width: 296, height: 140))
    private var rows: [(NSTextField, NSTextField, NSTextField)] = []
    private var header, charge, power: NSTextField!
    private var height: NSLayoutConstraint!

    override init(frame: NSRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 296).isActive = true
        height = heightAnchor.constraint(equalToConstant: 512)
        height.isActive = true
        header = label(self, NSRect(x: 0, y: 0, width: 296, height: 18), 11, secondary: true)
        for metric in [cpu, gpu, ram, disk, network, fan] { addSubview(metric.view) }
        cpu.meter.bars = true
        disk.meter.progress = true
        addSubview(battery)
        charge = label(battery, NSRect(x: 10, y: 28, width: 276, height: 18), 13)
        power = label(battery, NSRect(x: 10, y: 7, width: 276, height: 17), 11, secondary: true)
        addSubview(processes)
        for index in 0...5 {
            let y = 114 - 21 * index
            let name = label(processes, NSRect(x: 10, y: y, width: 136, height: 18), 12)
            let memory = label(processes, NSRect(x: 146, y: y, width: 76, height: 18), 11, right: true, secondary: true)
            let usage = label(processes, NSRect(x: 222, y: y, width: 64, height: 18), 11, right: true)
            if index == 0 {
                name.stringValue = "高占用进程"
                memory.stringValue = "驻留内存"
                usage.stringValue = "CPU"
            } else { rows.append((name, memory, usage)) }
        }
        arrange()
    }

    required init?(coder: NSCoder) { nil }

    private func arrange() {
        let base: CGFloat = battery.isHidden ? 148 : 210
        for (index, metric) in [cpu, gpu, ram, disk, network, fan].enumerated() {
            metric.view.setFrameOrigin(NSPoint(x: index % 2 == 0 ? 0 : 152, y: base + CGFloat(2 - index / 2) * 96))
        }
        header.setFrameOrigin(NSPoint(x: 2, y: base + 286))
        height.constant = base + 304
    }

    @discardableResult
    func updateBattery(_ s: ControlCenterState) -> Bool {
        let changed = battery.isHidden == s.batteryPresent
        if changed {
            battery.isHidden = !s.batteryPresent
            arrange()
        }
        guard s.batteryPresent else { return changed }
        let state = s.batteryIsCharging ? "充电中" : (s.batteryExternalConnected ? "已接电" : "使用电池")
        var info = ["电池 \(s.batteryPercent)%", state]
        if s.batteryHealthPercent > 0 { info.append("健康 \(s.batteryHealthPercent)%") }
        info.append("\(s.batteryCycleCount) 次循环")
        charge.stringValue = info.joined(separator: "  ")
        var details = [String(format: "电池 %.1f W", s.batteryWatts)]
        if s.batterySystemWatts > 0 { details.insert(String(format: "系统 %.1f W", s.batterySystemWatts), at: 0) }
        if s.batteryTemperatureC > 0 { details.append(String(format: "%.1f°C", s.batteryTemperatureC)) }
        power.stringValue = details.joined(separator: "  ·  ")
        return changed
    }

    func clearReadings() {
        header.stringValue = ""
        for metric in [cpu, gpu, ram, disk, network, fan] { metric.update("—", "", "") }
        for (name, memory, usage) in rows {
            name.stringValue = ""
            name.toolTip = nil
            memory.stringValue = ""
            usage.stringValue = ""
        }
    }

    func resetCharts() {
        for metric in [cpu, gpu, ram, disk, network, fan] { metric.meter.set([]) }
    }

    func render(_ s: SystemSample, cached: Bool = false) {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let model = s.chip.replacingOccurrences(of: "Apple ", with: "")
        let hours = s.uptime / 3600
        header.stringValue = "\(model)  ·  macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)  ·  已运行 \(hours/24)天 \(hours%24)小时"
        func temp(_ number: Double?) -> String {
            guard let number, number > 0 else { return "" }
            return String(format: "%.0f°C", number)
        }
        let n = s.cores.count
        cpu.update(n == 0 ? "—" : String(format: "%.0f%%", s.cores.reduce(0,+) / Double(n)),
                   temp(s.sensors?.cpuc), s.coreLayout ?? (n == 0 ? "" : "\(n) 核 · 实时负载"))
        cpu.meter.set(s.cores)
        gpu.update(s.gpu.map { "\($0)%" } ?? "—", temp(s.sensors?.gpuc),
                   s.gpuCores.map { "\($0) 核" } ?? (s.gpu == nil ? "暂无数据" : "使用率"))
        gpu.meter.append(s.gpu.map(Double.init))
        let used = s.memory.map { 100 * $0 / s.total }
        ram.update(used.map { String(format: "%.0f%%", $0) } ?? "—", s.pressure,
                   s.memory.map { bytes($0) + " / " + bytes(s.total) } ?? "")
        ram.meter.append(used)
        if let d = s.disk {
            let percent = 100 * (1 - d.free / d.total)
            disk.update(bytes(d.free, unit: 1000), String(format: "已用 %.0f%%", percent),
                        "总计 " + bytes(d.total, unit: 1000))
            disk.meter.set([percent])
        } else { disk.update("—", "", "暂无数据"); disk.meter.set([]) }
        network.update(s.rates.map { "↓ " + bytes($0.down) + "/s" } ?? "—", s.network,
                       s.rates.map { "↑ " + bytes($0.up) + "/s" } ?? "")
        network.meter.append(s.rates.map { min(100, 12 * log10(1 + $0.down)) })
        if let sensors = s.sensors, let rpm = sensors.fanRPM.max() {
            let speed = zip(sensors.fanRPM, sensors.fanMax).compactMap { v, limit in
                limit > 0 ? min(100, Double(v) * 100 / Double(limit)) : nil
            }.max()
            fan.update("\(rpm) RPM", speed.map { String(format: "%.0f%%", $0) } ?? "",
                       sensors.fanRPM.count > 1 ? sensors.fanRPM.map(String.init).joined(separator: " / ") + " RPM" : "系统调节")
            fan.meter.append(speed)
        } else { fan.update("—", "", "暂无转速数据"); fan.meter.set([]) }
        for (i, row) in rows.enumerated() {
            let item = i < s.processes.count ? s.processes[i] : nil
            row.0.stringValue = item?.name ?? (i == 0 && s.hasProcessDelta ? "暂无数据" : "")
            row.0.toolTip = item?.name
            row.1.stringValue = item.map { bytes($0.memory) } ?? ""
            row.2.stringValue = item.map { String(format: "%.1f%%", $0.cpu) } ?? ""
            row.2.textColor = (item?.cpu ?? 0) >= 80 ? .systemRed : .labelColor
        }
        if cached {
            header.stringValue = "\(model)  ·  上次记录  ·  正在刷新"
            resetCharts()
        }
    }
}
