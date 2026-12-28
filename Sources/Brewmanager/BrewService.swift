import Foundation
import OSLog
import DroppyKit

public struct BrewPackage: Identifiable, Hashable, Sendable {
    public var id: String { "\(name)-\(isCask ? "cask" : "formula")" }
    public let name: String
    public let description: String?
    public let isCask: Bool
}

public struct OutdatedPackage: Decodable, Identifiable, Hashable, Sendable {
    public var id: String { "\(name)-\(isCask ? "cask" : "formula")" }
    public let name: String
    public let installedVersions: [String]
    public let currentVersion: String
    public var isCask: Bool = false
    
    public var installedVersionString: String {
        installedVersions.first ?? String(dropletLocalized: "Unknown")
    }
    
    public var versionTransition: String {
        "\(installedVersionString) → \(currentVersion)"
    }
    
    enum CodingKeys: String, CodingKey {
        case name
        case token
        case installedVersions = "installed_versions"
        case currentVersion = "current_version"
    }
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let token = try? container.decode(String.self, forKey: .token) {
            self.name = token
        } else if let str = try? container.decode(String.self, forKey: .name) {
            self.name = str
        } else if let arr = try? container.decode([String].self, forKey: .name), let first = arr.first {
            self.name = first
        } else {
            self.name = "Unknown"
        }
        self.installedVersions = (try? container.decode([String].self, forKey: .installedVersions)) ?? []
        self.currentVersion = (try? container.decode(String.self, forKey: .currentVersion)) ?? "Unknown"
    }

    init(name: String, installedVersions: [String], currentVersion: String, isCask: Bool = false) {
        self.name = name
        self.installedVersions = installedVersions
        self.currentVersion = currentVersion
        self.isCask = isCask
    }
}

public struct OutdatedResponse: Decodable, Sendable {
    public let formulae: [OutdatedPackage]
    public let casks: [OutdatedPackage]
}

public struct InstalledPackageVersion: Decodable, Hashable, Sendable {
    public let version: String
}

public struct InstalledPackage: Decodable, Identifiable, Hashable, Sendable {
    public var id: String { "\(name)-\(isCask ? "cask" : "formula")" }
    public let name: String
    public let installed: [InstalledPackageVersion]?
    public let version: String?
    public let desc: String?
    public var isCask: Bool = false
    
    enum CodingKeys: String, CodingKey {
        case name
        case token
        case installed
        case version
        case desc
    }
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let token = try? container.decode(String.self, forKey: .token) {
            self.name = token
        } else if let str = try? container.decode(String.self, forKey: .name) {
            self.name = str
        } else if let arr = try? container.decode([String].self, forKey: .name), let first = arr.first {
            self.name = first
        } else {
            self.name = "Unknown"
        }
        self.installed = try? container.decodeIfPresent([InstalledPackageVersion].self, forKey: .installed)
        self.version = try? container.decodeIfPresent(String.self, forKey: .version)
        self.desc = try? container.decodeIfPresent(String.self, forKey: .desc)
    }
}

public struct InstalledResponse: Decodable, Sendable {
    public let formulae: [InstalledPackage]
    public let casks: [InstalledPackage]
}

// MARK: - Package Details Models

public struct BrewVersions: Decodable, Sendable {
    public let stable: String?
    public let head: String?
}

public struct BrewInstalledVersionInfo: Decodable, Sendable {
    public let version: String?
    public let installedOnRequest: Bool?
    public let pouredFromBottle: Bool?
    public let time: Int?

    enum CodingKeys: String, CodingKey {
        case version
        case installedOnRequest = "installed_on_request"
        case pouredFromBottle = "poured_from_bottle"
        case time
    }
}

public struct BrewFormulaInfo: Decodable, Sendable {
    public let name: String
    public let fullName: String?
    public let tap: String?
    public let desc: String?
    public let license: String?
    public let homepage: String?
    public let versions: BrewVersions?
    public let dependencies: [String]?
    public let buildDependencies: [String]?
    public let conflictsWith: [String]?
    public let caveats: String?
    public let kegOnly: Bool?
    public let outdated: Bool?
    public let deprecated: Bool?
    public let disabled: Bool?
    public let installed: [BrewInstalledVersionInfo]?

