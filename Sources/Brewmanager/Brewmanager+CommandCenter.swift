import Combine
import DroppyKit
import SwiftUI

extension BrewmanagerDroplet: CommandCenterTileProviding {
    private static let tileID = DropletCommandCenterTileID("brew-updates")

    public var commandCenterTiles: [DropletCommandCenterTileDescriptor] {
        [
            DropletCommandCenterTileDescriptor(
                id: Self.tileID,
                title: String(dropletLocalized: "Brew Manager"),
                subtitle: String(dropletLocalized: "Outdated packages & quick updates"),
                systemImage: "shippingbox.fill",
                supportedSizes: [.small, .wide, .large],
                defaultSize: .wide,
                supportsIslandCompact: true,
                supportsDetailPopover: true
            )
        ]
    }

    public func makeCommandCenterTileView(
        _ tileID: DropletCommandCenterTileID,
        context: DropletCommandCenterTileContext
    ) -> AnyView {
        AnyView(CommandCenterTileView(droplet: self, state: state, context: context))
    }

    public func makeCommandCenterDetailPopover(
        _ tileID: DropletCommandCenterTileID,
        context: DropletCommandCenterDetailContext
    ) -> AnyView? {
        AnyView(CommandCenterDetailPopoverView(droplet: self, state: state, context: context))
    }

    public var commandCenterLiveStatus: AnyPublisher<DropletCommandCenterLiveStatus?, Never> {
        state.commandCenterLiveStatusSubject.eraseToAnyPublisher()
    }
}
