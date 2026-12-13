import AppKit

@MainActor
final class PinManager: NSObject {
    var onAction: ((String, CGImage, AnnotationDocument?) -> Void)?

    private var pins: [PinPanel] = []
    private let store = PinStore()
    private var restore: Bool?
    private var generation = 0
    private var unlockRevision = 0
    private var hidden = false
    private var recoveryTimer: Timer?
    private var scale: CGFloat = 1
    private var opacity: CGFloat = 1
    private var border = true
    private var shadow = true
    private var rounded = false
    private(set) var doubleClose = true
    private(set) var reverse = false

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(displaysChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func configure(scale: Int, opacity: Int, border: Bool, shadow: Bool, rounded: Bool,
                   doubleClose: Bool, restore: Bool, reverse: Bool) {
        self.scale = CGFloat(scale) / 100
        self.opacity = CGFloat(opacity) / 100
        self.border = border
        self.shadow = shadow
        self.rounded = rounded
        self.doubleClose = doubleClose
        self.reverse = reverse
        for pin in pins { style(pin) }

        guard self.restore != restore else { return }
        let wasRestoring = self.restore == true
        self.restore = restore
        generation += 1
        if restore {
            let token = generation
            let revision = unlockRevision
            store.load { [weak self] saved in
                guard let self, self.generation == token else { return }
                for (state, image) in saved where !self.pins.contains(where: { $0.state.id == state.id }) {
                    var restored = state
                    if revision != self.unlockRevision { restored.unlock() }
                    self.install(restored, image: image)
                }
            }
            for pin in pins { store.save(pin.state, image: pin.image) }
        } else if wasRestoring {
            store.remove()
        }
    }

    private var target: NSScreen? {
        NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    }

    func add(_ image: CGImage, at rect: CGRect, document: AnnotationDocument? = nil) {
        guard let screen = target else { return }
        let centered = rect.isEmpty || rect.isInfinite
        let area = centered ? screen.visibleFrame : rect
        let density = screen.backingScaleFactor
        let fit = centered ? min(1 / density, area.width / CGFloat(image.width),
                                 area.height / CGFloat(image.height)) : rect.width / CGFloat(image.width)
        let size = CGSize(width: CGFloat(image.width) * fit, height: CGFloat(image.height) * fit)
        let state = PinState(size: size, center: CGPoint(x: area.midX, y: area.midY),
                             scale: scale, opacity: opacity)
        guard state.valid else { return }
        if hidden { toggle() }
        install(state, image: image, document: document)
    }

    private func install(_ state: PinState, image: CGImage, document: AnnotationDocument? = nil) {
        let pin = PinPanel(state: state, image: image, manager: self)
        pin.annotations = document
        pins.append(pin)
        style(pin)
        changed(pin)
        if !hidden { pin.orderFrontRegardless() }
    }

    func style(_ pin: PinPanel) {
        pin.hasShadow = pin.state.shadow ?? shadow
        pin.style(border: pin.state.border ?? border, rounded: pin.state.rounded ?? rounded)
    }

    @objc private func displaysChanged() {
        for pin in pins { changed(pin) }
    }

    func changed(_ pin: PinPanel) {
        guard pins.contains(where: { $0 === pin }) else { return }
        if let screen = target {
            pin.state.recover(on: NSScreen.screens.map(\.visibleFrame), fallback: screen.visibleFrame)
        }
        pin.applyState()
        updateRecovery()
        if restore == true { pin.scheduleSave() }
    }

    func save(_ pin: PinPanel) {
        if restore == true && pins.contains(where: { $0 === pin }) {
            store.save(pin.state, image: pin.image)
        }
    }

    // An ignored window receives no events. Poll only while needed, without
    // requiring Accessibility or Input Monitoring permission for a global tap.
    private func updateRecovery() {
        guard !hidden, pins.contains(where: { $0.state.passthrough }) else {
            recoveryTimer?.invalidate()
            recoveryTimer = nil
            return
        }
        refreshMouseAccess()
        guard recoveryTimer == nil else { return }
        let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                self.refreshMouseAccess()
            }
        }
        recoveryTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func refreshMouseAccess() {
        let recovering = NSEvent.modifierFlags.contains(.option)
        for pin in pins where pin.state.passthrough {
            pin.ignoresMouseEvents = !recovering
        }
    }

    func unlockAll() {
        unlockRevision += 1
        for pin in pins {
            pin.state.unlock()
            changed(pin)
        }
    }

    func hide(_ pin: PinPanel) {
        pin.orderOut(nil)
        hidden = !pins.contains(where: { $0.isVisible })
        updateRecovery()
    }

    func snap(_ pin: PinPanel) {
        guard pin.state.snap == true, let area = pin.screen?.visibleFrame else { return }
        let frame = pin.state.frame
        func offset(_ edges: [CGFloat]) -> CGFloat {
            let delta = edges.min { abs($0) < abs($1) } ?? 0
            return abs(delta) <= 10 ? delta : 0
        }
        var dx = [area.minX - frame.minX, area.maxX - frame.maxX]
        var dy = [area.minY - frame.minY, area.maxY - frame.maxY]
        for other in pins where other !== pin && other.isVisible {
            let r = other.frame
            if r.maxY >= frame.minY && r.minY <= frame.maxY {
                dx += [r.maxX - frame.minX, r.minX - frame.maxX]
            }
            if r.maxX >= frame.minX && r.minX <= frame.maxX {
                dy += [r.maxY - frame.minY, r.minY - frame.maxY]
            }
        }
        pin.state.origin.x += offset(dx)
        pin.state.origin.y += offset(dy)
    }

    func toggle() {
        hidden.toggle()
        for pin in pins {
            if hidden { pin.orderOut(nil) } else { pin.orderFrontRegardless() }
        }
        updateRecovery()
    }

    func dismiss(_ pin: PinPanel) {
        pins.removeAll { $0 === pin }
        pin.cancelSave()
        pin.close()
        if restore == true { store.remove(pin.state.id) }
        updateRecovery()
    }

    func dismissAll() {
        generation += 1
        for pin in pins {
            pin.cancelSave()
            pin.close()
        }
        pins.removeAll()
        updateRecovery()
        if restore == true { store.remove() }
    }

    func shutdown() {
        NotificationCenter.default.removeObserver(self)
        for pin in pins where restore == true { save(pin) }
        restore = nil
        dismissAll()
        store.flush()
        onAction = nil
    }
}
