import Foundation
import Network
import QuartzCore

/// Checks whether a TCP port answers, and how fast. Opens a connection and closes it
/// again without speaking VNC, so the server sees a short connect/disconnect.
enum ReachabilityProbe {
    /// Returns the connect time in milliseconds, or nil if the port did not answer.
    static func tcp(host: String, port: UInt16, timeout: TimeInterval = 2.5) async -> Double? {
        guard let nwPort = NWEndpoint.Port(rawValue: port), !host.isEmpty else { return nil }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        let box = OnceBox()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let once = Once(continuation: continuation, connection: connection)
                box.set(once)
                let start = CACurrentMediaTime()
                connection.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        once.finish((CACurrentMediaTime() - start) * 1000)
                    case .waiting, .failed, .cancelled:
                        once.finish(nil)
                    default:
                        break
                    }
                }
                connection.start(queue: .global(qos: .utility))
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) {
                    once.finish(nil)
                }
            }
        } onCancel: {
            box.cancel()
        }
    }

    /// Lets cancellation reach the probe, even if it comes before the probe starts.
    private final class OnceBox: @unchecked Sendable {
        private let lock = NSLock()
        private var once: Once?
        private var cancelled = false

        func set(_ once: Once) {
            let cancelNow: Bool = lock.withLock {
                self.once = once
                return cancelled
            }
            if cancelNow { once.finish(nil) }
        }

        func cancel() {
            let once: Once? = lock.withLock {
                cancelled = true
                return self.once
            }
            once?.finish(nil)
        }
    }

    /// Resumes the continuation exactly once and tears the connection down.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Double?, Never>?
        private let connection: NWConnection

        init(continuation: CheckedContinuation<Double?, Never>, connection: NWConnection) {
            self.continuation = continuation
            self.connection = connection
        }

        func finish(_ value: Double?) {
            let pending: CheckedContinuation<Double?, Never>? = lock.withLock {
                defer { continuation = nil }
                return continuation
            }
            guard let pending else { return }
            connection.stateUpdateHandler = nil
            connection.cancel()
            pending.resume(returning: value)
        }
    }
}
