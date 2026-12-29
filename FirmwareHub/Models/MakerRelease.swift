import Foundation

extension Firmware {
    /// A page the user can open when the app cannot resolve an asset.
    var makerReleasePage: URL? {
        if let url = URL(string: releaseURL), !Self.isHubHost(url.host) {
            return url
        }
        if let url = URL(string: repoURL), !Self.isHubHost(url.host) {
            return url
        }
        return nil
    }

    var githubRepository: String? {
        guard let url = URL(string: repoURL),
              let host = url.host?.lowercased(),
              host == "github.com" || host == "www.github.com" else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard parts.count >= 2 else { return nil }
        var repo = parts[1]
        if repo.hasSuffix(".git") { repo = String(repo.dropLast(4)) }
        guard !parts[0].isEmpty, !repo.isEmpty else { return nil }
        return "\(parts[0])/\(repo)"
    }

    var githubReleaseTag: String? {
        guard let range = releaseURL.range(of: "/releases/tag/") else { return nil }
        let tag = String(releaseURL[range.upperBound...])
            .split(separator: "?", maxSplits: 1).first
            .map(String.init) ?? ""
        return tag.isEmpty ? nil : tag
    }

    /// True when the app can resolve this package from a maker GitHub release
    /// page. Non-GitHub makers are linked out rather than guessed.
    var hasResolvableMakerRelease: Bool {
        githubRepository != nil && githubReleaseTag != nil
    }

    private static func isHubHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        return host == "thefirmwarehub.com" || host.hasSuffix(".thefirmwarehub.com")
    }
}
