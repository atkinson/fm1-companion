import Foundation

/// Decides whether a failed download is worth trying again. Permanent errors
/// (no maker release, no matching asset, HTTP 404) are surfaced and removed from
/// the pending set; transient errors stay queued and are retried automatically.
enum DownloadRetryPolicy {
    static let immediateAttempts = 2
    static let initialRetryDelaySeconds = 15
    static let maximumRetryDelaySeconds = 120

    static func shouldRetry(_ error: Error) -> Bool {
        if error is CancellationError { return false }

        // Integrity failures are permanent: retrying cannot make a corrupted
        // download match the catalogue digest.
        if error is FirmwarePackageError { return false }

        if let error = error as? PackageStoreError {
            switch error {
            case .noMakerRelease:
                return false
            case .httpStatus(let code, _):
                return code == 408 || code == 425 || code == 429 || (500..<600).contains(code)
            }
        }

        if let error = error as? PackageReleaseError {
            switch error {
            case .noGitHubRelease, .noMatchingAsset:
                return false
            case .releasePageUnavailable(let message):
                // A missing or gone release page will not heal by retrying.
                // Server errors, rate limits and timeouts still can.
                return !message.contains("HTTP 404") && !message.contains("HTTP 410")
            }
        }

        if let error = error as? URLError {
            switch error.code {
            case .badURL, .unsupportedURL, .cancelled:
                return false
            default:
                return true
            }
        }

        return true
    }
}
