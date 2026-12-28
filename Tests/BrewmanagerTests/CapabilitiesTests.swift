import Foundation
import Testing
import DroppyKit
import DroppyKitHarness
@testable import Brewmanager

extension BrewmanagerRuntimeSuite {
@MainActor
@Suite("Command Center, Thunderstorm, and MCP Capabilities")
struct CapabilitiesTests {
    private func makeInstalled(name: String, desc: String? = nil, version: String = "1.0.0", isCask: Bool = false) -> InstalledPackage {
        let json = """
        {
            "\(isCask ? "token" : "name")": "\(name)",
            "version": "\(version)",
            "desc": \(desc.map { "\"\($0)\"" } ?? "null")
        }
        """
        var pkg = try! JSONDecoder().decode(InstalledPackage.self, from: Data(json.utf8))
        pkg.isCask = isCask
        return pkg
    }

    private func makeOutdated(name: String, installed: String, current: String, isCask: Bool = false) -> OutdatedPackage {
        let json = """
        {
            "\(isCask ? "token" : "name")": "\(name)",
            "installed_versions": ["\(installed)"],
            "current_version": "\(current)"
        }
        """
        var pkg = try! JSONDecoder().decode(OutdatedPackage.self, from: Data(json.utf8))
        pkg.isCask = isCask
        return pkg
    }

    // MARK: - Command Center

    @Test("Command Center tile descriptor and live status publisher")
    func commandCenterTileDescriptor() {
        let droplet = BrewmanagerDroplet()
        let tiles = droplet.commandCenterTiles
        #expect(tiles.count == 1)

        guard let tile = tiles.first else {
            Issue.record("Missing command center tile descriptor")
            return
        }

        #expect(tile.id == DropletCommandCenterTileID("brew-updates"))
        #expect(tile.title == "Brew Manager")
        #expect(tile.systemImage == "shippingbox.fill")
        #expect(tile.supportedSizes == [.small, .wide, .large])
        #expect(tile.defaultSize == .wide)
        #expect(tile.supportsIslandCompact == true)
        #expect(tile.supportsDetailPopover == true)

        var received: [DropletCommandCenterLiveStatus?] = []
        let cancellable = droplet.commandCenterLiveStatus.sink { received.append($0) }
        defer { cancellable.cancel() }
        #expect(received.count == 1)
        #expect(received.first ?? nil == nil)
    }

    // MARK: - Thunderstorm

    @Test("Thunderstorm commands and slash commands reflect outdated state")
    func thunderstormCommandsMetadata() {
        let droplet = BrewmanagerDroplet()

        #expect(droplet.thunderstormCommands.count == 3)
        #expect(droplet.thunderstormCommands.first?.subtitle == "Run brew upgrade across installed packages")

        droplet.state.outdatedPackages = [makeOutdated(name: "git", installed: "2.45.0", current: "2.47.0")]
        #expect(droplet.thunderstormCommands.first?.subtitle == "1 outdated package ready to upgrade")

        droplet.state.outdatedPackages.append(makeOutdated(name: "node", installed: "22.0.0", current: "22.1.0"))
        #expect(droplet.thunderstormCommands.first?.subtitle == "2 outdated packages ready to upgrade")

        let slash = droplet.thunderstormSlashCommands
        #expect(slash.count == 1)
        #expect(slash.first?.command == "brew")
        #expect(slash.first?.availableInAI == true)
    }

