import Foundation
import Observation

/// Keeps a light watch on the MIDI world so the UI can show “FM-1 connected”
/// without the visitor pressing anything. Scans are serialised, and the watch
/// pauses for the duration of an install.
@MainActor
@Observable
final class DeviceMonitor {
    enum Status: Equatable {
        case idle
        case noDevice
        case connected(FM1DiscoveredDevice)
        case updateMode(FM1DiscoveredDevice)
    }

    private(set) var devices: [FM1DiscoveredDevice] = []
    private(set) var ports: [FM1Port] = []
    private(set) var isScanning = false
    /// The last settled connection. Presentation observes this rather than the
    /// transient isScanning/devices pair, so the three-second watch cannot
    /// swap a disconnected card for a scanning card (or re-measure the toolbar).
    private(set) var connectionStatus: Status = .idle
    private(set) var lastScan: Date?
    private(set) var probeError: String?
    var isPaused = false
    var autoScan = true {
        didSet { autoScan ? start() : stop() }
    }

    let source: CoreMIDIDeviceSource
    private var loopTask: Task<Void, Never>?
    private var hasStarted = false

    init(source: CoreMIDIDeviceSource) {
        self.source = source
    }

    var connectedDevice: FM1DiscoveredDevice? {
        devices.first(where: { !$0.isUpdateLoader })
    }

    var updateLoaderDevice: FM1DiscoveredDevice? {
        devices.first(where: \.isUpdateLoader)
    }

    var midiAvailable: Bool { source.isAvailable }
    var midiDiagnostic: String { source.midiDiagnostic }

    // MARK: Lifecycle

    func start() {
        guard autoScan, !hasStarted else { return }
        hasStarted = true
        loopTask = Task { [weak self] in
            guard let self else { return }
            await self.refresh()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if Task.isCancelled { break }
                if !self.isPaused, self.autoScan {
                    await self.refresh()
                }
            }
        }
    }

    func stop() {
        hasStarted = false
        loopTask?.cancel()
        loopTask = nil
    }

    // MARK: Scanning

    func refresh(probeAll: Bool = false) async {
        guard !isScanning, !isPaused else { return }
        isScanning = true
        probeError = nil
        let availablePorts = source.availablePorts()
        if ports != availablePorts {
            ports = availablePorts
        }
        let found = await source.scan(probeAll: probeAll)
        guard !Task.isCancelled else {
            isScanning = false
            return
        }
        if devices != found {
            devices = found
        }
        let portsAfterScan = source.availablePorts()
        if ports != portsAfterScan {
            ports = portsAfterScan
        }
        lastScan = Date()
        isScanning = false
        updateConnectionStatus()
    }

    private func updateConnectionStatus() {
        let settled: Status
        if let update = devices.first(where: \.isUpdateLoader) {
            settled = .updateMode(update)
        } else if let running = devices.first {
            settled = .connected(running)
        } else {
            settled = .noDevice
        }
        if settled != connectionStatus {
            connectionStatus = settled
        }
    }

    func pauseForInstall() async {
        isPaused = true
        // Let an in-flight probe finish before the installer opens its own
        // ports. Handshakes are short, but they must not overlap.
        while isScanning {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    func resumeAfterInstall() {
        isPaused = false
        Task { await refresh() }
    }

    func probe(_ port: FM1Port) async -> FM1Identity? {
        isScanning = true
        defer { isScanning = false }
        let identity = await source.probe(port)
        if let identity {
            source.rememberPort(port)
            if !devices.contains(where: { $0.port.id == port.id && $0.identity == identity }) {
                devices.removeAll { $0.port.id == port.id }
                devices.append(FM1DiscoveredDevice(port: port, identity: identity))
            }
            updateConnectionStatus()
            probeError = nil
        } else {
            probeError = "No FM-1 identity answered on “\(port.name)”."
        }
        lastScan = Date()
        return identity
    }

    func useAsFM1(_ port: FM1Port) async -> FM1Identity? {
        source.rememberPort(port)
        return await probe(port)
    }

    func refreshPorts() {
        ports = source.availablePorts()
    }
}
