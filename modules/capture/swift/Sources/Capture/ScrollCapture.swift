import AppKit
import ScreenCaptureKit

enum ScrollAction: String {
    case edit, pin, back, finish, save, copy, cancel
    var needsImage: Bool { self != .back && self != .cancel }
}

@MainActor
final class ScrollCapture {
    private var task: Task<Void, Never>?
    private var panel: ScrollPreview?
    private var callback: ((CGImage?, String) -> Void)?
    private var worker: ScrollWorker?

    func start(rect: CGRect, automatic: Bool, completion: @escaping (CGImage?, String) -> Void) {
        let old = reset()
        callback = completion
        defer { old?(nil, "cancel") }
        guard rect.width >= 16, rect.height >= 32,
              let screen = NSScreen.screens.first(where: { $0.frame.contains(rect) }),
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32
        else { cancel(); return }
        let preview = ScrollPreview(rect: rect, screen: screen, automatic: automatic)
        panel = preview
        preview.onAction = { [weak self] action in self?.end(action) }
        preview.onRestart = { [weak self] in self?.begin(rect, screen, id) }
        preview.onModeChange = { [weak self] in
            guard let self, let worker = self.worker else { return }
            self.begin(rect, screen, id, resuming: worker)
        }
        preview.showPanels()
        begin(rect, screen, id)
    }

    private func begin(_ rect: CGRect, _ screen: NSScreen, _ id: UInt32, resuming: ScrollWorker? = nil) {
        guard let panel else { return }
        task?.cancel()
        let worker = resuming ?? ScrollWorker(panel.direction)
        self.worker = worker
        if resuming == nil { panel.prepare() }
        task = Task {
            do {
                try Task.checkCancellation()
                try await run(rect, screen, id, panel, worker)
            } catch {
                guard !Task.isCancelled else { return }
                panel.update((error as? Failure)?.rawValue ?? "无法截图，请检查屏幕录制权限")
            }
        }
    }

    func cancel() { end(.cancel) }

    private func reset() -> ((CGImage?, String) -> Void)? {
        task?.cancel()
        task = nil
        worker = nil
        panel?.hidePanels()
        panel = nil
        defer { callback = nil }
        return callback
    }

    private func end(_ action: ScrollAction) {
        guard action.needsImage else { reset()?(nil, action.rawValue); return }
        guard let worker else { return }
        self.worker = nil
        task?.cancel()
        panel?.hidePanels()
        task = Task {
            let image = await worker.result()
            guard !Task.isCancelled else { return }
            reset()?(image, image == nil ? "cancel" : action.rawValue)
        }
    }

    private enum Failure: String, Error {
        case display = "无法读取所选屏幕"
        case limit = "截图尺寸超限或画面尺寸发生变化"
        case scroll = "无法发送滚动事件"
    }

    private func run(_ rect: CGRect, _ screen: NSScreen, _ id: UInt32,
                     _ preview: ScrollPreview, _ worker: ScrollWorker) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        try Task.checkCancellation()
        let ids = preview.excludedWindows
        let windows = content.windows.filter { ids.contains(Int($0.windowID)) }
        guard let display = content.displays.first(where: { $0.displayID == id }),
              windows.count == ids.count else { throw Failure.display }
        let filter = SCContentFilter(display: display, excludingWindows: windows)
        let config = SCStreamConfiguration()
        config.showsCursor = false
        config.sourceRect = CGRect(x: rect.minX - screen.frame.minX, y: screen.frame.maxY - rect.maxY,
                                   width: rect.width, height: rect.height)
        config.width = Int((rect.width * screen.backingScaleFactor).rounded())
        config.height = Int((rect.height * screen.backingScaleFactor).rounded())
        let point = CGPoint(x: CGDisplayBounds(id).minX + config.sourceRect.midX,
                            y: CGDisplayBounds(id).minY + config.sourceRect.midY)
        let direction = preview.direction
        let wheel = direction.wheel(in: rect)
        var progress = ScrollProgress()
        var firstSample = true
        while true {
            try Task.checkCancellation()
            guard screen.frame.contains(rect), CGDisplayIsActive(id) != 0 else { throw Failure.display }
            if preview.menuVisible {
                try await Task.sleep(for: .milliseconds(100))
                continue
            }
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            try Task.checkCancellation()
            if preview.menuVisible { continue }
            let (step, thumbnail, length) = await worker.process(image)
            try Task.checkCancellation()
            let auto = preview.automatic && CGPreflightPostEventAccess()
            let hint = auto ? "自动\(direction.rawValue)滚动" :
                (preview.automatic ? "无辅助功能权限，请手动滚动" : "请缓慢\(direction.rawValue)滚动")
            if firstSample { preview.update(hint); firstSample = false }
            let recovering = progress.missed > 0
            switch progress.update(step, automatic: auto) {
            case .bottom:
                let moved = progress.moved || length > (direction.horizontal ? image.width : image.height)
                preview.update(moved ? "已滚动到底，可完成或标注" : "画面未滚动，可重来或完成")
                return
            case .pauseAutomatic:
                preview.pauseAutomatic()
                try await Task.sleep(for: .milliseconds(100))
                continue
            case .retry:
                preview.update(auto ? "未找到重叠区域，正在重试…" : "手动往回滚动少许即可续接")
                try await Task.sleep(for: .milliseconds(auto ? 200 : 75))
                continue
            case .limit: throw Failure.limit
            case .idle:
                if recovering { preview.update(hint) }
                if !auto && progress.moved && progress.idle == 6 {
                    preview.update("可继续滚动或完成")
                }
            case .refresh:
                guard let thumbnail else { throw Failure.limit }
                let size = direction.horizontal ? "\(length) × \(image.height)" : "\(image.width) × \(length)"
                preview.update(hint, image: thumbnail, size: size)
            }
            if auto && !preview.menuVisible {
                guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                          wheel1: wheel.vertical, wheel2: wheel.horizontal, wheel3: 0)
                else { throw Failure.scroll }
                // Match Gesture's kTackSyntheticTag so automatic steps keep their requested direction.
                event.setIntegerValueField(.eventSourceUserData, value: 0x5441434B)
                event.location = point
                event.post(tap: .cghidEventTap)
            }
            try await Task.sleep(for: .milliseconds(auto ? 360 : 55))
        }
    }
}

struct ScrollProgress {
    enum Action { case refresh, idle, retry, bottom, pauseAutomatic, limit }
    private(set) var idle = 0
    private(set) var moved = false
    private(set) var missed = 0

    mutating func update(_ step: ScrollStitcher.Step, automatic: Bool) -> Action {
        idle = step == .duplicate ? idle + 1 : 0
        missed = step == .unmatched ? missed + 1 : 0
        switch step {
        case .first: return .refresh
        case .advanced:
            moved = true
            return .refresh
        case .duplicate: return automatic && idle >= 4 ? .bottom : .idle
        case .unmatched: return automatic && missed >= 5 ? .pauseAutomatic : .retry
        case .limit: return .limit
        }
    }
}

private actor ScrollWorker {
    private var stitcher: ScrollStitcher

    init(_ direction: ScrollDirection) {
        stitcher = ScrollStitcher(direction: direction)
    }

    func process(_ image: CGImage) -> (ScrollStitcher.Step, CGImage?, Int) {
        autoreleasepool {
            let step = stitcher.append(image)
            switch step {
            case .first, .advanced: return (step, stitcher.preview(), stitcher.height)
            default: return (step, nil, stitcher.height)
            }
        }
    }

    func result() -> CGImage? { stitcher.image() }
}
