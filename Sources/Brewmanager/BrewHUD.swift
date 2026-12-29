import DroppyKit
import SwiftUI

@MainActor
final class BrewHUD {
    private static let statusHUDID = "brewmanager-hud"
    private static let updatesHUDID = "brewmanager-updates-hud"

    private var lastNotifiedOutdatedIDs: Set<String> = []

    func resetTracking() {
        lastNotifiedOutdatedIDs.removeAll()
    }

    func dismissAll(on host: DropletHost?) {
        host?.hud.dismiss(id: Self.statusHUDID)
        host?.hud.dismiss(id: Self.updatesHUDID)
    }

    func notifyOutdatedIfNeeded(
        outdatedPackages: [OutdatedPackage],
        on host: DropletHost?,
        onUpdateAll: @escaping @MainActor @Sendable () -> Void,
        onOpenUpdates: @escaping @MainActor @Sendable () -> Void
    ) {
        if outdatedPackages.isEmpty {
            lastNotifiedOutdatedIDs.removeAll()
            host?.hud.dismiss(id: Self.updatesHUDID)
            return
        }

        let currentIDs = Set(outdatedPackages.map(\.id))
        guard !currentIDs.isSubset(of: lastNotifiedOutdatedIDs) else { return }
        lastNotifiedOutdatedIDs = currentIDs

        let count = outdatedPackages.count
        let title = count == 1
            ? String(dropletLocalized: "1 Homebrew update available")
            : String(format: String(dropletLocalized: "%lld Homebrew updates available"), locale: Locale.current, count)
        let previewNames = outdatedPackages.prefix(3).map(\.name).joined(separator: ", ")
        let message = count > 3
            ? String(format: String(dropletLocalized: "%@ +%lld more"), locale: Locale.current, previewNames, count - 3)
            : previewNames
        let trailingLabel = count == 1
            ? String(dropletLocalized: "1 update")
            : String(format: String(dropletLocalized: "%lld updates"), locale: Locale.current, count)

        presentCard(
            id: Self.updatesHUDID,
            duration: 6.0,
            title: title,
            message: message,
            trailingLabel: trailingLabel,
            systemImage: "shippingbox.fill",
            tint: .orange,
            actions: [
                DropletHUDAction(title: String(dropletLocalized: "Update all"), isPrimary: true, perform: onUpdateAll),
                DropletHUDAction(title: String(dropletLocalized: "Open"), perform: onOpenUpdates)
            ],
            on: host
        )
    }

    func presentUpgradeAllSuccess(upgradedCount: Int, on host: DropletHost?) {
        let message: String
        if upgradedCount == 1 {
            message = String(dropletLocalized: "1 package upgraded")
        } else if upgradedCount > 1 {
            message = String(format: String(dropletLocalized: "%lld packages upgraded"), locale: Locale.current, upgradedCount)
        } else {
            message = String(dropletLocalized: "All packages are up to date")
        }
        presentStatus(
            title: String(dropletLocalized: "Updated all packages"),
            message: message,
            systemImage: "checkmark.circle.fill",
            tint: .green,
            on: host
        )
    }

    func presentPackageUpgraded(
        name: String,
        isCask: Bool,
        on host: DropletHost?,
        onOpen: @escaping @MainActor @Sendable () -> Void
    ) {
        presentStatus(
            title: String(format: String(dropletLocalized: "Updated %@"), locale: Locale.current, name),
            message: isCask ? String(dropletLocalized: "Cask upgraded") : String(dropletLocalized: "Formula upgraded"),
            systemImage: "checkmark.circle.fill",
            tint: .green,
            actions: [DropletHUDAction(title: String(dropletLocalized: "Open"), isPrimary: true, perform: onOpen)],
            on: host
        )
    }

    func presentPackageInstalled(
        name: String,
        on host: DropletHost?,
        onOpen: @escaping @MainActor @Sendable () -> Void
    ) {
        presentStatus(
            title: String(format: String(dropletLocalized: "Installed %@"), locale: Locale.current, name),
            message: String(dropletLocalized: "Ready to use"),
            systemImage: "checkmark.circle.fill",
            tint: .green,
            actions: [DropletHUDAction(title: String(dropletLocalized: "Open"), isPrimary: true, perform: onOpen)],
            on: host
        )
    }

    func presentPackageUninstalled(name: String, on host: DropletHost?) {
        presentStatus(
            title: String(format: String(dropletLocalized: "Deleted %@"), locale: Locale.current, name),
            message: String(dropletLocalized: "Removed from Homebrew"),
            systemImage: "trash.fill",
            tint: .secondary,
            on: host
        )
    }

    private func presentStatus(
        title: String,
        message: String,
        systemImage: String,
        tint: Color,
        actions: [DropletHUDAction] = [],
        on host: DropletHost?
    ) {
        presentCard(
            id: Self.statusHUDID,
            duration: 4.5,
            title: title,
            message: message,
            trailingLabel: title,
            systemImage: systemImage,
            tint: tint,
            actions: actions,
            on: host
        )
    }

    private func presentCard(
        id: String,
        duration: TimeInterval,
        title: String,
        message: String,
        trailingLabel: String,
        systemImage: String,
        tint: Color,
        actions: [DropletHUDAction],
        on host: DropletHost?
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
            id: id,
            duration: duration,
            priority: .normal,
            accessibilityLabel: "\(title). \(message)",
            card: card,
            isExpanded: true
        ) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
        } trailing: {
            Text(verbatim: trailingLabel)
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        })
    }
}
