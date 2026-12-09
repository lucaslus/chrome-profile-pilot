import AppKit
import CryptoKit
import Darwin
import Foundation
import ProfileCore

@MainActor
final class AppUpdates: ObservableObject {
    static let repository = "lucaslus/chrome-profile-pilot"
    private static let latestReleaseAPI = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
    private static let releasesPageURL = URL(string: "https://github.com/\(repository)/releases/latest")!
    private static let autoCheckKey = "updates.automaticChecks"
    private static let lastCheckKey = "updates.lastCheckedAt"
    private static let checkInterval: TimeInterval = 86_400

    @Published private(set) var canCheck = true
    @Published private(set) var isChecking = false
    @Published private(set) var isInstalling = false
    @Published private(set) var installProgress: Double?
    @Published private(set) var automaticChecks: Bool
    @Published private(set) var availableUpdate: ReleaseInfo?
    @Published private(set) var availableVersion: String?
    @Published private(set) var statusMessage: String?

    private let defaults = UserDefaults.standard
    private var scheduledTimer: Timer?
    private var startupTask: Task<Void, Never>?

    init() {
        if defaults.object(forKey: Self.autoCheckKey) == nil {
            automaticChecks = true
        } else {
            automaticChecks = defaults.bool(forKey: Self.autoCheckKey)
        }
    }

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    func start() {
        scheduleAutomaticChecks()
    }

    func setAutomaticChecks(_ enabled: Bool) {
        automaticChecks = enabled
        defaults.set(enabled, forKey: Self.autoCheckKey)
        scheduleAutomaticChecks()
    }

    func check() {
        guard canCheck else { return }
        Task { @MainActor in
            await performCheck(userInitiated: true)
        }
    }

