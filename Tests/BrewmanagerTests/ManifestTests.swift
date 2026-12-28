import Foundation
import Testing
import DroppyKit
import DroppyKitHarness
@testable import Brewmanager

extension BrewmanagerRuntimeSuite {
@Suite("Manifest and Droplet Descriptors")
struct ManifestTests {
    private func manifestJSON() throws -> [String: Any] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("droplet.json")
        let data = try Data(contentsOf: url)
        return try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
    }

    private func capabilities() throws -> [String] {
        try manifestJSON()["capabilities"] as? [String] ?? []
    }

    private func surfaces() throws -> [String] {
        try manifestJSON()["surfaces"] as? [String] ?? []
    }

    @Test("droplet.json manifest has required droplet identification")
    func manifestIdentity() throws {
        let json = try manifestJSON()
        #expect(json["id"] as? String == "brewmanager")
        #expect(json["name"] as? String == "Brew Manager")
        #expect(json["version"] as? String == "1.1.0")
        #expect(json["minAppVersion"] as? String == "17.0.0")
        #expect(BrewmanagerDroplet.id == "brewmanager")
    }

    @Test("droplet.json specifies minAPI 1.36.0 for DroppyKit 1.36.0 surfaces")
    func requiresMinAPI136() throws {
        let kit = try manifestJSON()["kit"] as? [String: Any]
        #expect(kit?["minAPI"] as? String == "1.36.0")
        #expect(kit?["abi"] as? Int == 1)
    }

    @Test("droplet.json declares expected capabilities, capabilityReasons, and surfaces")
    func manifestCapabilitiesAndSurfaces() throws {
        let json = try manifestJSON()
        let caps = try capabilities()
        #expect(Set(caps) == Set(["hud", "network-client", "thunderstorm", "command-center"]))

        let reasons = json["capabilityReasons"] as? [String: String] ?? [:]
        for cap in caps {
            let reason = reasons[cap] ?? ""
            #expect(!reason.isEmpty)
        }

        let surfs = try surfaces()
        #expect(surfs.contains("shelf-widget"))
        #expect(surfs.contains("settings-pane"))
        #expect(surfs.contains("hud"))
        #expect(!surfs.contains("live-activity"))
    }

    @MainActor
    @Test("BrewmanagerDroplet advertises shelf widget composition descriptors")
    func widgetDescriptorTraits() {
        let droplet = BrewmanagerDroplet()
        let descriptors = droplet.widgetDescriptors
        #expect(descriptors.count == 1)

        guard let widget = descriptors.first else {
            Issue.record("Widget descriptor missing")
            return
        }

        #expect(widget.id == "brewmanager")
        #expect(widget.title == "Brew Manager")
        #expect(widget.systemImage == "shippingbox.fill")
        #expect(widget.layoutTraits.preferredSoloWidth == 420)
        #expect(widget.layoutTraits.preferredPairedWidth == 210)
        #expect(widget.layoutTraits.notchWrap != nil)
        #expect(widget.searchKeywords == ["brew", "homebrew", "packages", "updates"])
    }

    @MainActor
    @Test("BrewmanagerDroplet settings search entries, page routing, and toolbar")
    func settingsConfiguration() {
        let droplet = BrewmanagerDroplet()
        let searchEntries = droplet.settingsSearchEntries
        #expect(searchEntries.contains(where: { $0.title == "Homebrew executable" }))
        #expect(searchEntries.contains(where: { $0.title == "Check for updates" }))
        #expect(searchEntries.contains(where: { $0.title == "Activity log" }))

        let host = makeHarnessHost()
        try? droplet.activate(host: host)
        let context = SettingsPaneContext(presentation: .harness, preferredContentWidth: 420)

        #expect(droplet.makeSettingsPage(id: "cask:visual-studio-code", context: context) != nil)
        #expect(droplet.makeSettingsPage(id: "cask-iterm2", context: context) != nil)
        #expect(droplet.makeSettingsPage(id: "package:git", context: context) != nil)
        #expect(droplet.makeSettingsPage(id: "package-ripgrep", context: context) != nil)
        #expect(droplet.makeSettingsPage(id: "formula:node", context: context) != nil)
        #expect(droplet.makeSettingsPage(id: "formula-python", context: context) != nil)
        #expect(droplet.makeSettingsPage(id: "wget", context: context) != nil)
        #expect(droplet.makeSettingsPage(id: "package-detail", context: context) != nil)

        #expect(droplet.makeSettingsPageToolbar(id: "package-git", context: context) != nil)
        #expect(droplet.makeSettingsPageToolbar(id: "   ", context: context) == nil)

        droplet.deactivate()
    }

    @MainActor
    @Test("BrewmanagerDroplet conforms to expected DroppyKit 1.36.0 capabilities")
    func capabilityConformances() {
        let droplet = BrewmanagerDroplet()
        #expect(droplet is any ShelfWidgetCompositionProviding)
        #expect(droplet is any SettingsPaneProviding)
        #expect(droplet is any SettingsPagesProviding)
        #expect(droplet is any HUDPresenting)
        #expect(droplet is any CommandCenterTileProviding)
        #expect(droplet is any ThunderstormProviding)
        #expect(droplet is any MCPToolProviding)
        #expect(!(droplet is any LiveActivityProviding))
    }

    @MainActor
    @Test("BrewmanagerPrincipal instantiates droplet")
    func principalInstantiation() {
        let principal = BrewmanagerPrincipal()
        let dropletObj = principal.makeDroplet()
        #expect(dropletObj is BrewmanagerDroplet)
    }
}
}
