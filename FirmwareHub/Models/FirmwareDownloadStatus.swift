import Foundation

/// The download state a user needs to see on a firmware row. This is a
/// presentation summary, not another downloader: it combines the local package
/// store with the pending-download scheduler.
enum FirmwareDownloadStatus: Equatable, Sendable {
    case bundled
    case downloaded
    case imported
    case notDownloaded
    case pending
    case downloading
    case failed(String)

    var title: String {
        switch self {
        case .bundled: return "Bundled"
        case .downloaded: return "On this Mac"
        case .imported: return "Imported"
        case .notDownloaded: return "Not Downloaded"
        case .pending: return "Download Pending"
        case .downloading: return "Downloading…"
        case .failed: return "Download Failed"
        }
    }

    var icon: String {
        switch self {
        case .bundled: return "internaldrive.fill"
        case .downloaded: return "checkmark.circle.fill"
        case .imported: return "tray.and.arrow.down.fill"
        case .notDownloaded: return "arrow.down.circle"
        case .pending: return "clock.fill"
        case .downloading: return "arrow.down.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    var help: String? {
        switch self {
        case .failed(let message): return message
        case .pending: return "Waiting for the current download to finish."
        case .notDownloaded: return "Download this package to install it offline."
        case .downloading: return "Downloading from the maker."
        default: return nil
        }
    }

    var needsAttention: Bool {
        if case .failed = self { return true }
        return false
    }

    var isDownloading: Bool {
        if case .downloading = self { return true }
        return false
    }
}