    @Test("Thunderstorm search handles empty, scoped, local ranking, and remote fallback")
    func thunderstormSearchRankingAndRemote() async throws {
        let fakeBrew = try FakeBrewCLI(
            outdatedJSON: #"{"formulae":[{"name":"git","installed_versions":["2.45.0"],"current_version":"2.47.0"}],"casks":[]}"#,
            installedJSON: #"{"formulae":[{"name":"git","installed":[{"version":"2.45.0"}],"version":"2.45.0","desc":"Distributed revision control"},{"name":"git-lfs","installed":[{"version":"3.5.0"}],"version":"3.5.0","desc":"Git extension for large files"}],"casks":[{"token":"raycast","version":"1.90.0","desc":"Control your tools"}]}"#,
            searchOutput: "==> Formulae\ngitui: Blazing fast terminal-ui for git\n==> Casks\ngitkraken: Git GUI client\n"
        )
        defer { fakeBrew.cleanup() }

        let (host, _) = makeHarnessEnvironment()
        host.preferences.setValue(fakeBrew.executableURL.path, forKey: "brewExecutablePath")

        let droplet = BrewmanagerDroplet()
        try droplet.activate(host: host)
        defer { droplet.deactivate() }

        // Empty query unscoped returns nothing
        let emptyUnscoped = await droplet.searchThunderstorm(
            query: "",
            context: DropletThunderstormSearchContext(rawQuery: "", activeScope: nil, maxResults: 10)
        )
        #expect(emptyUnscoped.isEmpty)

        // Empty query scoped under /brew refreshes and surfaces outdated first, then installed
        let emptyScoped = await droplet.searchThunderstorm(
            query: "",
            context: DropletThunderstormSearchContext(rawQuery: "", activeScope: "brew", maxResults: 10)
        )
        #expect(emptyScoped.first?.id == "pkg:formula:git")
        #expect(emptyScoped.contains(where: { $0.id == "pkg:cask:raycast" }))

        // Ranked search for "git": exact match `git` > prefix `git-lfs` > remote `gitui`/`gitkraken`
        let ranked = await droplet.searchThunderstorm(
            query: "git",
            context: DropletThunderstormSearchContext(rawQuery: "git", activeScope: nil, maxResults: 10)
        )
        #expect(ranked.first?.id == "pkg:formula:git")
        #expect(ranked.contains(where: { $0.id == "pkg:formula:git-lfs" }))
        #expect(ranked.contains(where: { $0.id == "pkg:formula:gitui" && $0.badges.contains("Discover") }))
        #expect(ranked.contains(where: { $0.id == "pkg:cask:gitkraken" && $0.badges.contains("Cask") }))
    }

    @Test("Thunderstorm previews, Cmd+K actions, and fallback actions")
    func thunderstormPreviewsAndActions() async throws {
        let fakeBrew = try FakeBrewCLI(
            outdatedJSON: #"{"formulae":[{"name":"git","installed_versions":["2.45.0"],"current_version":"2.47.0"}],"casks":[]}"#,
            installedJSON: #"{"formulae":[{"name":"git","installed":[{"version":"2.45.0"}],"version":"2.45.0"},{"name":"wget","installed":[{"version":"1.25.0"}],"version":"1.25.0"}],"casks":[]}"#
        )
        defer { fakeBrew.cleanup() }

        let (host, _) = makeHarnessEnvironment()
        host.preferences.setValue(fakeBrew.executableURL.path, forKey: "brewExecutablePath")

        let droplet = BrewmanagerDroplet()
        try droplet.activate(host: host)
        defer { droplet.deactivate() }
        await droplet.state.refresh()

        droplet.state.setCachedPackageDetail(
            PackageDetail(
                name: "wget",
                displayName: "wget",
                isCask: false,
                tap: "homebrew/core",
                desc: "Downloader",
                homepage: "https://gnu.org/software/wget",
                license: "GPL-3.0",
                currentVersion: "1.25.0",
                installedVersions: ["1.25.0"],
                isOutdated: false,
                isInstalled: true,
                dependencies: [],
                buildDependencies: [],
                dependents: [],
                caveats: nil,
                conflictsWith: [],
                autoUpdates: nil,
                installedOn: nil,
                installedReason: nil,
                installedSize: nil
            )
        )

        // Previews
        let previewCtx = DropletThunderstormPreviewContext(query: "git", resultID: "pkg:formula:git")
        #expect(droplet.makeThunderstormPreview(for: "cmd:update-all", context: previewCtx) != nil)
        #expect(droplet.makeThunderstormPreview(for: "pkg:formula:git", context: previewCtx) != nil)
        #expect(droplet.makeThunderstormPreview(for: "invalid-id", context: previewCtx) == nil)

        // Actions for outdated package
        let outdatedActions = droplet.thunderstormActions(for: "pkg:formula:git").map(\.id)
        #expect(outdatedActions.contains("upgrade"))
        #expect(outdatedActions.contains("uninstall"))
        #expect(outdatedActions.contains("copy-command"))
        #expect(outdatedActions.contains("open-settings"))

        // Actions for up-to-date installed package with cached homepage
        let installedActions = droplet.thunderstormActions(for: "pkg:formula:wget").map(\.id)
        #expect(!installedActions.contains("upgrade"))
        #expect(!installedActions.contains("install"))
        #expect(installedActions.contains("open-homepage"))
        #expect(installedActions.contains("uninstall"))

        // Actions for uninstalled cask
        let uninstalledActions = droplet.thunderstormActions(for: "pkg:cask:raycast").map(\.id)
        #expect(uninstalledActions.contains("install"))
        #expect(!uninstalledActions.contains("uninstall"))

        // Fallback actions
        #expect(droplet.thunderstormFallbackActions(for: "   ").isEmpty)
        let fallback = droplet.thunderstormFallbackActions(for: "ffmpeg")
        #expect(fallback.first?.id == "fallback-discover")

        // Action execution outcomes
        let actionCtx = DropletThunderstormActionContext(query: "ffmpeg")
        if case .copy(let cmd) = await droplet.performThunderstormAction(resultID: "pkg:cask:raycast", actionID: "copy-command", context: actionCtx) {
            #expect(cmd == "brew install --cask raycast")
        } else {
            Issue.record("Expected .copy outcome for cask copy-command")
        }

        if case .openSettings(let pageID) = await droplet.performThunderstormAction(resultID: "pkg:formula:git", actionID: "open-settings", context: actionCtx) {
            #expect(pageID == "package-git")
        } else {
            Issue.record("Expected .openSettings outcome")
        }

        if case .dismiss = await droplet.performThunderstormAction(resultID: "pkg:formula:wget", actionID: "open-homepage", context: actionCtx) {
        } else {
            Issue.record("Expected .dismiss outcome when opening cached homepage")
        }

        if case .openSettings(let pageID) = await droplet.performThunderstormAction(resultID: "cmd:open-updates", actionID: nil, context: actionCtx) {
            #expect(pageID == nil)
            #expect(droplet.state.selectedTab == 0)
            #expect(droplet.state.showUpdatesOnly == true)
        } else {
            Issue.record("Expected .openSettings outcome for cmd:open-updates")
        }

        if case .toast(let msg) = await droplet.performThunderstormAction(resultID: "cmd:update-all", actionID: nil, context: actionCtx) {
            #expect(msg.contains("Updated 1 package"))
        } else {
            Issue.record("Expected .toast outcome for cmd:update-all")
        }

        if case .toast(let msg) = await droplet.performThunderstormAction(resultID: "cmd:update-brew", actionID: nil, context: actionCtx) {
            #expect(msg.contains("Homebrew refreshed"))
        } else {
            Issue.record("Expected .toast outcome for cmd:update-brew")
        }

        if case .failed = await droplet.performThunderstormAction(resultID: "bad-id", actionID: nil, context: actionCtx) {
        } else {
            Issue.record("Expected .failed outcome for invalid result ID")
        }
    }

