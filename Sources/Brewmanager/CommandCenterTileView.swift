import DroppyKit
import SwiftUI

struct CommandCenterTileView: View {
    @ObservedObject var droplet: BrewmanagerDroplet
    @ObservedObject var state: BrewState
    let context: DropletCommandCenterTileContext

    private var showsPreviewSample: Bool {
        context.isPreview && !state.hasRefreshed && state.installedPackages.isEmpty && state.outdatedPackages.isEmpty
    }

    private var effectiveOutdated: [OutdatedPackage] {
        if showsPreviewSample {
            return Self.previewSamples
        }
        return state.outdatedPackages
    }

    private var outdatedCount: Int {
        effectiveOutdated.count
    }

    private var installedCount: Int {
        showsPreviewSample ? 42 : state.installedPackages.count
    }

    private var isBusy: Bool {
        !context.isPreview && (state.isLoading || state.isUpdatingAll || state.isUpdatingBrew || !state.updatingPackageNames.isEmpty)
    }

    private var accentColor: Color {
        if isBusy { return AdaptiveColors.selectionBlueAuto }
        if outdatedCount > 0 { return .orange }
        return .green
    }

    private var upToDateProgress: Double? {
        guard !isBusy else { return nil }
        let total = max(installedCount, outdatedCount)
        guard total > 0 else { return nil }
        return Double(max(0, total - outdatedCount)) / Double(total)
    }

    var body: some View {
        Group {
            switch context.target {
            case .islandCompact:
                DropletCommandCenterMetricTile(
                    title: String(dropletLocalized: "Brew"),
                    value: isBusy ? "…" : "\(outdatedCount)",
                    unit: isBusy ? nil : (outdatedCount == 1 ? String(dropletLocalized: " upd") : String(dropletLocalized: " upds")),
                    systemImage: "shippingbox.fill",
                    accentColor: accentColor,
                    target: .islandCompact,
                    isEditing: context.isEditing
                ) {
                    guard context.isLive, !context.isPreview, !context.isEditing else { return }
                    context.openDetail()
                }

            case .tile(.large):
                let items = effectiveOutdated.prefix(4).map { pkg in
                    DropletCommandCenterListItem(
                        id: pkg.id,
                        title: pkg.name,
                        trailingText: pkg.currentVersion,
                        systemImage: pkg.isCask ? "macwindow" : "terminal.fill"
                    )
                }
                let headerTitle = outdatedCount > 0
                    ? "\(String(dropletLocalized: "Brew")) (\(outdatedCount))"
                    : String(dropletLocalized: "Brew")
                let emptyText: String = {
                    if isBusy { return String(dropletLocalized: "Checking Homebrew…") }
                    if installedCount > 0 { return String(format: String(dropletLocalized: "All %lld updated"), locale: Locale.current, installedCount) }
                    return String(dropletLocalized: "All brews updated")
                }()

                DropletCommandCenterListTile(
                    title: headerTitle,
                    systemImage: "shippingbox.fill",
                    items: items,
                    emptyText: emptyText,
                    accentColor: accentColor,
                    isEditing: context.isEditing,
                    headerActionSymbol: "ellipsis.circle"
                ) {
                    guard context.isLive, !context.isPreview, !context.isEditing else { return }
                    context.openDetail()
                } onSelect: { itemID in
                    guard context.isLive, !context.isPreview, !context.isEditing else { return }
                    if let pkg = effectiveOutdated.first(where: { $0.id == itemID }) {
                        let pageID = pkg.isCask ? "cask-\(pkg.name)" : "package-\(pkg.name)"
                        context.dismissPanel()
                        droplet.host?.workspace.openSettingsPage(pageID, title: pkg.name)
                    } else {
                        context.openDetail()
                    }
                }

            case .tile(let size):
                let isSmall = size == .small
                let metricValue: String = {
                    if isBusy { return "…" }
                    if outdatedCount == 0 && !isSmall && state.hasRefreshed {
                        return "0"
                    }
                    return "\(outdatedCount)"
                }()
                let subtitle: String? = {
                    if isBusy { return String(dropletLocalized: "Updating…") }
                    if isSmall {
                        return outdatedCount == 0
                            ? String(dropletLocalized: "Up to date")
                            : (outdatedCount == 1 ? String(dropletLocalized: "Update") : String(dropletLocalized: "Updates"))
                    }
                    // A 1-row (78pt) Wide tile fits one bottom band: keep the progress bar when
                    // available, and only fall back to a subtitle when no progress meter is shown.
                    guard upToDateProgress == nil else { return nil }
                    if outdatedCount == 0 {
                        return installedCount > 0
                            ? String(format: String(dropletLocalized: "%lld packages up to date"), locale: Locale.current, installedCount)
                            : String(dropletLocalized: "All brews updated")
                    }
                    return effectiveOutdated.prefix(2).map(\.name).joined(separator: ", ")
                }()

                DropletCommandCenterMetricTile(
                    title: isSmall ? String(dropletLocalized: "Brew") : String(dropletLocalized: "Brew Manager"),
                    value: metricValue,
                    unit: (isSmall || isBusy) ? nil : (outdatedCount == 1 ? String(dropletLocalized: "update") : String(dropletLocalized: "updates")),
                    subtitle: subtitle,
                    systemImage: "shippingbox.fill",
                    progress: isSmall ? nil : upToDateProgress,
                    accentColor: accentColor,
                    target: context.target,
                    isEditing: context.isEditing
                ) {
                    guard context.isLive, !context.isPreview, !context.isEditing else { return }
                    context.openDetail()
                }

            @unknown default:
                DropletCommandCenterMetricTile(
                    title: String(dropletLocalized: "Brew Manager"),
                    value: isBusy ? "…" : "\(outdatedCount)",
                    unit: isBusy ? nil : (outdatedCount == 1 ? String(dropletLocalized: "update") : String(dropletLocalized: "updates")),
                    systemImage: "shippingbox.fill",
                    accentColor: accentColor,
                    target: context.target,
                    isEditing: context.isEditing
                ) {
                    guard context.isLive, !context.isPreview, !context.isEditing else { return }
                    context.openDetail()
                }
            }
        }
        .task(id: context.isLive) {
            guard context.isLive, !context.isPreview else { return }
            await state.refreshIfNeeded()
        }
    }

