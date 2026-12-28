import Foundation
import Testing
import DroppyKit
import DroppyKitHarness
@testable import Brewmanager

extension BrewmanagerRuntimeSuite {
@MainActor
@Suite("BrewState Management and Navigation")
struct BrewStateTests {
    private func makeSampleDetail(name: String, isCask: Bool, isOutdated: Bool = false) -> PackageDetail {
        PackageDetail(
            name: name,
            displayName: name.capitalized,
            isCask: isCask,
            tap: isCask ? "homebrew/cask" : "homebrew/core",
            desc: "Sample description for \(name)",
            homepage: "https://example.com/\(name)",
            license: "MIT",
            currentVersion: "2.0.0",
            installedVersions: ["1.0.0"],
            isOutdated: isOutdated,
            isInstalled: true,
            dependencies: [],
            buildDependencies: [],
            dependents: [],
            caveats: nil,
            conflictsWith: [],
            autoUpdates: nil,
            installedOn: "Nov 7, 2026",
            installedReason: "Installed on request",
            installedSize: "12 MB"
        )
    }

    @Test("Initial state has correct defaults")
    func initialState() {
        let state = BrewState()
        #expect(state.version == "Loading...")
        #expect(state.outdatedPackages.isEmpty)
        #expect(state.installedPackages.isEmpty)
        #expect(state.outdatedByID.isEmpty)
        #expect(state.installedIDs.isEmpty)
        #expect(state.hasRefreshed == false)
        #expect(state.isLoading == false)
        #expect(state.isRefreshSuccess == false)
        #expect(state.isUpdatingBrew == false)
        #expect(state.isUpdateSuccess == false)
        #expect(state.isUpdatingAll == false)
        #expect(state.showUpdatesOnly == false)
        #expect(state.selectedTab == 0)
        #expect(state.updatingPackageNames.isEmpty)
        #expect(state.errorMessage == nil)
        #expect(state.searchResults.isEmpty)
        #expect(state.isSearching == false)
        #expect(state.installingPackages.isEmpty)
        #expect(state.selectedPackageDetail == nil)
        #expect(state.packageHistory.isEmpty)
        #expect(state.isLoadingDetail == false)
        #expect(state.commandCenterLiveStatusSubject.value == nil)
    }

    @Test("Navigation stack pushes to history and pops back")
    func navigationStack() async {
        let state = BrewState()
        let pkg1 = makeSampleDetail(name: "curl", isCask: false)

        state.selectedPackageDetail = pkg1

        await state.navigateToPackage(name: "wget", isCask: false)
        #expect(state.packageHistory.count == 1)
        #expect(state.packageHistory.first?.name == "curl")

        state.popPackageHistory()
        #expect(state.selectedPackageDetail?.name == "curl")
        #expect(state.packageHistory.isEmpty)

        state.popPackageHistory()
        #expect(state.selectedPackageDetail == nil)
        #expect(state.packageHistory.isEmpty)
    }

    @Test("closePackageDetail clears current detail, history, and loading flag")
    func closePackageDetailResetsState() {
        let state = BrewState()
        state.selectedPackageDetail = makeSampleDetail(name: "git", isCask: false)
        state.packageHistory = [makeSampleDetail(name: "gh", isCask: false)]
        state.isLoadingDetail = true

        state.closePackageDetail()
        #expect(state.selectedPackageDetail == nil)
        #expect(state.packageHistory.isEmpty)
        #expect(state.isLoadingDetail == false)
    }

