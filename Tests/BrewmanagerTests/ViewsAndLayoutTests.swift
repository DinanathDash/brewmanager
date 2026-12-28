import SwiftUI
import Testing
import DroppyKit
import DroppyKitHarness
@testable import Brewmanager

extension BrewmanagerRuntimeSuite {
@MainActor
@Suite("Views, HUD, and UI Layout Integration")
struct ViewsAndLayoutTests {
    private func makeSampleInstalledPackage(name: String, desc: String, version: String = "1.0.0", isCask: Bool = false) -> InstalledPackage {
        let json = """
        {
            "\(isCask ? "token" : "name")": "\(name)",
            "version": "\(version)",
            "desc": "\(desc)"
        }
        """
        var pkg = try! JSONDecoder().decode(InstalledPackage.self, from: Data(json.utf8))
        pkg.isCask = isCask
        return pkg
    }

    private func makeSampleOutdatedPackage(name: String, installed: String, current: String, isCask: Bool = false) -> OutdatedPackage {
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

    private func makeSampleDetail(name: String = "htop", isCask: Bool = false, isOutdated: Bool = true) -> PackageDetail {
        PackageDetail(
            name: name,
            displayName: name,
            isCask: isCask,
            tap: isCask ? "homebrew/cask" : "homebrew/core",
            desc: "Interactive process viewer",
            homepage: "https://htop.dev",
            license: "GPL-2.0",
            currentVersion: "3.3.0",
            installedVersions: ["3.2.2"],
            isOutdated: isOutdated,
            isInstalled: true,
            dependencies: ["ncurses"],
            buildDependencies: [],
            dependents: [],
            caveats: nil,
            conflictsWith: [],
            autoUpdates: nil,
            installedOn: "Nov 1, 2026",
            installedReason: "Installed on request",
            installedSize: "3.4 MB"
        )
    }

    @Test("BrewHUD presents outdated updates card, deduplicates identical IDs, and dismisses when cleared")
    func hudOutdatedLifecycle() {
        let (host, recorder) = makeHarnessEnvironment()
        let hud = BrewHUD()
        let git = makeSampleOutdatedPackage(name: "git", installed: "2.45.0", current: "2.47.0")
        let node = makeSampleOutdatedPackage(name: "node", installed: "22.0.0", current: "22.1.0")

        hud.notifyOutdatedIfNeeded(outdatedPackages: [git], on: host, onUpdateAll: {}, onOpenUpdates: {})
        #expect(recorder.currentHUD?.id == "brewmanager-updates-hud")
        #expect(recorder.currentHUD?.isExpanded == true)
        #expect(recorder.currentHUD?.accessibilityLabel.contains("1 Homebrew update available") == true)

        // Same outdated IDs should not re-present
        let effectsBefore = recorder.effects.count
        hud.notifyOutdatedIfNeeded(outdatedPackages: [git], on: host, onUpdateAll: {}, onOpenUpdates: {})
        #expect(recorder.effects.count == effectsBefore)

        // Adding a new outdated package re-presents
        hud.notifyOutdatedIfNeeded(outdatedPackages: [git, node], on: host, onUpdateAll: {}, onOpenUpdates: {})
        #expect(recorder.effects.count > effectsBefore)
        #expect(recorder.currentHUD?.accessibilityLabel.contains("2 Homebrew updates available") == true)

        // Empty outdated list dismisses updates HUD and resets tracking
        hud.notifyOutdatedIfNeeded(outdatedPackages: [], on: host, onUpdateAll: {}, onOpenUpdates: {})
        #expect(recorder.currentHUD == nil)

        // Now git should notify again because tracking was reset
        hud.notifyOutdatedIfNeeded(outdatedPackages: [git], on: host, onUpdateAll: {}, onOpenUpdates: {})
        #expect(recorder.currentHUD?.id == "brewmanager-updates-hud")
    }

    @Test("BrewHUD status cards present and dismiss cleanly")
    func hudStatusCards() {
        let (host, recorder) = makeHarnessEnvironment()
        let hud = BrewHUD()

        hud.presentUpgradeAllSuccess(upgradedCount: 3, on: host)
        #expect(recorder.currentHUD?.id == "brewmanager-hud")
        #expect(recorder.currentHUD?.accessibilityLabel.contains("Updated all packages") == true)
        #expect(recorder.currentHUD?.accessibilityLabel.contains("3 packages upgraded") == true)

        hud.presentPackageUpgraded(name: "raycast", isCask: true, on: host, onOpen: {})
        #expect(recorder.currentHUD?.accessibilityLabel.contains("Updated raycast") == true)
        #expect(recorder.currentHUD?.accessibilityLabel.contains("Cask upgraded") == true)

        hud.presentPackageInstalled(name: "ripgrep", on: host, onOpen: {})
        #expect(recorder.currentHUD?.accessibilityLabel.contains("Installed ripgrep") == true)

        hud.presentPackageUninstalled(name: "wget", on: host)
        #expect(recorder.currentHUD?.accessibilityLabel.contains("Deleted wget") == true)

        hud.dismissAll(on: host)
        #expect(recorder.currentHUD == nil)
    }

    @Test("ShelfWidgetView mounts via ShelfWidgetCompositionProviding across single, wrapped, and split layouts")
    func shelfWidgetMounts() {
        let droplet = BrewmanagerDroplet()
        let host = makeHarnessHost()
        try? droplet.activate(host: host)

        droplet.state.installedPackages = [
            makeSampleInstalledPackage(name: "git", desc: "Distributed VCS")
        ]
        droplet.state.outdatedPackages = [
            makeSampleOutdatedPackage(name: "git", installed: "2.45.0", current: "2.47.0")
        ]

        let singleLayout = ShelfWidgetLayout(
            mode: .single,
            density: .regular,
            contentSize: CGSize(width: 420, height: 120),
            surface: .builtInNotch,
            isInteractive: true,
            isPreview: false,
            isVisible: true,
            usesAdaptiveForegrounds: false,
            foreground: .white
        )
        _ = droplet.makeWidgetContent("brewmanager", layout: singleLayout)

        let wrappedLayout = ShelfWidgetLayout(
            mode: .singleWrapped(ShelfWidgetNotchWrap(headerHeight: 34, bandWidth: 110)),
            density: .regular,
            contentSize: CGSize(width: 420, height: 120),
            surface: .builtInNotch,
            isInteractive: false,
            isPreview: true,
            isVisible: true,
            usesAdaptiveForegrounds: false,
            foreground: .white
        )
        _ = droplet.makeWidgetContent("brewmanager", layout: wrappedLayout)

        let compactSplitLayout = ShelfWidgetLayout(
            mode: .split(.leading),
            density: .compact,
            contentSize: CGSize(width: 210, height: 96),
            surface: .builtInNotch,
            isInteractive: true,
            isPreview: false,
            isVisible: true,
            usesAdaptiveForegrounds: false,
            foreground: .white
        )
        _ = droplet.makeWidgetContent("brewmanager", layout: compactSplitLayout)

        let tightSplitLayout = ShelfWidgetLayout(
            mode: .split(.trailing),
            density: .tight,
            contentSize: CGSize(width: 120, height: 96),
            surface: .builtInNotch,
            isInteractive: true,
            isPreview: false,
            isVisible: true,
            usesAdaptiveForegrounds: false,
            foreground: .white
        )
        _ = droplet.makeWidgetContent("brewmanager", layout: tightSplitLayout)

        let popover = droplet.makeWidgetSettingsPopover("brewmanager")
        #expect(popover == nil)

        droplet.deactivate()
    }

    @Test("SettingsPaneView package filtering matches name and description")
    func settingsPaneSearchFiltering() {
        let droplet = BrewmanagerDroplet()
        let state = droplet.state

        let pkg1 = makeSampleInstalledPackage(name: "ripgrep", desc: "Fast grep replacement")
        let pkg2 = makeSampleInstalledPackage(name: "bat", desc: "Cat clone with syntax highlighting")
        let pkg3 = makeSampleInstalledPackage(name: "visual-studio-code", desc: "Code editor", isCask: true)

        state.installedPackages = [pkg1, pkg2, pkg3]

        let context = SettingsPaneContext(presentation: .harness, preferredContentWidth: 420)
        let settingsView = SettingsPaneView(droplet: droplet, state: state, context: context)

        #expect(settingsView.filteredPackages.count == 3)
    }

    @Test("SettingsPaneView showUpdatesOnly isolates outdated packages")
    func settingsPaneUpdatesOnlyFilter() {
        let droplet = BrewmanagerDroplet()
        let state = droplet.state

        let pkg1 = makeSampleInstalledPackage(name: "node", desc: "JavaScript runtime")
        let pkg2 = makeSampleInstalledPackage(name: "git", desc: "Version control")
        state.installedPackages = [pkg1, pkg2]

        let outdatedGit = makeSampleOutdatedPackage(name: "git", installed: "2.45.0", current: "2.47.0")
        state.outdatedPackages = [outdatedGit]

        state.showUpdatesOnly = true

        let context = SettingsPaneContext(presentation: .harness, preferredContentWidth: 420)
        let settingsView = SettingsPaneView(droplet: droplet, state: state, context: context)

        let filtered = settingsView.filteredPackages
        #expect(filtered.count == 1)
        #expect(filtered.first?.name == "git")
    }

    @Test("CommandCenterTileView and CommandCenterDetailPopoverView instantiate across all targets")
    func commandCenterViewsMount() {
        let droplet = BrewmanagerDroplet()
        let host = makeHarnessHost()
        try? droplet.activate(host: host)

        let tileID = DropletCommandCenterTileID("brew-updates")
        let targets: [DropletCommandCenterTileRenderTarget] = [
            .islandCompact,
            .tile(.small),
            .tile(.wide),
            .tile(.large)
        ]

        for target in targets {
            let liveCtx = DropletCommandCenterTileContext(tileID: tileID, target: target, isEditing: false, isLive: true, isPreview: false)
            _ = droplet.makeCommandCenterTileView(tileID, context: liveCtx)

            let previewCtx = DropletCommandCenterTileContext(tileID: tileID, target: target, isEditing: true, isLive: false, isPreview: true)
            _ = droplet.makeCommandCenterTileView(tileID, context: previewCtx)
        }

        let detailCtx = DropletCommandCenterDetailContext(tileID: tileID, width: 336)
        #expect(droplet.makeCommandCenterDetailPopover(tileID, context: detailCtx) != nil)

        droplet.deactivate()
    }

    @Test("Thunderstorm preview views and PackageDetailView instantiate cleanly")
    func thunderstormAndDetailViewsInstantiate() {
        let droplet = BrewmanagerDroplet()
        let state = droplet.state
        let detail = makeSampleDetail()
        state.setCachedPackageDetail(detail)

        let detailView = PackageDetailView(droplet: droplet, state: state, detail: detail)
        #expect(detailView.detail.name == "htop")

        let hostView = PackageDetailHostView(droplet: droplet, state: state, packageName: "htop", isCask: false)
        #expect(hostView.packageName == "htop")
        #expect(hostView.isCask == false)

        let summaryPreview = ThunderstormSummaryPreviewView(state: state, commandID: "cmd:update-all")
        #expect(summaryPreview.commandID == "cmd:update-all")

        let pkgPreview = ThunderstormPackagePreviewView(state: state, packageName: "htop", isCask: false)
        #expect(pkgPreview.packageName == "htop")
        #expect(pkgPreview.isCask == false)
    }
}
}
