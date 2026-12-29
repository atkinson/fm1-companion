import CoreMIDI
import Foundation

/// One client for the app's lifetime. CoreMIDI clients are cheap to keep and
/// expensive to churn during an install.
final class CoreMIDIClient: @unchecked Sendable {
    static let shared = CoreMIDIClient()

    private let lock = NSLock()
    private var clientRef: MIDIClientRef = 0
    private var status: OSStatus = -1
    private var loggedFailure = false

    private init() {}

    /// CoreMIDI can fail transiently if the client is created too early in the
    /// launch sequence. Keep a retryable creation path and log the OSStatus once
    /// so a genuine entitlement/sandbox problem is not hidden.
    @discardableResult
    private func ensureClient() -> MIDIClientRef {
        lock.lock()
        defer { lock.unlock() }
        if clientRef != 0 { return clientRef }

        var ref: MIDIClientRef = 0
        let result = MIDIClientCreateWithBlock("FM-1 Companion" as CFString, &ref) { _ in }
        status = result
        if result == noErr, ref != 0 {
            clientRef = ref
            NSLog("[FM1Companion] CoreMIDI client ready")
        } else {
            clientRef = 0
            if !loggedFailure {
                loggedFailure = true
                NSLog("[FM1Companion] MIDIClientCreateWithBlock failed: OSStatus %d", result)
            }
            if ref != 0 {
                MIDIClientDispose(ref)
            }
        }
        return clientRef
    }

    var client: MIDIClientRef { ensureClient() }

    var isAvailable: Bool { ensureClient() != 0 }

    var creationStatus: OSStatus {
        _ = ensureClient()
        lock.lock()
        defer { lock.unlock() }
        return status
    }

    var diagnostic: String {
        _ = ensureClient()
        if isAvailable { return "CoreMIDI ready" }
        return "CoreMIDI unavailable (OSStatus \(creationStatus))"
    }

    // MARK: Endpoints

    func availablePorts() -> [FM1Port] {
        let client = ensureClient()
        guard client != 0 else { return [] }
        let sources = (0..<MIDIGetNumberOfSources()).map(MIDIGetSource)
        let destinations = (0..<MIDIGetNumberOfDestinations()).map(MIDIGetDestination)

        return sources.compactMap { source in
            guard let destination = pairedDestination(for: source, among: destinations) else { return nil }
            return makePort(source: source, destination: destination)
        }
    }

    private func pairedDestination(for source: MIDIEndpointRef, among destinations: [MIDIEndpointRef]) -> MIDIEndpointRef? {
        let sourceDevice = device(of: source)
        let sourceName = displayName(of: source)

        if let sourceDevice {
            if let same = destinations.first(where: { device(of: $0) == sourceDevice }) {
                return same
            }
        }
        if let named = destinations.first(where: { displayName(of: $0) == sourceName }) {
            return named
        }
        if destinations.count == 1 {
            return destinations[0]
        }
        return nil
    }

    private func makePort(source: MIDIEndpointRef, destination: MIDIEndpointRef) -> FM1Port {
        let sourceID = uniqueID(of: source) ?? Int32(bitPattern: source)
        let destinationID = uniqueID(of: destination) ?? Int32(bitPattern: destination)
        let device = device(of: source)
        let name = displayName(of: source)

        return FM1Port(
            name: name,
            sourceRef: source,
            destinationRef: destination,
            sourceUniqueID: sourceID,
            destinationUniqueID: destinationID,
            manufacturer: device.flatMap { stringProperty($0, kMIDIPropertyManufacturer) } ?? "",
            model: device.flatMap { stringProperty($0, kMIDIPropertyModel) } ?? "",
            driverOwner: device.flatMap { stringProperty($0, kMIDIPropertyDriverOwner) }
                ?? stringProperty(source, kMIDIPropertyDriverOwner) ?? "",
            deviceName: device.flatMap { stringProperty($0, kMIDIPropertyName) } ?? ""
        )
    }

    // MARK: Links

    func makeLink(for port: FM1Port) -> CoreMIDILink? {
        let client = ensureClient()
        guard client != 0 else { return nil }
        let source = MIDIEndpointRef(port.sourceRef)
        let destination = MIDIEndpointRef(port.destinationRef)
        let link = CoreMIDILink(name: port.name)

        var input: MIDIPortRef = 0
        let inputStatus = MIDIInputPortCreateWithProtocol(
            client,
            "FM-1 Companion in" as CFString,
            ._1_0,
            &input
        ) { [weak link] eventList, _ in
            link?.receive(eventList)
        }
        guard inputStatus == noErr, input != 0 else { return nil }

        var output: MIDIPortRef = 0
        let outputStatus = MIDIOutputPortCreate(client, "FM-1 Companion out" as CFString, &output)
        guard outputStatus == noErr, output != 0 else {
            MIDIPortDispose(input)
            return nil
        }

        link.attach(inputPort: input, outputPort: output, source: source, destination: destination)
        let connectStatus = MIDIPortConnectSource(input, source, nil)
        guard connectStatus == noErr else {
            link.close()
            return nil
        }
        return link
    }

    // MARK: Properties

    private func device(of endpoint: MIDIEndpointRef) -> MIDIDeviceRef? {
        var entity: MIDIEntityRef = 0
        guard MIDIEndpointGetEntity(endpoint, &entity) == noErr, entity != 0 else { return nil }
        var device: MIDIDeviceRef = 0
        guard MIDIEntityGetDevice(entity, &device) == noErr, device != 0 else { return nil }
        return device
    }

    private func displayName(of object: MIDIObjectRef) -> String {
        stringProperty(object, kMIDIPropertyDisplayName)
            ?? stringProperty(object, kMIDIPropertyName)
            ?? "MIDI \(uniqueID(of: object).map(String.init) ?? "port")"
    }

    private func stringProperty(_ object: MIDIObjectRef, _ property: CFString) -> String? {
        var value: Unmanaged<CFString>?
        guard MIDIObjectGetStringProperty(object, property, &value) == noErr,
              let string = value?.takeRetainedValue() else {
            return nil
        }
        let trimmed = (string as String).trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func uniqueID(of object: MIDIObjectRef) -> Int32? {
        var value: Int32 = 0
        guard MIDIObjectGetIntegerProperty(object, kMIDIPropertyUniqueID, &value) == noErr else {
            return nil
        }
        return value
    }
}