    @Test("Fallback package detail creation for uninstalled or unresolvable package")
    func fallbackDetailCreation() async {
        let state = BrewState()
        let installedPkg = try! JSONDecoder().decode(
            InstalledPackage.self,
            from: Data(#"{"name": "mockpkg", "version": "1.4.2", "desc": "Mock description"}"#.utf8)
        )
        state.installedPackages = [installedPkg]

        await state.selectPackage(name: "mockpkg", isCask: false)

        let detail = state.selectedPackageDetail
        #expect(detail != nil)
        #expect(detail?.name == "mockpkg")
        #expect(detail?.displayName == "mockpkg")
        #expect(detail?.desc == "Mock description")
        #expect(detail?.installedVersions == ["1.4.2"])
        #expect(detail?.isInstalled == true)
        #expect(detail?.isOutdated == false)

        let cached = state.cachedPackageDetail(name: "MOCKPKG", isCask: false)
        #expect(cached?.name == "mockpkg")
    }

    @Test("Upgrading package clears updating flag on failure")
    func upgradeClearsUpdatingFlagOnFailure() async {
        let (host, _) = makeHarnessEnvironment()
        let state = BrewState()
        host.preferences.setValue("/nonexistent/brew", forKey: "brewExecutablePath")
        state.attach(host: host)

        let outdated = try! JSONDecoder().decode(
            OutdatedPackage.self,
            from: Data(#"{"name": "htop", "installed_versions": ["3.2.0"], "current_version": "3.3.0"}"#.utf8)
        )
        state.outdatedPackages = [outdated]
        state.selectedPackageDetail = makeSampleDetail(name: "htop", isCask: false, isOutdated: true)

        let ok = await state.upgrade(name: "htop", isCask: false)
        #expect(ok == false)
        #expect(!state.updatingPackageNames.contains("htop-formula"))
        #expect(state.errorMessage != nil)
        state.detach()
    }

    @Test("Empty search query resets search results and errors")
    func emptySearchResets() async {
        let state = BrewState()
        state.searchResults = [BrewPackage(name: "zsh", description: "Shell", isCask: false)]
        state.errorMessage = "Previous error"

        await state.search(query: "")
        #expect(state.searchResults.isEmpty)
        #expect(state.errorMessage == nil)

        state.searchResults = [BrewPackage(name: "fish", description: "Shell", isCask: false)]
        await state.search(query: "   ")
        #expect(state.searchResults.isEmpty)
        #expect(state.errorMessage == nil)
    }

    @Test("Host attach and detach manages lifecycle, live status, and HUD")
    func hostLifecycle() async throws {
        let fakeBrew = try FakeBrewCLI(
            outdatedJSON: #"{"formulae":[{"name":"git","installed_versions":["2.45.0"],"current_version":"2.47.0"}],"casks":[]}"#,
            installedJSON: #"{"formulae":[{"name":"git","installed":[{"version":"2.45.0"}],"version":"2.45.0"}],"casks":[]}"#
        )
        defer { fakeBrew.cleanup() }

        let (host, recorder) = makeHarnessEnvironment()
        host.preferences.setValue(fakeBrew.executableURL.path, forKey: "brewExecutablePath")

        let state = BrewState()
        state.attach(host: host)

        let refreshed = await state.refresh()
        #expect(refreshed == true)
        #expect(state.hasRefreshed == true)
        #expect(recorder.currentHUD?.id == "brewmanager-updates-hud")
        #expect(state.commandCenterLiveStatusSubject.value?.text == "1 update")

        state.isRefreshSuccess = true
        state.isUpdateSuccess = true
        state.detach()

        #expect(state.isRefreshSuccess == false)
        #expect(state.isUpdateSuccess == false)
        #expect(state.hasRefreshed == false)
        #expect(state.installedPackages.isEmpty)
        #expect(state.outdatedPackages.isEmpty)
        #expect(state.commandCenterLiveStatusSubject.value == nil)
        #expect(recorder.currentHUD == nil)
    }

    @Test("refreshIfNeeded skips duplicate refresh within maxAge and populates fast lookup indexes")
    func refreshIfNeededCachingAndIndexes() async throws {
        let fakeBrew = try FakeBrewCLI(
            versionOutput: "Homebrew 4.4.12",
            outdatedJSON: #"{"formulae":[{"name":"node","installed_versions":["22.0.0"],"current_version":"22.2.0"}],"casks":[{"token":"raycast","installed_versions":["1.90.0"],"current_version":"1.91.0"}]}"#,
            installedJSON: #"{"formulae":[{"name":"node","installed":[{"version":"22.0.0"}],"version":"22.0.0","desc":"JS runtime"}],"casks":[{"token":"raycast","version":"1.90.0","desc":"Launcher"}]}"#
        )
        defer { fakeBrew.cleanup() }

        let (host, recorder) = makeHarnessEnvironment()
        host.preferences.setValue(fakeBrew.executableURL.path, forKey: "brewExecutablePath")

        let state = BrewState()
        state.attach(host: host)
        defer { state.detach() }

        await state.refreshIfNeeded(maxAge: 300)
        let firstCount = fakeBrew.recordedInvocations().count
        #expect(firstCount == 3)
        #expect(state.version == "Homebrew 4.4.12")
        #expect(state.installedIDs == Set(["node-formula", "raycast-cask"]))
        #expect(state.outdatedByID.keys.sorted() == ["node-formula", "raycast-cask"])
        #expect(state.commandCenterLiveStatusSubject.value?.text == "2 updates")
        #expect(state.commandCenterLiveStatusSubject.value?.tintHex == "#F59E0B")
        #expect(recorder.currentHUD?.id == "brewmanager-updates-hud")

        // Second call within maxAge should be a no-op
        await state.refreshIfNeeded(maxAge: 300)
        #expect(fakeBrew.recordedInvocations().count == firstCount)
    }

    @Test("install, upgrade, uninstall, and upgradeAll succeed against CLI and present completion HUDs")
    func mutationsUpdateStateAndHUD() async throws {
        let fakeBrew = try FakeBrewCLI(
            outdatedJSON: #"{"formulae":[{"name":"git","installed_versions":["2.45.0"],"current_version":"2.47.0"}],"casks":[]}"#,
            installedJSON: #"{"formulae":[{"name":"git","installed":[{"version":"2.45.0"}],"version":"2.45.0","desc":"VCS"}],"casks":[]}"#,
            infoJSON: #"{"formulae":[{"name":"wget","full_name":"homebrew/core/wget","tap":"homebrew/core","desc":"Downloader","license":"GPL-3.0","homepage":"https://gnu.org/software/wget","versions":{"stable":"1.25.0"},"installed":[{"version":"1.25.0","installed_on_request":true}]}],"casks":[]}"#,
            searchOutput: "==> Formulae\nwget: Internet file retriever\n"
        )
        defer { fakeBrew.cleanup() }

        let (host, recorder) = makeHarnessEnvironment()
        host.preferences.setValue(fakeBrew.executableURL.path, forKey: "brewExecutablePath")

        let state = BrewState()
        state.attach(host: host)
        defer { state.detach() }

        await state.refresh()
        #expect(await state.install(name: "wget", isCask: false) == true)
        #expect(recorder.currentHUD?.id == "brewmanager-hud")
        #expect(recorder.currentHUD?.accessibilityLabel.contains("Installed wget") == true)

        #expect(await state.upgrade(name: "git", isCask: false) == true)
        #expect(recorder.currentHUD?.accessibilityLabel.contains("Updated git") == true)

        #expect(await state.uninstall(name: "wget", isCask: false) == true)
        #expect(recorder.currentHUD?.accessibilityLabel.contains("Deleted wget") == true)

        #expect(await state.upgradeAll() == true)
        #expect(recorder.currentHUD?.accessibilityLabel.contains("Updated all packages") == true)

        // Inline search and snapshot fetch must not overwrite Discover results or Settings detail selection
        state.searchResults = [BrewPackage(name: "existing", description: nil, isCask: false)]
        let inlineResults = try await state.searchPackagesInline(query: "wget")
        #expect(inlineResults.map(\.name) == ["wget"])
        #expect(state.searchResults.map(\.name) == ["existing"])

        let snapshot = try await state.fetchPackageDetailSnapshot(name: "wget", isCask: false)
        #expect(snapshot.name == "wget")
        #expect(state.selectedPackageDetail == nil)
        #expect(state.cachedPackageDetail(name: "wget", isCask: false)?.name == "wget")
    }
}
}
