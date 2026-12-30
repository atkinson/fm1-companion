import AppKit
import Foundation
import Observation
import PDFKit

/// Fetches maker guides on demand and keeps a plain-text copy on this Mac.
/// The public release does not redistribute third-party manuals.
@MainActor
@Observable
final class ManualCache {
    enum State: Equatable {
        case idle
        case downloading
        case cached
        case failed(String)
    }

    private(set) var states: [String: State] = [:]
    let directory: URL

    init(directory: URL = ManualCache.defaultDirectory) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    nonisolated static var defaultDirectory: URL {
        AppIdentity.supportRoot.appendingPathComponent("Manuals", isDirectory: true)
    }

    func state(for firmware: Firmware) -> State {
        if let state = states[firmware.id] {
            return state
        }
        return cachedText(for: firmware) == nil ? .idle : .cached
    }

    func cachedText(for firmware: Firmware) -> String? {
        if let bundled = bundledText(for: firmware) {
            return bundled
        }
        guard let url = fileURL(for: firmware),
              let text = try? String(contentsOf: url, encoding: .utf8),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return text
    }

    func fetch(_ firmware: Firmware) async throws -> String {
        guard let manualURL = firmware.manualURLValue else {
            throw ManualCacheError.noGuide
        }
        if let cached = cachedText(for: firmware) {
            states[firmware.id] = .cached
            return cached
        }

        states[firmware.id] = .downloading
        do {
            let sourceURL = Self.readableURL(manualURL)
            var request = URLRequest(url: sourceURL, timeoutInterval: 20)
            request.setValue(
                "FM1Companion/1.2 (offline maker-guide cache; +https://github.com/atkinson/fm1-companion)",
                forHTTPHeaderField: "User-Agent"
            )
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw ManualCacheError.downloadFailed("The maker's server did not return a readable guide.")
            }
            guard data.count <= 12 * 1024 * 1024 else {
                throw ManualCacheError.tooLarge
            }
            let contentType = http.value(forHTTPHeaderField: "Content-Type")
            let text = try Self.extractedText(from: data, contentType: contentType, url: sourceURL)
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ManualCacheError.empty
            }
            guard let fileURL = fileURL(for: firmware) else {
                throw ManualCacheError.noGuide
            }
            let header = "Source: \(sourceURL.absoluteString)\nFetched: \(Date().formatted(date: .abbreviated, time: .shortened))\n\n"
            try (header + text).write(to: fileURL, atomically: true, encoding: .utf8)
            states[firmware.id] = .cached
            return text
        } catch let error as ManualCacheError {
            states[firmware.id] = .failed(error.localizedDescription)
            throw error
        } catch {
            let message = "The maker's guide could not be downloaded: \(error.localizedDescription)"
            states[firmware.id] = .failed(message)
            throw ManualCacheError.downloadFailed(message)
        }
    }

    private func fileURL(for firmware: Firmware) -> URL? {
        guard let manualURL = firmware.manualURLValue else { return nil }
        let safeID = firmware.id.replacingOccurrences(
            of: "[^A-Za-z0-9._-]",
            with: "-",
            options: .regularExpression
        )
        let digest = FirmwarePackage.sha256Hex(Data("\(firmware.id)|\(manualURL.absoluteString)".utf8))
        return directory.appendingPathComponent("\(safeID)-\(digest.prefix(16)).txt")
    }

    private func bundledText(for firmware: Firmware) -> String? {
        let safeID = firmware.id.replacingOccurrences(
            of: "[^A-Za-z0-9._-]",
            with: "-",
            options: .regularExpression
        )
        guard let url = Bundle.main.url(forResource: "MANUAL-\(safeID)", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return text
    }

    nonisolated static func readableURL(_ url: URL) -> URL {
        guard url.host?.lowercased() == "github.com",
              url.path.contains("/blob/"),
              let raw = URL(string: url.absoluteString
                .replacingOccurrences(of: "https://github.com/", with: "https://raw.githubusercontent.com/")
                .replacingOccurrences(of: "/blob/", with: "/")) else {
            return url
        }
        return raw
    }

    nonisolated static func extractedText(from data: Data, contentType: String?, url: URL) throws -> String {
        let type = (contentType ?? "").lowercased()
        let imageExtensions = ["png", "jpg", "jpeg", "gif", "webp"]
        if type.hasPrefix("image/") || imageExtensions.contains(url.pathExtension.lowercased()) {
            throw ManualCacheError.unsupported("This maker guide is an image. Open it online instead.")
        }
        let isPDF = type.contains("pdf") || data.starts(with: Data("%PDF".utf8))
        if isPDF {
            guard let document = PDFDocument(data: data), let text = document.string else {
                throw ManualCacheError.unsupported("The maker's PDF could not be read.")
            }
            return normalized(text)
        }

        let prefix = String(decoding: data.prefix(512), as: UTF8.self)
        let isHTML = type.contains("html") || prefix.localizedCaseInsensitiveContains("<html")
        if isHTML {
            let options: [NSAttributedString.DocumentReadingOptionKey: Any] = [
                .documentType: NSAttributedString.DocumentType.html,
                .characterEncoding: String.Encoding.utf8.rawValue,
            ]
            if let attributed = try? NSAttributedString(data: data, options: options, documentAttributes: nil) {
                return normalized(attributed.string)
            }
            throw ManualCacheError.unsupported("The maker's HTML guide could not be read.")
        }

        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        guard !text.isEmpty else {
            throw ManualCacheError.unsupported("The maker's guide is not a readable text, HTML or PDF file.")
        }
        return normalized(text)
    }

    private nonisolated static func normalized(_ text: String) -> String {
        let lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
        var output: [String] = []
        var blank = false
        for line in lines {
            if line.isEmpty {
                if !blank && !output.isEmpty { output.append("") }
                blank = true
            } else {
                output.append(line)
                blank = false
            }
        }
        return String(output.joined(separator: "\n").prefix(600_000))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum ManualCacheError: LocalizedError {
    case noGuide
    case tooLarge
    case empty
    case unsupported(String)
    case downloadFailed(String)

    var errorDescription: String? {
        switch self {
        case .noGuide:
            return "This firmware does not list a maker guide."
        case .tooLarge:
            return "The maker's guide is too large to cache."
        case .empty:
            return "The maker's guide was empty."
        case .unsupported(let message), .downloadFailed(let message):
            return message
        }
    }
}
