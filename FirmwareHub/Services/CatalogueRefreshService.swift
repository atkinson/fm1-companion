import Foundation

enum CatalogueRefreshError: LocalizedError {
    case invalidURL(String)
    case httpStatus(Int)
    case emptyResponse
    case writeFailed(Error)

    var errorDescription: String? {
        switch self {
        case .invalidURL(let value):
            return "The catalogue URL is not valid: \(value)"
        case .httpStatus(let code):
            return "The Firmware Hub answered HTTP \(code)."
        case .emptyResponse:
            return "The Firmware Hub returned an empty catalogue."
        case .writeFailed(let error):
            return "The refreshed catalogue could not be saved: \(error.localizedDescription)"
        }
    }
}

enum CatalogueRefreshService {
    /// The hub asks for an identifying User-Agent and at most one catalogue read
    /// a day. The daily gate is enforced by AppModel before this is called.
    static func fetch(
        source: CatalogueSource,
        appVersion: String
    ) async throws -> (catalogue: Catalogue, normalizedJSON: Data) {
        guard let url = URL(string: source.catalogURL) else {
            throw CatalogueRefreshError.invalidURL(source.catalogURL)
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("FM-1 Companion/\(appVersion) (macOS; catalogue refresh)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw CatalogueRefreshError.httpStatus(http.statusCode)
        }
        guard !data.isEmpty else { throw CatalogueRefreshError.emptyResponse }
        return try CatalogueRemoteNormalizer.normalize(data)
    }
}