    // MARK: - MCP

    @Test("MCP tool declarations have valid JSON schemas and destructive flags")
    func mcpToolDescriptors() throws {
        let droplet = BrewmanagerDroplet()
        let tools = droplet.mcpTools
        #expect(tools.count == 7)

        let expectedNames = [
            "list_installed",
            "list_outdated",
            "package_info",
            "search_packages",
            "refresh_packages",
            "upgrade_package",
            "uninstall_package"
        ]
        #expect(tools.map(\.name) == expectedNames)

        for tool in tools {
            #expect(!tool.title.isEmpty)
            #expect(!tool.summary.isEmpty)
            let data = Data(tool.inputSchemaJSON.utf8)
            let schema = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            #expect(schema?["type"] as? String == "object")
        }

        let destructiveNames = Set(tools.filter(\.isDestructive).map(\.name))
        #expect(destructiveNames == Set(["upgrade_package", "uninstall_package"]))
    }

    @Test("MCP tools execute list, info, search, refresh, upgrade, and uninstall")
    func mcpToolExecution() async throws {
        let fakeBrew = try FakeBrewCLI(
            versionOutput: "Homebrew 4.4.12",
            outdatedJSON: #"{"formulae":[{"name":"git","installed_versions":["2.45.0"],"current_version":"2.47.0"}],"casks":[]}"#,
            installedJSON: #"{"formulae":[{"name":"git","installed":[{"version":"2.45.0"}],"version":"2.45.0","desc":"VCS"}],"casks":[{"token":"raycast","version":"1.90.0","desc":"Launcher"}]}"#,
            infoJSON: #"{"formulae":[],"casks":[{"token":"raycast","name":["Raycast"],"tap":"homebrew/cask","desc":"Launcher","homepage":"https://raycast.com","version":"1.91.0","installed":"1.90.0","outdated":false}]}"#,
            searchOutput: "==> Formulae\nripgrep: Fast grep\n"
        )
        defer { fakeBrew.cleanup() }

        let (host, _) = makeHarnessEnvironment()
        host.preferences.setValue(fakeBrew.executableURL.path, forKey: "brewExecutablePath")

        let droplet = BrewmanagerDroplet()
        try droplet.activate(host: host)
        defer { droplet.deactivate() }

        // refresh_packages
        let refreshJSON = try await droplet.performMCPTool(named: "refresh_packages", argumentsJSON: "{}")
        let refreshObj = try JSONSerialization.jsonObject(with: Data(refreshJSON.utf8)) as? [String: Any]
        #expect(refreshObj?["version"] as? String == "Homebrew 4.4.12")
        #expect(refreshObj?["installed_count"] as? Int == 2)
        #expect(refreshObj?["outdated_count"] as? Int == 1)

        // list_installed filtered to casks
        let casksJSON = try await droplet.performMCPTool(named: "list_installed", argumentsJSON: #"{"kind":"cask","filter":"ray"}"#)
        let casks = try JSONSerialization.jsonObject(with: Data(casksJSON.utf8)) as? [[String: Any]]
        #expect(casks?.count == 1)
        #expect(casks?.first?["name"] as? String == "raycast")
        #expect(casks?.first?["kind"] as? String == "cask")

        // list_outdated
        let outdatedJSON = try await droplet.performMCPTool(named: "list_outdated", argumentsJSON: "{}")
        let outdated = try JSONSerialization.jsonObject(with: Data(outdatedJSON.utf8)) as? [[String: Any]]
        #expect(outdated?.count == 1)
        #expect(outdated?.first?["name"] as? String == "git")

        // package_info resolves raycast as cask automatically when is_cask is omitted
        let infoJSON = try await droplet.performMCPTool(named: "package_info", argumentsJSON: #"{"name":"raycast"}"#)
        let infoObj = try JSONSerialization.jsonObject(with: Data(infoJSON.utf8)) as? [String: Any]
        #expect(infoObj?["kind"] as? String == "cask")
        #expect(infoObj?["display_name"] as? String == "Raycast")

        // search_packages
        let searchJSON = try await droplet.performMCPTool(named: "search_packages", argumentsJSON: #"{"query":"ripgrep"}"#)
        let searchArr = try JSONSerialization.jsonObject(with: Data(searchJSON.utf8)) as? [[String: Any]]
        #expect(searchArr?.first?["name"] as? String == "ripgrep")

        // upgrade_package & uninstall_package
        let upgradeJSON = try await droplet.performMCPTool(named: "upgrade_package", argumentsJSON: #"{"name":"git"}"#)
        let upgradeObj = try JSONSerialization.jsonObject(with: Data(upgradeJSON.utf8)) as? [String: Any]
        #expect(upgradeObj?["status"] as? String == "upgraded")

        let uninstallJSON = try await droplet.performMCPTool(named: "uninstall_package", argumentsJSON: #"{"name":"raycast"}"#)
        let uninstallObj = try JSONSerialization.jsonObject(with: Data(uninstallJSON.utf8)) as? [String: Any]
        #expect(uninstallObj?["status"] as? String == "uninstalled")
        #expect(uninstallObj?["kind"] as? String == "cask")
    }

    @Test("MCP rejects invalid arguments, flag injection, and unknown tools")
    func mcpValidationAndErrors() async throws {
        let droplet = BrewmanagerDroplet()

        await #expect(throws: Error.self) {
            _ = try await droplet.performMCPTool(named: "nonexistent_tool", argumentsJSON: "{}")
        }
        await #expect(throws: Error.self) {
            _ = try await droplet.performMCPTool(named: "list_installed", argumentsJSON: "[1,2,3]")
        }
        await #expect(throws: Error.self) {
            _ = try await droplet.performMCPTool(named: "package_info", argumentsJSON: #"{"name":"--help"}"#)
        }
        await #expect(throws: Error.self) {
            _ = try await droplet.performMCPTool(named: "upgrade_package", argumentsJSON: #"{"name":"git;rm -rf /"}"#)
        }
        await #expect(throws: Error.self) {
            _ = try await droplet.performMCPTool(named: "search_packages", argumentsJSON: #"{"query":"-v"}"#)
        }
        await #expect(throws: Error.self) {
            _ = try await droplet.performMCPTool(named: "search_packages", argumentsJSON: #"{"query":"   "}"#)
        }
    }
}
}
