import Foundation

/// The FM-1's USB-MIDI update protocol - the same one M-VAVE's M-UPGRADE and
/// The Firmware Hub's browser installer speak.
///
/// Frames are `F0`, an 8-to-7-bit packed body, `F7`. A body starts `00 59`,
/// has a command byte, then command-specific fields and a checksum: the
/// complement of the byte sum from offset 6 to the end of the body.
enum FM1Protocol {
    /// Ask a running firmware who it is. The reply is a 0x11 identity frame.
    static let handshakeQuery: [UInt8] = [
        0xf0, 0x00, 0x32, 0x45, 0x00, 0x00, 0x00, 0x40, 0x7f, 0xf7,
    ]

    /// A second handshake a firmware on fm1-base answers with its full identity
    /// when the first reply only had three version digits.
    static let handshakeFull: [UInt8] = [
        0xf0, 0x00, 0x32, 0x45, 0x08, 0x00, 0x00, 0x40, 0x00, 0x7e, 0x01, 0xf7,
    ]

    /// Tell the running firmware or its update loader to begin reading.
    static let upgrade: [UInt8] = [0xf0, 0x22, 0x24, 0x35, 0x7f, 0xf7]

    /// The device never asks for more than this in one read request.
    static let maxReadLength = 512

    /// Step 1 finishes when the running firmware has staged the update loader.
    static let stageFinishAddress: UInt32 = 0xe000_0000
    /// Step 2 finishes when the loader has written the image.
    static let writeFinishAddress: UInt32 = 0xf000_0000

    // MARK: 8-to-7 packing

    static func pack7(_ data: [UInt8]) -> [UInt8] {
        var output: [UInt8] = []
        output.reserveCapacity((data.count * 8 + 6) / 7)
        var accumulator: UInt32 = 0
        var bits = 0
        for byte in data {
            accumulator |= UInt32(byte) << UInt32(bits)
            bits += 8
            while bits >= 7 {
                output.append(UInt8(accumulator & 0x7f))
                accumulator >>= 7
                bits -= 7
            }
        }
        if bits > 0 {
            output.append(UInt8(accumulator & 0x7f))
        }
        return output
    }

    static func unpack7(_ data: ArraySlice<UInt8>) -> [UInt8] {
        var output: [UInt8] = []
        output.reserveCapacity(data.count * 7 / 8)
        var accumulator: UInt32 = 0
        var bits = 0
        for byte in data {
            accumulator |= UInt32(byte & 0x7f) << UInt32(bits)
            bits += 7
            while bits >= 8 {
                output.append(UInt8(accumulator & 0xff))
                accumulator >>= 8
                bits -= 8
            }
        }
        return output
    }

    // MARK: Frames

    /// The reply to a device read request. `fl` is echoed back untouched.
    static func response(address: UInt32, data: [UInt8], flags: UInt8 = 0) -> [UInt8] {
        let length = data.count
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
            0,
        ]
        body.append(contentsOf: data)
        body.append(checksum(from: 6, in: body))
        return [0xf0] + pack7(body) + [0xf7]
    }

    /// The acknowledgement the installer sends at either finish address.
    static func successResponse(address: UInt32) -> [UInt8] {
        response(address: address, data: Array("success".utf8) + [0])
    }

    private static func checksum(from start: Int, in body: [UInt8]) -> UInt8 {
        checksum(from: start, to: body.count, in: body)
    }

    private static func checksum(from start: Int, to end: Int, in body: [UInt8]) -> UInt8 {
        var sum = 0
        for index in start..<end {
            sum = (sum + Int(body[index])) & 0xff
        }
        return UInt8((~sum) & 0xff)
    }

    // MARK: Parsing

    static func isFrame(_ packet: [UInt8]) -> Bool {
        packet.first == 0xf0 && packet.last == 0xf7 && packet.count > 2
    }

    /// A device read request (`cmd 0x30`).
    static func parseRequest(_ packet: [UInt8]) -> FM1ReadRequest? {
        guard isFrame(packet) else { return nil }
        let body = unpack7(packet[1..<(packet.count - 1)])
        guard body.count == 15, body[0] == 0x00, body[1] == 0x59, body[2] == 0x30 else {
            return nil
        }
        guard checksum(from: 6, to: 14, in: body) == body[14] else { return nil }
        let address = le32(body, 7)
        let length = UInt32(body[11]) | (UInt32(body[12]) << 8) | (UInt32(body[13]) << 16)
        return FM1ReadRequest(flags: body[6], address: address, length: length)
    }

    /// A response frame, for the built-in simulator and diagnostics.
    static func parseResponse(_ packet: [UInt8]) -> FM1ResponseFrame? {
        guard isFrame(packet) else { return nil }
        let body = unpack7(packet[1..<(packet.count - 1)])
        guard body.count >= 15, body[0] == 0x00, body[1] == 0x59, body[2] == 0x30 else {
            return nil
        }
        let address = le32(body, 7)
        let length = Int(UInt32(body[11]) | (UInt32(body[12]) << 8) | (UInt32(body[13]) << 16))
        guard body.count == 15 + length else { return nil }
        guard checksum(from: 6, to: 14 + length, in: body) == body[14 + length] else {
            return nil
        }
        let start = 14
        let data = Array(body[start..<(start + length)])
        return FM1ResponseFrame(address: address, flags: body[6], data: data)
    }

    /// An identity reply (`cmd 0x11`), e.g. `FM-1_918`.
    static func parseIdentity(_ packet: [UInt8]) -> FM1Identity? {
        guard isFrame(packet) else { return nil }
        let body = unpack7(packet[1..<(packet.count - 1)])
        guard body.count >= 33, body[0] == 0x00, body[1] == 0x59, body[2] == 0x11 else {
            return nil
        }
        let textBytes = body[6..<33]
        let trimmed = textBytes.prefix { $0 != 0 }
        guard let text = String(bytes: trimmed, encoding: .ascii) else { return nil }
        return FM1Identity.parse(text)
    }

    static func le32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }
}

struct FM1ReadRequest: Equatable, Sendable {
    let flags: UInt8
    let address: UInt32
    let length: UInt32
}

struct FM1ResponseFrame: Equatable, Sendable {
    let address: UInt32
    let flags: UInt8
    let data: [UInt8]
}
