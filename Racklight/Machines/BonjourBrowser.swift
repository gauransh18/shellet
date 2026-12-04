import dnssd
import Foundation
import Network
import Observation

/// Finds screen-sharing computers on the local network.
///
/// Macs with Screen Sharing (and VNC servers set up with Avahi) advertise
/// `_rfb._tcp`. Macs also advertise `_device-info._tcp` under the same name with a
/// `model=` TXT record, which tells a Mac mini from a MacBook. Each `_rfb._tcp`
/// service is resolved with `DNSServiceResolve` to its `.local` host name and port,
/// which stay valid when DHCP hands the machine a new IP address.
@MainActor
@Observable
final class BonjourBrowser {
    struct Service: Identifiable, Hashable {
        var name: String
        var model: String?
        var host: String?
        var port: UInt16?

        var id: String { name }
        var isResolved: Bool { host != nil && port != nil }
        var kind: Machine.Kind { Machine.kind(forModel: model) }
    }

    private(set) var services: [Service] = []
    private(set) var isBrowsing = false
    private(set) var failure: String?

    @ObservationIgnored private var screenBrowser: NWBrowser?
    @ObservationIgnored private var infoBrowser: NWBrowser?
    @ObservationIgnored private var models: [String: String] = [:]
    @ObservationIgnored private var resolvers: [String: ServiceResolver] = [:]
    @ObservationIgnored private var modelQueries: [String: ModelQuery] = [:]

    func start() {
        guard screenBrowser == nil else { return }
        #if DEBUG
        // Demo mode: no real computers on screen, so nothing is looked for.
        if DemoMode.isOn { return }
        #endif
        isBrowsing = true
        failure = nil

        let screen = NWBrowser(for: .bonjour(type: "_rfb._tcp", domain: nil), using: .tcp)
        screen.browseResultsChangedHandler = { [weak self] results, _ in
            let found = results.compactMap { result -> ServiceKey? in
                guard case let .service(name, type, domain, _) = result.endpoint else { return nil }
                return ServiceKey(name: name, type: type, domain: domain)
            }
            Task { @MainActor in self?.updateScreens(found) }
        }
        screen.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in self?.browserStateChanged(state) }
        }

        let info = NWBrowser(for: .bonjourWithTXTRecord(type: "_device-info._tcp", domain: nil), using: .tcp)
        info.browseResultsChangedHandler = { [weak self] results, _ in
            var found: [String: String] = [:]
            for result in results {
                guard case let .service(name, _, _, _) = result.endpoint,
                      case let .bonjour(txt) = result.metadata,
                      let model = txt["model"] else { continue }
                found[name] = model
            }
            Task { @MainActor in self?.updateModels(found) }
        }

        screen.start(queue: .main)
        info.start(queue: .main)
        screenBrowser = screen
        infoBrowser = info
    }

    func stop() {
        screenBrowser?.cancel()
        infoBrowser?.cancel()
        screenBrowser = nil
        infoBrowser = nil
        resolvers.values.forEach { $0.cancel() }
        resolvers.removeAll()
        modelQueries.values.forEach { $0.cancel() }
        modelQueries.removeAll()
        isBrowsing = false
    }

    // MARK: Results

    private func browserStateChanged(_ state: NWBrowser.State) {
        switch state {
        case .failed(let error):
            failure = "Can't look for nearby computers: \(error.localizedDescription)"
            isBrowsing = false
        case .waiting(let error):
            // Usually local network access was denied in Settings.
            failure = "Can't look for nearby computers (\(error.localizedDescription)). Check Settings › Privacy & Security › Local Network."
        case .ready:
            failure = nil
        default:
            break
        }
    }

    private func updateScreens(_ found: [ServiceKey]) {
        let names = Set(found.map(\.name))
        services.removeAll { !names.contains($0.name) }
        for (name, resolver) in resolvers where !names.contains(name) {
            resolver.cancel()
            resolvers[name] = nil
        }
        for key in found where !services.contains(where: { $0.name == key.name }) {
            services.append(Service(name: key.name, model: models[key.name]))
            resolve(key)
            queryModel(key)
        }
        services.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func updateModels(_ found: [String: String]) {
        models = found
        for index in services.indices {
            services[index].model = found[services[index].name] ?? services[index].model
        }
    }

    /// Reads `model=` from the Mac's `_device-info._tcp` TXT record directly. Macs
    /// publish that service on port 0, and NWBrowser doesn't report port-0 services.
    private func queryModel(_ key: ServiceKey) {
        guard modelQueries[key.name] == nil, models[key.name] == nil else { return }
        let query = ModelQuery(serviceName: key.name, domain: key.domain) { [weak self] model in
            guard let self else { return }
            self.modelQueries[key.name] = nil
            guard let model else { return }
            self.models[key.name] = model
            if let index = self.services.firstIndex(where: { $0.name == key.name }) {
                self.services[index].model = model
            }
        }
        modelQueries[key.name] = query
        query.start()
    }

    private func resolve(_ key: ServiceKey) {
        guard resolvers[key.name] == nil else { return }
        let resolver = ServiceResolver(key: key) { [weak self] host, port in
            guard let self else { return }
            self.resolvers[key.name] = nil
            guard let index = self.services.firstIndex(where: { $0.name == key.name }) else { return }
            self.services[index].host = host
            self.services[index].port = port
        }
        resolvers[key.name] = resolver
        resolver.start()
    }
}

