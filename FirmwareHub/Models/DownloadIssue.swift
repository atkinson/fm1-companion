import Foundation

/// A failed download that the user can act on. Stored separately from the
/// pending queue so it survives relaunches and can be reviewed later.
struct DownloadIssue: Codable, Identifiable, Equatable, Sendable {
    let firmwareID: String
    let name: String
    let version: String
    let message: String
    let releasePage: String
    let attemptedAt: Date

    var id: String { firmwareID }
    var releaseURL: URL? { URL(string: releasePage) }
}
