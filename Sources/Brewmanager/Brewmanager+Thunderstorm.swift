import DroppyKit
import SwiftUI

extension BrewmanagerDroplet: ThunderstormProviding {
    private static let commandUpdateAll = "cmd:update-all"
    private static let commandUpdateBrew = "cmd:update-brew"
    private static let commandOpenUpdates = "cmd:open-updates"
    private static var sectionTitle: String { String(dropletLocalized: "Brew Manager") }

    public var thunderstormCommands: [DropletThunderstormCommand] {
        let updateCount = state.outdatedPackages.count
        let updateSubtitle: String
        if updateCount == 0 {
            updateSubtitle = String(dropletLocalized: "Run brew upgrade across installed packages")
        } else {
            updateSubtitle = updateCount == 1
                ? String(dropletLocalized: "1 outdated package ready to upgrade")
                : String(format: String(dropletLocalized: "%lld outdated packages ready to upgrade"), locale: Locale.current, updateCount)
        }

        return [
            DropletThunderstormCommand(
                id: Self.commandUpdateAll,
                title: String(dropletLocalized: "Update all Homebrew packages"),
                subtitle: updateSubtitle,
                keywords: ["brew", "homebrew", "upgrade", "update", "outdated"],
                alias: "brewup",
                systemImage: "arrow.triangle.2.circlepath",
                section: Self.sectionTitle
            ),
            DropletThunderstormCommand(
                id: Self.commandUpdateBrew,
                title: String(dropletLocalized: "Update Homebrew index"),
                subtitle: String(dropletLocalized: "Run brew update and refresh installed packages"),
                keywords: ["brew", "homebrew", "refresh", "index"],
                alias: "brewrefresh",
                systemImage: "arrow.clockwise",
                section: Self.sectionTitle
            ),
            DropletThunderstormCommand(
                id: Self.commandOpenUpdates,
                title: String(dropletLocalized: "Show outdated Homebrew packages"),
                subtitle: String(dropletLocalized: "Open Brew Manager filtered to pending updates"),
                keywords: ["brew", "homebrew", "updates", "settings"],
                alias: "brew",
                systemImage: "shippingbox.fill",
                section: Self.sectionTitle
            )
        ]
    }

    public var thunderstormSlashCommands: [DropletThunderstormSlashCommand] {
        [
            DropletThunderstormSlashCommand(
                id: "brew",
                command: "brew",
                title: String(dropletLocalized: "Brew Manager"),
                subtitle: String(dropletLocalized: "Search installed, outdated, and available Homebrew packages"),
                systemImage: "shippingbox.fill",
                argumentPlaceholder: String(dropletLocalized: "Filter installed or search Homebrew…"),
                availableInAI: true
            )
        ]
    }

    public func searchThunderstorm(
        query: String,
        context: DropletThunderstormSearchContext
    ) async -> [DropletThunderstormResult] {
        let isScoped = context.activeScope == "brew"
        if context.isEmptyQuery && !isScoped {
            return []
        }

        if isScoped && !state.hasRefreshed && !state.isLoading {
            await state.refreshIfNeeded()
        }
        guard !Task.isCancelled else { return [] }

        let outdatedByID = state.outdatedByID
        var results: [DropletThunderstormResult] = []
        var seenIDs: Set<String> = []

        if context.isEmptyQuery && isScoped {
            for pkg in state.outdatedPackages {
                seenIDs.insert(pkg.id)
                results.append(outdatedResult(for: pkg, relevance: 0.96))
            }
            for pkg in state.installedPackages where !seenIDs.contains(pkg.id) {
                seenIDs.insert(pkg.id)
                results.append(installedResult(for: pkg, outdated: nil, relevance: 0.72))
                if results.count >= context.maxResults { break }
            }
            return Array(results.prefix(context.maxResults))
        }

        let needle = context.normalizedQuery
        var scoredLocal: [(score: Double, result: DropletThunderstormResult)] = []

        for pkg in state.installedPackages {
            let lowerName = pkg.name.lowercased()
            let lowerDesc = pkg.desc?.lowercased() ?? ""
            let isOutdated = outdatedByID[pkg.id] != nil

            let baseScore: Double?
            if lowerName == needle {
                baseScore = 0.98
            } else if lowerName.hasPrefix(needle) {
                baseScore = 0.90
            } else if lowerName.contains(needle) {
                baseScore = 0.78
            } else if lowerDesc.contains(needle) {
                baseScore = 0.62
            } else {
                baseScore = nil
            }

            if let baseScore {
                seenIDs.insert(pkg.id)
                let score = isOutdated ? min(1.0, baseScore + 0.02) : baseScore
                scoredLocal.append((score, installedResult(for: pkg, outdated: outdatedByID[pkg.id], relevance: score)))
            }
        }

        scoredLocal.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.result.title.localizedCaseInsensitiveCompare(rhs.result.title) == .orderedAscending
        }
        results = scoredLocal.prefix(context.maxResults).map(\.result)

