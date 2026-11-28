import ColorSync
import CoreGraphics
import Foundation

/// Every display macOS has online, then the monitors that answer DDC.
enum Displays {
    static func online() -> [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        if CGGetOnlineDisplayList(16, &ids, &count) != .success || count == 0 {
            return [CGMainDisplayID()]
        }
        return Array(ids.prefix(Int(count)))
    }

    static func uuid(_ id: CGDirectDisplayID) -> String {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return "" }
        return (CFUUIDCreateString(nil, uuid) as String?) ?? ""
    }

    static func list() {
        print("#swift")
        for id in online() {
            let level = BuiltInBrightness.get(id) ?? -1
            print("RLB\t\(id)\t\(CGDisplayIsBuiltin(id) != 0 ? 1 : 0)\t\(level)\t\(CGDisplayPixelsWide(id))x\(CGDisplayPixelsHigh(id))\t\(uuid(id))")
        }
        guard DDC.isAvailable else { return }
        print("#m1ddc")
        for (index, monitor) in DDC.monitors().enumerated() {
            let luminance = DDC.read(.luminance, from: monitor)
            // Only ask about volume when the monitor answers at all, so a silent
            // one doesn't cost two rounds of retries.
            let volume = luminance == nil ? nil : DDC.read(.volume, from: monitor)
            let fields: [String] = [
                "RLD", "\(index + 1)",
                "\(luminance?.current ?? -1)", "\(luminance?.max ?? 100)",
                monitor.name, monitor.uuid,
                "\(volume?.current ?? -1)", "\(volume?.max ?? 100)",
            ]
            print(fields.joined(separator: "\t"))
        }
    }
}

/// Built-in screens through DisplayServices, the private framework the brightness
/// keys use. Loaded at run time; anything missing reads as "can't set".
enum BuiltInBrightness {
    private typealias Get = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (UInt32, Float) -> Int32
    private typealias CanChange = @convention(c) (UInt32) -> Bool

    private static let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)

    private static func symbol<T>(_ name: String, _ type: T.Type) -> T? {
        guard let library, let pointer = dlsym(library, name) else { return nil }
        return unsafeBitCast(pointer, to: type)
    }

    private static let getter = symbol("DisplayServicesGetBrightness", Get.self)
    private static let setter = symbol("DisplayServicesSetBrightness", Set.self)
    private static let canChange = symbol("DisplayServicesCanChangeBrightness", CanChange.self)

    /// 0…1, or nil when macOS can't set this display.
    static func get(_ id: CGDirectDisplayID) -> Float? {
        guard canChange?(id) == true, let getter else { return nil }
        var level: Float = -1
        return getter(id, &level) == 0 ? level : nil
    }

    static func set(_ id: CGDirectDisplayID, _ level: Float) -> Bool {
        guard let setter else { return false }
        return setter(id, max(0, min(1, level))) == 0
    }
}
