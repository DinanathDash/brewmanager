import Foundation
import SwiftUI
import Combine
import DroppyKit

@MainActor
public final class BrewState: ObservableObject {
    @Published public var version: String = String(dropletLocalized: "Loading...")
    @Published public var outdatedPackages: [OutdatedPackage] = [] {
        didSet {
            outdatedByID = Dictionary(outdatedPackages.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
    }
    @Published public var installedPackages: [InstalledPackage] = [] {
        didSet {
            installedIDs = Set(installedPackages.map(\.id))
        }
    }
    public private(set) var outdatedByID: [String: OutdatedPackage] = [:]
    public private(set) var installedIDs: Set<String> = []

    @Published public var isLoading: Bool = false
    @Published public var isRefreshSuccess: Bool = false
    @Published public var isUpdatingBrew: Bool = false
    @Published public var isUpdateSuccess: Bool = false
    @Published public var isUpdatingAll: Bool = false
    @Published public var showUpdatesOnly: Bool = false
    @Published public var selectedTab: Int = 0 // 0: Installed, 1: Discover
    @Published public var updatingPackageNames: Set<String> = []
    @Published public var errorMessage: String? = nil
    
    // Discover State
    @Published public var searchResults: [BrewPackage] = []
    @Published public var isSearching: Bool = false
    @Published public var installingPackages: Set<String> = []
    
    // Package Detail State & History
    @Published public var selectedPackageDetail: PackageDetail? = nil
    @Published public var packageHistory: [PackageDetail] = []
    @Published public var isLoadingDetail: Bool = false
    
    // Bounded cache for loaded package details to enable instant back/forward navigation without memory bloat.
    private static let maxDetailCacheCount = 60
    private var packageDetailCache: [String: PackageDetail] = [:]
    private var packageDetailCacheOrder: [String] = []

    public let liveActivitySubject = CurrentValueSubject<LiveActivityState?, Never>(nil)
    public let commandCenterLiveStatusSubject = CurrentValueSubject<DropletCommandCenterLiveStatus?, Never>(nil)
    public private(set) var activeOperationLabel: String = ""
    public private(set) var activeOperationStartedAt: Date?

    private let service = BrewService()
    private var host: DropletHost?
    private var activeGeneration = UUID()
    private var activeTaskCancellers: [UUID: () -> Void] = [:]
    private var activeRefreshTask: Task<Bool, Never>?
    private var activeDetailRequestID: UUID?
    private var activeSearchTask: Task<Void, Never>?
    private var activeSearchRequestID: UUID?
    private var isMutatingHomebrew = false
    private var mutationWaiters: [(id: UUID, continuation: CheckedContinuation<Void, Error>)] = []
    private var lastRefreshDate: Date?
    private var notificationCancellable: AnyCancellable?
    private var lastNotifiedOutdatedIDs: Set<String> = []
    private var liveActivityActive = false

    public var hasRefreshed: Bool {
        lastRefreshDate != nil
    }

    public init() {}

    private func runTracked<T: Sendable>(_ operation: @escaping @Sendable () async throws -> T) async throws -> T {
        try Task.checkCancellation()
        let id = UUID()
        let task = Task<T, Error> {
            try await operation()
        }
        activeTaskCancellers[id] = { task.cancel() }
        defer { activeTaskCancellers.removeValue(forKey: id) }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// Serializes mutating Homebrew workflows (`update`, `upgrade`, `install`, `uninstall`) so Homebrew's
    /// internal lock is respected while allowing read-only and unrelated tasks to run concurrently.
    private func withHomebrewMutationLock<T: Sendable>(
        generation: UUID,
        _ body: () async throws -> T
    ) async throws -> T {
        try Task.checkCancellation()
        if isMutatingHomebrew {
            let waiterID = UUID()
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    mutationWaiters.append((id: waiterID, continuation: continuation))
                }
            } onCancel: {
                Task { @MainActor [weak self] in
                    self?.cancelMutationWaiter(id: waiterID)
                }
            }
        }
        guard generation == activeGeneration, !Task.isCancelled else {
            throw CancellationError()
        }
        isMutatingHomebrew = true
        defer {
            isMutatingHomebrew = false
            resumeNextMutationWaiter()
        }
        return try await body()
    }

    private func cancelMutationWaiter(id: UUID) {
        guard let index = mutationWaiters.firstIndex(where: { $0.id == id }) else { return }
        let waiter = mutationWaiters.remove(at: index)
        waiter.continuation.resume(throwing: CancellationError())
    }

    private func resumeNextMutationWaiter() {
        guard !mutationWaiters.isEmpty else { return }
        let next = mutationWaiters.removeFirst()
        next.continuation.resume()
    }
    
    private func cacheKey(name: String, isCask: Bool) -> String {
        let cleanName = name.trimmingCharacters(in: .whitespaces).lowercased()
        return "\(cleanName):\(isCask ? "cask" : "formula")"
    }
    
    public func cachedPackageDetail(name: String, isCask: Bool) -> PackageDetail? {
        packageDetailCache[cacheKey(name: name, isCask: isCask)]
    }
    
    public func setCachedPackageDetail(_ detail: PackageDetail) {
        let key = cacheKey(name: detail.name, isCask: detail.isCask)
        packageDetailCache[key] = detail
        if let existingIdx = packageDetailCacheOrder.firstIndex(of: key) {
            packageDetailCacheOrder.remove(at: existingIdx)
        }
        packageDetailCacheOrder.append(key)
        while packageDetailCacheOrder.count > Self.maxDetailCacheCount {
            let evicted = packageDetailCacheOrder.removeFirst()
            packageDetailCache.removeValue(forKey: evicted)
        }
    }
    
    public func attach(host: DropletHost) {
        self.host = host
        self.activeGeneration = UUID()
        notificationCancellable?.cancel()
        notificationCancellable = host.notifications.events.sink { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleNotificationEvent(event)
            }
        }
        BrewLogger.shared.info("BrewState attached to host")
    }
    