struct ServiceKey: Hashable {
    let name: String
    let type: String
    let domain: String
}

/// One `DNSServiceResolve` call, delivered on the main queue, with a timeout.
@MainActor
private final class ServiceResolver {
    private let key: ServiceKey
    private let completion: (String?, UInt16?) -> Void
    private var ref: DNSServiceRef?
    private var finished = false

    init(key: ServiceKey, completion: @escaping (String?, UInt16?) -> Void) {
        self.key = key
        self.completion = completion
    }

    func start() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let error = DNSServiceResolve(&ref, 0, 0, key.name, key.type, key.domain, { _, _, _, errorCode, _, hostTarget, port, _, _, context in
            guard let context else { return }
            let resolver = Unmanaged<ServiceResolver>.fromOpaque(context).takeUnretainedValue()
            var host: String?
            if errorCode == kDNSServiceErr_NoError, let hostTarget {
                host = String(cString: hostTarget)
                if host?.hasSuffix(".") == true { host?.removeLast() }
            }
            let resolvedPort = errorCode == kDNSServiceErr_NoError ? UInt16(bigEndian: port) : nil
            MainActor.assumeIsolated {
                resolver.finish(host: host, port: resolvedPort)
            }
        }, context)

        guard error == kDNSServiceErr_NoError, let ref else {
            finish(host: nil, port: nil)
            return
        }
        DNSServiceSetDispatchQueue(ref, .main)

        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            MainActor.assumeIsolated { self?.finish(host: nil, port: nil) }
        }
    }

    func cancel() {
        finished = true
        release()
    }

    private func finish(host: String?, port: UInt16?) {
        guard !finished else { return }
        finished = true
        release()
        completion(host, port)
    }

    private func release() {
        if let ref {
            DNSServiceRefDeallocate(ref)
            self.ref = nil
        }
    }
}

/// One `DNSServiceQueryRecord` for a `_device-info._tcp` TXT record, with a timeout.
@MainActor
private final class ModelQuery {
    private let serviceName: String
    private let domain: String
    private let completion: (String?) -> Void
    private var ref: DNSServiceRef?
    private var finished = false

    init(serviceName: String, domain: String, completion: @escaping (String?) -> Void) {
        self.serviceName = serviceName
        self.domain = domain
        self.completion = completion
    }

    func start() {
        var buffer = [CChar](repeating: 0, count: Int(kDNSServiceMaxDomainName))
        guard DNSServiceConstructFullName(&buffer, serviceName, "_device-info._tcp.", domain) == 0 else {
            finish(nil)
            return
        }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let error = DNSServiceQueryRecord(&ref, 0, 0, buffer,
                                          UInt16(kDNSServiceType_TXT), UInt16(kDNSServiceClass_IN),
                                          { _, _, _, errorCode, _, _, _, length, data, _, context in
            guard let context else { return }
            let query = Unmanaged<ModelQuery>.fromOpaque(context).takeUnretainedValue()
            var model: String?
            if errorCode == kDNSServiceErr_NoError, let data, length > 0 {
                model = ModelQuery.model(in: Data(bytes: data, count: Int(length)))
            }
            MainActor.assumeIsolated { query.finish(model) }
        }, context)

        guard error == kDNSServiceErr_NoError, let ref else {
            finish(nil)
            return
        }
        DNSServiceSetDispatchQueue(ref, .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            MainActor.assumeIsolated { self?.finish(nil) }
        }
    }

    func cancel() {
        finished = true
        release()
    }

    private func finish(_ model: String?) {
        guard !finished else { return }
        finished = true
        release()
        completion(model)
    }

    private func release() {
        if let ref {
            DNSServiceRefDeallocate(ref)
            self.ref = nil
        }
    }

    /// TXT rdata is a list of length-prefixed `key=value` strings.
    nonisolated static func model(in rdata: Data) -> String? {
        var index = rdata.startIndex
        while index < rdata.endIndex {
            let length = Int(rdata[index])
            let start = rdata.index(after: index)
            let end = rdata.index(start, offsetBy: length, limitedBy: rdata.endIndex) ?? rdata.endIndex
            if let entry = String(data: rdata[start..<end], encoding: .utf8), entry.hasPrefix("model=") {
                return String(entry.dropFirst("model=".count))
            }
            index = end
        }
        return nil
    }
}
