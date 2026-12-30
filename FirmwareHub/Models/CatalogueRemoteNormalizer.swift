import Foundation

/// Converts The Firmware Hub's raw `catalog.json` into the app's normalized
/// catalogue model. This is the same normalization the build script applies,
/// kept in Swift so a user-triggered refresh can be local and auditable.
enum CatalogueRemoteNormalizer {
    static let hub = "https://thefirmwarehub.com/"
    static let catalogURL = hub + "catalog.json"

    static func normalize(_ data: Data, snapshotOverride: String? = nil) throws -> (catalogue: Catalogue, normalizedJSON: Data) {
        let root: [String: Any]
        do {
            root = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        } catch {
            throw CatalogueError.invalidCatalogue("The hub's JSON could not be parsed: \(error.localizedDescription)")
        }
        guard let rawFirmwares = root["firmwares"] as? [[String: Any]] else {
            throw CatalogueError.invalidCatalogue("The hub's JSON has no firmwares array.")
        }

        let rawUpdated = text(root["updated"])
        guard let snapshotDate = datePrefix(rawUpdated) ?? snapshotOverride else {
            throw CatalogueError.invalidCatalogue("The hub's JSON has no readable updated date.")
        }
        let source: [String: Any] = [
            "name": "The Firmware Hub",
            "url": hub,
            "catalogURL": catalogURL,
            "license": text(root["license"], defaultValue: "CC-BY-4.0"),
            "attribution": "Firmware list: The Firmware Hub – https://thefirmwarehub.com",
            "note": "Catalogue refreshed from The Firmware Hub. Card texts and pictures belong to their makers; each firmware links to its maker and repository.",
            "readAtMost": "once a day",
        ]

        let rawDevices = root["devices"] as? [String: Any] ?? [:]
        var devices: [String: Any] = [:]
        for (key, value) in rawDevices {
            guard let value = value as? [String: Any] else { continue }
            devices[key] = [
                "name": text(value["name"]),
                "maker": text(value["maker"]),
            ]
        }

        let rawStock = root["stock"] as? [String: Any]
        var stock: [String: Any]?
        if let rawStock, !text(rawStock["pkg"]).isEmpty {
            let package = text(rawStock["pkg"])
            stock = [
                "name": "Official FM-1 firmware",
                "version": text(rawStock["version"], defaultValue: "V15"),
                "product": text(rawStock["product"], defaultValue: "FM-1_015"),
                "file": (package as NSString).lastPathComponent,
                "sha256": text(rawStock["sha256"]),
                "size": integer(rawStock["size"]),
                "license": "Apache-2.0",
                "sourceURL": text(rawStock["source"]),
                "note": "M-VAVE's own V15. The digest pins every byte.",
            ]
        }

        var firmwares: [[String: Any]] = []
        firmwares.reserveCapacity(rawFirmwares.count)
        for (index, raw) in rawFirmwares.enumerated() {
            let kinds = kindsOf(raw)
            let loader = text(raw["loader"])
            let externalInstall = boolean(raw["externalInstall"]) || boolean(raw["linkOnly"])
            let installer = text(raw["install"])
            let policy: String
            let installNote: String
            if loader == "mvave" {
                policy = "maker"
                installNote = "Built with M-VAVE's SDK. Use M-VAVE's own Workbench; installing the mirrored package here is experimental."
            } else if externalInstall {
                policy = "maker"
                installNote = "Its maker publishes a dedicated installer. Installing the mirrored package here is experimental."
            } else if !installer.isEmpty {
                policy = "maker"
                installNote = "The maker publishes a dedicated installer."
            } else {
                policy = "standard"
                installNote = ""
            }
            let package = text(raw["pkg"])
            let packageFile = package.isEmpty ? "" : (package as NSString).lastPathComponent
            let repo = text(raw["repo"])
            let repoURL = repo.isEmpty ? "" : "https://github.com/\(repo)"
            let sourceURL = text(raw["source"]).isEmpty ? repoURL : text(raw["source"])
            let release = text(raw["release"])
            let site = text(raw["site"])
            let lic = text(raw["lic"])
            let kind = kinds.first ?? "other"

            let firmware: [String: Any] = [
                "order": index,
                "id": text(raw["id"]),
                "name": text(raw["name"]),
                "author": text(raw["author"]),
                "repo": repo,
                "repoURL": repoURL,
                "kind": kind,
                "kinds": kinds,
                "what": text(raw["what"]),
                "version": text(raw["version"]),
                "date": text(raw["date"]),
                "published": text(raw["published"]),
                "added": text(raw["added"]),
                "lic": lic.isEmpty ? "Not stated" : lic,
                "openSource": !lic.isEmpty,
                "product": text(raw["product"]),
                "ident": text(raw["ident"]),
                "size": integer(raw["size"]),
                "sha256": text(raw["sha256"]),
                "packageFile": packageFile,
                "packageURL": package.isEmpty ? "" : absolute(package),
                "siteURL": site,
                "releaseURL": release.isEmpty ? site : release,
                "sourceURL": sourceURL,
                "installerURL": installer,
                "editorURL": text(raw["editor"]),
                "playURL": text(raw["play"]),
                "videoURL": text(raw["video"]),
                "manualURL": text(raw["cheat"]),
                "talkURL": text(raw["talk"]),
                "cardURL": text(raw["card"]).isEmpty ? "" : absolute(text(raw["card"])),
                "color": text(raw["color"]),
                "beta": boolean(raw["beta"]),
                "chip": text(raw["chip"], defaultValue: "any"),
                "loader": loader,
                "installPolicy": policy,
                "installNote": installNote,
                "requiresMbootloader": boolean(raw["requiresMbootloader"]),
                "devices": (raw["devices"] as? [Any] ?? []).compactMap { text($0) }.filter { !$0.isEmpty },
                "stars": integer(raw["stars"]),
                "installs": integer(raw["installs"]),
                "installs7": integer(raw["installs7"]),
                "commits": integer(raw["commits"]),
                "flags": ["vintage", "ambient", "generative"].filter { boolean(raw[$0]) },
                "notice": text(raw["notice"]),
            ]
            firmwares.append(firmware)
        }

        var seenIDs = Set<String>()
        for firmware in firmwares {
            let id = firmware["id"] as? String ?? ""
            guard !id.isEmpty, seenIDs.insert(id).inserted else {
                throw CatalogueError.invalidCatalogue("The hub's catalogue has a blank or duplicate firmware id: “\(id)”.")
            }
        }

        var rootObject: [String: Any] = [
            "schema": 2,
            "snapshotDate": snapshotDate,
            "catalogUpdated": rawUpdated,
            "source": source,
            "devices": devices,
            "firmwares": firmwares,
        ]
        if let stock { rootObject["stock"] = stock }

        let normalized = try JSONSerialization.data(withJSONObject: rootObject, options: [.sortedKeys])
        let catalogue = try JSONDecoder().decode(Catalogue.self, from: normalized)
        return (catalogue, normalized)
    }