    public func detach() {
        notificationCancellable?.cancel()
        notificationCancellable = nil
        host?.notifications.withdrawAll()
        if liveActivityActive {
            liveActivitySubject.send(nil)
            host?.liveActivity.yield(reason: .idle)
            liveActivityActive = false
        }
        commandCenterLiveStatusSubject.send(nil)
        host = nil
        activeGeneration = UUID()

        activeRefreshTask?.cancel()
        activeRefreshTask = nil
        activeSearchTask?.cancel()
        activeSearchTask = nil
        activeDetailRequestID = nil
        activeSearchRequestID = nil

        let waiters = mutationWaiters
        mutationWaiters.removeAll()
        isMutatingHomebrew = false
        for waiter in waiters {
            waiter.continuation.resume(throwing: CancellationError())
        }

        let cancellers = activeTaskCancellers.values
        activeTaskCancellers.removeAll()
        for cancel in cancellers {
            cancel()
        }
        BrewService.terminateAllActiveProcesses()

        clearActivity()
        lastRefreshDate = nil
        lastNotifiedOutdatedIDs.removeAll()
        isLoading = false
        isUpdatingBrew = false
        isUpdatingAll = false
        isSearching = false
        isLoadingDetail = false
        updatingPackageNames.removeAll()
        installingPackages.removeAll()
        activeOperationLabel = ""
        activeOperationStartedAt = nil
        selectedPackageDetail = nil
        packageHistory.removeAll()
        packageDetailCache.removeAll()
        packageDetailCacheOrder.removeAll()
        searchResults.removeAll()
        outdatedPackages.removeAll()
        installedPackages.removeAll()
        errorMessage = nil
        BrewLogger.shared.info("BrewState detached")
    }

    private func handleNotificationEvent(_ event: DropletNotificationEvent) {
        switch event {
        case .opened("brew-updates"), .action("brew-updates", "open-settings"):
            showUpdatesOnly = true
            selectedTab = 0
            host?.workspace.openSettings()
        case .action("brew-updates", "update-all"):
            Task { await upgradeAll() }
        default:
            break
        }
    }