        let wantsRemote = context.normalizedQuery.count >= 2 && (results.count < min(6, context.maxResults) || isScoped)
        if wantsRemote, !Task.isCancelled {
            if let remoteMatches = try? await state.searchPackagesInline(query: context.rawQuery) {
                guard !Task.isCancelled else { return results }
                for pkg in remoteMatches where !seenIDs.contains(pkg.id) {
                    seenIDs.insert(pkg.id)
                    let isExact = pkg.name.lowercased() == needle
                    results.append(
                        DropletThunderstormResult(
                            id: resultID(name: pkg.name, isCask: pkg.isCask),
                            title: pkg.name,
                            subtitle: pkg.description ?? (pkg.isCask ? String(dropletLocalized: "Homebrew Cask") : String(dropletLocalized: "Homebrew Formula")),
                            section: Self.sectionTitle,
                            icon: .symbol(pkg.isCask ? "macwindow" : "terminal.fill"),
                            relevance: isExact ? 0.80 : 0.48,
                            badges: [pkg.isCask ? String(dropletLocalized: "Cask") : String(dropletLocalized: "Formula"), String(dropletLocalized: "Discover")],
                            hasPreview: true,
                            isPinnedEligible: false,
                            metadata: [
                                "name": pkg.name,
                                "kind": pkg.isCask ? "cask" : "formula",
                                "installed": "false"
                            ]
                        )
                    )
                    if results.count >= context.maxResults { break }
                }
            }
        }