    enum CodingKeys: String, CodingKey {
        case name
        case fullName = "full_name"
        case tap
        case desc
        case license
        case homepage
        case versions
        case dependencies
        case buildDependencies = "build_dependencies"
        case conflictsWith = "conflicts_with"
        case caveats
        case kegOnly = "keg_only"
        case outdated
        case deprecated
        case disabled
        case installed
    }
}

public struct BrewCaskInfo: Decodable, Sendable {
    public let token: String
    public let fullToken: String?
    public let tap: String?
    public let name: [String]?
    public let desc: String?
    public let homepage: String?
    public let version: String?
    public let installed: String?
    public let installedTime: Int?
    public let outdated: Bool?
    public let autoUpdates: Bool?
    public let caveats: String?
    public let deprecated: Bool?
    public let disabled: Bool?

    enum CodingKeys: String, CodingKey {
        case token
        case fullToken = "full_token"
        case tap
        case name
        case desc
        case homepage
        case version
        case installed
        case installedTime = "installed_time"
        case outdated
        case autoUpdates = "auto_updates"
        case caveats
        case deprecated
        case disabled
    }
}

public struct BrewInfoResponse: Decodable, Sendable {
    public let formulae: [BrewFormulaInfo]
    public let casks: [BrewCaskInfo]
}

public struct PackageDetail: Identifiable, Sendable {
    public var id: String { "\(name)-\(isCask ? "cask" : "formula")" }
    public let name: String
    public let displayName: String
    public let isCask: Bool
    public let tap: String
    public let desc: String?
    public let homepage: String?
    public let license: String?
    public let currentVersion: String
    public let installedVersions: [String]
    public let isOutdated: Bool
    public let isInstalled: Bool
    public let dependencies: [String]
    public let buildDependencies: [String]
    public let dependents: [String]
    public let caveats: String?
    public let conflictsWith: [String]
    public let autoUpdates: Bool?
    public let installedOn: String?
    public let installedReason: String?
    public let installedSize: String?
    
    public var installedVersionString: String {
        installedVersions.first ?? String(dropletLocalized: "None")
    }
    
    public var versionTransition: String {
        "\(installedVersionString) → \(currentVersion)"
    }
}