    private func syncLiveSurfaces() {
        guard host != nil else { return }

        let newLabel: String?
        if isUpdatingAll {
            let count = outdatedPackages.count
            newLabel = count > 0
                ? String(format: String(dropletLocalized: "Updating %lld…"), locale: Locale.current, count)
                : String(dropletLocalized: "Updating all…")
        } else if isUpdatingBrew {
            newLabel = String(dropletLocalized: "Updating Homebrew")
        } else if let firstInstall = installingPackages.sorted().first {
            let name = firstInstall.replacingOccurrences(of: "-cask", with: "").replacingOccurrences(of: "-formula", with: "")
            newLabel = String(format: String(dropletLocalized: "Installing %@"), locale: Locale.current, name)
        } else if let firstUpdate = updatingPackageNames.sorted().first {
            let name = firstUpdate.replacingOccurrences(of: "-cask", with: "").replacingOccurrences(of: "-formula", with: "")
            newLabel = String(format: String(dropletLocalized: "Updating %@"), locale: Locale.current, name)
        } else {
            newLabel = nil
        }

        if let newLabel {
            activeOperationLabel = newLabel
            if activeOperationStartedAt == nil {
                activeOperationStartedAt = Date()
            }
            if !liveActivityActive {
                liveActivityActive = true
                liveActivitySubject.send(
                    LiveActivityState(
                        priority: .progress,
                        kind: .custom,
                        accessibilityTitle: String(dropletLocalized: "Brew Manager"),
                        accessibilityValue: { [weak self] in
                            self?.activeOperationLabel ?? ""
                        }
                    )
                )
            }
            commandCenterLiveStatusSubject.send(
                DropletCommandCenterLiveStatus(
                    text: newLabel,
                    systemImage: "arrow.triangle.2.circlepath",
                    accessibilityLabel: newLabel
                )
            )
        } else {
            activeOperationLabel = ""
            activeOperationStartedAt = nil
            if liveActivityActive {
                liveActivityActive = false
                liveActivitySubject.send(nil)
                host?.liveActivity.yield(reason: .idle)
            }
            let count = outdatedPackages.count
            if count > 0 {
                let text = count == 1
                    ? String(dropletLocalized: "1 update")
                    : String(format: String(dropletLocalized: "%lld updates"), locale: Locale.current, count)
                let accessibility = String(format: String(dropletLocalized: "%@ available in Homebrew"), locale: Locale.current, text)
                commandCenterLiveStatusSubject.send(
                    DropletCommandCenterLiveStatus(
                        text: text,
                        systemImage: "shippingbox.fill",
                        accessibilityLabel: accessibility,
                        tintHex: "#F59E0B"
                    )
                )
            } else {
                commandCenterLiveStatusSubject.send(nil)
            }
        }
        host?.commandCenter.invalidateLiveStatus()
    }

    private func notifyOutdatedIfNeeded() {
        let currentIDs = Set(outdatedPackages.map(\.id))
        if outdatedPackages.isEmpty {
            lastNotifiedOutdatedIDs.removeAll()
            host?.notifications.withdraw(id: "brew-updates")
            return
        }
        guard !currentIDs.isSubset(of: lastNotifiedOutdatedIDs) else { return }
        lastNotifiedOutdatedIDs = currentIDs

        let count = outdatedPackages.count
        let title = count == 1
            ? String(dropletLocalized: "1 Homebrew update available")
            : String(format: String(dropletLocalized: "%lld Homebrew updates available"), locale: Locale.current, count)
        let previewNames = outdatedPackages.prefix(3).map(\.name).joined(separator: ", ")
        let body = count > 3
            ? String(format: String(dropletLocalized: "%@ +%lld more"), locale: Locale.current, previewNames, count - 3)
            : previewNames
        let notice = DropletNotification(
            id: "brew-updates",
            threadID: "brew-updates",
            title: title,
            body: body,
            systemImage: "shippingbox.fill",
            actions: [
                DropletNotificationAction(id: "update-all", title: String(dropletLocalized: "Update all")),
                DropletNotificationAction(id: "open-settings", title: String(dropletLocalized: "Open"))
            ]
        )
        _ = host?.notifications.post(notice)
    }

    private var executablePath: String {
        guard let host = host else { return "/opt/homebrew/bin/brew" }
        return service.getExecutablePath(from: host.preferences)
    }
    
    private var dismissalTask: Task<Void, Never>?
    