        return Array(results.prefix(context.maxResults))
    }

    public func makeThunderstormPreview(
        for resultID: String,
        context: DropletThunderstormPreviewContext
    ) -> AnyView? {
        if resultID.hasPrefix("cmd:") {
            return AnyView(ThunderstormSummaryPreviewView(state: state, commandID: resultID))
        }
        guard let target = parseResultID(resultID) else { return nil }
        return AnyView(
            ThunderstormPackagePreviewView(
                state: state,
                packageName: target.name,
                isCask: target.isCask
            )
        )
    }

    public func thunderstormActions(for resultID: String) -> [DropletThunderstormAction] {
        guard let target = parseResultID(resultID) else { return [] }
        let fastID = "\(target.name)-\(target.isCask ? "cask" : "formula")"
        let isOutdated = state.outdatedByID[fastID] != nil || state.outdatedPackages.contains(where: {
            $0.name.caseInsensitiveCompare(target.name) == .orderedSame && $0.isCask == target.isCask
        })
        let isInstalled = isOutdated || state.installedIDs.contains(fastID) || state.installedPackages.contains(where: {
            $0.name.caseInsensitiveCompare(target.name) == .orderedSame && $0.isCask == target.isCask
        })

        var actions: [DropletThunderstormAction] = [
            DropletThunderstormAction(
                id: "open-settings",
                title: String(dropletLocalized: "Open in Brew Manager"),
                systemImage: "gearshape"
            )
        ]

        if isOutdated {
            actions.insert(
                DropletThunderstormAction(
                    id: "upgrade",
                    title: String(dropletLocalized: "Upgrade package"),
                    systemImage: "arrow.up.circle.fill"
                ),
                at: 0
            )
        } else if !isInstalled {
            actions.insert(
                DropletThunderstormAction(
                    id: "install",
                    title: String(dropletLocalized: "Install package"),
                    systemImage: "arrow.down.circle.fill"
                ),
                at: 0
            )
        }

        let cachedHomepage = state.cachedPackageDetail(name: target.name, isCask: target.isCask)?.homepage
        if let cachedHomepage, URL(string: cachedHomepage) != nil {
            actions.append(
                DropletThunderstormAction(
                    id: "open-homepage",
                    title: String(dropletLocalized: "Open homepage"),
                    systemImage: "safari"
                )
            )
        }

        let brewCommand = target.isCask ? "brew install --cask \(target.name)" : "brew install \(target.name)"
        actions.append(
            DropletThunderstormAction(
                id: "copy-command",
                title: String(format: String(dropletLocalized: "Copy '%@'"), locale: Locale.current, brewCommand),
                systemImage: "doc.on.doc",
                shortcutHint: "Cmd+C"
            )
        )

        if isInstalled {
            actions.append(
                DropletThunderstormAction(
                    id: "uninstall",
                    title: String(dropletLocalized: "Uninstall package"),
                    systemImage: "trash.fill",
                    group: String(dropletLocalized: "Danger"),
                    isDestructive: true
                )
            )
        }

        return actions
    }

    public func performThunderstormAction(
        resultID: String,
        actionID: String?,
        context: DropletThunderstormActionContext
    ) async -> DropletThunderstormOutcome {
        if resultID == "__fallback__", actionID == "fallback-discover" {
            state.selectedTab = 1
            Task { await state.search(query: context.query) }
            return .openSettings(pageID: nil)
        }

        if resultID == Self.commandUpdateAll {
            if state.outdatedPackages.isEmpty {
                await state.refreshIfNeeded()
                if state.outdatedPackages.isEmpty {
                    return .toast(String(dropletLocalized: "All Homebrew packages are up to date"))
                }
            }
            let count = state.outdatedPackages.count
            let ok = await state.upgradeAll()
            return ok
                ? .toast(count == 1 ? String(dropletLocalized: "Updated 1 package") : String(format: String(dropletLocalized: "Updated %lld packages"), locale: Locale.current, count))
                : .failed(state.errorMessage ?? String(dropletLocalized: "Failed to update packages"))
        }

        if resultID == Self.commandUpdateBrew {
            let ok = await state.updateBrew()
            return ok
                ? .toast(String(format: String(dropletLocalized: "Homebrew refreshed (%lld outdated)"), locale: Locale.current, state.outdatedPackages.count))
                : .failed(state.errorMessage ?? String(dropletLocalized: "Homebrew update failed"))
        }

        if resultID == Self.commandOpenUpdates {
            state.selectedTab = 0
            state.showUpdatesOnly = true
            return .openSettings(pageID: nil)
        }

        guard let target = parseResultID(resultID) else {
            return .failed(String(dropletLocalized: "Package selection is no longer valid."))
        }

        let pageID = target.isCask ? "cask-\(target.name)" : "package-\(target.name)"
        let resolvedAction = actionID ?? "open-settings"

        switch resolvedAction {
        case "open-settings":
            return .openSettings(pageID: pageID)
        case "upgrade":
            let ok = await state.upgrade(name: target.name, isCask: target.isCask)
            return ok
                ? .toast(String(format: String(dropletLocalized: "Upgraded %@"), locale: Locale.current, target.name))
                : .failed(state.errorMessage ?? String(format: String(dropletLocalized: "Upgrade failed for %@"), locale: Locale.current, target.name))
        case "install":
            let ok = await state.install(name: target.name, isCask: target.isCask)
            return ok
                ? .toast(String(format: String(dropletLocalized: "Installed %@"), locale: Locale.current, target.name))
                : .failed(state.errorMessage ?? String(format: String(dropletLocalized: "Install failed for %@"), locale: Locale.current, target.name))
        case "uninstall":
            let ok = await state.uninstall(name: target.name, isCask: target.isCask)
            return ok
                ? .toast(String(format: String(dropletLocalized: "Uninstalled %@"), locale: Locale.current, target.name))
                : .failed(state.errorMessage ?? String(format: String(dropletLocalized: "Uninstall failed for %@"), locale: Locale.current, target.name))
        case "open-homepage":
            if let raw = state.cachedPackageDetail(name: target.name, isCask: target.isCask)?.homepage,
               let url = URL(string: raw) {
                host?.workspace.open(url)
                return .dismiss
            }
            return .openSettings(pageID: pageID)
        case "copy-command":
            let cmd = target.isCask ? "brew install --cask \(target.name)" : "brew install \(target.name)"
            return .copy(cmd)
        default:
            return .openSettings(pageID: pageID)
        }
    }

    public func thunderstormFallbackActions(for query: String) -> [DropletThunderstormAction] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return [
            DropletThunderstormAction(
                id: "fallback-discover",
                title: String(format: String(dropletLocalized: "Search Homebrew for \"%@\""), locale: Locale.current, trimmed),
                systemImage: "magnifyingglass"
            )
        ]
    }

    // MARK: - Helpers

    private func resultID(name: String, isCask: Bool) -> String {
        "pkg:\(isCask ? "cask" : "formula"):\(name)"
    }

    private func parseResultID(_ resultID: String) -> (name: String, isCask: Bool)? {
        if resultID.hasPrefix("pkg:cask:") {
            let name = String(resultID.dropFirst("pkg:cask:".count))
            return name.isEmpty ? nil : (name, true)
        }
        if resultID.hasPrefix("pkg:formula:") {
            let name = String(resultID.dropFirst("pkg:formula:".count))
            return name.isEmpty ? nil : (name, false)
        }
        return nil
    }

    private func outdatedResult(for pkg: OutdatedPackage, relevance: Double) -> DropletThunderstormResult {
        DropletThunderstormResult(
            id: resultID(name: pkg.name, isCask: pkg.isCask),
            title: pkg.name,
            subtitle: pkg.versionTransition,
            section: Self.sectionTitle,
            icon: .symbol(pkg.isCask ? "macwindow" : "terminal.fill"),
            relevance: relevance,
            badges: [pkg.isCask ? String(dropletLocalized: "Cask") : String(dropletLocalized: "Formula"), String(dropletLocalized: "Update")],
            hasPreview: true,
            isPinnedEligible: true,
            metadata: [
                "name": pkg.name,
                "kind": pkg.isCask ? "cask" : "formula",
                "installed": "true",
                "outdated": "true"
            ]
        )
    }

    private func installedResult(
        for pkg: InstalledPackage,
        outdated: OutdatedPackage?,
        relevance: Double
    ) -> DropletThunderstormResult {
        let subtitle: String
        var badges = [pkg.isCask ? String(dropletLocalized: "Cask") : String(dropletLocalized: "Formula")]
        if let outdated {
            subtitle = outdated.versionTransition
            badges.append(String(dropletLocalized: "Update"))
        } else {
            let ver = pkg.installed?.first?.version ?? pkg.version
            if let desc = pkg.desc, !desc.isEmpty {
                subtitle = ver.map { "\($0) · \(desc)" } ?? desc
            } else {
                subtitle = ver ?? String(dropletLocalized: "Installed")
            }
        }

        return DropletThunderstormResult(
            id: resultID(name: pkg.name, isCask: pkg.isCask),
            title: pkg.name,
            subtitle: subtitle,
            section: Self.sectionTitle,
            icon: .symbol(pkg.isCask ? "macwindow" : "terminal.fill"),
            relevance: relevance,
            badges: badges,
            hasPreview: true,
            isPinnedEligible: true,
            metadata: [
                "name": pkg.name,
                "kind": pkg.isCask ? "cask" : "formula",
                "installed": "true",
                "outdated": outdated != nil ? "true" : "false"
            ]
        )
    }
}