    private func scheduleAutomaticChecks() {
        scheduledTimer?.invalidate()
        scheduledTimer = nil
        startupTask?.cancel()
        startupTask = nil
        guard automaticChecks else { return }

        let lastChecked = defaults.double(forKey: Self.lastCheckKey)
        let elapsed = lastChecked > 0 ? Date().timeIntervalSince1970 - lastChecked : Self.checkInterval
        if elapsed >= Self.checkInterval {
            startupTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard let self, !Task.isCancelled, self.automaticChecks, self.canCheck else { return }
                await self.performCheck(userInitiated: false)
            }
        }
        scheduledTimer = Timer.scheduledTimer(withTimeInterval: Self.checkInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.automaticChecks, self.canCheck else { return }
                await self.performCheck(userInitiated: false)
            }
        }
    }

    private func updateCanCheck() {
        canCheck = !isChecking && !isInstalling
    }

    private func performCheck(userInitiated: Bool) async {
        guard canCheck else { return }
        isChecking = true
        statusMessage = nil
        updateCanCheck()
        defer {
            isChecking = false
            updateCanCheck()
        }

        do {
            let release = try await fetchLatestRelease()
            defaults.set(Date().timeIntervalSince1970, forKey: Self.lastCheckKey)
            if release.hasUpdate {
                availableUpdate = release
                availableVersion = release.latestVersion
                if userInitiated {
                    presentUpdateDialog(for: release)
                }
            } else {
                availableUpdate = nil
                availableVersion = nil
                cleanupCachedUpdates()
                if userInitiated {
                    statusMessage = L10n.text("You’re up to date (v%@).", currentVersion)
                    presentInfoAlert(
                        title: L10n.text("You’re up to date"),
                        message: L10n.text("Chrome Profile Pilot v%@ is the latest version.", currentVersion)
                    )
                }
            }
        } catch {
            if userInitiated {
                statusMessage = error.localizedDescription
                presentErrorAlert(
                    title: L10n.text("Couldn’t check for updates"),
                    message: error.localizedDescription,
                    openURL: Self.releasesPageURL
                )
            }
        }
    }

    private func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 300
        return URLSession(configuration: config)
    }

    private func fetchLatestRelease() async throws -> ReleaseInfo {
        let session = makeSession()
        defer { session.finishTasksAndInvalidate() }

        var components = URLComponents(url: Self.latestReleaseAPI, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "_t", value: String(Int(Date().timeIntervalSince1970)))]
        var request = URLRequest(url: components.url!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ChromeProfilePilot/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ReleaseError.invalidPayload }
        if http.statusCode == 404 {
            return ReleaseInfo(
                currentVersion: currentVersion,
                latestVersion: currentVersion,
                tagName: "v\(currentVersion)",
                hasUpdate: false,
                releaseURL: Self.releasesPageURL,
                notes: "",
                zipURL: nil,
                zipFileName: nil,
                dmgURL: nil,
                dmgFileName: nil,
                expectedSHA256: nil,
                sha256SumsURL: nil
            )
        }
        guard (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "AppUpdates", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: L10n.text("GitHub Releases returned HTTP %@.", String(http.statusCode))
            ])
        }

        let initial = try ReleaseParser.parse(releaseJSON: data, currentVersion: currentVersion, repo: Self.repository)
        guard initial.hasUpdate, let sumsURL = initial.sha256SumsURL else { return initial }

        var sumsRequest = URLRequest(url: sumsURL)
        sumsRequest.setValue("ChromeProfilePilot/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        sumsRequest.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        if let (sumsData, sumsResp) = try? await session.data(for: sumsRequest),
           let sumsHTTP = sumsResp as? HTTPURLResponse, (200..<300).contains(sumsHTTP.statusCode),
           let sumsText = String(data: sumsData, encoding: .utf8) {
            return try ReleaseParser.parse(
                releaseJSON: data,
                sha256Sums: sumsText,
                currentVersion: currentVersion,
                repo: Self.repository
            )
        }
        return initial
    }

    private func presentUpdateDialog(for release: ReleaseInfo) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.text("Update available: v%@", release.latestVersion)
        let summary = release.notes.isEmpty
            ? L10n.text("Chrome Profile Pilot v%@ is ready to install (current: v%@).", release.latestVersion, release.currentVersion)
            : String(release.notes.prefix(600))
        alert.informativeText = summary

        let canAutoInstall = release.installURL != nil && release.expectedSHA256 != nil
        if canAutoInstall {
            alert.addButton(withTitle: L10n.text("Install & Relaunch"))
            alert.addButton(withTitle: L10n.text("Download Page"))
            alert.addButton(withTitle: L10n.text("Later"))
        } else {
            alert.addButton(withTitle: L10n.text("Download Page"))
            alert.addButton(withTitle: L10n.text("Later"))
        }

        let response = alert.runModal()
        if canAutoInstall {
            switch response {
            case .alertFirstButtonReturn:
                Task { @MainActor in await self.install(release) }
            case .alertSecondButtonReturn:
                NSWorkspace.shared.open(release.releaseURL)
            default:
                break
            }
        } else if response == .alertFirstButtonReturn {
            NSWorkspace.shared.open(release.releaseURL)
        }
    }

    private func install(_ release: ReleaseInfo) async {
        guard !isInstalling else { return }
        guard let targetURL = release.installURL,
              let fileName = release.installFileName else {
            NSWorkspace.shared.open(release.releaseURL)
            return
        }
        guard let expectedSHA256 = release.expectedSHA256 else {
            presentErrorAlert(
                title: L10n.text("Update failed"),
                message: ReleaseError.missingChecksum.localizedDescription,
                openURL: release.releaseURL
            )
            return
        }

        isInstalling = true
        installProgress = 0.05
        statusMessage = L10n.text("Downloading v%@…", release.latestVersion)
        updateCanCheck()
        defer {
            isInstalling = false
            installProgress = nil
            updateCanCheck()
        }

        do {
            let cacheDir = updateCacheDirectory()
            try? FileManager.default.removeItem(at: cacheDir)
            try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
            let packageURL = cacheDir.appendingPathComponent(fileName)

            try await downloadAndVerifySHA256(from: targetURL, to: packageURL, expectedHex: expectedSHA256)

            if fileName.lowercased().hasSuffix(".dmg") {
                NSWorkspace.shared.open(packageURL)
                statusMessage = L10n.text("Opened installer image for v%@.", release.latestVersion)
                return
            }

            statusMessage = L10n.text("Installing v%@…", release.latestVersion)
            installProgress = 0.96

            let targetBundle = Bundle.main.bundleURL
            let canReplaceInPlace = targetBundle.pathExtension == "app"
                && !targetBundle.path.hasPrefix("/Volumes/")
                && !PrivacySettings.isTranslocated(bundlePath: targetBundle.path)
                && FileManager.default.isWritableFile(atPath: targetBundle.deletingLastPathComponent().path)

            let stageDir: URL?
            let extractDir: URL
            if canReplaceInPlace {
                let staged = try BundleUpdater.createStagingDirectory(in: targetBundle.deletingLastPathComponent())
                stageDir = staged
                extractDir = staged
            } else {
                stageDir = nil
                extractDir = cacheDir.appendingPathComponent("extracted", isDirectory: true)
                try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
            }

            do {
                try await runTool("/usr/bin/ditto", arguments: ["-x", "-k", packageURL.path, extractDir.path])
                let extractedApp = extractDir.appendingPathComponent("Chrome Profile Pilot.app", isDirectory: true)
                guard FileManager.default.fileExists(atPath: extractedApp.path),
                      let extractedBundle = Bundle(url: extractedApp),
                      extractedBundle.bundleIdentifier == "com.lucas.ProfileHop",
                      let executableURL = extractedBundle.executableURL,
                      FileManager.default.isExecutableFile(atPath: executableURL.path) else {
                    throw ReleaseError.invalidAsset
                }
                try await runTool("/usr/bin/codesign", arguments: ["--verify", "--deep", "--strict", extractedApp.path])

                if let stageDir {
                    let targetExecutable = targetBundle
                        .appendingPathComponent("Contents/MacOS")
                        .appendingPathComponent(executableURL.lastPathComponent)
                    let failure = BundleUpdater.replaceAndRestart(
                        stageDirectory: stageDir,
                        appName: "Chrome Profile Pilot.app",
                        targetApp: targetBundle
                    ) {
                        Self.execReplacement(
                            executablePath: targetExecutable.path,
                            stageDirectoryName: stageDir.lastPathComponent
                        )
                    }
                    throw NSError(domain: "AppUpdates", code: 2, userInfo: [NSLocalizedDescriptionKey: failure])
                } else {
                    NSWorkspace.shared.activateFileViewerSelecting([extractedApp])
                    statusMessage = L10n.text("Update downloaded. Drag Chrome Profile Pilot to Applications.")
                }
            } catch {
                if let stageDir { try? FileManager.default.removeItem(at: stageDir) }
                throw error
            }
        } catch {
            statusMessage = error.localizedDescription
            presentErrorAlert(
                title: L10n.text("Update failed"),
                message: error.localizedDescription,
                openURL: release.releaseURL
            )
        }
    }

    private func downloadAndVerifySHA256(from url: URL, to destination: URL, expectedHex: String) async throws {
        let session = makeSession()
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: url)
        request.setValue("ChromeProfilePilot/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw ReleaseError.invalidAsset
        }
        let expectedLength = http.expectedContentLength

        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let handle = try FileHandle(forWritingTo: destination)
        defer { try? handle.close() }

        var hasher = SHA256()
        var buffer = Data()
        buffer.reserveCapacity(65_536)
        var received: Int64 = 0

        for try await byte in bytes {
            buffer.append(byte)
            if buffer.count >= 65_536 {
                hasher.update(data: buffer)
                try handle.write(contentsOf: buffer)
                received += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                if expectedLength > 0 {
                    installProgress = min(0.92, Double(received) / Double(expectedLength) * 0.92)
                }
            }
        }
        if !buffer.isEmpty {
            hasher.update(data: buffer)
            try handle.write(contentsOf: buffer)
            received += Int64(buffer.count)
        }
        try handle.synchronize()

        let actualHex = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard actualHex == expectedHex.lowercased() else {
            try? FileManager.default.removeItem(at: destination)
            throw ReleaseError.checksumMismatch
        }
        installProgress = 0.94
    }

    private func runTool(_ path: String, arguments: [String]) async throws {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            let stderrPipe = Pipe()
            process.standardOutput = FileHandle.nullDevice
            process.standardError = stderrPipe
            process.terminationHandler = { proc in
                if proc.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    let message = String(decoding: stderrPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(throwing: NSError(
                        domain: "AppUpdates",
                        code: Int(proc.terminationStatus),
                        userInfo: [NSLocalizedDescriptionKey: message.isEmpty ? ReleaseError.invalidAsset.localizedDescription : message]
                    ))
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    private nonisolated static func execReplacement(executablePath: String, stageDirectoryName: String) -> Error {
        var env = ProcessInfo.processInfo.environment
        env[BundleUpdater.backupEnvKey] = stageDirectoryName
        let envStrings = env.map { "\($0.key)=\($0.value)" }
        let cArgs: [UnsafeMutablePointer<CChar>?] = [strdup(executablePath), nil]
        let cEnv: [UnsafeMutablePointer<CChar>?] = envStrings.map { strdup($0) } + [nil]
        defer {
            cArgs.compactMap { $0 }.forEach { free($0) }
            cEnv.compactMap { $0 }.forEach { free($0) }
        }
        Darwin.execve(executablePath, cArgs, cEnv)
        return NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }

    private func updateCacheDirectory() -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return caches.appendingPathComponent("com.lucas.ProfileHop/updates", isDirectory: true)
    }

    private func cleanupCachedUpdates() {
        try? FileManager.default.removeItem(at: updateCacheDirectory())
    }

    private func presentInfoAlert(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: L10n.text("OK"))
        alert.runModal()
    }

    private func presentErrorAlert(title: String, message: String, openURL: URL) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: L10n.text("OK"))
        alert.addButton(withTitle: L10n.text("Download Page"))
        if alert.runModal() == .alertSecondButtonReturn {
            NSWorkspace.shared.open(openURL)
        }
    }
}
