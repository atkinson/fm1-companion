import Foundation

/// A bidirectional CoreMIDI endpoint pair that can carry SysEx.
protocol FM1Link: AnyObject {
    var name: String { get }
    var isLost: Bool { get }
    @discardableResult func send(_ bytes: [UInt8]) -> Bool
    func read(timeout: TimeInterval) async -> [UInt8]?
    func drain()
    func close()
}

/// A MIDI source/destination pair on the system. References are kept as
/// integers so this type stays independent of CoreMIDI (and testable).
struct FM1Port: Identifiable, Hashable, Sendable {
    let name: String
    let sourceRef: UInt32
    let destinationRef: UInt32
    let sourceUniqueID: Int32
    let destinationUniqueID: Int32
    let manufacturer: String
    let model: String
    let driverOwner: String
    let deviceName: String

    var id: String { "\(sourceUniqueID)-\(destinationUniqueID)" }

    var detail: String {
        let bits = [manufacturer, model].filter { !$0.isEmpty }
        return bits.isEmpty ? "MIDI port" : bits.joined(separator: " · ")
    }

    /// Ports this app may probe on its own. The list mirrors the names the FM-1
    /// and community firmwares use, plus the USB driver's own names, so another
    /// synth on the same Mac is never poked without the visitor asking.
    var isLikelyFM1: Bool {
        let haystack = [name, manufacturer, model, driverOwner, deviceName]
            .joined(separator: " ")
            .lowercased()
        guard !haystack.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        return haystack.range(
            of: #"fm-?1|fm1|felucca|sloop|clipper|etch|jiant|ota|update|composite|sinco|usb-?midi|vibe fm link|pocket fm|optimist|melodee|loom-?8|m-?vave"#,
            options: .regularExpression
        ) != nil
    }
}

struct FM1DiscoveredDevice: Identifiable, Hashable, Sendable {
    let port: FM1Port
    let identity: FM1Identity

    var id: String { port.id }
    var isUpdateLoader: Bool { identity.isUpdateLoader }
}

struct FM1Connection {
    let port: FM1Port
    let identity: FM1Identity
    let link: any FM1Link
}

/// The installer's view of the MIDI world. The real implementation lives in
/// `CoreMIDIDeviceSource`; tests use a virtual FM-1.
protocol FM1DeviceSource: AnyObject {
    func availablePorts() -> [FM1Port]
    func scan(probeAll: Bool) async -> [FM1DiscoveredDevice]
    func connect(_ port: FM1Port) async throws -> FM1Connection
    func find(matching: @escaping (FM1Identity) -> Bool, probeAll: Bool) async -> FM1Connection?
    func probe(_ port: FM1Port) async -> FM1Identity?
    func rememberPort(_ port: FM1Port)
    var preferredPortIDs: Set<String> { get }
}

extension FM1DeviceSource {
    func rememberPort(_ port: FM1Port) {}
    var preferredPortIDs: Set<String> { [] }
}
