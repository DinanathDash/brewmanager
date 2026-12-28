import SwiftUI
import DroppyKit

struct SettingsPaneView: View {
    @ObservedObject var droplet: BrewmanagerDroplet
    @ObservedObject var state: BrewState
    let context: SettingsPaneContext
    
    @Environment(\.dropletSettingsPageOpener) private var opener
    
    @State private var searchText = ""
    @State private var discoverSearchText = ""
    @State private var isExportingLogs = false
    
    var filteredPackages: [InstalledPackage] {
        var pkgs = state.installedPackages
        if state.showUpdatesOnly {
            pkgs = pkgs.filter { state.outdatedByID[$0.id] != nil }
        }
        let query = searchText.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            pkgs = pkgs.filter { pkg in
                let matchesName = pkg.name.localizedCaseInsensitiveContains(query)
                let matchesDesc = pkg.desc?.localizedCaseInsensitiveContains(query) ?? false
                return matchesName || matchesDesc
            }
        }
        return pkgs
    }
    
    var brewExecutablePathBinding: Binding<String> {
        Binding(
            get: { droplet.host?.preferences.value(forKey: "brewExecutablePath", default: "/opt/homebrew/bin/brew") ?? "/opt/homebrew/bin/brew" },
            set: { droplet.host?.preferences.setValue($0, forKey: "brewExecutablePath") }
        )
    }

    private func navigateToPackage(name: String, isCask: Bool) {
        let pageID = isCask ? "cask-\(name)" : "package-\(name)"
        BrewLogger.shared.info("Navigating to package \(name), pageID=\(pageID), openerPresent=\(opener != nil)")
        if let opener {
            opener(page: pageID, title: name)
        } else {
            let opened = droplet.host?.workspace.openSettingsPage(pageID, title: name) ?? false
            if !opened {
                Task { await state.selectPackage(name: name, isCask: isCask) }
            }
        }
    }

    private var packagesTabSelection: Binding<Int?> {
        Binding(
            get: { state.selectedTab },
            set: { newValue in
                guard let newValue else { return }
                state.selectedTab = newValue
            }
        )
    }

    var body: some View {
        // In harness testing where opener is nil, show package detail inline as fallback
        if opener == nil, let detail = state.selectedPackageDetail {
            PackageDetailView(droplet: droplet, state: state, detail: detail)
        } else {
            mainSettingsPane
        }
    }

    private var mainSettingsPane: some View {
        DropletSettingsPane {
            DropletSettingsSection(header: { DropletText("Configuration") }) {
                DropletSettingsCard {
                    DropletControlRow(title: String(dropletLocalized: "Homebrew executable")) {
                        TextField("", text: brewExecutablePathBinding, prompt: Text(verbatim: String(dropletLocalized: "Path")))
                            .labelsHidden()
                            .textFieldStyle(.plain)
                            .dropletGlassTextField()
                            .frame(width: 250)
                    }
                    .dropletSettingsSearchAnchor("brew-executable")
                    
                    DropletControlRow(title: String(dropletLocalized: "Check for updates")) {
                        HStack(spacing: DroppySpacing.sm) {
                            Button(state.isUpdatingBrew
                                ? String(dropletLocalized: "Updating...")
                                : (state.isUpdateSuccess ? String(dropletLocalized: "Updated") : String(dropletLocalized: "Update Homebrew"))) {
                                Task { await state.updateBrew() }
                            }
                            .disabled(state.isLoading || state.isUpdatingBrew || state.isUpdateSuccess)
                            
                            Button(state.isLoading
                                ? String(dropletLocalized: "Refreshing...")
                                : (state.isRefreshSuccess ? String(dropletLocalized: "Refreshed") : String(dropletLocalized: "Refresh data now"))) {
                                Task { await state.refresh() }
                            }
                            .disabled(state.isLoading || state.isUpdatingBrew || state.isRefreshSuccess)
                        }
                    }
                    .dropletSettingsSearchAnchor("check-updates")
                    
                    DropletControlRow(title: String(dropletLocalized: "Version")) {
                        Text(state.version)
                            .foregroundStyle(.secondary)
                    }
                }
            }
                
            DropletSettingsSection {
                HStack(alignment: .center, spacing: DroppySpacing.md) {
                    DropletText("Packages")
                    Spacer(minLength: DroppySpacing.sm)
                    DropletGlassTabBar(
                        String(dropletLocalized: "Packages"),
                        items: [
                            DropletGlassTabBarItem(
                                id: 0,
                                title: String(dropletLocalized: "Installed"),
                                systemImage: "shippingbox.fill",
                                showsTitle: true,
                                badge: state.outdatedPackages.isEmpty ? nil : state.outdatedPackages.count
                            ),
                            DropletGlassTabBarItem(
                                id: 1,
                                title: String(dropletLocalized: "Discover"),
                                systemImage: "magnifyingglass",
                                showsTitle: true
                            )
                        ],
                        selection: packagesTabSelection,
                        size: .header
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } content: {
                if state.selectedTab == 0 {
                    DropletSettingsCard {
                        DropletToggleRow(
                            title: String(dropletLocalized: "Show only updates"),
                            isOn: $state.showUpdatesOnly
                        )
                        
                        if !state.outdatedPackages.isEmpty {
                            DropletControlRow(title: String(format: String(dropletLocalized: "Update all (%lld)"), locale: Locale.current, state.outdatedPackages.count)) {
                                Button {
                                    Task { await state.upgradeAll() }
                                } label: {
                                    if state.isUpdatingAll {
                                        HStack {
                                            DropletText("Updating all...")
                                            ProgressView().controlSize(.small)
                                        }
                                    } else {
                                        DropletText("Update all")
                                    }
                                }
                                .disabled(state.isUpdatingAll)
                            }
                        }
                        
                        SearchField(text: $searchText, placeholder: String(dropletLocalized: "Search..."))
                            .padding(.vertical, 4)
                    }
                    
                    DropletSettingsCard {
                        if state.isLoading && state.installedPackages.isEmpty {
                            HStack {
                                Spacer()
                                ProgressView()
                                Spacer()
                            }
                        } else if state.installedPackages.isEmpty {
                            Text(verbatim: state.errorMessage ?? String(dropletLocalized: "No packages found."))
                                .foregroundStyle(.secondary)
                        } else {
                            let pkgs = filteredPackages
                            if pkgs.isEmpty {
                                DropletText(state.showUpdatesOnly ? "No updates available." : "No packages match your search.")
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(pkgs) { pkg in
                                    let outdated = state.outdatedByID[pkg.id]
                                    Button {
                                        navigateToPackage(name: pkg.name, isCask: pkg.isCask)
                                    } label: {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                HStack(spacing: 6) {
                                                    Text(pkg.name)
                                                        .font(.system(size: 14, weight: .medium))
                                                        .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                                                    DropletText(pkg.isCask ? "Cask" : "Formula")
                                                        .font(.system(size: 10, weight: .medium))
                                                        .foregroundStyle(.secondary)
                                                }
                                                
                                                if let outdated = outdated {
                                                    HStack(spacing: 4) {
                                                        Text(outdated.installedVersionString)
                                                            .foregroundStyle(.secondary)
                                                        Image(systemName: "arrow.right")
                                                            .font(.system(size: 9, weight: .semibold))
                                                            .foregroundStyle(.secondary)
                                                        Text(outdated.currentVersion)
                                                            .fontWeight(.semibold)
                                                            .foregroundStyle(Color.accentColor)
                                                    }
                                                    .font(.system(size: 12))
                                                } else if let v = pkg.installed?.first?.version ?? pkg.version {
                                                    Text(v)
                                                        .font(.system(size: 12))
                                                        .foregroundStyle(.secondary)
                                                }
                                                
                                                if let desc = pkg.desc {
                                                    Text(desc)
                                                        .font(.system(size: 11))
                                                        .foregroundStyle(.secondary.opacity(0.8))
                                                        .lineLimit(1)
                                                }
                                            }
                                            
                                            Spacer(minLength: 8)
                                            
                                            if state.updatingPackageNames.contains(pkg.id) {
                                                ProgressView()
                                                    .controlSize(.small)
                                            } else {
                                                Image(systemName: "chevron.right")
                                                    .font(.system(size: 11, weight: .semibold))
                                                    .foregroundStyle(.tertiary)
                                            }
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .padding(.vertical, 4)
                                }
                            }
                        }
                    }
                } else {
                    // Discover Tab
                    DropletSettingsCard {
                        HStack {
                            SearchField(text: $discoverSearchText, placeholder: String(dropletLocalized: "Search Homebrew..."), sendsWholeSearchString: true) {
                                Task { await state.search(query: discoverSearchText) }
                            }
                                
                            Button(state.isSearching ? String(dropletLocalized: "Searching...") : String(dropletLocalized: "Search")) {
                                Task { await state.search(query: discoverSearchText) }
                            }
                            .disabled(state.isSearching || discoverSearchText.isEmpty)
                        }
                    }

                    DropletSettingsCard {
                        let pkgs = state.searchResults
                        if pkgs.isEmpty {
                            DropletText(discoverSearchText.isEmpty ? "Search for a package to install." : "No packages found.")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(pkgs) { pkg in
                                Button {
                                    navigateToPackage(name: pkg.name, isCask: pkg.isCask)
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(pkg.name)
                                                    .font(.system(size: 14, weight: .medium))
                                                    .foregroundStyle(AdaptiveColors.notchSurfacePrimaryText)
                                                DropletText(pkg.isCask ? "Cask" : "Formula")
                                                    .font(.system(size: 10, weight: .medium))
                                                    .foregroundStyle(.secondary)
                                            }
                                            if let desc = pkg.description {
                                                Text(desc)
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                        Spacer(minLength: 8)
                                        
                                        if state.installingPackages.contains(pkg.id) {
                                            ProgressView()
                                                .controlSize(.small)
                                        } else if state.installedIDs.contains(pkg.id) {
                                            DropletText("Installed")
                                                .font(.system(size: 12, weight: .medium))
                                                .foregroundStyle(Color.green.opacity(0.8))
                                        }
                                        
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }
            }
            
            // Diagnostics & Logging Section
            DropletSettingsSection(header: { DropletText("Diagnostics") }) {
                DropletSettingsCard {
                    DropletControlRow(
                        title: String(dropletLocalized: "Activity log"),
                        infoTip: String(dropletLocalized: "Recent commands, outputs and error messages.")
                    ) {
                        HStack(spacing: DroppySpacing.sm) {
                            Button(String(dropletLocalized: "Show in Finder")) {
                                BrewLogExporter.showLogsInFinder()
                            }
                            
                            Button(isExportingLogs ? String(dropletLocalized: "Exporting...") : String(dropletLocalized: "Export logs…")) {
                                guard !isExportingLogs else { return }
                                isExportingLogs = true
                                BrewLogExporter.promptExportLogs { _ in
                                    Task { @MainActor in
                                        isExportingLogs = false
                                    }
                                }
                            }
                            .disabled(isExportingLogs)
                        }
                    }
                    .dropletSettingsSearchAnchor("activity-log")
                }
            }
        }
        .task {
            await state.refreshIfNeeded()
        }
    }
}

struct SearchField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var sendsWholeSearchString: Bool = false
    var onSubmit: (() -> Void)? = nil

    func makeNSView(context: Context) -> NSSearchField {
        let searchField = NSSearchField()
        searchField.placeholderString = placeholder
        searchField.delegate = context.coordinator
        searchField.target = context.coordinator
        searchField.action = #selector(Coordinator.onSubmitAction(_:))
        searchField.sendsWholeSearchString = sendsWholeSearchString
        if sendsWholeSearchString {
            searchField.sendsSearchStringImmediately = false
        }
        return searchField
    }

    func updateNSView(_ nsView: NSSearchField, context: Context) {
        if nsView.stringValue != text {
            nsView.stringValue = text
        }
        if nsView.placeholderString != placeholder {
            nsView.placeholderString = placeholder
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, onSubmit: onSubmit)
    }

    @MainActor
    class Coordinator: NSObject, NSSearchFieldDelegate {
        @Binding var text: String
        var onSubmit: (() -> Void)?

        init(text: Binding<String>, onSubmit: (() -> Void)?) {
            _text = text
            self.onSubmit = onSubmit
        }

        func controlTextDidChange(_ obj: Notification) {
            if let searchField = obj.object as? NSSearchField {
                text = searchField.stringValue
            }
        }
        
        @objc func onSubmitAction(_ sender: NSSearchField) {
            text = sender.stringValue
            onSubmit?()
        }
    }
}
