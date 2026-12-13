import Foundation

/// One short pair of samples on enable, then only while the page is visible.
/// Keep the completed snapshot, never the counters used to measure a delta.
@MainActor
final class MonitorSession {
    private weak var view: SystemMonitorView?
    private var worker: Task<Void, Never>?
    private var snapshot: (time: ContinuousClock.Instant, sample: SystemSample)?
    private var generation = 0
    var isSampling: Bool { worker != nil }
    var cached: SystemSample? {
        guard let snapshot, snapshot.time.duration(to: .now) < .seconds(60) else { return nil }
        return snapshot.sample
    }

    func start(view: SystemMonitorView?, readSensors: (@Sendable () -> MonitorSensors)?) {
        self.view = view
        view?.resetCharts()
        if let cached {
            view?.render(cached, cached: true)
        } else {
            snapshot = nil
            view?.clearReadings()
        }
        // Opening during startup adopts the warm-up instead of scanning twice.
        guard worker == nil else { return }
        let token = generation
        worker = Task.detached(priority: .utility) { [weak self] in
            let sampler = SystemSampler()
            var baseline = true
            while !Task.isCancelled {
                let sample = sampler.collect(readSensors: readSensors)
                guard await self?.publish(sample, baseline: baseline, token: token) == true else { return }
                do {
                    try await Task.sleep(for: baseline ? .milliseconds(160) : .seconds(1))
                } catch { return }
                baseline = false
            }
        }
    }

    private func publish(_ sample: SystemSample, baseline: Bool, token: Int) -> Bool {
        guard generation == token else { return false }
        if baseline {
            if cached == nil { view?.render(sample) }
            return true
        }
        snapshot = (.now, sample)
        view?.render(sample)
        if view == nil {
            worker = nil
            return false
        }
        return true
    }

    func stop(clearCache: Bool = false) {
        generation += 1
        worker?.cancel()
        worker = nil
        view = nil
        if clearCache { snapshot = nil }
    }

    deinit { worker?.cancel() }
}
