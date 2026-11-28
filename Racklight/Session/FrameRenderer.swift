import CoreGraphics
import Foundation
import QuartzCore
import RoyalVNCKit

/// Turns framebuffer updates into layer contents, at most one frame per display refresh.
///
/// Updates arrive on RoyalVNCKit's queue and only mark the buffer dirty. A display link
/// on the main thread starts a build when the buffer is dirty and no frame is in flight,
/// so bursts of small rectangles collapse into one `layer.contents` swap per refresh.
final class FrameRenderer: @unchecked Sendable {
    enum Path: String, CaseIterable, Identifiable {
        /// Copy the BGRA surface into a CGImage ourselves.
        case direct
        /// Use `VNCFramebuffer.cgImage` (CoreImage, deferred rendering).
        case coreImage

        var id: String { rawValue }
        var label: String { self == .direct ? "Direct" : "CoreImage" }
    }

    /// Main-thread only.
    weak var layer: CALayer?
    /// Main-thread only. Extra layers that show the same frame (the screen preview
    /// above the trackpad, the zoom lens). Held weakly.
    private let mirrors = NSHashTable<CALayer>.weakObjects()
    /// The last presented frame, so a mirror added later isn't blank.
    private(set) var lastImage: CGImage?

    /// Main thread.
    func addMirror(_ mirror: CALayer) {
        mirrors.add(mirror)
        mirror.contents = lastImage
    }

    /// Main thread.
    func removeMirror(_ mirror: CALayer) {
        mirrors.remove(mirror)
    }
    /// Main-thread only. Called after each presented frame with the build time in ms.
    var onFramePresented: ((Double) -> Void)?

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "app.racklight.render", qos: .userInteractive)
    private var _path: Path = .direct
    private var inFlight = false
    private var dirty = false
    private var generation = 0
    private weak var framebuffer: VNCFramebuffer?
    private var _updateCount = 0
    /// Main-thread only.
    private var displayLink: CADisplayLink?
    /// Main-thread only. Diagnostics for the last presented frame.
    private(set) var lastQueueWaitMs: Double = 0
    private(set) var lastCommitMs: Double = 0
    private(set) var ticks = 0
    private(set) var ticksSkippedInFlight = 0

    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let bitmapInfo = CGBitmapInfo(rawValue:
        CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue)

    var path: Path {
        get { lock.withLock { _path } }
        set { lock.withLock { _path = newValue } }
    }

    /// Number of framebuffer update callbacks since the last call. Thread-safe.
    func takeUpdateCount() -> Int {
        lock.withLock {
            defer { _updateCount = 0 }
            return _updateCount
        }
    }

    /// Main thread. Starts pulling frames on every display refresh.
    func start() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: DisplayLinkProxy(self), selector: #selector(DisplayLinkProxy.tick))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    /// Main thread.
    func reset() {
        displayLink?.invalidate()
        displayLink = nil
        lock.withLock {
            generation += 1
            framebuffer = nil
            dirty = false
            inFlight = false
            _updateCount = 0
        }
        layer?.contents = nil
        lastImage = nil
        for mirror in mirrors.allObjects { mirror.contents = nil }
    }

    /// Called on RoyalVNCKit's queue.
    func framebufferUpdated(_ framebuffer: VNCFramebuffer) {
        lock.withLock {
            self.framebuffer = framebuffer
            _updateCount += 1
            dirty = true
        }
    }

    /// Main thread, once per display refresh.
    fileprivate func displayTick() {
        ticks += 1
        let shouldBuild: Bool = lock.withLock {
            if dirty, inFlight { ticksSkippedInFlight += 1 }
            guard dirty, !inFlight, framebuffer != nil else { return false }
            inFlight = true
            dirty = false
            return true
        }
        if shouldBuild {
            queue.async { self.buildFrame() }
        }
    }

    private func buildFrame() {
        let (framebuffer, path, generation): (VNCFramebuffer?, Path, Int) = lock.withLock {
            (self.framebuffer, _path, self.generation)
        }

        guard let framebuffer else {
            lock.withLock { inFlight = false }
            return
        }

        let start = CACurrentMediaTime()
        let image: CGImage?
        switch path {
        case .direct:
            image = Self.directImage(from: framebuffer)
        case .coreImage:
            image = framebuffer.cgImage
        }
        let buildMs = (CACurrentMediaTime() - start) * 1000

        let builtAt = CACurrentMediaTime()
        DispatchQueue.main.async {
            let isCurrent = self.lock.withLock { self.generation == generation }
            if isCurrent, let image {
                let presentStart = CACurrentMediaTime()
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                self.layer?.contents = image
                self.lastImage = image
                for mirror in self.mirrors.allObjects { mirror.contents = image }
                CATransaction.commit()
                CATransaction.flush()
                let end = CACurrentMediaTime()
                self.lastQueueWaitMs = (presentStart - builtAt) * 1000
                self.lastCommitMs = (end - presentStart) * 1000
                self.onFramePresented?(buildMs)
            }
            self.lock.withLock {
                if self.generation == generation { self.inFlight = false }
            }
        }
    }

    /// Copies the framebuffer's BGRA8 surface into an immutable CGImage.
    /// Reads without RoyalVNCKit's surface lock (it is internal), so a frame can tear
    /// if the server writes mid-copy; the next update repaints it.
    private static func directImage(from framebuffer: VNCFramebuffer) -> CGImage? {
        let width = Int(framebuffer.size.width)
        let height = Int(framebuffer.size.height)
        let bytesPerRow = width * 4
        guard width > 0, height > 0,
              framebuffer.surfaceByteCount >= bytesPerRow * height,
              let data = CFDataCreate(nil,
                                      framebuffer.surfaceAddress.assumingMemoryBound(to: UInt8.self),
                                      bytesPerRow * height),
              let provider = CGDataProvider(data: data) else {
            return nil
        }

        return CGImage(width: width,
                       height: height,
                       bitsPerComponent: 8,
                       bitsPerPixel: 32,
                       bytesPerRow: bytesPerRow,
                       space: colorSpace,
                       bitmapInfo: bitmapInfo,
                       provider: provider,
                       decode: nil,
                       shouldInterpolate: true,
                       intent: .defaultIntent)
    }
}

/// Breaks the CADisplayLink → target retain cycle.
private final class DisplayLinkProxy: NSObject {
    weak var renderer: FrameRenderer?
    init(_ renderer: FrameRenderer) { self.renderer = renderer }
    @objc func tick() { renderer?.displayTick() }
}
