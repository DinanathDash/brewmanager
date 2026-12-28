import DroppyKit
import Foundation

private enum BrewMCPToolError: LocalizedError {
    case unknownTool(String)
    case invalidArguments(String)
    case operationFailed(String)

    var errorDescription: String? {
        switch self {
        case .unknownTool(let name):
            return "Unknown Brew Manager MCP tool: \(name)."
        case .invalidArguments(let reason):
            return reason
        case .operationFailed(let reason):
            return reason
        }
    }
}

extension BrewmanagerDroplet: MCPToolProviding {
    public var mcpTools: [DropletMCPTool] {
        [
            DropletMCPTool(
                name: "list_installed",
                title: "List installed packages",
                summary: "Returns installed Homebrew formulae and casks as JSON. Optional arguments: {\"filter\": \"git\", \"kind\": \"formula\"|\"cask\"|\"all\"}.",
                inputSchemaJSON: #"{"type":"object","properties":{"filter":{"type":"string"},"kind":{"type":"string","enum":["all","formula","cask"]}}}"#
            ),
            DropletMCPTool(
                name: "list_outdated",
                title: "List outdated packages",
                summary: "Returns Homebrew packages with pending updates as JSON. Optional arguments: {\"refresh\": true}.",
                inputSchemaJSON: #"{"type":"object","properties":{"refresh":{"type":"boolean"}}}"#
            ),
            DropletMCPTool(
                name: "package_info",
                title: "Get Homebrew package info",
                summary: "Fetches version, description, license, tap, dependencies, and caveats for a Homebrew formula or cask. Takes {\"name\": \"git\", \"is_cask\": false}.",
                inputSchemaJSON: #"{"type":"object","properties":{"name":{"type":"string"},"is_cask":{"type":"boolean"}},"required":["name"]}"#
            ),
            DropletMCPTool(
                name: "search_packages",
                title: "Search Homebrew packages",
                summary: "Searches Homebrew formulae and casks matching a query. Takes {\"query\": \"ripgrep\"}.",
                inputSchemaJSON: #"{"type":"object","properties":{"query":{"type":"string"}},"required":["query"]}"#
            ),
            DropletMCPTool(
                name: "refresh_packages",
                title: "Refresh Homebrew status",
                summary: "Refreshes installed and outdated Homebrew package lists and returns summary counts as JSON.",
                inputSchemaJSON: #"{"type":"object"}"#
            ),
            DropletMCPTool(
                name: "upgrade_package",
                title: "Upgrade Homebrew package",
                summary: "Upgrades an outdated Homebrew formula or cask. Takes {\"name\": \"git\", \"is_cask\": false}.",
                inputSchemaJSON: #"{"type":"object","properties":{"name":{"type":"string"},"is_cask":{"type":"boolean"}},"required":["name"]}"#,
                isDestructive: true
            ),
            DropletMCPTool(
                name: "uninstall_package",
                title: "Uninstall Homebrew package",
                summary: "Uninstalls an installed Homebrew formula or cask. Takes {\"name\": \"wget\", \"is_cask\": false}.",
                inputSchemaJSON: #"{"type":"object","properties":{"name":{"type":"string"},"is_cask":{"type":"boolean"}},"required":["name"]}"#,
                isDestructive: true
            )
        ]
    }

