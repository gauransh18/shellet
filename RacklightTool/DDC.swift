import CoreGraphics
import Foundation
import IOKit

/// External monitors over DDC/CI on Apple silicon, through IOAVService (private
/// IOKit calls, loaded at run time so the tool still starts on Intel Macs, where
/// they don't exist and DDC reports unavailable).
///
/// Each monitor's DCPAVServiceProxy follows its framebuffer in the I/O Registry;
/// the framebuffer's DisplayAttributes carry the same vendor, model and serial
/// numbers CoreGraphics reports, which ties the service to a display UUID.
enum DDC {
    enum Control {
        case luminance, volume

        init?(_ name: String) {
            switch name {
            case "luminance", "l": self = .luminance
            case "volume", "v": self = .volume
            default: return nil
            }
        }

        /// MCCS VCP codes.
        var code: UInt8 {
            switch self {
            case .luminance: 0x10
            case .volume: 0x62
            }
        }
    }

    struct Monitor {
        var uuid: String
        var name: String
        var service: CFTypeRef
    }

    // MARK: IOAVService

    private typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias Transfer = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    private static func symbol<T>(_ name: String, _ type: T.Type) -> T? {
        // RTLD_DEFAULT: IOKit is already loaded.
        guard let pointer = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
        return unsafeBitCast(pointer, to: type)
    }

    private static let create = symbol("IOAVServiceCreateWithService", Create.self)
    private static let readI2C = symbol("IOAVServiceReadI2C", Transfer.self)
    private static let writeI2C = symbol("IOAVServiceWriteI2C", Transfer.self)

    static var isAvailable: Bool { create != nil && readI2C != nil && writeI2C != nil }

    /// DDC/CI talks to the monitor at I²C address 0x37; 0x51 is the host's address.
    private static let chip: UInt32 = 0x37
    private static let host: UInt32 = 0x51

    // MARK: Finding monitors

    /// Monitors with a DDC service, matched to online displays.
    static func monitors() -> [Monitor] {
        guard let create else { return [] }
        let externals = Displays.online().filter { CGDisplayIsBuiltin($0) == 0 }
        var found: [Monitor] = []
        var claimed: Set<CGDirectDisplayID> = []
        for (attributes, service) in services(create) {
            let product = attributes?["ProductAttributes"] as? [String: Any]
            let vendor = (product?["LegacyManufacturerID"] as? NSNumber)?.uint32Value
            let model = (product?["ProductID"] as? NSNumber)?.uint32Value
            let serial = (product?["SerialNumber"] as? NSNumber)?.uint32Value
            // Vendor and model must match; the serial picks between twins.
            let candidates = externals.filter {
                !claimed.contains($0) && CGDisplayVendorNumber($0) == vendor && CGDisplayModelNumber($0) == model
            }
            guard let display = candidates.first(where: { CGDisplaySerialNumber($0) == serial }) ?? candidates.first else {
                continue
            }
            claimed.insert(display)
            let name = product?["ProductName"] as? String ?? "Display \(CGDisplayPixelsWide(display))×\(CGDisplayPixelsHigh(display))"
            found.append(Monitor(uuid: Displays.uuid(display), name: name, service: service))
        }
        return found
    }

    /// External DCPAVServiceProxy services, each with the DisplayAttributes of the
    /// framebuffer before it in the registry.
    private static func services(_ create: Create) -> [(attributes: [String: Any]?, service: CFTypeRef)] {
        var iterator = io_iterator_t()
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        guard IORegistryEntryCreateIterator(root, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }

        var results: [(attributes: [String: Any]?, service: CFTypeRef)] = []
        var attributes: [String: Any]?
        while true {
            let entry = IOIteratorNext(iterator)
            guard entry != 0 else { break }
            defer { IOObjectRelease(entry) }
            let className = IOObjectCopyClass(entry)?.takeRetainedValue() as String? ?? ""
            switch className {
            case "IOMobileFramebufferShim", "AppleCLCD2":
                attributes = property(entry, "DisplayAttributes") as? [String: Any]
            case "DCPAVServiceProxy":
                guard property(entry, "Location") as? String == "External",
                      let service = create(kCFAllocatorDefault, entry)?.takeRetainedValue() else { continue }
                results.append((attributes, service))
            default:
                break
            }
        }
        return results
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    // MARK: Reading and writing

    /// The control's current and maximum value, or nil when the monitor doesn't
    /// answer or doesn't support it.
    static func read(_ control: Control, from monitor: Monitor) -> (current: Int, max: Int)? {
        guard let readI2C, let writeI2C else { return nil }
        var request: [UInt8] = [0x82, 0x01, control.code, 0]
        request[3] = checksum(request[0..<3])
        for _ in 0..<4 {
            guard writeI2C(monitor.service, chip, host, &request, UInt32(request.count)) == kIOReturnSuccess else {
                usleep(20_000)
                continue
            }
            // The monitor needs a moment to prepare its reply.
            usleep(50_000)
            var reply = [UInt8](repeating: 0, count: 12)
            guard readI2C(monitor.service, chip, host, &reply, UInt32(reply.count)) == kIOReturnSuccess else { continue }
            // 6E 88 02 result vcp type maxHi maxLo curHi curLo checksum
            guard reply[2] == 0x02, reply[4] == control.code else { continue }
            guard reply[3] == 0 else { return nil } // unsupported VCP code
            return (Int(reply[8]) << 8 | Int(reply[9]), Int(reply[6]) << 8 | Int(reply[7]))
        }
        return nil
    }

    static func write(_ control: Control, value: Int, to monitor: Monitor) -> Bool {
        guard let writeI2C else { return false }
        let clamped = UInt16(min(max(value, 0), 0xFFFF))
        var packet: [UInt8] = [0x84, 0x03, control.code, UInt8(clamped >> 8), UInt8(clamped & 0xFF), 0]
        packet[5] = checksum(packet[0..<5])
        for _ in 0..<4 {
            if writeI2C(monitor.service, chip, host, &packet, UInt32(packet.count)) == kIOReturnSuccess { return true }
            usleep(20_000)
        }
        return false
    }

    /// DDC/CI checksum: XOR of the destination (0x6E), the source (0x51) and the bytes.
    private static func checksum(_ bytes: ArraySlice<UInt8>) -> UInt8 {
        bytes.reduce(0x6E ^ 0x51) { $0 ^ $1 }
    }
}