    private func scheduleDismissal() {
        dismissalTask?.cancel()
        dismissalTask = Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            self.isRefreshSuccess = false
            self.isUpdateSuccess = false
        }
    }
    
    public func clearActivity() {
        dismissalTask?.cancel()
        isRefreshSuccess = false
        isUpdateSuccess = false
    }

    public func refreshIfNeeded(maxAge: TimeInterval = 300) async {
        if let activeRefreshTask {
            _ = await activeRefreshTask.value
            return
        }
        guard !isUpdatingBrew, !isUpdatingAll else { return }
        if let lastRefreshDate, Date().timeIntervalSince(lastRefreshDate) < maxAge {
            return
        }
        await refresh()
    }
    
    @discardableResult
    public func refresh(generation: UUID? = nil) async -> Bool {
        let gen = generation ?? activeGeneration
        if let activeRefreshTask, gen == activeGeneration {
            return await activeRefreshTask.value
        }

        let task = Task<Bool, Never> { @MainActor [weak self] in
            guard let self else { return false }
            self.isLoading = true
            self.errorMessage = nil
            defer {
                if gen == self.activeGeneration {
                    self.isLoading = false
                }
            }

            do {
                let exe = self.executablePath
                let (fetchedVersion, outdatedRes, installedRes) = try await self.runTracked { [service = self.service] in
                    async let v = service.checkVersion(executable: exe)
                    async let o = service.fetchOutdated(executable: exe)
                    async let i = service.fetchInstalled(executable: exe)
                    return try await (v, o, i)
                }

                guard gen == self.activeGeneration, !Task.isCancelled else { return false }
                self.version = fetchedVersion
                self.outdatedPackages = outdatedRes.formulae + outdatedRes.casks.map { var c = $0; c.isCask = true; return c }
                self.installedPackages = installedRes.formulae + installedRes.casks.map { var c = $0; c.isCask = true; return c }
                self.lastRefreshDate = Date()
                self.syncLiveSurfaces()
                self.notifyOutdatedIfNeeded()
                self.host?.commandCenter.reloadTiles()
                self.host?.thunderstorm.invalidateResults()
                BrewLogger.shared.info("Refresh complete: \(self.outdatedPackages.count) outdated, \(self.installedPackages.count) installed")
            } catch is CancellationError {
                return false
            } catch {
                guard gen == self.activeGeneration, !Task.isCancelled else { return false }
                self.errorMessage = error.localizedDescription
                self.host?.log.error("BrewState refresh failed: \(error.localizedDescription)")
                BrewLogger.shared.error("Refresh failed: \(error.localizedDescription)")
                return false
            }

            guard gen == self.activeGeneration, !Task.isCancelled else { return false }
            self.isRefreshSuccess = true
            self.scheduleDismissal()
            return true
        }

        activeRefreshTask = task
        let succeeded = await task.value
        if gen == activeGeneration {
            activeRefreshTask = nil
        }
        return succeeded
    }
    
    @discardableResult
    public func updateBrew() async -> Bool {
        let gen = activeGeneration
        BrewLogger.shared.info("Updating Homebrew...")
        do {
            return try await withHomebrewMutationLock(generation: gen) {
                isUpdatingBrew = true
                syncLiveSurfaces()
                defer {
                    if gen == activeGeneration {
                        isUpdatingBrew = false
                        syncLiveSurfaces()
                    }
                }
                let exe = executablePath
                try await runTracked { [service] in
                    try await service.updateBrew(executable: exe)
                }
                guard gen == activeGeneration, !Task.isCancelled else { return false }
                let refreshed = await refresh(generation: gen)
                guard gen == activeGeneration, !Task.isCancelled, refreshed else { return false }
                isUpdateSuccess = true
                scheduleDismissal()
                return true
            }
        } catch is CancellationError {
            return false
        } catch {
            guard gen == activeGeneration, !Task.isCancelled else { return false }
            let prefix = String(format: String(dropletLocalized: "Update failed: %@"), locale: Locale.current, error.localizedDescription)
            self.errorMessage = prefix
            BrewLogger.shared.error("Homebrew update failed: \(error.localizedDescription)")
            return false
        }
    }
    
    private func presentStatusHUD(
        title: String,
        message: String,
        systemImage: String,
        tint: Color,
        actions: [DropletHUDAction] = []
    ) {
        let card = DropletHUDCard(
            title: title,
            message: message,
            art: nil,
            systemImage: systemImage,
            tint: tint,
            progress: nil,
            trailingText: nil,
            actions: actions
        )
        _ = host?.hud.present(DropletHUDRequest(
            id: "brewmanager-hud",
            duration: 4.5,
            priority: .normal,
            accessibilityLabel: "\(title). \(message)",
            card: card,
            isExpanded: true
        ) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
        } trailing: {
            Text(verbatim: title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                .lineLimit(1)
        })
    }

    private func openPackageAction(name: String, isCask: Bool) -> DropletHUDAction {
        let pageID = isCask ? "cask-\(name)" : "package-\(name)"
        return DropletHUDAction(title: String(dropletLocalized: "Open"), isPrimary: true) { [weak self] in
            self?.host?.workspace.openSettingsPage(pageID, title: name)
        }
    }

    @discardableResult
    public func upgradeAll() async -> Bool {
        let gen = activeGeneration
        BrewLogger.shared.info("Upgrading all packages...")
        do {
            return try await withHomebrewMutationLock(generation: gen) {
                let targetCount = outdatedPackages.count
                isUpdatingAll = true
                syncLiveSurfaces()
                defer {
                    if gen == activeGeneration {
                        isUpdatingAll = false
                        syncLiveSurfaces()
                    }
                }
                let exe = executablePath
                try await runTracked { [service] in
                    try await service.upgradeAll(executable: exe)
                }
                guard gen == activeGeneration, !Task.isCancelled else { return false }
                self.outdatedPackages = []
                let refreshed = await refresh(generation: gen)
                guard gen == activeGeneration, !Task.isCancelled, refreshed else { return false }
                let message: String
                if targetCount == 1 {
                    message = String(dropletLocalized: "1 package upgraded")
                } else if targetCount > 1 {
                    message = String(format: String(dropletLocalized: "%lld packages upgraded"), locale: Locale.current, targetCount)
                } else {
                    message = String(dropletLocalized: "All packages are up to date")
                }
                presentStatusHUD(
                    title: String(dropletLocalized: "Updated all packages"),
                    message: message,
                    systemImage: "checkmark.circle.fill",
                    tint: .green
                )
                return true
            }
        } catch is CancellationError {
            return false
        } catch {
            guard gen == activeGeneration, !Task.isCancelled else { return false }
            self.errorMessage = String(format: String(dropletLocalized: "Upgrade failed: %@"), locale: Locale.current, error.localizedDescription)
            BrewLogger.shared.error("Upgrade all failed: \(error.localizedDescription)")
            return false
        }
    }
    
    public func selectPackage(name: String, isCask: Bool, forceRefresh: Bool = false) async {
        let gen = activeGeneration
        let requestID = UUID()
        activeDetailRequestID = requestID
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        isLoadingDetail = true
        defer {
            if gen == activeGeneration, activeDetailRequestID == requestID {
                isLoadingDetail = false
            }
        }
        
        if !forceRefresh, let cached = cachedPackageDetail(name: trimmedName, isCask: isCask) {
            self.selectedPackageDetail = cached
            return
        }
        
        if selectedPackageDetail?.name.caseInsensitiveCompare(trimmedName) != .orderedSame || selectedPackageDetail?.isCask != isCask {
            self.selectedPackageDetail = nil
        }
        
        do {
            let exe = executablePath
            let detail = try await runTracked { [service] in
                try await service.fetchPackageDetail(executable: exe, name: trimmedName, isCask: isCask)
            }
            guard gen == activeGeneration, activeDetailRequestID == requestID, !Task.isCancelled else {
                BrewLogger.shared.info("selectPackage cancelled or generation mismatch for \(trimmedName)")
                return
            }
            self.selectedPackageDetail = detail
            self.setCachedPackageDetail(detail)
            BrewLogger.shared.info("selectPackage successfully loaded detail for \(trimmedName)")
        } catch is CancellationError {
            return
        } catch {
            guard gen == activeGeneration, activeDetailRequestID == requestID, !Task.isCancelled else { return }
            host?.log.notice("Could not fetch full details for \(trimmedName): \(error.localizedDescription)")
            BrewLogger.shared.notice("Could not fetch full details for \(trimmedName): \(error.localizedDescription)")
            
            if self.selectedPackageDetail == nil {
                let fallback = buildFallbackDetail(name: trimmedName, isCask: isCask)
                self.selectedPackageDetail = fallback
                self.setCachedPackageDetail(fallback)
            }
        }
    }

    private func buildFallbackDetail(name: String, isCask: Bool) -> PackageDetail {
        let existingInstalled = installedPackages.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame && $0.isCask == isCask })
        let existingOutdated = outdatedPackages.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame && $0.isCask == isCask })
        let existingSearch = searchResults.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame && $0.isCask == isCask })
        let installedVer = existingInstalled?.installed?.first?.version ?? existingInstalled?.version
        let currentVer = existingOutdated?.currentVersion
            ?? (existingInstalled != nil && existingOutdated == nil ? installedVer : nil)
            ?? String(dropletLocalized: "Unknown")
        return PackageDetail(
            name: name,
            displayName: name,
            isCask: isCask,
            tap: isCask ? "homebrew/cask" : "homebrew/core",
            desc: existingInstalled?.desc ?? existingSearch?.description,
            homepage: nil,
            license: nil,
            currentVersion: currentVer,
            installedVersions: existingInstalled?.installed?.compactMap(\.version) ?? (installedVer != nil ? [installedVer!] : []),
            isOutdated: existingOutdated != nil,
            isInstalled: existingInstalled != nil,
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
    }

    /// Fetches metadata for a package without modifying the Settings detail selection.
    public func fetchPackageDetailSnapshot(name: String, isCask: Bool) async throws -> PackageDetail {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let cached = cachedPackageDetail(name: trimmedName, isCask: isCask) {
            return cached
        }
        let gen = activeGeneration
        let exe = executablePath
        let detail = try await runTracked { [service] in
            try await service.fetchPackageDetail(executable: exe, name: trimmedName, isCask: isCask)
        }
        if gen == activeGeneration {
            setCachedPackageDetail(detail)
        }
        return detail
    }
    
    public func navigateToPackage(name: String, isCask: Bool) async {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        if let current = selectedPackageDetail {
            if current.name.caseInsensitiveCompare(trimmedName) == .orderedSame && current.isCask == isCask {
                await selectPackage(name: trimmedName, isCask: isCask)
                return
            }
            if packageHistory.count >= 50 {
                packageHistory.removeFirst()
            }
            packageHistory.append(current)
        }
        await selectPackage(name: trimmedName, isCask: isCask)
    }
    
    public func popPackageHistory() {
        if !packageHistory.isEmpty {
            selectedPackageDetail = packageHistory.removeLast()
        } else {
            closePackageDetail()
        }
    }
    
    public func closePackageDetail() {
        selectedPackageDetail = nil
        packageHistory = []
        isLoadingDetail = false
    }
    
    @discardableResult
    public func upgrade(name: String, isCask: Bool) async -> Bool {
        let gen = activeGeneration
        let pkgId = "\(name)-\(isCask ? "cask" : "formula")"
        BrewLogger.shared.info("Upgrading package \(name)...")
        do {
            return try await withHomebrewMutationLock(generation: gen) {
                updatingPackageNames.insert(pkgId)
                syncLiveSurfaces()
                defer {
                    updatingPackageNames.remove(pkgId)
                    syncLiveSurfaces()
                }
                let exe = executablePath
                try await runTracked { [service] in
                    try await service.upgradePackage(executable: exe, name: name, isCask: isCask)
                }
                guard gen == activeGeneration, !Task.isCancelled else { return false }

                self.outdatedPackages.removeAll(where: {
                    $0.name.caseInsensitiveCompare(name) == .orderedSame && $0.isCask == isCask
                })

                if var current = selectedPackageDetail, current.name.caseInsensitiveCompare(name) == .orderedSame && current.isCask == isCask {
                    current = PackageDetail(
                        name: current.name,
                        displayName: current.displayName,
                        isCask: current.isCask,
                        tap: current.tap,
                        desc: current.desc,
                        homepage: current.homepage,
                        license: current.license,
                        currentVersion: current.currentVersion,
                        installedVersions: [current.currentVersion],
                        isOutdated: false,
                        isInstalled: true,
                        dependencies: current.dependencies,
                        buildDependencies: current.buildDependencies,
                        dependents: current.dependents,
                        caveats: current.caveats,
                        conflictsWith: current.conflictsWith,
                        autoUpdates: current.autoUpdates,
                        installedOn: current.installedOn,
                        installedReason: current.installedReason,
                        installedSize: current.installedSize
                    )
                    self.selectedPackageDetail = current
                    self.setCachedPackageDetail(current)
                }

                let refreshed = await refresh(generation: gen)
                guard gen == activeGeneration, !Task.isCancelled, refreshed else { return false }
                if selectedPackageDetail?.name.caseInsensitiveCompare(name) == .orderedSame && selectedPackageDetail?.isCask == isCask {
                    await selectPackage(name: name, isCask: isCask, forceRefresh: true)
                    guard gen == activeGeneration, !Task.isCancelled else { return false }
                }

                presentStatusHUD(
                    title: String(format: String(dropletLocalized: "Updated %@"), locale: Locale.current, name),
                    message: isCask ? String(dropletLocalized: "Cask upgraded") : String(dropletLocalized: "Formula upgraded"),
                    systemImage: "checkmark.circle.fill",
                    tint: .green,
                    actions: [openPackageAction(name: name, isCask: isCask)]
                )
                BrewLogger.shared.info("Successfully upgraded \(name)")
                return true
            }
        } catch is CancellationError {
            return false
        } catch {
            guard gen == activeGeneration, !Task.isCancelled else { return false }
            self.errorMessage = String(format: String(dropletLocalized: "Upgrade failed for %@: %@"), locale: Locale.current, name, error.localizedDescription)
            BrewLogger.shared.error("Upgrade failed for \(name): \(error.localizedDescription)")
            return false
        }
    }
    
    public func upgrade(package: OutdatedPackage) async {
        await upgrade(name: package.name, isCask: package.isCask)
    }
    
    @discardableResult
    public func uninstall(name: String, isCask: Bool) async -> Bool {
        let gen = activeGeneration
        let pkgId = "\(name)-\(isCask ? "cask" : "formula")"
        BrewLogger.shared.info("Uninstalling package \(name)...")
        do {
            return try await withHomebrewMutationLock(generation: gen) {
                updatingPackageNames.insert(pkgId)
                syncLiveSurfaces()
                defer {
                    updatingPackageNames.remove(pkgId)
                    syncLiveSurfaces()
                }
                let exe = executablePath
                try await runTracked { [service] in
                    try await service.uninstallPackage(executable: exe, name: name, isCask: isCask)
                }
                guard gen == activeGeneration, !Task.isCancelled else { return false }

                self.installedPackages.removeAll(where: {
                    $0.name.caseInsensitiveCompare(name) == .orderedSame && $0.isCask == isCask
                })
                self.outdatedPackages.removeAll(where: {
                    $0.name.caseInsensitiveCompare(name) == .orderedSame && $0.isCask == isCask
                })
                let removedKey = cacheKey(name: name, isCask: isCask)
                self.packageDetailCache.removeValue(forKey: removedKey)
                self.packageDetailCacheOrder.removeAll(where: { $0 == removedKey })

                let refreshed = await refresh(generation: gen)
                guard gen == activeGeneration, !Task.isCancelled, refreshed else { return false }
                if selectedPackageDetail?.name.caseInsensitiveCompare(name) == .orderedSame && selectedPackageDetail?.isCask == isCask {
                    await selectPackage(name: name, isCask: isCask, forceRefresh: true)
                    guard gen == activeGeneration, !Task.isCancelled else { return false }
                }

                presentStatusHUD(
                    title: String(format: String(dropletLocalized: "Deleted %@"), locale: Locale.current, name),
                    message: String(dropletLocalized: "Removed from Homebrew"),
                    systemImage: "trash.fill",
                    tint: .secondary
                )
                BrewLogger.shared.info("Successfully uninstalled \(name)")
                return true
            }
        } catch is CancellationError {
            return false
        } catch {
            guard gen == activeGeneration, !Task.isCancelled else { return false }
            self.errorMessage = String(format: String(dropletLocalized: "Uninstall failed for %@: %@"), locale: Locale.current, name, error.localizedDescription)
            BrewLogger.shared.error("Uninstall failed for \(name): \(error.localizedDescription)")
            return false
        }
    }
    
    public func uninstall(package: InstalledPackage) async {
        await uninstall(name: package.name, isCask: package.isCask)
    }
    
    @discardableResult
    public func install(name: String, isCask: Bool) async -> Bool {
        let gen = activeGeneration
        let pkgId = "\(name)-\(isCask ? "cask" : "formula")"
        BrewLogger.shared.info("Installing package \(name)...")
        do {
            return try await withHomebrewMutationLock(generation: gen) {
                installingPackages.insert(pkgId)
                syncLiveSurfaces()
                defer {
                    installingPackages.remove(pkgId)
                    syncLiveSurfaces()
                }
                let exe = executablePath
                try await runTracked { [service] in
                    try await service.installPackage(executable: exe, name: name, isCask: isCask)
                }
                guard gen == activeGeneration, !Task.isCancelled else { return false }
                let refreshed = await refresh(generation: gen)
                guard gen == activeGeneration, !Task.isCancelled, refreshed else { return false }
                if selectedPackageDetail?.name.caseInsensitiveCompare(name) == .orderedSame && selectedPackageDetail?.isCask == isCask {
                    await selectPackage(name: name, isCask: isCask, forceRefresh: true)
                    guard gen == activeGeneration, !Task.isCancelled else { return false }
                }

                presentStatusHUD(
                    title: String(format: String(dropletLocalized: "Installed %@"), locale: Locale.current, name),
                    message: String(dropletLocalized: "Ready to use"),
                    systemImage: "checkmark.circle.fill",
                    tint: .green,
                    actions: [openPackageAction(name: name, isCask: isCask)]
                )
                BrewLogger.shared.info("Successfully installed \(name)")
                return true
            }
        } catch is CancellationError {
            return false
        } catch {
            guard gen == activeGeneration, !Task.isCancelled else { return false }
            self.errorMessage = String(format: String(dropletLocalized: "Install failed for %@: %@"), locale: Locale.current, name, error.localizedDescription)
            BrewLogger.shared.error("Install failed for \(name): \(error.localizedDescription)")
            return false
        }
    }
    
    public func install(package: BrewPackage) async {
        await install(name: package.name, isCask: package.isCask)
    }

    /// Searches Homebrew without overwriting `searchResults` used by the Settings Discover tab.
    public func searchPackagesInline(query: String) async throws -> [BrewPackage] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else { return [] }
        let exe = executablePath
        return try await runTracked { [service] in
            try await service.searchPackages(executable: exe, query: trimmedQuery)
        }
    }
    
    public func search(query: String) async {
        let gen = activeGeneration
        let trimmedQuery = query.trimmingCharacters(in: .whitespaces)
        activeSearchTask?.cancel()
        activeSearchTask = nil

        guard !trimmedQuery.isEmpty else {
            activeSearchRequestID = nil
            self.isSearching = false
            self.searchResults = []
            self.errorMessage = nil
            return
        }

        let requestID = UUID()
        activeSearchRequestID = requestID
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            self.isSearching = true
            self.errorMessage = nil
            defer {
                if gen == self.activeGeneration, self.activeSearchRequestID == requestID {
                    self.isSearching = false
                }
            }
            BrewLogger.shared.info("Searching packages: \(trimmedQuery)")
            do {
                let exe = self.executablePath
                let res = try await self.runTracked { [service = self.service] in
                    try await service.searchPackages(executable: exe, query: trimmedQuery)
                }
                guard gen == self.activeGeneration, self.activeSearchRequestID == requestID, !Task.isCancelled else { return }
                self.searchResults = res
            } catch is CancellationError {
                return
            } catch {
                guard gen == self.activeGeneration, self.activeSearchRequestID == requestID, !Task.isCancelled else { return }
                self.errorMessage = String(format: String(dropletLocalized: "Search failed: %@"), locale: Locale.current, error.localizedDescription)
                BrewLogger.shared.error("Search failed for \(trimmedQuery): \(error.localizedDescription)")
                self.searchResults = []
            }
        }
        activeSearchTask = task
        await task.value
    }
}
