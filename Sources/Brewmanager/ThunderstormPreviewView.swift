import DroppyKit
import SwiftUI

struct ThunderstormSummaryPreviewView: View {
    @ObservedObject var state: BrewState
    let commandID: String

    var body: some View {
        VStack(alignment: .leading, spacing: DroppySpacing.md) {
            HStack(spacing: DroppySpacing.sm) {
                Image(systemName: "shippingbox.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(AdaptiveColors.selectionBlueAuto)
                VStack(alignment: .leading, spacing: 2) {
                    DropletText("Brew Manager")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AdaptiveColors.primaryTextAuto)
                    Text(state.version)
                        .font(.system(size: 11))
                        .foregroundStyle(AdaptiveColors.secondaryTextAuto)
                }
                Spacer()
            }

            Divider()

            HStack(spacing: DroppySpacing.lg) {
                metricBlock(label: String(dropletLocalized: "Installed"), value: "\(state.installedPackages.count)")
                metricBlock(
                    label: String(dropletLocalized: "Outdated"),
                    value: "\(state.outdatedPackages.count)",
                    highlight: !state.outdatedPackages.isEmpty
                )
            }

            if !state.outdatedPackages.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    DropletText("Pending updates")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AdaptiveColors.secondaryTextAuto)
                    ForEach(state.outdatedPackages.prefix(5)) { pkg in
                        HStack {
                            Text(pkg.name)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(AdaptiveColors.primaryTextAuto)
                                .lineLimit(1)
                            Spacer()
                            Text(pkg.versionTransition)
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(AdaptiveColors.secondaryTextAuto)
                                .lineLimit(1)
                        }
                    }
                }
            } else {
                DropletText("All brews are updated")
                    .font(.system(size: 12))
                    .foregroundStyle(AdaptiveColors.secondaryTextAuto)
            }

            Spacer(minLength: 0)
        }
        .padding(DroppySpacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func metricBlock(label: String, value: String, highlight: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(highlight ? Color.orange : AdaptiveColors.primaryTextAuto)
            Text(verbatim: label)
                .font(.system(size: 11))
                .foregroundStyle(AdaptiveColors.secondaryTextAuto)
        }
    }
}

struct ThunderstormPackagePreviewView: View {
    @ObservedObject var state: BrewState
    let packageName: String
    let isCask: Bool

    @State private var fetchedDetail: PackageDetail?
    @State private var isLoading = false

    private var installedPkg: InstalledPackage? {
        state.installedPackages.first {
            $0.name.caseInsensitiveCompare(packageName) == .orderedSame && $0.isCask == isCask
        }
    }

    private var outdatedPkg: OutdatedPackage? {
        state.outdatedByID["\(packageName)-\(isCask ? "cask" : "formula")"]
            ?? state.outdatedPackages.first {
                $0.name.caseInsensitiveCompare(packageName) == .orderedSame && $0.isCask == isCask
            }
    }

    private var detail: PackageDetail? {
        fetchedDetail ?? state.cachedPackageDetail(name: packageName, isCask: isCask)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DroppySpacing.md) {
                HStack(alignment: .top, spacing: DroppySpacing.sm) {
                    Image(systemName: isCask ? "macwindow" : "terminal.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AdaptiveColors.selectionBlueAuto)
                        .frame(width: 24, height: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(detail?.displayName ?? packageName)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AdaptiveColors.primaryTextAuto)
                            .lineLimit(2)
                        Text(verbatim: isCask
                            ? String(format: String(dropletLocalized: "Cask · %@"), locale: Locale.current, detail?.tap ?? "homebrew/cask")
                            : String(format: String(dropletLocalized: "Formula · %@"), locale: Locale.current, detail?.tap ?? "homebrew/core"))
                            .font(.system(size: 11))
                            .foregroundStyle(AdaptiveColors.secondaryTextAuto)
                    }
                    Spacer()
                    if isLoading {
                        ProgressView().controlSize(.small)
                    }
                }

                if let desc = detail?.desc ?? installedPkg?.desc, !desc.isEmpty {
                    Text(desc)
                        .font(.system(size: 12))
                        .foregroundStyle(AdaptiveColors.secondaryTextAuto)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    if let outdatedPkg {
                        infoRow(String(dropletLocalized: "Status"), value: String(dropletLocalized: "Update available"), valueColor: .orange)
                        infoRow(String(dropletLocalized: "Installed"), value: outdatedPkg.installedVersionString)
                        infoRow(String(dropletLocalized: "Latest"), value: outdatedPkg.currentVersion)
                    } else if let installedPkg {
                        let ver = detail?.installedVersions.first ?? installedPkg.installed?.first?.version ?? installedPkg.version ?? String(dropletLocalized: "Installed")
                        infoRow(String(dropletLocalized: "Status"), value: String(dropletLocalized: "Installed"), valueColor: .green)
                        infoRow(String(dropletLocalized: "Version"), value: ver)
                    } else if let detail {
                        infoRow(String(dropletLocalized: "Status"), value: detail.isInstalled ? String(dropletLocalized: "Installed") : String(dropletLocalized: "Not installed"))
                        infoRow(String(dropletLocalized: "Latest"), value: detail.currentVersion)
                    }

                    if let license = detail?.license, !license.isEmpty {
                        infoRow(String(dropletLocalized: "License"), value: license)
                    }
                    if let installedSize = detail?.installedSize, !installedSize.isEmpty {
                        infoRow(String(dropletLocalized: "Size"), value: installedSize)
                    }
                    if let homepage = detail?.homepage, !homepage.isEmpty {
                        infoRow(String(dropletLocalized: "Homepage"), value: homepage)
                    }
                    if let deps = detail?.dependencies, !deps.isEmpty {
                        infoRow(String(dropletLocalized: "Dependencies"), value: deps.prefix(6).joined(separator: ", ") + (deps.count > 6 ? " +\(deps.count - 6)" : ""))
                    }
                }
            }
            .padding(DroppySpacing.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: "\(packageName):\(isCask)") {
            if let cached = state.cachedPackageDetail(name: packageName, isCask: isCask) {
                fetchedDetail = cached
                return
            }
            isLoading = true
            defer { isLoading = false }
            if let loaded = try? await state.fetchPackageDetailSnapshot(name: packageName, isCask: isCask), !Task.isCancelled {
                fetchedDetail = loaded
            }
        }
    }

    private func infoRow(_ label: String, value: String, valueColor: Color = AdaptiveColors.primaryTextAuto) -> some View {
        HStack(alignment: .top, spacing: DroppySpacing.sm) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(AdaptiveColors.secondaryTextAuto)
                .frame(width: 82, alignment: .leading)
            Text(value)
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(valueColor)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
