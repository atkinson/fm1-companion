import CryptoKit
import Foundation

/// A `.fwsc` firmware package, understood the way the FM-1's updater does.
///
/// A package is the logical flash image with 20 marker bytes woven into its
/// first 20 blocks. Each marker carries one character of the package identity
/// ("FM-1_918"); the marker is skipped when the device addresses the image.
///
/// In an FM-1 package the bytes at offsets `i * 0x30 + 0x2f` (for i in 0..<20)
/// encode `(character + i + 1) & 0xff`, except `0x7d`, which means "no
/// character". The image itself is the file with those 20 bytes removed.
struct FirmwarePackage: Sendable {
    static let blockCount = 20
    static let blockSize = 0x30
    static let keepBytes = 0x2f

    let url: URL?
    let data: Data
    let product: String
    let image: [UInt8]
    let sha256: String
    let size: Int

    var imageData: Data { Data(image) }
    var sizeText: String { Formatters.bytes(size) }

    init(data: Data, url: URL? = nil) throws {
        let (product, image) = try Self.parsePackage(data)
        self.url = url
        self.data = data
        self.product = product
        self.image = image
        self.sha256 = Self.sha256Hex(data)
        self.size = data.count
    }

    func verify(expectedSHA256: String, expectedSize: Int? = nil) throws {
        if let expectedSize, expectedSize != size {
            throw FirmwarePackageError.sizeMismatch(expected: expectedSize, actual: size)
        }
        guard sha256.caseInsensitiveCompare(expectedSHA256) == .orderedSame else {
            throw FirmwarePackageError.digestMismatch(expected: expectedSHA256, actual: sha256)
        }
    }

    func verify(product expectedProduct: String) throws {
        guard product.caseInsensitiveCompare(expectedProduct) == .orderedSame else {
            throw FirmwarePackageError.productMismatch(expected: expectedProduct, actual: product)
        }
    }

    static func load(contentsOf url: URL) throws -> FirmwarePackage {
        let data: Data
        do {
            data = try Data(contentsOf: url, options: .mappedIfSafe)
        } catch {
            throw FirmwarePackageError.unreadable(url, error)
        }
        return try FirmwarePackage(data: data, url: url)
    }

    // MARK: Format

    static func parsePackage(_ data: Data) throws -> (product: String, image: [UInt8]) {
        let markerEnd = blockCount * blockSize
        guard data.count >= markerEnd else {
            throw FirmwarePackageError.tooShort(bytes: data.count)
        }

        var product = ""
        product.reserveCapacity(blockCount)
        for i in 0..<blockCount {
            let marker = data[data.startIndex + i * blockSize + keepBytes]
            guard marker != 0x7d else { continue }
            let value = Int(marker) - i - 1
            let scalar = UnicodeScalar(UInt8(truncatingIfNeeded: value))
            product.unicodeScalars.append(scalar)
        }
        product = product.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !product.isEmpty else {
            throw FirmwarePackageError.missingIdentity
        }

        var image = [UInt8]()
        image.reserveCapacity(data.count - blockCount)
        data.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            for i in 0..<blockCount {
                let start = i * blockSize
                image.append(contentsOf: bytes[start..<(start + keepBytes)])
            }
            image.append(contentsOf: bytes[markerEnd..<bytes.count])
        }

        guard !image.isEmpty else {
            throw FirmwarePackageError.emptyImage
        }
        return (product, image)
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func sha256Hex(_ bytes: [UInt8]) -> String {
        sha256Hex(Data(bytes))
    }

    /// The identity encoded in a package, without building the whole image.
    static func product(of data: Data) -> String? {
        guard data.count >= blockCount * blockSize else { return nil }
        var product = ""
        for i in 0..<blockCount {
            let marker = data[data.startIndex + i * blockSize + keepBytes]
            guard marker != 0x7d else { continue }
            let scalar = UnicodeScalar(UInt8(truncatingIfNeeded: Int(marker) - i - 1))
            product.unicodeScalars.append(scalar)
        }
        return product.isEmpty ? nil : product
    }
}

enum FirmwarePackageError: LocalizedError, Equatable {
    case tooShort(bytes: Int)
    case missingIdentity
    case emptyImage
    case unreadable(URL, Error)
    case digestMismatch(expected: String, actual: String)
    case sizeMismatch(expected: Int, actual: Int)
    case productMismatch(expected: String, actual: String)

    static func == (lhs: FirmwarePackageError, rhs: FirmwarePackageError) -> Bool {
        switch (lhs, rhs) {
        case (.tooShort(let a), .tooShort(let b)): return a == b
        case (.missingIdentity, .missingIdentity): return true
        case (.emptyImage, .emptyImage): return true
        case (.unreadable(let a, _), .unreadable(let b, _)): return a == b
        case (.digestMismatch(let a, let b), .digestMismatch(let c, let d)): return a == c && b == d
        case (.sizeMismatch(let a, let b), .sizeMismatch(let c, let d)): return a == c && b == d
        case (.productMismatch(let a, let b), .productMismatch(let c, let d)): return a == c && b == d
        default: return false
        }
    }

    var errorDescription: String? {
        switch self {
        case .tooShort(let bytes):
            return "This is not an FM-1 package: it is only \(bytes) bytes long."
        case .missingIdentity:
            return "This is not an FM-1 package: its firmware identity is missing."
        case .emptyImage:
            return "This package contains no firmware image."
        case .unreadable(let url, let error):
            return "Could not read \(url.lastPathComponent): \(error.localizedDescription)"
        case .digestMismatch(let expected, let actual):
            return "The package failed verification (expected SHA-256 \(expected.prefix(16))…, got \(actual.prefix(16))…)."
        case .sizeMismatch(let expected, let actual):
            return "The package is \(Formatters.bytes(actual)); the catalogue says \(Formatters.bytes(expected))."
        case .productMismatch(let expected, let actual):
            return "This package is for \(actual), not \(expected)."
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .digestMismatch, .sizeMismatch:
            return "Delete the downloaded copy and download the package again from its source."
        case .productMismatch:
            return "Choose a package built for your FM-1. Nothing was sent to the device."
        default:
            return nil
        }
    }
}
