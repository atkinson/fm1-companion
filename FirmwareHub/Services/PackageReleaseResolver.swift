import Foundation

enum PackageReleaseError: LocalizedError {
    case noGitHubRelease
    case releasePageUnavailable(String)
    case noMatchingAsset(expected: String, available: [String], releasePage: String)

    var errorDescription: String? {
        switch self {
        case .noGitHubRelease:
            return "The maker has no GitHub release page to resolve the package from."
        case .releasePageUnavailable(let message):
            return "The maker's release page could not be read: \(message)"
        case .noMatchingAsset(let expected, let available, let page):
            let assets = available.isEmpty ? "no .fwsc assets were listed" : "listed: \(available.joined(separator: ", "))"
            return "No release asset had SHA-256 \(expected) (\(assets)). Open the maker's release page: \(page)"
        }
    }
}

/// Resolves a package from the maker's GitHub release page.
///
/// This is intentionally a single source with a hard contract: the release page
/// must list a `.fwsc` asset whose `sha256:` digest exactly equals the
/// catalogue's digest. There is no URL-name guess, API retry or "try the next
/// thing" path; a mismatch is a user-visible error.
enum PackageReleaseResolver {
    private struct HTMLAsset {
        let url: URL
        let sha256: String
    }

    static func resolve(_ firmware: Firmware) async throws -> URL? {
        guard let repo = firmware.githubRepository,
              let tag = firmware.githubReleaseTag else {
            return nil
        }
        let cacheKey = "makerReleaseAsset.v2.\(repo)@\(tag)|\(firmware.sha256.lowercased())"
        if let cached = UserDefaults.standard.string(forKey: cacheKey), let url = URL(string: cached) {
            return url
        }

        let encodedRepo = repo.split(separator: "/").map { percent(String($0)) }.joined(separator: "/")
        let encodedTag = percent(tag)
        guard let pageURL = URL(string: "https://github.com/\(encodedRepo)/releases/expanded_assets/\(encodedTag)") else {
            throw PackageReleaseError.noGitHubRelease
        }
        var request = URLRequest(url: pageURL)
        request.timeoutInterval = 30
        request.setValue("FM-1 Companion/1.0 (macOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("text/html", forHTTPHeaderField: "Accept")

        let data: Data
        do {
            let (body, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw PackageReleaseError.releasePageUnavailable("HTTP \(http.statusCode) from \(pageURL.absoluteString)")
            }
            data = body
        } catch let error as PackageReleaseError {
            throw error
        } catch {
            throw PackageReleaseError.releasePageUnavailable(error.localizedDescription)
        }

        let assets = try parseAssets(from: data, pageURL: pageURL)
        guard let exact = assets.first(where: { $0.sha256 == firmware.sha256.lowercased() }) else {
            throw PackageReleaseError.noMatchingAsset(
                expected: firmware.sha256.lowercased(),
                available: assets.map { $0.url.lastPathComponent },
                releasePage: firmware.makerReleasePage?.absoluteString ?? pageURL.absoluteString
            )
        }
        UserDefaults.standard.set(exact.url.absoluteString, forKey: cacheKey)
        return exact.url
    }

    /// Parses the release-assets fragment. GitHub shows a `sha256:` digest next
    /// to each asset; that digest is the only selection key we accept.
    static func parseAssets(from data: Data, pageURL: URL) throws -> [(url: URL, sha256: String)] {
        guard let html = String(data: data, encoding: .utf8) else {
            throw PackageReleaseError.releasePageUnavailable("the page was not UTF-8")
        }
        let pattern = #"href="([^"]+\.fwsc)"([\s\S]*?)(?=href="[^"]+\.fwsc"|$)"#
        let regex = try NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        let digestRegex = try NSRegularExpression(pattern: #"sha256:([0-9a-fA-F]{64})"#)
        let ns = html as NSString
        var assets: [HTMLAsset] = []
        var seen = Set<String>()
        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            guard match.numberOfRanges > 2 else { continue }
            let href = ns.substring(with: match.range(at: 1))
            let block = ns.substring(with: match.range(at: 2))
            guard let digest = digestRegex.firstMatch(in: block, range: NSRange(location: 0, length: (block as NSString).length)),
                  digest.numberOfRanges > 1 else {
                continue
            }
            let blockNS = block as NSString
            let sha = blockNS.substring(with: digest.range(at: 1)).lowercased()
            let absolute = href.hasPrefix("http") ? href : "https://github.com" + href
            if let url = URL(string: absolute), seen.insert(url.absoluteString).inserted {
                assets.append(HTMLAsset(url: url, sha256: sha))
            }
        }
        return assets.map { ($0.url, $0.sha256) }
    }

    private static func percent(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
    }
}
