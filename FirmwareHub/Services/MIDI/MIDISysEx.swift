import Foundation

/// Translation between a MIDI 1.0 SysEx message and the Universal MIDI Packet
/// (UMP) stream CoreMIDI's modern input and output ports use.
///
/// A SysEx7 UMP message is 64 bits: six data bytes, a status (complete, start,
/// continue, end) and a valid-byte count. CoreMIDI represents the F0/F7
/// delimiters with the status bits; the data fields do not contain them.
enum MIDISysEx {
    /// Strips the `F0`/`F7` delimiters (CoreMIDI carries those in the SysEx7
    /// status bits) and chunks the payload into 6-byte UMP messages.
    static func words(for sysEx: [UInt8]) -> [UInt32] {
        var payload = sysEx
        if payload.first == 0xf0 { payload.removeFirst() }
        if payload.last == 0xf7 { payload.removeLast() }
        assert(payload.allSatisfy { $0 < 0x80 }, "SysEx7 data must be 7-bit")

        // An empty message is still one complete UMP SysEx7 event (F0 F7 on
        // the wire). Split the payload into six-byte groups otherwise.
        let chunks: [[UInt8]]
        if payload.isEmpty {
            chunks = [[]]
        } else {
            chunks = stride(from: 0, to: payload.count, by: 6).map {
                Array(payload[$0..<min($0 + 6, payload.count)])
            }
        }

        var words: [UInt32] = []
        words.reserveCapacity(chunks.count * 2)

        for (index, chunk) in chunks.enumerated() {
            let status: UInt32
            if chunks.count == 1 {
                status = 0 // complete
            } else if index == 0 {
                status = 1 // start
            } else if index == chunks.count - 1 {
                status = 3 // end
            } else {
                status = 2 // continue
            }

            var padded = chunk
            while padded.count < 6 { padded.append(0) }
            let count = UInt32(chunk.count)
            let word0 = (UInt32(0x3) << 28)
                | (status << 20)
                | (count << 16)
                | (UInt32(padded[0]) << 8)
                | UInt32(padded[1])
            let word1 = (UInt32(padded[2]) << 24)
                | (UInt32(padded[3]) << 16)
                | (UInt32(padded[4]) << 8)
                | UInt32(padded[5])
            words.append(word0)
            words.append(word1)
        }
        return words
    }

    /// Reassembles complete `F0 ... F7` SysEx messages from UMP words.
    ///
    /// CoreMIDI represents the delimiters with the SysEx7 start/continue/end
    /// status bits and does **not** include `F0`/`F7` in the data bytes. The
    /// returned stream therefore adds them back, so `takeMessages` can split
    /// messages (including messages spread across receive callbacks).
    static func sysExData(from words: [UInt32]) -> [UInt8] {
        var output: [UInt8] = []
        var index = 0
        while index < words.count {
            let word0 = words[index]
            let messageType = (word0 >> 28) & 0xf
            switch messageType {
            case 0x3: // SysEx7, 64-bit
                guard index + 1 < words.count else { return output }
                let word1 = words[index + 1]
                let status = UInt8((word0 >> 20) & 0xf)
                let valid = Int((word0 >> 16) & 0xf)
                let bytes: [UInt8] = [
                    UInt8((word0 >> 8) & 0xff),
                    UInt8(word0 & 0xff),
                    UInt8((word1 >> 24) & 0xff),
                    UInt8((word1 >> 16) & 0xff),
                    UInt8((word1 >> 8) & 0xff),
                    UInt8(word1 & 0xff),
                ]
                let data = bytes.prefix(max(0, min(valid, 6)))
                switch status {
                case 0: // complete
                    output.append(0xf0)
                    output.append(contentsOf: data)
                    output.append(0xf7)
                case 1: // start
                    output.append(0xf0)
                    output.append(contentsOf: data)
                case 2: // continue
                    output.append(contentsOf: data)
                case 3: // end
                    output.append(contentsOf: data)
                    output.append(0xf7)
                default:
                    break
                }
                index += 2
            case 0x4: // MIDI 2.0 channel voice, 64-bit
                index += 2
            case 0x5: // 128-bit data messages
                index += 4
            default:
                index += 1
            }
        }
        return output
    }

    /// Pull complete `F0 ... F7` messages out of a growing byte stream. A
    /// partial message stays in the stream for the next callback.
    static func takeMessages(from stream: inout [UInt8]) -> [[UInt8]] {
        var messages: [[UInt8]] = []
        while true {
            guard let start = stream.firstIndex(of: 0xf0) else {
                stream.removeAll(keepingCapacity: true)
                break
            }
            if start > 0 {
                stream.removeFirst(start)
            }
            guard let end = stream.dropFirst().firstIndex(of: 0xf7) else {
                break
            }
            messages.append(Array(stream[0...end]))
            stream.removeFirst(end + 1)
        }
        return messages
    }
}