    private static func kindsOf(_ raw: [String: Any]) -> [String] {
        if let list = raw["kind"] as? [Any] {
            let kinds = list.compactMap { text($0) }.filter { !$0.isEmpty }
            return kinds.isEmpty ? ["other"] : kinds
        }
        let kind = text(raw["kind"])
        return kind.isEmpty ? ["other"] : [kind]
    }

    private static func text(_ value: Any?, defaultValue: String = "") -> String {
        if let value = value as? String { return value.trimmingCharacters(in: .whitespacesAndNewlines) }
        return defaultValue
    }

    private static func integer(_ value: Any?) -> Int {
        if let value = value as? Int { return value }
        if let value = value as? NSNumber { return value.intValue }
        if let value = value as? String { return Int(value) ?? 0 }
        return 0
    }

    private static func boolean(_ value: Any?) -> Bool {
        if let value = value as? Bool { return value }
        if let value = value as? NSNumber { return value.boolValue }
        if let value = value as? String { return ["1", "true", "yes"].contains(value.lowercased()) }
        return false
    }

    private static func absolute(_ value: String) -> String {
        if value.hasPrefix("http://") || value.hasPrefix("https://") { return value }
        return hub + value.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private static func datePrefix(_ value: String) -> String? {
        guard value.count >= 10 else { return nil }
        let prefix = String(value.prefix(10))
        let parts = prefix.split(separator: "-")
        guard parts.count == 3, Int(parts[0]) != nil, Int(parts[1]) != nil, Int(parts[2]) != nil else {
            return nil
        }
        return prefix
    }

    private static func today() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
}
