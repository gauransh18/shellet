import Foundation
import Observation
import QuartzCore

/// Spike measurements shown in the stats overlay and logged once per second.
@MainActor
@Observable
final class SessionStats {
    var authType = "none"
    var connectMs: Double?
    /// Time from connect() until the server asked for credentials (network + handshake).
    var authAskedMs: Double?
    var firstFrameMs: Double?
    var serverCursor = false

    private(set) var updatesPerSecond = 0
    private(set) var framesPerSecond = 0
    private(set) var buildMsAvg: Double = 0
    private(set) var buildMsMax: Double = 0
    private(set) var worstMainFrameMs: Double = 0
    private(set) var inputLatencyMs: Double?
    private(set) var inputLatencyAvgMs: Double?
    private(set) var memoryMB: Double = 0

    @ObservationIgnored weak var renderer: FrameRenderer?
    @ObservationIgnored private var frames = 0
    @ObservationIgnored private var buildTotal: Double = 0
    @ObservationIgnored private var buildMax: Double = 0
    @ObservationIgnored private var latencies: [Double] = []
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var displayLink: CADisplayLink?
    @ObservationIgnored private var lastTick: CFTimeInterval = 0
    @ObservationIgnored private var worstFrame: CFTimeInterval = 0
    @ObservationIgnored private lazy var linkTarget = DisplayLinkTarget { [weak self] link in
        self?.displayLinkFired(link)
    }

    func reset() {
        authType = "none"
        connectMs = nil
        authAskedMs = nil
        firstFrameMs = nil
        serverCursor = false
        updatesPerSecond = 0
        framesPerSecond = 0
        buildMsAvg = 0
        buildMsMax = 0
        worstMainFrameMs = 0
        inputLatencyMs = nil
        inputLatencyAvgMs = nil
        frames = 0
        buildTotal = 0
        buildMax = 0
        latencies = []
    }

    func start() {
        stop()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        let link = CADisplayLink(target: linkTarget, selector: #selector(DisplayLinkTarget.fire(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
        lastTick = 0
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        displayLink?.invalidate()
        displayLink = nil
    }

    func recordFrame(renderMs: Double) {
        frames += 1
        buildTotal += renderMs
        buildMax = max(buildMax, renderMs)
    }

    func recordInputLatency(_ ms: Double) {
        inputLatencyMs = ms
        latencies.append(ms)
        if latencies.count > 50 { latencies.removeFirst(latencies.count - 50) }
        inputLatencyAvgMs = latencies.reduce(0, +) / Double(latencies.count)
    }

    private func displayLinkFired(_ link: CADisplayLink) {
        if lastTick > 0 {
            worstFrame = max(worstFrame, link.timestamp - lastTick)
        }
        lastTick = link.timestamp
    }

    private func tick() {
        updatesPerSecond = renderer?.takeUpdateCount() ?? 0
        framesPerSecond = frames
        buildMsAvg = frames > 0 ? buildTotal / Double(frames) : 0
        buildMsMax = buildMax
        worstMainFrameMs = worstFrame * 1000
        memoryMB = Self.footprintMB()

        print(String(format: "[racklight] fps=%d updates=%d build=%.1f/%.1fms worstMain=%.1fms latency=%@ mem=%.0fMB ticks=%d skippedInFlight=%d queueWait=%.1fms commit=%.1fms",
                     framesPerSecond, updatesPerSecond, buildMsAvg, buildMsMax, worstMainFrameMs,
                     inputLatencyMs.map { String(format: "%.0fms", $0) } ?? "-", memoryMB,
                     renderer?.ticks ?? 0, renderer?.ticksSkippedInFlight ?? 0,
                     renderer?.lastQueueWaitMs ?? 0, renderer?.lastCommitMs ?? 0))

        frames = 0
        buildTotal = 0
        buildMax = 0
        worstFrame = 0
    }

    private static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / 1_048_576
    }
}

private final class DisplayLinkTarget: NSObject {
    let handler: (CADisplayLink) -> Void
    init(_ handler: @escaping (CADisplayLink) -> Void) { self.handler = handler }
    @objc func fire(_ link: CADisplayLink) { handler(link) }
}
