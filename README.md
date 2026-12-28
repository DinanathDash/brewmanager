# Brew Manager

A Droplet for [Droppy](https://getdroppy.app) to manage and monitor your Homebrew formulae and casks. Built with [DroppyKit](https://getdroppy.app/docs/droppykit).

## Features

- **Package Management & Discovery**: Browse installed packages, search Homebrew to install new formulae and casks, upgrade outdated packages individually or all at once, and uninstall unused packages from Settings.
- **Package Details Page**: Inspect overview metadata, caveats, version and installation details, conflicts, and interactive dependencies/dependents navigation.
- **Shelf Widget**: Monitor pending updates at a glance in both single and notch-wrap split layouts, with `installed → current` upgrade paths and quick actions.
- **Command Center Tile**: Compact, small, wide, and large tiles with live menu bar status and an interactive update popover.
- **Thunderstorm (`/brew`)**: Search installed, outdated, and available packages, preview package details, and run quick commands (`brewup`, `brewrefresh`, `brew`).
- **HUD Alerts**: Receive notch HUD cards when Homebrew updates are available (with **Update all** and **Open** actions) and when installs, upgrades, or uninstalls finish.
- **MCP Tools**: Expose package listing, outdated checks, search, info lookup, refresh, upgrade, and uninstall tools to connected AI clients.
- **Diagnostics & Localization**: Rotating file logs with archive export in Settings and full localization across all 28 languages supported by Droppy.

## Requirements

- macOS 14+
- Droppy v17.0.0+ (DroppyKit 1.36.0+)
- Homebrew installed at `/opt/homebrew/bin/brew` or `/usr/local/bin/brew` (or a custom path configured in Settings)
