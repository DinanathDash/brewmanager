//
//  BrewmanagerDroplet.swift
//  Brewmanager
//

import Combine
import DroppyKit
import SwiftUI

/// The class Droppy's loader instantiates, named in the bundle's
/// `NSPrincipalClass`. Keep it empty: it runs before the host is ready.
@objc(BrewmanagerPrincipal)
public final class BrewmanagerPrincipal: NSObject, DropletPrincipal {
    public override init() { super.init() }

    @MainActor public func makeDroplet() -> AnyObject { BrewmanagerDroplet() }
}

/// Brewmanager.
@MainActor
public final class BrewmanagerDroplet: NSObject, ObservableObject, Droplet {
    /// Must equal `DroppyDropletID` in the bundle's Info.plist and `id` in
    /// droplet.json. The loader refuses the bundle if the three disagree.
    public nonisolated static let id: DropletID = "brewmanager"

    public private(set) var host: DropletHost?
    public let state = BrewState()
    private var stateCancellable: AnyCancellable?

    public func activate(host: DropletHost) throws {
        self.host = host
        stateCancellable?.cancel()
        stateCancellable = state.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        state.attach(host: host)
        host.log.info("Brewmanager activated")
    }

    public func deactivate() {
        stateCancellable?.cancel()
        stateCancellable = nil
        state.detach()
        host = nil
    }
}

// MARK: - Shelf widget

extension BrewmanagerDroplet: ShelfWidgetCompositionProviding {
    public var widgetDescriptors: [ShelfWidgetDescriptor] {
        [
            ShelfWidgetDescriptor(
                id: "brewmanager",
                title: String(dropletLocalized: "Brew Manager"),
                systemImage: "shippingbox.fill",
                layoutTraits: ShelfWidgetLayoutTraits(
                    single: ShelfWidgetModeSize(width: 420, contentHeight: 120),
                    split: ShelfWidgetModeSize(width: 210, contentHeight: 96),
                    header: .standard
                ),
                searchKeywords: ["brew", "homebrew", "packages", "updates"]
            )
        ]
    }

    public func makeWidgetContent(_ id: ShelfWidgetID, layout: ShelfWidgetLayout) -> AnyView {
        AnyView(ShelfWidgetView(droplet: self, state: state, layout: layout))
    }

    public func makeWidgetSettingsPopover(_ id: ShelfWidgetID) -> AnyView? { nil }
}

// MARK: - Settings Pane & Pages

extension BrewmanagerDroplet: SettingsPaneProviding {
    public func makeSettingsPane(context: SettingsPaneContext) -> AnyView {
        AnyView(SettingsPaneView(droplet: self, state: state, context: context))
    }
    
    public var settingsSearchEntries: [SettingsSearchEntry] {
        [
            SettingsSearchEntry(title: String(dropletLocalized: "Homebrew executable"), keywords: ["brew", "path", "executable"], anchorID: "brew-executable"),
            SettingsSearchEntry(title: String(dropletLocalized: "Check for updates"), keywords: ["refresh", "update", "homebrew"], anchorID: "check-updates"),
            SettingsSearchEntry(title: String(dropletLocalized: "Activity log"), keywords: ["logs", "export", "diagnostics", "finder"], anchorID: "activity-log")
        ]
    }
}

extension BrewmanagerDroplet: SettingsPagesProviding {
    private func resolvePackageTarget(for pageID: String) -> (name: String, isCask: Bool) {
        let lower = pageID.lowercased()
        if lower.hasPrefix("cask:") {
            return (String(pageID.dropFirst("cask:".count)).trimmingCharacters(in: .whitespaces), true)
        } else if lower.hasPrefix("package:") {
            return (String(pageID.dropFirst("package:".count)).trimmingCharacters(in: .whitespaces), false)
        } else if lower.hasPrefix("formula:") {
            return (String(pageID.dropFirst("formula:".count)).trimmingCharacters(in: .whitespaces), false)
        } else if lower.hasPrefix("cask-") {
            // Check if exact name exists as formula (e.g. formula 'cask-repair')
            let candidate = String(pageID.dropFirst("cask-".count)).trimmingCharacters(in: .whitespaces)
            if state.installedPackages.contains(where: { $0.name.caseInsensitiveCompare(pageID) == .orderedSame && !$0.isCask }) {
                return (pageID, false)
            }
            return (candidate, true)
        } else if lower.hasPrefix("package-") {
            return (String(pageID.dropFirst("package-".count)).trimmingCharacters(in: .whitespaces), false)
        } else if lower.hasPrefix("formula-") {
            return (String(pageID.dropFirst("formula-".count)).trimmingCharacters(in: .whitespaces), false)
        } else if pageID == "package-detail", let current = state.selectedPackageDetail {
            return (current.name, current.isCask)
        } else {
            let trimmed = pageID.trimmingCharacters(in: .whitespaces)
            let isCask = state.installedPackages.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame })?.isCask
                ?? state.outdatedPackages.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame })?.isCask
                ?? false
            return (trimmed, isCask)
        }
    }

    public func makeSettingsPage(id: String, context: SettingsPaneContext) -> AnyView? {
        BrewLogger.shared.info("makeSettingsPage called with id: \(id)")
        let target = resolvePackageTarget(for: id)
        return AnyView(PackageDetailHostView(droplet: self, state: state, packageName: target.name, isCask: target.isCask))
    }

    public func makeSettingsPageToolbar(id: String, context: SettingsPaneContext) -> AnyView? {
        let target = resolvePackageTarget(for: id)
        guard !target.name.isEmpty else { return nil }
        return AnyView(
            DropletSettingsToolbarButton(String(dropletLocalized: "Refresh"), iconOnly: "arrow.clockwise") { [weak self] in
                guard let self else { return }
                Task {
                    await self.state.selectPackage(name: target.name, isCask: target.isCask, forceRefresh: true)
                }
            }
        )
    }
}

// MARK: - HUD

extension BrewmanagerDroplet: HUDPresenting {}
