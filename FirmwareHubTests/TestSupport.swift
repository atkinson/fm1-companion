import Foundation
@testable import FM1Companion

// MARK: - Frames

enum TestFrames {
    static func identity(_ text: String) -> [UInt8] {
        var body: [UInt8] = [0x00, 0x59, 0x11, 0, 0, 0]
        var chars = Array(Array(text.utf8).prefix(27))
        while chars.count < 27 { chars.append(0) }
        body.append(contentsOf: chars)
        var sum = 0
        for index in 6..<body.count { sum = (sum + Int(body[index])) & 0xff }
        body.append(UInt8((~sum) & 0xff))
        return [0xf0] + FM1Protocol.pack7(body) + [0xf7]
    }

    static func readRequest(address: UInt32, length: UInt32, flags: UInt8 = 0) -> [UInt8] {
        var body: [UInt8] = [
            0x00, 0x59, 0x30,
            UInt8((length + 8) & 0xff),
            UInt8(((length + 8) >> 8) & 0xff),
            0,
            flags,
            UInt8(address & 0xff),
            UInt8((address >> 8) & 0xff),
            UInt8((address >> 16) & 0xff),
            UInt8((address >> 24) & 0xff),
            UInt8(length & 0xff),
            UInt8((length >> 8) & 0xff),
            UInt8((length >> 16) & 0xff),
        ]
        var sum = 0
        for index in 6..<body.count { sum = (sum + Int(body[index])) & 0xff }
        body.append(UInt8((~sum) & 0xff))
        return [0xf0] + FM1Protocol.pack7(body) + [0xf7]
    }
}

// MARK: - Packages

enum TestPackages {
    static func synthetic(product: String, imageSize: Int = 16 * 1024) -> FirmwarePackage {
        precondition(imageSize >= 20 * 47)
        let image: [UInt8] = (0..<imageSize).map { UInt8(truncatingIfNeeded: UInt32($0) &* 37 &+ 11) }
        let productBytes = Array(product.utf8)
        var file = Data()
        for block in 0..<20 {
            file.append(contentsOf: image[(block * 47)..<(block * 47 + 47)])
            if block < productBytes.count {
                file.append(UInt8(truncatingIfNeeded: Int(productBytes[block]) + block + 1))
            } else {
                file.append(0x7d)
            }
        }
        file.append(contentsOf: image[(20 * 47)...])
        return try! FirmwarePackage(data: file)
    }
}

// MARK: - Virtual device

final class SimChannel {
    private let lock = NSLock()
    private var queue: [[UInt8]] = []
    private var waiter: CheckedContinuation<[UInt8]?, Never>?
    private var waiterID: UUID?
    private var closed = false

    func push(_ bytes: [UInt8]) {
        lock.lock()
        if let continuation = waiter {
            waiter = nil
            waiterID = nil
            lock.unlock()
            continuation.resume(returning: bytes)
            return
        }
        queue.append(bytes)
        lock.unlock()
    }

    func read(timeout: TimeInterval) async -> [UInt8]? {
        await withCheckedContinuation { continuation in
            lock.lock()
            if !queue.isEmpty {
                let value = queue.removeFirst()
                lock.unlock()
                continuation.resume(returning: value)
                return
            }
            if closed {
                lock.unlock()
                continuation.resume(returning: nil)
                return
            }
            if waiter != nil {
                lock.unlock()
                continuation.resume(returning: nil)
                return
            }
            let id = UUID()
            waiter = continuation
            waiterID = id
            lock.unlock()

            DispatchQueue.global().asyncAfter(deadline: .now() + max(timeout, 0.001)) { [weak self] in
                self?.timeout(id)
            }
        }
    }

    private func timeout(_ id: UUID) {
        lock.lock()
        guard waiterID == id, let continuation = waiter else {
            lock.unlock()
            return
        }
        waiter = nil
        waiterID = nil
        lock.unlock()
        continuation.resume(returning: nil)
    }

    func close() {
        lock.lock()
        closed = true
        let continuation = waiter
        waiter = nil
        waiterID = nil
        queue.removeAll()
        lock.unlock()
        continuation?.resume(returning: nil)
    }

    func drain() {
        lock.lock()
        queue.removeAll()
        lock.unlock()
    }
}

final class SimulatedFM1DeviceSource: FM1DeviceSource, @unchecked Sendable {
    enum State {
        case none
        case firmware(FM1Identity)
        case loader(FM1Identity)
    }

    struct Failure {
        var loaderNeverAppears = false
        var stopWriteAfter: Int?
        var finalIdentityOverride: String?
    }