    private static let previewSamples: [OutdatedPackage] = [
        OutdatedPackage(name: "git", installedVersions: ["2.48.0"], currentVersion: "2.49.0", isCask: false),
        OutdatedPackage(name: "node", installedVersions: ["22.13.0"], currentVersion: "22.14.0", isCask: false),
        OutdatedPackage(name: "raycast", installedVersions: ["1.92.0"], currentVersion: "1.93.1", isCask: true)
    ]
}

struct CommandCenterDetailPopoverView: View {
    @ObservedObject var droplet: BrewmanagerDroplet
    @ObservedObject var state: BrewState
    let context: DropletCommandCenterDetailContext

    private var isBusy: Bool {
        state.isLoading || state.isUpdatingBrew || state.isUpdatingAll
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DroppySpacing.md) {
            HStack(spacing: DroppySpacing.sm) {
                Image(systemName: "shippingbox.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(state.outdatedPackages.isEmpty ? Color.green : Color.orange)
                VStack(alignment: .leading, spacing: 1) {
                    DropletText("Brew Manager")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(AdaptiveColors.primaryTextAuto)
                    Text(verbatim: state.installedPackages.isEmpty
                        ? state.version
                        : String(format: String(dropletLocalized: "%lld installed · %lld outdated"), locale: Locale.current, state.installedPackages.count, state.outdatedPackages.count))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(AdaptiveColors.secondaryTextAuto)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Button {
                    Task { await state.refresh() }
                } label: {
                    if state.isLoading {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .buttonStyle(DroppyWashCircleButtonStyle(diameter: 26, tone: .neutral, usesAdaptiveForegrounds: true))
                .disabled(isBusy)
                .help(String(dropletLocalized: "Refresh"))
                .accessibilityLabel(String(dropletLocalized: "Refresh"))
            }

            if let errorMessage = state.errorMessage {
                Text(errorMessage)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }

            if state.outdatedPackages.isEmpty {
                HStack(spacing: DroppySpacing.sm) {
                    Image(systemName: state.isLoading ? "hourglass" : "checkmark.circle.fill")
                        .foregroundStyle(state.isLoading ? AdaptiveColors.secondaryTextAuto : Color.green)
                    DropletText(state.isLoading ? "Checking Homebrew…" : "All brews are updated")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(AdaptiveColors.primaryTextAuto)
                    Spacer()
                }
                .padding(.vertical, DroppySpacing.sm)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(state.outdatedPackages) { pkg in
                            HStack(spacing: DroppySpacing.sm) {
                                Button {
                                    let pageID = pkg.isCask ? "cask-\(pkg.name)" : "package-\(pkg.name)"
                                    context.dismissPanel()
                                    droplet.host?.workspace.openSettingsPage(pageID, title: pkg.name)
                                } label: {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(pkg.name)
                                            .font(.system(size: 12.5, weight: .medium))
                                            .foregroundStyle(AdaptiveColors.primaryTextAuto)
                                            .lineLimit(1)
                                        Text(pkg.versionTransition)
                                            .font(.system(size: 10.5).monospacedDigit())
                                            .foregroundStyle(AdaptiveColors.secondaryTextAuto)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if state.updatingPackageNames.contains(pkg.id) {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Button(String(dropletLocalized: "Update")) {
                                        Task { await state.upgrade(package: pkg) }
                                    }
                                    .dropletSettingsButton()
                                    .disabled(state.isUpdatingAll)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }
                .frame(maxHeight: 200)
            }

            HStack(spacing: DroppySpacing.sm) {
                Button(String(dropletLocalized: "Open Settings")) {
                    if !state.outdatedPackages.isEmpty {
                        state.showUpdatesOnly = true
                    }
                    context.dismissPanel()
                    droplet.host?.workspace.openSettings()
                }
                .dropletSettingsButton()

                Spacer(minLength: 4)

                if !state.outdatedPackages.isEmpty {
                    Button {
                        Task { await state.upgradeAll() }
                    } label: {
                        Text(verbatim: state.isUpdatingAll
                            ? String(dropletLocalized: "Updating…")
                            : String(format: String(dropletLocalized: "Update all (%lld)"), locale: Locale.current, state.outdatedPackages.count))
                    }
                    .dropletSettingsButton(prominent: true)
                    .disabled(state.isUpdatingAll)
                }
            }
        }
        .padding(DroppySpacing.lg)
        .frame(width: max(280, context.width - 16), alignment: .leading)
        .task {
            await state.refreshIfNeeded()
        }
    }
}
