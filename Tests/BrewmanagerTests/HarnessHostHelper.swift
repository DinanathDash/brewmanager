import Foundation
import Testing
import DroppyKit
import DroppyKitHarness
@testable import Brewmanager

@Suite("Brewmanager Runtime", .serialized)
enum BrewmanagerRuntimeSuite {}

/// Helper creating a DropletHost using DroppyKitHarness fake services.
@MainActor
func makeHarnessHost(
    grantedCapabilities: Set<DropletPermission> = [.hud, .networkClient, .thunderstorm, .commandCenter]
) -> DropletHost {
    makeHarnessEnvironment(grantedCapabilities: grantedCapabilities).host
}

@MainActor
func makeHarnessEnvironment(
    grantedCapabilities: Set<DropletPermission> = [.hud, .networkClient, .thunderstorm, .commandCenter]
) -> (host: DropletHost, recorder: HarnessRecorder) {
    let recorder = HarnessRecorder()
    recorder.grantedCapabilities = grantedCapabilities
    let host = DropletHost.harness(
        dropletID: BrewmanagerDroplet.id,
        recorder: recorder,
        appVersion: "17.0.0"
    )
    return (host, recorder)
}

/// Writes an executable fake `brew` script in a temporary directory for deterministic CLI tests.
struct FakeBrewCLI {
    let directory: URL
    let executableURL: URL
    let invocationsURL: URL

    init(
        versionOutput: String = "Homebrew 4.4.12",
        outdatedJSON: String = #"{"formulae":[],"casks":[]}"#,
        installedJSON: String = #"{"formulae":[],"casks":[]}"#,
        infoJSON: String = #"{"formulae":[],"casks":[]}"#,
        usesOutput: String = "",
        searchOutput: String = "",
        failingSubcommands: Set<String> = []
    ) throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("FakeBrew-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let scriptURL = dir.appendingPathComponent("brew")
        let logURL = dir.appendingPathComponent("invocations.log")
        try "".write(to: logURL, atomically: true, encoding: .utf8)

        let outdatedPath = dir.appendingPathComponent("outdated.json")
        let installedPath = dir.appendingPathComponent("installed.json")
        let infoPath = dir.appendingPathComponent("info.json")
        let usesPath = dir.appendingPathComponent("uses.txt")
        let searchPath = dir.appendingPathComponent("search.txt")

        try outdatedJSON.write(to: outdatedPath, atomically: true, encoding: .utf8)
        try installedJSON.write(to: installedPath, atomically: true, encoding: .utf8)
        try infoJSON.write(to: infoPath, atomically: true, encoding: .utf8)
        try usesOutput.write(to: usesPath, atomically: true, encoding: .utf8)
        try searchOutput.write(to: searchPath, atomically: true, encoding: .utf8)

        let failChecks = failingSubcommands.sorted().map { sub in
            """
            if [ "${1:-}" = "\(sub)" ]; then
              echo "Simulated failure for \(sub)" >&2
              exit 1
            fi
            """
        }.joined(separator: "\n")

        let script = """
        #!/bin/sh
        echo "$*" >> "\(logURL.path)"
        \(failChecks)
        case "${1:-}" in
          --version)
            printf '%s\\n' "\(versionOutput)"
            exit 0
            ;;
          outdated)
            cat "\(outdatedPath.path)"
            exit 0
            ;;
          info)
            for arg in "$@"; do
              if [ "$arg" = "--installed" ]; then
                cat "\(installedPath.path)"
                exit 0
              fi
            done
            cat "\(infoPath.path)"
            exit 0
            ;;
          uses)
            cat "\(usesPath.path)"
            exit 0
            ;;
          desc)
            cat "\(searchPath.path)"
            exit 0
            ;;
          update|upgrade|install|uninstall)
            exit 0
            ;;
          *)
            echo "Unexpected command: $*" >&2
            exit 1
            ;;
        esac
        """

        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        self.directory = dir
        self.executableURL = scriptURL
        self.invocationsURL = logURL
    }

    func recordedInvocations() -> [String] {
        guard let content = try? String(contentsOf: invocationsURL, encoding: .utf8) else { return [] }
        return content.components(separatedBy: .newlines).filter { !$0.isEmpty }
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: directory)
    }
}