    let image: [UInt8]
    let product: String
    var state: State
    var failure = Failure()
    private(set) var upgradeCount = 0
    private(set) var writtenImage: [UInt8]?
    private(set) var stageRequests = 0
    private(set) var writeRequests = 0
    private(set) var stagingFinishCount = 0
    private(set) var writeFinishCount = 0
    private(set) var linkIdentity: FM1Identity?

    private let lock = NSLock()
    let port: FM1Port
    private let initialIdentity: FM1Identity
    private let finalIdentity: FM1Identity

    init(
        package: FirmwarePackage,
        initialIdentity: String = "FM-1_900",
        finalIdentity: String? = nil,
        state: State? = nil
    ) {
        self.image = package.image
        self.product = package.product
        let initial = FM1Identity.parse(initialIdentity)!
        self.initialIdentity = initial
        self.finalIdentity = FM1Identity.parse(finalIdentity ?? package.product)!
        self.state = state ?? .firmware(initial)
        self.port = FM1Port(
            name: "Simulated FM-1",
            sourceRef: 1,
            destinationRef: 2,
            sourceUniqueID: 1,
            destinationUniqueID: 2,
            manufacturer: "Test",
            model: "FM-1",
            driverOwner: "Test",
            deviceName: "Simulated FM-1"
        )
    }

    func initialState(_ state: State) {
        lock.lock()
        self.state = state
        lock.unlock()
    }

    private func currentState() -> State {
        lock.lock()
        defer { lock.unlock() }
        return state
    }

    private func identity(of state: State) -> FM1Identity? {
        switch state {
        case .none: return nil
        case .firmware(let identity), .loader(let identity): return identity
        }
    }

    var currentIdentity: FM1Identity? { identity(of: currentState()) }

    // MARK: FM1DeviceSource

    func availablePorts() -> [FM1Port] {
        currentIdentity == nil ? [] : [port]
    }

    func scan(probeAll: Bool) async -> [FM1DiscoveredDevice] {
        guard let identity = currentIdentity else { return [] }
        return [FM1DiscoveredDevice(port: port, identity: identity)]
    }

    func connect(_ port: FM1Port) async throws -> FM1Connection {
        guard let identity = currentIdentity else {
            throw FM1InstallError.deviceNotFound(ports: [])
        }
        return FM1Connection(port: port, identity: identity, link: makeLink(identity: identity))
    }

    func find(matching: @escaping (FM1Identity) -> Bool, probeAll: Bool) async -> FM1Connection? {
        guard let identity = currentIdentity, matching(identity) else { return nil }
        return FM1Connection(port: port, identity: identity, link: makeLink(identity: identity))
    }

    func probe(_ port: FM1Port) async -> FM1Identity? { currentIdentity }

    private func makeLink(identity: FM1Identity) -> SimLink {
        lock.lock()
        linkIdentity = identity
        lock.unlock()
        return SimLink(source: self, identity: identity, isLoader: identity.isUpdateLoader)
    }

    // MARK: Transfers

    fileprivate func didReceiveUpgrade() {
        lock.lock()
        upgradeCount += 1
        lock.unlock()
    }

    fileprivate func beginStaging(on link: SimLink) {
        Task.detached { [weak self] in
            guard let self else { return }
            let stagingBlocks = min(12, (self.image.count + 511) / 512)
            for block in 0..<stagingBlocks {
                let address = block * 512
                let length = min(512, self.image.count - address)
                if !link.enqueue(TestFrames.readRequest(address: UInt32(address), length: UInt32(length))) {
                    return
                }
                guard let response = await link.nextAppResponse(timeout: 2),
                      let parsed = FM1Protocol.parseResponse(response),
                      parsed.address == UInt32(address),
                      parsed.data == Array(self.image[address..<(address + length)]) else {
                    link.fail()
                    return
                }
                self.lock.lock()
                self.stageRequests += 1
                self.lock.unlock()
            }

            guard link.enqueue(TestFrames.readRequest(address: FM1Protocol.stageFinishAddress, length: 0)) else {
                return
            }
            guard let finish = await link.nextAppResponse(timeout: 2),
                  let ack = FM1Protocol.parseResponse(finish),
                  ack.address == FM1Protocol.stageFinishAddress else {
                link.fail()
                return
            }
            self.lock.lock()
            self.stagingFinishCount += 1
            self.lock.unlock()

            if self.failure.loaderNeverAppears {
                self.lock.lock()
                self.state = .firmware(self.initialIdentity)
                self.lock.unlock()
            } else {
                let loader = FM1Identity.parse("ota-\(self.initialIdentity.hardwareModel)_900")!
                self.lock.lock()
                self.state = .loader(loader)
                self.lock.unlock()
            }
            link.fail()
        }
    }

