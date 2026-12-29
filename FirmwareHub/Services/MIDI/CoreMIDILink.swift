import CoreMIDI
import Foundation

/// A CoreMIDI input/output pair. Responses are reassembled into complete
/// `F0 ... F7` messages and handed to one awaited reader at a time.
final class CoreMIDILink: FM1Link, @unchecked Sendable {
    let name: String

    private let lock = NSLock()
    private var inputPort: MIDIPortRef = 0
    private var outputPort: MIDIPortRef = 0
    private var source: MIDIEndpointRef = 0
    private var destination: MIDIEndpointRef = 0
    private var ready = false
    private var closed = false
    private var lost = false

    private var stream: [UInt8] = []
    private var messages: [[UInt8]] = []
    private var waiter: CheckedContinuation<[UInt8]?, Never>?
    private var waiterID: UUID?

    init(name: String) {
        self.name = name
    }

    func attach(inputPort: MIDIPortRef, outputPort: MIDIPortRef, source: MIDIEndpointRef, destination: MIDIEndpointRef) {
        lock.lock()
        self.inputPort = inputPort
        self.outputPort = outputPort
        self.source = source
        self.destination = destination
        self.ready = true
        lock.unlock()
    }

    var isLost: Bool {
        lock.lock()
        defer { lock.unlock() }
        return lost || closed
    }

    // MARK: Sending

    @discardableResult
    func send(_ bytes: [UInt8]) -> Bool {
        lock.lock()
        let closed = self.closed
        let output = outputPort
        let destination = self.destination
        lock.unlock()
        guard !closed, output != 0, destination != 0 else { return false }

        var words = MIDISysEx.words(for: bytes)
        guard !words.isEmpty, words.count <= 16_000 else { return false }

        let capacity = 16 + words.count * MemoryLayout<UInt32>.size + 32
        let raw = UnsafeMutableRawPointer.allocate(byteCount: capacity, alignment: 8)
        defer { raw.deallocate() }
        let list = raw.bindMemory(to: MIDIEventList.self, capacity: 1)

        var packet = MIDIEventListInit(list, ._1_0)
        words.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            packet = MIDIEventListAdd(list, capacity, packet, 0, buffer.count, base)
        }
        _ = packet

        let status = MIDISendEventList(output, destination, list)
        if status != noErr {
            markLost()
            return false
        }
        return true
    }

    // MARK: Receiving

    func receive(_ eventList: UnsafePointer<MIDIEventList>) {
        let list = eventList.pointee
        let packetOffset = MemoryLayout<MIDIEventList>.offset(of: \.packet) ?? 8
        var packet = UnsafeRawPointer(eventList)
            .advanced(by: packetOffset)
            .assumingMemoryBound(to: MIDIEventPacket.self)

        for _ in 0..<Int(list.numPackets) {
            let count = Int(packet.pointee.wordCount)
            if count > 0 {
                let wordsOffset = MemoryLayout<MIDIEventPacket>.offset(of: \.words) ?? 12
                let words = UnsafeRawPointer(packet)
                    .advanced(by: wordsOffset)
                    .assumingMemoryBound(to: UInt32.self)
                var buffer = [UInt32]()
                buffer.reserveCapacity(count)
                for index in 0..<count {
                    buffer.append(words[index])
                }
                let bytes = MIDISysEx.sysExData(from: buffer)
                if !bytes.isEmpty {
                    ingest(bytes)
                }
            }
            packet = UnsafePointer(MIDIEventPacketNext(UnsafePointer(packet)))
        }
    }

    private func ingest(_ bytes: [UInt8]) {
        lock.lock()
        guard ready, !closed, !lost else {
            lock.unlock()
            return
        }
        stream.append(contentsOf: bytes)
        let complete = MIDISysEx.takeMessages(from: &stream)

        var resume: CheckedContinuation<[UInt8]?, Never>?
        var first: [UInt8]?
        for message in complete {
            if resume == nil, let waiting = waiter {
                waiter = nil
                waiterID = nil
                resume = waiting
                first = message
            } else {
                messages.append(message)
            }
        }
        lock.unlock()
        if let resume, let first {
            resume.resume(returning: first)
        }
    }

    func read(timeout: TimeInterval) async -> [UInt8]? {
        await withCheckedContinuation { continuation in
            lock.lock()
            if !messages.isEmpty {
                let message = messages.removeFirst()
                lock.unlock()
                continuation.resume(returning: message)
                return
            }
            if closed || lost {
                lock.unlock()
                continuation.resume(returning: nil)
                return
            }
            if waiter != nil {
                // One reader at a time is part of this link's contract.
                lock.unlock()
                continuation.resume(returning: nil)
                return
            }
            let id = UUID()
            waiter = continuation
            waiterID = id
            lock.unlock()

            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + max(timeout, 0.001)) { [weak self] in
                self?.fireTimeout(id)
            }
        }
    }

    private func fireTimeout(_ id: UUID) {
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

    func drain() {
        lock.lock()
        messages.removeAll(keepingCapacity: true)
        stream.removeAll(keepingCapacity: true)
        lock.unlock()
    }

    private func markLost() {
        lock.lock()
        lost = true
        let continuation = waiter
        waiter = nil
        waiterID = nil
        lock.unlock()
        continuation?.resume(returning: nil)
    }

    func close() {
        lock.lock()
        guard !closed else {
            lock.unlock()
            return
        }
        closed = true
        ready = false
        let continuation = waiter
        waiter = nil
        waiterID = nil
        let input = inputPort
        let output = outputPort
        let src = source
        inputPort = 0
        outputPort = 0
        source = 0
        destination = 0
        messages.removeAll(keepingCapacity: false)
        stream.removeAll(keepingCapacity: false)
        lock.unlock()

        continuation?.resume(returning: nil)
        if input != 0 {
            if src != 0 {
                MIDIPortDisconnectSource(input, src)
            }
            MIDIPortDispose(input)
        }
        if output != 0 {
            MIDIPortDispose(output)
        }
    }

    deinit {
        close()
    }
}
