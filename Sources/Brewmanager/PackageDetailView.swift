import SwiftUI
import AppKit
import DroppyKit

struct PackageDetailHostView: View {
    @ObservedObject var droplet: BrewmanagerDroplet
    @ObservedObject var state: BrewState
    let packageName: String
    let isCask: Bool
    
    private var detail: PackageDetail? {
        if let current = state.selectedPackageDetail, current.name.caseInsensitiveCompare(packageName) == .orderedSame && current.isCask == isCask {
            return current
        }
        return state.cachedPackageDetail(name: packageName, isCask: isCask)
    }
    
    var body: some View {
        DropletSettingsPage {
            if let detail {
                PackageDetailContentView(droplet: droplet, state: state, detail: detail)
            } else {
                DropletSettingsSection(header: { DropletText("Overview") }) {
                    DropletSettingsCard {
                        VStack(alignment: .leading, spacing: DroppySpacing.md) {
                            HStack {
                                Text(packageName)
                                    .font(.system(size: 20, weight: .bold))
                                Spacer()
                                ProgressView().controlSize(.small)
                            }
                            DropletText("Loading package information…")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .navigationTitle(detail?.displayName ?? packageName)
        .task(id: "\(packageName):\(isCask)") {
            await state.selectPackage(name: packageName, isCask: isCask)
        }
    }
}

struct PackageDetailView: View {
    @ObservedObject var droplet: BrewmanagerDroplet
    @ObservedObject var state: BrewState
    let detail: PackageDetail
    
    var body: some View {
        DropletSettingsPage {
            PackageDetailContentView(droplet: droplet, state: state, detail: detail)
        }
        .navigationTitle(detail.displayName)
    }
}

struct PackageDetailContentView: View {
    @ObservedObject var droplet: BrewmanagerDroplet
    @ObservedObject var state: BrewState
    let detail: PackageDetail
    
    @Environment(\.dropletSettingsPageOpener) private var opener
    @State private var isConfirmingUninstall = false
    
    private var isUpdating: Bool {
        state.updatingPackageNames.contains(detail.id) || state.installingPackages.contains(detail.id)
    }
    
    private func navigateToPackage(name: String, isCask: Bool) {
        let pageID = isCask ? "cask-\(name)" : "package-\(name)"
        BrewLogger.shared.info("Navigating to dependent/dependency \(name), pageID=\(pageID), openerPresent=\(opener != nil)")
        if let opener {
            opener(page: pageID, title: name)
        } else {
            let opened = droplet.host?.workspace.openSettingsPage(pageID, title: name) ?? false
            if !opened {
                Task { await state.navigateToPackage(name: name, isCask: isCask) }
            }
        }
    }

    var body: some View {
        Group {
            // Harness fallback back button (only shown when opener == nil in isolated harness)
            if opener == nil {
                if !state.packageHistory.isEmpty {
                    HStack {
                        Button {
                            state.popPackageHistory()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(verbatim: state.packageHistory.last?.displayName ?? String(dropletLocalized: "Back"))
                                    .font(.system(size: 12, weight: .medium))
                            }
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.accentColor)
                        Spacer()
                    }
                    .padding(.horizontal, DroppySpacing.sm)
                    .padding(.top, DroppySpacing.xs)
                } else {
                    HStack {
                        Button {
                            state.closePackageDetail()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 11, weight: .semibold))
                                DropletText("Packages")
                                    .font(.system(size: 12, weight: .medium))
                            }
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.accentColor)
                        Spacer()
                    }
                    .padding(.horizontal, DroppySpacing.sm)
                    .padding(.top, DroppySpacing.xs)
                }
            }
            
            // 1. Overview Card (Reverted to the clean in-card overview)
            DropletSettingsSection(header: { DropletText("Overview") }) {
                DropletSettingsCard {
                    VStack(alignment: .leading, spacing: DroppySpacing.sm) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(detail.displayName)
                                    .font(.system(size: 20, weight: .bold))
                                
                                HStack(spacing: DroppySpacing.xs) {
                                    DropletText(detail.isCask ? "Cask" : "Formula")
                                        .font(.system(size: 11, weight: .semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Color.secondary.opacity(0.15)))
                                    
                                    Text(detail.tap)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            
                            Spacer()
                            
                            // Status Badge
                            if detail.isOutdated {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                    DropletText("Update Available")
                                }
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color.orange)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.orange.opacity(0.12)))
                            } else if detail.isInstalled {
                                HStack(spacing: 4) {
                                    Image(systemName: "checkmark.circle.fill")
                                    DropletText("Installed")
                                }
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color.green)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.green.opacity(0.12)))
                            } else {
                                DropletText("Not Installed")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(Color.secondary.opacity(0.12)))
                            }
                        }
                        
                        if let desc = detail.desc, !desc.isEmpty {
                            Text(desc)
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        
                        Divider().padding(.vertical, 2)
                        
                        // Action Buttons Row (Right-aligned)
                        HStack(spacing: DroppySpacing.sm) {
                            Spacer()
                            
                            if isUpdating {
                                HStack(spacing: DroppySpacing.xsm) {
                                    ProgressView().controlSize(.small)
                                    DropletText("Processing...")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                }
                            } else {
                                if detail.isOutdated {
                                    Button {
                                        Task { await state.upgrade(name: detail.name, isCask: detail.isCask) }
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: "arrow.triangle.2.circlepath")
                                            Text(verbatim: String(format: String(dropletLocalized: "Upgrade to %@"), locale: Locale.current, detail.currentVersion))
                                        }
                                    }
                                    .dropletSettingsButton(prominent: true)
                                } else if !detail.isInstalled {
                                    Button {
                                        Task { await state.install(name: detail.name, isCask: detail.isCask) }
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: "arrow.down.circle.fill")
                                            DropletText("Install")
                                        }
                                    }
                                    .dropletSettingsButton(prominent: true)
                                }
                                
                                if detail.isInstalled {
                                    Button(role: .destructive) {
                                        guard !isConfirmingUninstall else { return }
                                        isConfirmingUninstall = true
                                        Task { @MainActor in
                                            defer { isConfirmingUninstall = false }
                                            let confirmed = await DropletConfirmationDialog.confirm(
                                                title: String(format: String(dropletLocalized: "Delete %@?"), locale: Locale.current, detail.displayName),
                                                message: String(dropletLocalized: "This will run brew uninstall and cannot be undone."),
                                                confirmTitle: String(dropletLocalized: "Delete"),
                                                symbol: "trash.fill",
                                                isDestructive: true
                                            )
                                            guard confirmed else { return }
                                            let uninstalled = await state.uninstall(name: detail.name, isCask: detail.isCask)
                                            if uninstalled {
                                                if opener != nil {
                                                    _ = droplet.host?.workspace.goBackInSettings()
                                                } else {
                                                    state.closePackageDetail()
                                                }
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: "trash")
                                            DropletText("Uninstall")
                                        }
                                    }
                                    .disabled(isConfirmingUninstall)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            
            // 2. Caveats (Immediately after Overview)
            if let caveats = detail.caveats, !caveats.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                DropletSettingsSection(header: { DropletText("Caveats") }) {
                    DropletSettingsCard {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(Color.orange)
                                DropletText("Important notes")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            Text(caveats)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            
            // 3. Version & Installation Details Card
            DropletSettingsSection(header: { DropletText("Version & Installation") }) {
                DropletSettingsCard {
                    if detail.isInstalled {
                        DropletControlRow(title: String(dropletLocalized: "Installed version")) {
                            Text(detail.installedVersionString)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        
                        if let installedOn = detail.installedOn {
                            DropletControlRow(title: String(dropletLocalized: "Installed on")) {
                                Text(installedOn)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        
                        if let reason = detail.installedReason {
                            DropletControlRow(title: String(dropletLocalized: "Install reason")) {
                                Text(reason)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        
                        if let size = detail.installedSize {
                            DropletControlRow(title: String(dropletLocalized: "Installed size")) {
                                Text(size)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    
                    DropletControlRow(title: String(dropletLocalized: "Latest version")) {
                        Text(detail.currentVersion)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    
                    if let autoUpdates = detail.autoUpdates {
                        DropletControlRow(title: String(dropletLocalized: "Auto-updates")) {
                            DropletText(autoUpdates ? "Yes" : "No")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            
            // 4. Information Card (Links, License)
            DropletSettingsSection(header: { DropletText("Information") }) {
                DropletSettingsCard {
                    if let homepage = detail.homepage, let url = URL(string: homepage) {
                        DropletControlRow(title: String(dropletLocalized: "Homepage")) {
                            Button {
                                NSWorkspace.shared.open(url)
                            } label: {
                                HStack(spacing: 4) {
                                    Text(homepage)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Image(systemName: "arrow.up.right.square")
                                        .font(.system(size: 11))
                                }
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    
                    if let license = detail.license {
                        DropletControlRow(title: String(dropletLocalized: "License")) {
                            Text(license)
                                .foregroundStyle(.secondary)
                        }
                    }
                    
                    DropletControlRow(title: String(dropletLocalized: "Identifier")) {
                        Text(detail.name)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            
            // 5. Dependencies
            if !detail.dependencies.isEmpty || !detail.buildDependencies.isEmpty {
                DropletSettingsSection(header: { DropletText("Dependencies") }) {
                    DropletSettingsCard {
                        if !detail.dependencies.isEmpty {
                            DropletControlRow(title: String(dropletLocalized: "Required")) {
                                FlowLayout(spacing: 6) {
                                    ForEach(detail.dependencies, id: \.self) { dep in
                                        Button {
                                            navigateToPackage(name: dep, isCask: false)
                                        } label: {
                                            Text(dep)
                                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 3)
                                                .background(
                                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                        .fill(Color.secondary.opacity(0.12))
                                                )
                                        }
                                        .buttonStyle(.plain)
                                        .help(String(format: String(dropletLocalized: "View %@"), locale: Locale.current, dep))
                                    }
                                }
                            }
                        }
                        
                        if !detail.buildDependencies.isEmpty {
                            DropletControlRow(title: String(dropletLocalized: "Build only")) {
                                FlowLayout(spacing: 6) {
                                    ForEach(detail.buildDependencies, id: \.self) { dep in
                                        Button {
                                            navigateToPackage(name: dep, isCask: false)
                                        } label: {
                                            Text(dep)
                                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 3)
                                                .background(
                                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                        .fill(Color.secondary.opacity(0.12))
                                                )
                                        }
                                        .buttonStyle(.plain)
                                        .help(String(format: String(dropletLocalized: "View %@"), locale: Locale.current, dep))
                                    }
                                }
                            }
                        }
                    }
                }
            }
            
            // 6. Dependents Section (Packages that require this one)
            if !detail.isCask {
                DropletSettingsSection(header: { DropletText("Dependents") }) {
                    DropletSettingsCard {
                        DropletControlRow(title: String(dropletLocalized: "Required by (installed)")) {
                            if detail.dependents.isEmpty {
                                DropletText("No installed packages depend on this formula")
                                    .foregroundStyle(.secondary)
                            } else {
                                FlowLayout(spacing: 6) {
                                    ForEach(detail.dependents, id: \.self) { dep in
                                        Button {
                                            navigateToPackage(name: dep, isCask: false)
                                        } label: {
                                            Text(dep)
                                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 3)
                                                .background(
                                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                        .fill(Color.secondary.opacity(0.12))
                                                )
                                        }
                                        .buttonStyle(.plain)
                                        .help(String(format: String(dropletLocalized: "View %@"), locale: Locale.current, dep))
                                    }
                                }
                            }
                        }
                    }
                }
            }
            
            // 7. Conflicts (if any)
            if !detail.conflictsWith.isEmpty {
                DropletSettingsSection(header: { DropletText("Conflicts With") }) {
                    DropletSettingsCard {
                        DropletControlRow(title: String(dropletLocalized: "Conflicting formulae")) {
                            Text(detail.conflictsWith.joined(separator: ", "))
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - FlowLayout helper for chips

struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 300
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX + size.width > width && currentX > 0 {
                currentX = 0
                currentY += lineHeight + spacing
                lineHeight = 0
            }
            currentX += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: width, height: currentY + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX: CGFloat = bounds.minX
        var currentY: CGFloat = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX + size.width > bounds.maxX && currentX > bounds.minX {
                currentX = bounds.minX
                currentY += lineHeight + spacing
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: currentX, y: currentY), proposal: ProposedViewSize(size))
            currentX += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}