    fileprivate func beginWriting(on link: SimLink) {
        Task.detached { [weak self] in
            guard let self else { return }
            var collected: [UInt8] = []
            var served = 0
            var offset = 0
            while offset < self.image.count {
                if let limit = self.failure.stopWriteAfter, served >= limit {
                    link.fail()
                    return
                }
                let length = min(512, self.image.count - offset)
                guard link.enqueue(TestFrames.readRequest(address: UInt32(offset), length: UInt32(length))) else {
                    return
                }
                guard let response = await link.nextAppResponse(timeout: 2),
                      let parsed = FM1Protocol.parseResponse(response),
                      parsed.address == UInt32(offset),
                      parsed.data == Array(self.image[offset..<(offset + length)]) else {
                    link.fail()
                    return
                }
                collected.append(contentsOf: parsed.data)
                served += 1
                offset += length
                self.lock.lock()
                self.writeRequests = served
                self.lock.unlock()
            }

            guard link.enqueue(TestFrames.readRequest(address: FM1Protocol.writeFinishAddress, length: 0)) else {
                return
            }
            guard let finish = await link.nextAppResponse(timeout: 2),
                  let ack = FM1Protocol.parseResponse(finish),
                  ack.address == FM1Protocol.writeFinishAddress else {
                link.fail()
                return
            }
            self.lock.lock()
            self.writtenImage = collected
            self.writeFinishCount += 1
            if let override = self.failure.finalIdentityOverride,
               let identity = FM1Identity.parse(override) {
                self.state = .firmware(identity)
            } else {
                self.state = .firmware(self.finalIdentity)
            }
            self.lock.unlock()
            link.fail()
        }
    }
}

final class SimLink: FM1Link, @unchecked Sendable {
    let name = "Simulated FM-1"
    private weak var source: SimulatedFM1DeviceSource?
    private let identity: FM1Identity
    private let isLoader: Bool
    private let toApp = SimChannel()
    private let fromApp = SimChannel()
    private let lock = NSLock()
    private var started = false
    private var lost = false
    private var closed = false

    init(source: SimulatedFM1DeviceSource, identity: FM1Identity, isLoader: Bool) {
        self.source = source
        self.identity = identity
        self.isLoader = isLoader
    }

    var isLost: Bool {
        lock.lock()
        defer { lock.unlock() }
        return lost || closed
    }

    @discardableResult
    func send(_ bytes: [UInt8]) -> Bool {
        guard !isLost else { return false }
        if bytes == FM1Protocol.handshakeQuery || bytes == FM1Protocol.handshakeFull {
            toApp.push(TestFrames.identity(identity.text))
            return true
        }
        if bytes == FM1Protocol.upgrade {
            let shouldStart: Bool
            lock.lock()
            shouldStart = !started
            started = true
            lock.unlock()
            guard shouldStart, let source else { return false }
            source.didReceiveUpgrade()
            if isLoader {
                source.beginWriting(on: self)
            } else {
                source.beginStaging(on: self)
            }
            return true
        }
        if FM1Protocol.parseResponse(bytes) != nil {
            fromApp.push(bytes)
            return true
        }
        return true
    }

    func read(timeout: TimeInterval) async -> [UInt8]? {
        await toApp.read(timeout: timeout)
    }

    func drain() {
        toApp.drain()
    }

    func close() {
        lock.lock()
        guard !closed else {
            lock.unlock()
            return
        }
        closed = true
        lock.unlock()
        toApp.close()
        fromApp.close()
    }

    fileprivate func enqueue(_ frame: [UInt8]) -> Bool {
        guard !isLost else { return false }
        toApp.push(frame)
        return true
    }

    fileprivate func nextAppResponse(timeout: TimeInterval) async -> [UInt8]? {
        await fromApp.read(timeout: timeout)
    }

    fileprivate func fail() {
        lock.lock()
        lost = true
        lock.unlock()
        toApp.close()
        fromApp.close()
    }
}

extension SimulatedFM1DeviceSource.State: Equatable {
    static func == (lhs: SimulatedFM1DeviceSource.State, rhs: SimulatedFM1DeviceSource.State) -> Bool {
        switch (lhs, rhs) {
        case (.none, .none): return true
        case (.firmware(let a), .firmware(let b)): return a == b
        case (.loader(let a), .loader(let b)): return a == b
        default: return false
        }
    }
}
