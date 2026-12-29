import Foundation

/// The real FM-1 device source: CoreMIDI endpoint discovery plus the SysEx
/// handshake. Ports are probed only when they look like an FM-1 (or the visitor
/// explicitly nominated them), so other gear on the same Mac is left alone.
final class CoreMIDIDeviceSource: FM1DeviceSource, @unchecked Sendable {
    private let client = CoreMIDIClient.shared
    private let lock = NSLock()
    private var preferredIDs: Set<String> = []
    private var preferredNames: Set<String> = []
    private let timeouts: FM1Timeouts

    init(timeouts: FM1Timeouts = .standard) {
        self.timeouts = timeouts
    }

    var isAvailable: Bool { client.isAvailable }
    var midiDiagnostic: String { client.diagnostic }

    var preferredPortIDs: Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return preferredIDs
    }

    func rememberPort(_ port: FM1Port) {
        lock.lock()
        preferredIDs.insert(port.id)
        preferredNames.insert(port.name)
        lock.unlock()
    }

    private func shouldProbe(_ port: FM1Port, probeAll: Bool) -> Bool {
        if probeAll || port.isLikelyFM1 { return true }
        lock.lock()
        defer { lock.unlock() }
        return preferredIDs.contains(port.id) || preferredNames.contains(port.name)
    }

    func availablePorts() -> [FM1Port] {
        client.availablePorts()
    }

    func probe(_ port: FM1Port) async -> FM1Identity? {
        guard let link = client.makeLink(for: port) else { return nil }
        defer { link.close() }
        return await handshake(link)
    }

    func connect(_ port: FM1Port) async throws -> FM1Connection {
        guard let link = client.makeLink(for: port) else {
            throw FM1InstallError.linkUnavailable(port.name)
        }
        guard let identity = await handshake(link) else {
            link.close()
            throw FM1InstallError.linkUnavailable(port.name)
        }
        return FM1Connection(port: port, identity: identity, link: link)
    }

    func scan(probeAll: Bool) async -> [FM1DiscoveredDevice] {
        var found: [FM1DiscoveredDevice] = []
        var seen = Set<String>()

        for port in availablePorts() where shouldProbe(port, probeAll: probeAll) {
            if Task.isCancelled { return found }
            guard let link = client.makeLink(for: port) else { continue }
            if let identity = await handshake(link) {
                link.close()
                let key = "\(port.id)|\(identity.text)"
                if !seen.contains(key) {
                    seen.insert(key)
                    found.append(FM1DiscoveredDevice(port: port, identity: identity))
                }
            } else {
                link.close()
            }
        }
        return found
    }

    func find(matching: @escaping (FM1Identity) -> Bool, probeAll: Bool) async -> FM1Connection? {
        for port in availablePorts() where shouldProbe(port, probeAll: probeAll) {
            if Task.isCancelled { return nil }
            guard let link = client.makeLink(for: port) else { continue }
            guard let identity = await handshake(link) else {
                link.close()
                continue
            }
            if matching(identity) {
                return FM1Connection(port: port, identity: identity, link: link)
            }
            link.close()
        }
        return nil
    }

    // MARK: Handshake

    private func handshake(_ link: any FM1Link) async -> FM1Identity? {
        link.drain()
        for _ in 0..<max(1, timeouts.handshakeAttempts) {
            guard link.send(FM1Protocol.handshakeQuery) else { return nil }
            guard let identity = await identityReply(link, timeout: timeouts.handshake) else { continue }
            if shouldAskForFullIdentity(identity) {
                guard link.send(FM1Protocol.handshakeFull) else { return identity }
                if let full = await identityReply(link, timeout: max(0.3, timeouts.handshake * 0.75)),
                   full.model == identity.model,
                   full.text.hasPrefix(identity.text) {
                    return full
                }
            }
            return identity
        }
        return nil
    }

    private func identityReply(_ link: any FM1Link, timeout: TimeInterval) async -> FM1Identity? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else { break }
            guard let packet = await link.read(timeout: remaining) else { return nil }
            if let identity = FM1Protocol.parseIdentity(packet) {
                return identity
            }
        }
        return nil
    }

    private func shouldAskForFullIdentity(_ identity: FM1Identity) -> Bool {
        if identity.isUpdateLoader { return false }
        guard identity.text.range(of: #"^[^_]+_\d{3}$"#, options: .regularExpression) != nil else {
            return false
        }
        // M-VAVE's own firmware reports FM-1_0dd and does not answer the fuller query.
        return identity.text.range(of: #"_0\d\d$"#, options: .regularExpression) == nil
    }
}