    public func performMCPTool(named name: String, argumentsJSON: String) async throws -> String {
        let args = try parseJSONArguments(argumentsJSON)

        switch name {
        case "list_installed":
            if !state.hasRefreshed {
                await state.refreshIfNeeded()
            }
            let filter = (args["filter"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let kind = (args["kind"] as? String)?.lowercased() ?? "all"
            let outdatedIDs = Set(state.outdatedPackages.map(\.id))

            let filtered = state.installedPackages.filter { pkg in
                switch kind {
                case "formula":
                    if pkg.isCask { return false }
                case "cask":
                    if !pkg.isCask { return false }
                default:
                    break
                }
                guard !filter.isEmpty else { return true }
                return pkg.name.localizedCaseInsensitiveContains(filter)
                    || (pkg.desc?.localizedCaseInsensitiveContains(filter) ?? false)
            }

            let payload: [[String: Any]] = filtered.prefix(200).map { pkg in
                [
                    "name": pkg.name,
                    "kind": pkg.isCask ? "cask" : "formula",
                    "version": pkg.installed?.first?.version ?? pkg.version ?? "",
                    "outdated": outdatedIDs.contains(pkg.id),
                    "description": pkg.desc ?? ""
                ]
            }
            return try encodeJSON(payload)

        case "list_outdated":
            let shouldRefresh = (args["refresh"] as? Bool) ?? false
            if shouldRefresh {
                await state.refresh()
            } else if !state.hasRefreshed {
                await state.refreshIfNeeded()
            }
            let payload: [[String: Any]] = state.outdatedPackages.map { pkg in
                [
                    "name": pkg.name,
                    "kind": pkg.isCask ? "cask" : "formula",
                    "installed_versions": pkg.installedVersions,
                    "current_version": pkg.currentVersion
                ]
            }
            return try encodeJSON(payload)

        case "package_info":
            let pkgName = try validatedToken(args["name"] as? String, label: "package name")
            let isCask = resolveIsCask(name: pkgName, explicit: args["is_cask"] as? Bool)
            let detail = try await state.fetchPackageDetailSnapshot(name: pkgName, isCask: isCask)
            let payload: [String: Any] = [
                "name": detail.name,
                "display_name": detail.displayName,
                "kind": detail.isCask ? "cask" : "formula",
                "tap": detail.tap,
                "description": detail.desc ?? "",
                "homepage": detail.homepage ?? "",
                "license": detail.license ?? "",
                "current_version": detail.currentVersion,
                "installed_versions": detail.installedVersions,
                "is_installed": detail.isInstalled,
                "is_outdated": detail.isOutdated,
                "dependencies": detail.dependencies,
                "dependents": detail.dependents,
                "caveats": detail.caveats ?? ""
            ]
            return try encodeJSON(payload)

        case "search_packages":
            let query = try validatedQuery(args["query"] as? String)
            let matches = try await state.searchPackagesInline(query: query)
            let payload: [[String: Any]] = matches.prefix(25).map { pkg in
                [
                    "name": pkg.name,
                    "kind": pkg.isCask ? "cask" : "formula",
                    "description": pkg.description ?? ""
                ]
            }
            return try encodeJSON(payload)

        case "refresh_packages":
            await state.refresh()
            if let errorMessage = state.errorMessage {
                throw BrewMCPToolError.operationFailed(errorMessage)
            }
            let payload: [String: Any] = [
                "version": state.version,
                "installed_count": state.installedPackages.count,
                "outdated_count": state.outdatedPackages.count
            ]
            return try encodeJSON(payload)

        case "upgrade_package":
            let pkgName = try validatedToken(args["name"] as? String, label: "package name")
            let isCask = resolveIsCask(name: pkgName, explicit: args["is_cask"] as? Bool)
            let ok = await state.upgrade(name: pkgName, isCask: isCask)
            if !ok {
                throw BrewMCPToolError.operationFailed(state.errorMessage ?? "Failed to upgrade \(pkgName).")
            }
            return try encodeJSON(["status": "upgraded", "name": pkgName, "kind": isCask ? "cask" : "formula"])

        case "uninstall_package":
            let pkgName = try validatedToken(args["name"] as? String, label: "package name")
            let isCask = resolveIsCask(name: pkgName, explicit: args["is_cask"] as? Bool)
            let ok = await state.uninstall(name: pkgName, isCask: isCask)
            if !ok {
                throw BrewMCPToolError.operationFailed(state.errorMessage ?? "Failed to uninstall \(pkgName).")
            }
            return try encodeJSON(["status": "uninstalled", "name": pkgName, "kind": isCask ? "cask" : "formula"])

        default:
            throw BrewMCPToolError.unknownTool(name)
        }
    }

    // MARK: - Helpers

    private func resolveIsCask(name: String, explicit: Bool?) -> Bool {
        if let explicit { return explicit }
        if let installed = state.installedPackages.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            return installed.isCask
        }
        if let outdated = state.outdatedPackages.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            return outdated.isCask
        }
        return false
    }

    private func parseJSONArguments(_ json: String) throws -> [String: Any] {
        let trimmed = json.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return [:] }
        guard let data = trimmed.data(using: .utf8),
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BrewMCPToolError.invalidArguments("Arguments must be a JSON object.")
        }
        return object
    }

    private func encodeJSON(_ value: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    private func validatedToken(_ raw: String?, label: String) throws -> String {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // Reject leading dashes (flag injection) and unexpected characters.
        let pattern = #"^[A-Za-z0-9][A-Za-z0-9._@+-]*(?:/[A-Za-z0-9._@+-]+){0,2}$"#
        guard !trimmed.isEmpty,
              trimmed.count <= 128,
              trimmed.range(of: pattern, options: .regularExpression) != nil else {
            throw BrewMCPToolError.invalidArguments("Invalid \(label). Provide a valid Homebrew formula or cask token.")
        }
        return trimmed
    }

    private func validatedQuery(_ raw: String?) throws -> String {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty,
              trimmed.count <= 128,
              !trimmed.hasPrefix("-") else {
            throw BrewMCPToolError.invalidArguments("Provide a non-empty search query that does not start with '-'.")
        }
        return trimmed
    }
}