public final class BrewService: Sendable {
    private static let ansiRegex = try? NSRegularExpression(pattern: #"\x1b\[[0-9;]*[a-zA-Z]"#)

    public init() {}
    
    @MainActor
    public func getExecutablePath(from preferences: any DropletPreferencesService) -> String {
        let setting = preferences.value(forKey: "brewExecutablePath", default: "").trimmingCharacters(in: .whitespaces)
        if !setting.isEmpty { return setting }
        let appleSiliconPath = "/opt/homebrew/bin/brew"
        let intelPath = "/usr/local/bin/brew"
        if FileManager.default.fileExists(atPath: appleSiliconPath) { return appleSiliconPath }
        if FileManager.default.fileExists(atPath: intelPath) { return intelPath }
        return appleSiliconPath
    }
    
    public func checkVersion(executable: String) async throws -> String {
        let output = try await runCommand(executable: executable, arguments: ["--version"], timeout: 10)
        return output.components(separatedBy: .newlines).first ?? String(dropletLocalized: "Unknown")
    }
    
    public func fetchOutdated(executable: String) async throws -> OutdatedResponse {
        let data = try await Self.runCommandData(executable: executable, arguments: ["outdated", "--json"], timeout: 20)
        return try JSONDecoder().decode(OutdatedResponse.self, from: data)
    }
    
    public func fetchInstalled(executable: String) async throws -> InstalledResponse {
        let data = try await Self.runCommandData(executable: executable, arguments: ["info", "--installed", "--json=v2"], timeout: 30)
        return try JSONDecoder().decode(InstalledResponse.self, from: data)
    }
    
    public func fetchPackageDetail(executable: String, name: String, isCask: Bool) async throws -> PackageDetail {
        let args = ["info", isCask ? "--cask" : "--formula", name, "--json=v2"]
        let data: Data
        do {
            data = try await Self.runCommandData(executable: executable, arguments: args, timeout: 20)
        } catch {
            if error is CancellationError || Task.isCancelled || (error as NSError).code == Int(ETIMEDOUT) {
                throw error
            }
            // Fallback without specifying kind
            data = try await Self.runCommandData(executable: executable, arguments: ["info", name, "--json=v2"], timeout: 20)
        }

        try Task.checkCancellation()
        let response = try JSONDecoder().decode(BrewInfoResponse.self, from: data)

        // Fetch dependents and installed size concurrently since they do not depend on each other.
        async let dependentsTask: [String] = {
            guard !isCask else { return [] }
            guard let usesOutput = try? await Self.runCommand(executable: executable, arguments: ["uses", "--installed", name], timeout: 5) else {
                return []
            }
            return usesOutput
                .components(separatedBy: .whitespacesAndNewlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !$0.hasPrefix("Warning:") && !$0.hasPrefix("Error:") }
        }()
        async let installedSizeTask = Self.calculateInstalledSize(executable: executable, name: name, isCask: isCask)

        let (dependents, installedSize) = await (dependentsTask, installedSizeTask)
        try Task.checkCancellation()

        if isCask {
            if let cask = response.casks.first(where: { $0.token.caseInsensitiveCompare(name) == .orderedSame }) ?? response.casks.first {
                return PackageDetail(
                    name: cask.token,
                    displayName: cask.name?.first ?? cask.token,
                    isCask: true,
                    tap: cask.tap ?? "homebrew/cask",
                    desc: cask.desc,
                    homepage: cask.homepage,
                    license: nil,
                    currentVersion: cask.version ?? String(dropletLocalized: "Unknown"),
                    installedVersions: cask.installed != nil ? [cask.installed!] : [],
                    isOutdated: cask.outdated ?? false,
                    isInstalled: cask.installed != nil,
                    dependencies: [],
                    buildDependencies: [],
                    dependents: [],
                    caveats: cask.caveats,
                    conflictsWith: [],
                    autoUpdates: cask.autoUpdates,
                    installedOn: Self.formatInstalledDate(timestamp: cask.installedTime),
                    installedReason: cask.installed != nil ? String(dropletLocalized: "Installed via Cask") : nil,
                    installedSize: installedSize
                )
            }
        }
        
        if let formula = response.formulae.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) ?? response.formulae.first {
            let installedList = formula.installed ?? []
            let installedVersions = installedList.compactMap(\.version)
            let isInstalled = !installedVersions.isEmpty
            
            let firstInstalled = installedList.first
            let installedReason: String? = {
                guard isInstalled, let req = firstInstalled?.installedOnRequest else {
                    return isInstalled ? String(dropletLocalized: "Installed") : nil
                }
                return req
                    ? String(dropletLocalized: "Installed on request")
                    : String(dropletLocalized: "Installed as a dependency")
            }()
            
            return PackageDetail(
                name: formula.name,
                displayName: formula.fullName ?? formula.name,
                isCask: false,
                tap: formula.tap ?? "homebrew/core",
                desc: formula.desc,
                homepage: formula.homepage,
                license: formula.license,
                currentVersion: formula.versions?.stable ?? String(dropletLocalized: "Unknown"),
                installedVersions: installedVersions,
                isOutdated: formula.outdated ?? false,
                isInstalled: isInstalled,
                dependencies: formula.dependencies ?? [],
                buildDependencies: formula.buildDependencies ?? [],
                dependents: dependents,
                caveats: formula.caveats,
                conflictsWith: formula.conflictsWith ?? [],
                autoUpdates: nil,
                installedOn: Self.formatInstalledDate(timestamp: firstInstalled?.time),
                installedReason: installedReason,
                installedSize: installedSize
            )
        }
        
        // If searching as formula didn't find but cask exists
        if let cask = response.casks.first {
            return PackageDetail(
                name: cask.token,
                displayName: cask.name?.first ?? cask.token,
                isCask: true,
                tap: cask.tap ?? "homebrew/cask",
                desc: cask.desc,
                homepage: cask.homepage,
                license: nil,
                currentVersion: cask.version ?? String(dropletLocalized: "Unknown"),
                installedVersions: cask.installed != nil ? [cask.installed!] : [],
                isOutdated: cask.outdated ?? false,
                isInstalled: cask.installed != nil,
                dependencies: [],
                buildDependencies: [],
                dependents: [],
                caveats: cask.caveats,
                conflictsWith: [],
                autoUpdates: cask.autoUpdates,
                installedOn: Self.formatInstalledDate(timestamp: cask.installedTime),
                installedReason: cask.installed != nil ? String(dropletLocalized: "Installed via Cask") : nil,
                installedSize: installedSize
            )
        }
        
        let notFoundMsg = String(format: String(dropletLocalized: "Package details not found for %@"), locale: Locale.current, name)
        throw NSError(domain: "BrewService", code: 404, userInfo: [NSLocalizedDescriptionKey: notFoundMsg])
    }

