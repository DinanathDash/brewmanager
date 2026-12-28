import SwiftUI
import DroppyKit

struct ShelfWidgetView: View {
    @ObservedObject var droplet: BrewmanagerDroplet
    @ObservedObject var state: BrewState
    let layout: ShelfWidgetLayout

    var body: some View {
        ShelfWidgetScaffold(
            "Brew Manager",
            systemImage: "shippingbox.fill",
            hidesHeaderWhenPaired: true,
            contextMenuItems: { contextMenuItems }
        ) {
            headerTrailing
        } content: {
            DropletWidgetComposition {
                singleContent
            } split: {
                splitContent
            }
        }
        .task(id: layout.isVisible) {
            guard !layout.isPreview, layout.isVisible else { return }
            await state.refreshIfNeeded()
        }
    }

    @ViewBuilder
    private var headerTrailing: some View {
        if state.isLoading || state.isUpdatingBrew {
            ProgressView()
                .controlSize(.small)
        }
        Button {
            Task { await state.refresh() }
        } label: {
            Image(systemName: "arrow.clockwise")
        }
        .disabled(state.isLoading || state.isUpdatingBrew)
        .help(String(dropletLocalized: "Refresh"))
        .accessibilityLabel(String(dropletLocalized: "Refresh"))
    }

    private var contextMenuItems: [DropletLiquidMenuItem] {
        var items: [DropletLiquidMenuItem] = [
            DropletLiquidMenuItem(
                id: "refresh",
                title: String(dropletLocalized: "Refresh"),
                systemImage: "arrow.clockwise",
                isEnabled: !state.isLoading && !state.isUpdatingBrew
            ) {
                Task { await state.refresh() }
            }
        ]
        if !state.outdatedPackages.isEmpty {
            items.append(
                DropletLiquidMenuItem(
                    id: "update-all",
                    title: String(format: String(dropletLocalized: "Update all (%lld)"), locale: Locale.current, state.outdatedPackages.count),
                    systemImage: "arrow.triangle.2.circlepath",
                    isEnabled: !state.isUpdatingAll
                ) {
                    Task { await state.upgradeAll() }
                }
            )
        }
        items.append(
            DropletLiquidMenuItem(
                id: "open-settings",
                title: state.outdatedPackages.isEmpty ? String(dropletLocalized: "Open Brew Manager") : String(dropletLocalized: "View updates"),
                systemImage: "gearshape",
                beginsGroup: true
            ) {
                if !state.outdatedPackages.isEmpty {
                    state.showUpdatesOnly = true
                }
                droplet.host?.workspace.openSettings()
            }
        )
        return items
    }

    @ViewBuilder
    private var singleContent: some View {
        if state.errorMessage != nil && state.installedPackages.isEmpty && state.outdatedPackages.isEmpty {
            ShelfWidgetEmptyState(
                "Refresh failed",
                systemImage: "exclamationmark.triangle.fill",
                message: state.errorMessage,
                action: ShelfWidgetEmptyState.Action("Retry", systemImage: "arrow.clockwise") {
                    Task { await state.refresh() }
                }
            )
        } else if state.isLoading && state.installedPackages.isEmpty && state.outdatedPackages.isEmpty {
            HStack(spacing: layout.metrics.controlSpacing) {
                ProgressView()
                    .controlSize(.small)
                DropletText("Checking Homebrew…")
                    .droppyWidgetText(.secondary)
                    .lineLimit(1)
            }
        } else if state.outdatedPackages.isEmpty {
            HStack(alignment: .center, spacing: layout.metrics.controlSpacing) {
                VStack(alignment: .leading, spacing: 2) {
                    DropletText("All brews are updated")
                        .droppyWidgetText(.title)
                        .lineLimit(1)
                    Text(verbatim: state.installedPackages.isEmpty
                        ? String(format: String(dropletLocalized: "Version: %@"), locale: Locale.current, state.version)
                        : String(format: String(dropletLocalized: "%lld installed · %@"), locale: Locale.current, state.installedPackages.count, state.version))
                        .droppyWidgetText(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: DroppySpacing.md)

                Button(String(dropletLocalized: "View details")) {
                    state.showUpdatesOnly = false
                    droplet.host?.workspace.openSettings()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(alignment: .bottom, spacing: layout.metrics.controlSpacing) {
                VStack(alignment: .leading, spacing: layout.metrics.rowSpacing) {
                    Text(verbatim: state.outdatedPackages.count == 1
                        ? String(dropletLocalized: "1 update available")
                        : String(format: String(dropletLocalized: "%lld updates available"), locale: Locale.current, state.outdatedPackages.count))
                        .droppyWidgetText(.title)
                        .lineLimit(1)
                    ShelfWidgetRows(state.outdatedPackages, id: \.id, maximumRows: 2) { pkg in
                        ShelfWidgetValueRow(pkg.name, value: "\(pkg.installedVersionString) → \(pkg.currentVersion)")
                    }
                }

                Spacer(minLength: DroppySpacing.sm)

                Button(String(dropletLocalized: "View details")) {
                    state.showUpdatesOnly = true
                    droplet.host?.workspace.openSettings()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var splitContent: some View {
        if state.errorMessage != nil && state.installedPackages.isEmpty && state.outdatedPackages.isEmpty {
            ShelfWidgetEmptyState(
                "Refresh failed",
                systemImage: "exclamationmark.triangle.fill",
                action: ShelfWidgetEmptyState.Action("Retry", systemImage: "arrow.clockwise") {
                    Task { await state.refresh() }
                }
            )
        } else if state.isLoading && state.installedPackages.isEmpty && state.outdatedPackages.isEmpty {
            VStack(alignment: .leading, spacing: layout.metrics.rowSpacing) {
                ProgressView()
                    .controlSize(.small)
                DropletText("Checking brews…")
                    .droppyWidgetText(.secondary)
                    .lineLimit(1)
            }
        } else if state.outdatedPackages.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                ShelfWidgetReadout("0")
                DropletText("All brews updated")
                    .droppyWidgetText(.secondary)
                    .lineLimit(1)
                if layout.density != .tight {
                    Text(verbatim: String(format: String(dropletLocalized: "%lld installed"), locale: Locale.current, state.installedPackages.count))
                        .droppyWidgetText(.caption)
                        .lineLimit(1)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 2) {
                ShelfWidgetReadout("\(state.outdatedPackages.count)")
                DropletText(state.outdatedPackages.count == 1 ? "update available" : "updates available")
                    .droppyWidgetText(.secondary)
                    .lineLimit(1)
                if layout.density != .tight, let first = state.outdatedPackages.first {
                    Text(verbatim: state.outdatedPackages.count > 1
                        ? String(format: String(dropletLocalized: "%@ +%lld more"), locale: Locale.current, first.name, state.outdatedPackages.count - 1)
                        : first.name)
                        .droppyWidgetText(.caption)
                        .lineLimit(1)
                }
            }
        }
    }
}
