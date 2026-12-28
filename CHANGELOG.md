## [1.1.0] - 2026-12-28

- Adopted DroppyKit 1.36.0 surfaces: Command Center tile (compact, small, wide, large) with interactive update popover and live status, Thunderstorm `/brew` search/actions/previews, Live Activity elapsed progress, Notch Banner update alerts, and MCP package tools.
- Added dedicated Package Details page (`Overview`, `Caveats`, `Version & Installation`, `Dependencies`, `Dependents`, `Conflicts With`) with interactive dependency navigation and streamlined package rows.
- Updated shelf widget composition for notch-wrap single and split layouts with upgrade paths (`installed → current`).
- Hardened subprocess lifecycle: each command runs on its own concurrent queue, drains stdout/stderr concurrently with output caps (64 MB / 1 MB), signals process groups (`SIGTERM` -> `SIGKILL` to `-pid`) on timeout/cancellation/deactivation, and serializes mutating Homebrew commands while coalescing refreshes and bounding the detail cache (60 entries).
- Moved `BrewService` parsing and `BrewLogExporter` archive creation off `@MainActor`, adding atomic logger snapshots before `/usr/bin/zip` and atomic file replacement on export.
- Localized Brew Manager across all 28 languages supported by Droppy.

## [1.0.1] - 2026-09-24

- Added settings to view and manage installed Homebrew packages.
- Added a package search to discover and install new Formulae and Casks.
- Included a shelf widget to monitor Homebrew status at a glance.
- Added an interactive HUD for quick status updates.
- Added clear UI badges to distinguish between Formulae and Casks.
- Included a one-click action to keep all Homebrew packages up to date.

## [1.0.0] - 2026-09-22

- Basic package viewing and management.
- Initial DroppyKit integration with shelf widget.
- Settings pane for Homebrew configuration.