    private static func formatInstalledDate(timestamp: Int?) -> String? {
        guard let timestamp, timestamp > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(timestamp)).formatted(date: .abbreviated, time: .shortened)
    }
    
    private static func calculateInstalledSize(executable: String, name: String, isCask: Bool) async -> String? {
        await Task.detached(priority: .utility) {
            calculateInstalledSizeSync(executable: executable, name: name, isCask: isCask)
        }.value
    }

    private static func calculateInstalledSizeSync(executable: String, name: String, isCask: Bool) -> String? {
        let basePrefix = executable.replacingOccurrences(of: "/bin/brew", with: "")
        let folderPath = isCask ? "\(basePrefix)/Caskroom/\(name)" : "\(basePrefix)/Cellar/\(name)"

        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: folderPath) else { return nil }

        var totalBytes: Int64 = 0
        let folderURL = URL(fileURLWithPath: folderPath)
        let keys: [URLResourceKey] = [.fileSizeKey, .isDirectoryKey]
        if let enumerator = fileManager.enumerator(at: folderURL, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) {
            for case let fileURL as URL in enumerator {
                if Task.isCancelled { return nil }
                if let values = try? fileURL.resourceValues(forKeys: Set(keys)), values.isDirectory != true {
                    totalBytes += Int64(values.fileSize ?? 0)
                }
            }
        }

        guard totalBytes > 0 else { return nil }
        return totalBytes.formatted(.byteCount(style: .file))
    }
    
    public func updateBrew(executable: String) async throws {
        _ = try await runCommand(executable: executable, arguments: ["update"], timeout: 120)
    }
    
    public func upgradeAll(executable: String) async throws {
        _ = try await runCommand(executable: executable, arguments: ["upgrade"], timeout: 600)
    }
    
    public func upgradePackage(executable: String, name: String, isCask: Bool) async throws {
        let kind = isCask ? "--cask" : "--formula"
        _ = try await runCommand(executable: executable, arguments: ["upgrade", kind, name], timeout: 300)
    }
    
    public func uninstallPackage(executable: String, name: String, isCask: Bool) async throws {
        let kind = isCask ? "--cask" : "--formula"
        _ = try await runCommand(executable: executable, arguments: ["uninstall", kind, name], timeout: 180)
    }
    
    public func installPackage(executable: String, name: String, isCask: Bool) async throws {
        let kind = isCask ? "--cask" : "--formula"
        _ = try await runCommand(executable: executable, arguments: ["install", kind, name], timeout: 300)
    }
    
    public static func parseSearchOutput(_ output: String) -> [BrewPackage] {
        var results: [BrewPackage] = []
        var parsingCasks = false
        
        let cleanOutput: String
        if let regex = ansiRegex {
            cleanOutput = regex.stringByReplacingMatches(
                in: output,
                range: NSRange(output.startIndex..., in: output),
                withTemplate: ""
            )
        } else {
            cleanOutput = output
        }
        
        for rawLine in cleanOutput.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            
            if trimmed.hasPrefix("==> Casks") {
                parsingCasks = true
                continue
            } else if trimmed.hasPrefix("==> Formulae") {
                parsingCasks = false
                continue
            } else if trimmed.hasPrefix("==>") {
                continue
            }
            
            // Skip CLI warning and error messages
            if trimmed.hasPrefix("Warning:") || trimmed.hasPrefix("Error:") || trimmed.hasPrefix("Notice:") {
                continue
            }
            
            // Expected format: "name: description"
            if let colonIndex = trimmed.firstIndex(of: ":") {
                let name = String(trimmed[..<colonIndex]).trimmingCharacters(in: .whitespaces)
                let descStart = trimmed.index(after: colonIndex)
                let description = String(trimmed[descStart...]).trimmingCharacters(in: .whitespaces)
                
                // Package names in Homebrew do not contain spaces
                if !name.isEmpty && !name.contains(" ") {
                    results.append(BrewPackage(name: name, description: description.isEmpty ? nil : description, isCask: parsingCasks))
                }
            } else if !trimmed.contains(" ") {
                results.append(BrewPackage(name: trimmed, description: nil, isCask: parsingCasks))
            }
        }
        return results
    }
    
    public func searchPackages(executable: String, query: String) async throws -> [BrewPackage] {
        let output = try await runCommand(executable: executable, arguments: ["desc", "--search", query], timeout: 20)
        return Self.parseSearchOutput(output)
    }
    
    private func runCommand(executable: String, arguments: [String], timeout: TimeInterval) async throws -> String {
        try await Self.runCommand(executable: executable, arguments: arguments, timeout: timeout)
    }

    // Constructed outside @MainActor so Foundation's background termination callback never trips actor isolation.
    private final class ProcessLifecycle: @unchecked Sendable {
        private let lock = NSLock()
        private var pid: pid_t = 0
        private var timedOutFlag = false
        private var cancelledFlag = false
        private var terminatedFlag = false
        private var overflowedFlag = false

        func setPID(_ pid: pid_t) {
            lock.lock()
            self.pid = pid
            lock.unlock()
        }

        func markTimedOutIfRunning() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard !terminatedFlag else { return false }
            timedOutFlag = true
            return true
        }

        func markCancelledIfRunning() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard !terminatedFlag else { return false }
            cancelledFlag = true
            return true
        }

        func markOverflowedIfRunning() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard !terminatedFlag else { return false }
            overflowedFlag = true
            return true
        }

        func markTerminated() {
            lock.lock()
            terminatedFlag = true
            lock.unlock()
        }

        func signalGroupIfRunning(_ signal: Int32) {
            lock.lock()
            let shouldSignal = !terminatedFlag && pid > 0
            let targetPID = pid
            lock.unlock()
            if shouldSignal {
                BrewService.signalProcessGroup(pid: targetPID, signal: signal)
            }
        }

        var isTimedOut: Bool { lock.lock(); defer { lock.unlock() }; return timedOutFlag }
        var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelledFlag }
        var isTerminated: Bool { lock.lock(); defer { lock.unlock() }; return terminatedFlag }
        var isOverflowed: Bool { lock.lock(); defer { lock.unlock() }; return overflowedFlag }
    }

    private final class ActiveProcessRegistry: @unchecked Sendable {
        static let shared = ActiveProcessRegistry()
        private let lock = NSLock()
        private var entries: [UUID: ProcessLifecycle] = [:]

        func register(_ id: UUID, lifecycle: ProcessLifecycle) {
            lock.lock()
            entries[id] = lifecycle
            lock.unlock()
        }

        func unregister(_ id: UUID) {
            lock.lock()
            entries.removeValue(forKey: id)
            lock.unlock()
        }

        func terminateAll() {
            lock.lock()
            let active = Array(entries.values)
            lock.unlock()
            guard !active.isEmpty else { return }
            for lifecycle in active {
                _ = lifecycle.markCancelledIfRunning()
                lifecycle.signalGroupIfRunning(SIGTERM)
            }
            Task.detached(priority: .utility) {
                try? await Task.sleep(for: .seconds(2))
                for lifecycle in active where !lifecycle.isTerminated {
                    lifecycle.signalGroupIfRunning(SIGKILL)
                }
            }
        }
    }

    static func terminateAllActiveProcesses() {
        ActiveProcessRegistry.shared.terminateAll()
    }

    private static func makeTerminationHandler(
        lifecycle: ProcessLifecycle,
        continuation: AsyncStream<Process.TerminationReason>.Continuation
    ) -> @Sendable (Process) -> Void {
        { finished in
            finished.terminationHandler = nil
            lifecycle.markTerminated()
            continuation.yield(finished.terminationReason)
            continuation.finish()
        }
    }

    private static func signalProcessGroup(pid: pid_t, signal: Int32) {
        guard pid > 0 else { return }
        if Darwin.kill(-pid, signal) != 0 {
            _ = Darwin.kill(pid, signal)
        }
    }

    private static func readPipeToEnd(
        _ handle: FileHandle,
        on queue: DispatchQueue,
        maxBytes: Int,
        onOverflow: (@Sendable () -> Void)?
    ) async -> Data {
        await withCheckedContinuation { continuation in
            queue.async {
                var buffer = Data()
                var overflowTriggered = false
                let chunkSize = 65_536
                while true {
                    let chunk = (try? handle.read(upToCount: chunkSize)) ?? Data()
                    if chunk.isEmpty {
                        break
                    }
                    if buffer.count < maxBytes {
                        let remaining = maxBytes - buffer.count
                        if chunk.count <= remaining {
                            buffer.append(chunk)
                        } else {
                            buffer.append(chunk.prefix(remaining))
                            if !overflowTriggered {
                                overflowTriggered = true
                                onOverflow?()
                            }
                        }
                    } else if !overflowTriggered {
                        overflowTriggered = true
                        onOverflow?()
                    }
                }
                try? handle.close()
                continuation.resume(returning: buffer)
            }
        }
    }

    static func runCommand(
        executable: String,
        arguments: [String],
        timeout: TimeInterval,
        maxOutputBytes: Int = 64 * 1024 * 1024
    ) async throws -> String {
        let data = try await runCommandData(
            executable: executable,
            arguments: arguments,
            timeout: timeout,
            maxOutputBytes: maxOutputBytes
        )
        return String(decoding: data, as: UTF8.self)
    }

    static func runCommandData(
        executable: String,
        arguments: [String],
        timeout: TimeInterval,
        maxOutputBytes: Int = 64 * 1024 * 1024
    ) async throws -> Data {
        try Task.checkCancellation()
        BrewLogger.shared.info("Executing: \(executable) \(arguments.joined(separator: " "))")

        let processID = UUID()
        let ioQueue = DispatchQueue(
            label: "com.brewmanager.process.\(processID.uuidString)",
            qos: .utility,
            attributes: .concurrent
        )

        // droppykit-lint: allow process: Brewmanager executes user-configured Homebrew commands and /usr/bin/zip for log export; each process runs on its own concurrent queue with terminationHandler, bounded streaming pipe readers, deadline SIGTERM/SIGKILL, process-group signaling, and deactivation cleanup.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        process.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let lifecycle = ProcessLifecycle()
        let (exits, exitContinuation) = AsyncStream.makeStream(of: Process.TerminationReason.self)
        process.terminationHandler = makeTerminationHandler(lifecycle: lifecycle, continuation: exitContinuation)

        ActiveProcessRegistry.shared.register(processID, lifecycle: lifecycle)
        defer {
            ActiveProcessRegistry.shared.unregister(processID)
        }

        do {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                ioQueue.async {
                    do {
                        try process.run()
                        lifecycle.setPID(process.processIdentifier)
                        continuation.resume()
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } catch {
            process.terminationHandler = nil
            lifecycle.markTerminated()
            exitContinuation.finish()
            try? stdoutPipe.fileHandleForWriting.close()
            try? stderrPipe.fileHandleForWriting.close()
            try? stdoutPipe.fileHandleForReading.close()
            try? stderrPipe.fileHandleForReading.close()
            BrewLogger.shared.error("Failed to run process \(executable): \(error.localizedDescription)")
            throw error
        }

        // Close parent write ends immediately so EOF is delivered as soon as the process group exits.
        try? stdoutPipe.fileHandleForWriting.close()
        try? stderrPipe.fileHandleForWriting.close()

        let deadline = Task.detached(priority: .utility) {
            try await Task.sleep(for: .seconds(timeout))
            guard lifecycle.markTimedOutIfRunning() else { return }
            lifecycle.signalGroupIfRunning(SIGTERM)
            try await Task.sleep(for: .seconds(2))
            if !lifecycle.isTerminated {
                lifecycle.signalGroupIfRunning(SIGKILL)
            }
        }
        defer { deadline.cancel() }

        return try await withTaskCancellationHandler {
            async let outData = readPipeToEnd(
                stdoutPipe.fileHandleForReading,
                on: ioQueue,
                maxBytes: maxOutputBytes
            ) {
                if lifecycle.markOverflowedIfRunning() {
                    lifecycle.signalGroupIfRunning(SIGTERM)
                    Task.detached(priority: .utility) {
                        try? await Task.sleep(for: .seconds(2))
                        if !lifecycle.isTerminated {
                            lifecycle.signalGroupIfRunning(SIGKILL)
                        }
                    }
                }
            }
            async let errData = readPipeToEnd(
                stderrPipe.fileHandleForReading,
                on: ioQueue,
                maxBytes: 1024 * 1024,
                onOverflow: nil
            )

            let (stdoutBytes, stderrBytes) = await (outData, errData)
            var uncaughtSignal = false
            for await reason in exits where reason == .uncaughtSignal {
                uncaughtSignal = true
            }

            if Task.isCancelled || lifecycle.isCancelled {
                throw CancellationError()
            }
            if lifecycle.isTimedOut {
                let msg = String(
                    format: String(dropletLocalized: "Command timed out after %llds"),
                    locale: Locale.current,
                    Int(timeout)
                )
                BrewLogger.shared.error(msg)
                throw NSError(domain: "BrewService", code: Int(ETIMEDOUT), userInfo: [NSLocalizedDescriptionKey: msg])
            }
            if lifecycle.isOverflowed {
                let msg = String(dropletLocalized: "Command output exceeded memory limit.")
                BrewLogger.shared.error(msg)
                throw NSError(domain: "BrewService", code: Int(EFBIG), userInfo: [NSLocalizedDescriptionKey: msg])
            }
            if uncaughtSignal {
                let msg = String(dropletLocalized: "Command terminated unexpectedly")
                BrewLogger.shared.error(msg)
                throw NSError(domain: "BrewService", code: -1, userInfo: [NSLocalizedDescriptionKey: msg])
            }

            if process.terminationStatus != 0 {
                let errorOutput = String(decoding: stderrBytes, as: UTF8.self)
                let outOutput = String(decoding: stdoutBytes, as: UTF8.self)
                let msg = errorOutput.isEmpty ? outOutput : errorOutput
                let truncated = msg.count > 2048 ? String(msg.prefix(2048)) + "…" : msg
                BrewLogger.shared.error("Command exited with code \(process.terminationStatus): \(truncated)")
                throw NSError(domain: "BrewService", code: Int(process.terminationStatus), userInfo: [NSLocalizedDescriptionKey: msg])
            }

            BrewLogger.shared.debug("Command succeeded: \(arguments.first ?? "")")
            return stdoutBytes
        } onCancel: {
            guard lifecycle.markCancelledIfRunning() else { return }
            lifecycle.signalGroupIfRunning(SIGTERM)
            Task.detached(priority: .utility) {
                try? await Task.sleep(for: .seconds(2))
                if !lifecycle.isTerminated {
                    lifecycle.signalGroupIfRunning(SIGKILL)
                }
            }
        }
    }
}
