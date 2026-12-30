import Foundation
import CmdrFoundation

extension CMDRCLI {
    func availableThemeNames() -> [String] {
        GhosttyThemeCatalog(directories: themeDirectoryURLs()).entries().map(\.name)
    }

    func themeDirectoryURLs() -> [URL] {
        GhosttyThemeDirectories(
            environment: ProcessInfo.processInfo.environment,
            bundledThemeDirectories: bundledThemeDirectoryURLs()
        ).urls
    }

    /// Theme directories inside this CLI's app bundle, or the repo checkout
    /// when running a development build.
    private func bundledThemeDirectoryURLs() -> [URL] {
        let fileManager = FileManager.default
        var urls: [URL] = []
        if let resourceURL = Bundle.main.resourceURL {
            urls.append(resourceURL.appendingPathComponent("ghostty/themes", isDirectory: true))
        }
        guard let executableURL = resolvedExecutableURL() else { return urls }

        var current = executableURL.deletingLastPathComponent().standardizedFileURL
        while true {
            if current.lastPathComponent == "Resources" {
                urls.append(current.appendingPathComponent("ghostty/themes", isDirectory: true))
            }
            if current.lastPathComponent == "Contents" {
                urls.append(current.appendingPathComponent("Resources/ghostty/themes", isDirectory: true))
            }

            let projectMarker = current.appendingPathComponent("cmdr.xcodeproj/project.pbxproj", isDirectory: false)
            let repoThemes = current.appendingPathComponent("Resources/ghostty/themes", isDirectory: true)
            if fileManager.fileExists(atPath: projectMarker.path),
               fileManager.fileExists(atPath: repoThemes.path) {
                urls.append(repoThemes)
                break
            }

            guard let parent = parentSearchURL(for: current) else { break }
            current = parent
        }
        return urls
    }

    func validatedThemeName(_ rawValue: String, availableThemes: [String]) throws -> String {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw CLIError(message: "Theme name cannot be empty")
        }
        if let matched = availableThemes.first(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return matched
        }
        if availableThemes.isEmpty {
            return trimmed
        }
        throw CLIError(message: "Unknown theme '\(trimmed)'. Run 'cmdr themes' to list available themes.")
    }

    func themeConfigSearchURLs(targetBundleIdentifier: String) -> [URL] {
        let fileManager = FileManager.default
        var urls: [URL] = []
        var seen = Set<String>()

        func append(_ url: URL) {
            let standardized = url.standardizedFileURL
            if seen.insert(standardized.path).inserted {
                urls.append(standardized)
            }
        }

        for url in CmdrGhosttyConfigPathResolver().loadConfigURLs(
            fileManager: fileManager
        ) {
            append(url)
        }

        return urls
    }

    func lastThemeDirective(in contents: String) -> String? {
        var lastValue: String?

        for line in contents.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed.hasPrefix("#") {
                continue
            }

            let parts = trimmed.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            guard parts[0].trimmingCharacters(in: .whitespacesAndNewlines) == "theme" else { continue }

            let value = parts[1]
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            if !value.isEmpty {
                lastValue = value
            }
        }

        return lastValue
    }

    func cmdrThemeOverrideConfigURL(targetBundleIdentifier: String) throws -> URL {
        CmdrGhosttyConfigPathResolver().editableConfigURL()
    }

    func writeManagedThemeOverride(
        rawThemeValue: String,
        targetBundleIdentifier: String
    ) throws -> URL {
        let configURL = try cmdrThemeOverrideConfigURL(targetBundleIdentifier: targetBundleIdentifier)
        try CmdrManagedThemeConfigFile(url: configURL).write(rawThemeValue: rawThemeValue)
        return configURL
    }

    func clearManagedThemeOverride(targetBundleIdentifier: String) throws -> URL {
        let configURL = try cmdrThemeOverrideConfigURL(targetBundleIdentifier: targetBundleIdentifier)
        try CmdrManagedThemeConfigFile(url: configURL).clear()
        return configURL
    }

    func reloadThemesIfPossible(
        socketPath: String,
        targetBundleIdentifier: String,
        explicitPassword _: String?
    ) -> ThemeReloadStatus {
        DistributedNotificationCenter.default().post(
            name: Notification.Name(Self.cmdrThemesReloadNotificationName),
            object: nil,
            userInfo: [
                "bundleIdentifier": targetBundleIdentifier,
                "socketPath": socketPath,
                "phase": "final",
            ]
        )
        return ThemeReloadStatus(requested: true, targetBundleIdentifier: targetBundleIdentifier)
    }

    func themeTargetBundleIdentifier(socketPath: String) -> String {
        bundleIdentifierForThemeReloadSocketPath(socketPath)
            ?? currentCmdrAppBundleIdentifier()
            ?? Self.cmdrThemeOverrideBundleIdentifier
    }

    private func bundleIdentifierForThemeReloadSocketPath(_ socketPath: String) -> String? {
        let name = URL(fileURLWithPath: socketPath).lastPathComponent
        switch name {
        case "cmdr.sock":
            return Self.cmdrThemeOverrideBundleIdentifier
        case "cmdr-debug.sock":
            return "com.cmdrterm.app.debug"
        case "cmdr-nightly.sock":
            return "com.cmdrterm.app.nightly"
        case "cmdr-rc.sock":
            return "com.cmdrterm.app.rc"
        case "cmdr-staging.sock":
            return "com.cmdrterm.app.staging"
        default:
            break
        }

        if name.range(of: #"^cmdr-\d+\.sock$"#, options: .regularExpression) != nil {
            return Self.cmdrThemeOverrideBundleIdentifier
        }

        if let slug = themeReloadSocketSlug(name, prefix: "cmdr-debug-", suffix: ".sock") {
            return "com.cmdrterm.app.debug.\(slug)"
        }
        if let slug = themeReloadSocketSlug(name, prefix: "cmdr-nightly-", suffix: ".sock") {
            return "com.cmdrterm.app.nightly.\(slug)"
        }
        if let slug = themeReloadSocketSlug(name, prefix: "cmdr-rc-", suffix: ".sock") {
            return "com.cmdrterm.app.rc.\(slug)"
        }
        if let slug = themeReloadSocketSlug(name, prefix: "cmdr-staging-", suffix: ".sock") {
            return "com.cmdrterm.app.staging.\(slug)"
        }
        return nil
    }

    private func themeReloadSocketSlug(_ name: String, prefix: String, suffix: String) -> String? {
        guard name.hasPrefix(prefix), name.hasSuffix(suffix) else {
            return nil
        }
        let start = name.index(name.startIndex, offsetBy: prefix.count)
        let end = name.index(name.endIndex, offsetBy: -suffix.count)
        let rawSlug = String(name[start..<end])
        let bundleSlug = rawSlug
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: ".", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return bundleSlug.isEmpty ? nil : bundleSlug
    }

    func currentCmdrAppBundleIdentifier() -> String? {
        if let bundleIdentifier = ProcessInfo.processInfo.environment["CMDR_BUNDLE_ID"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !bundleIdentifier.isEmpty {
            return bundleIdentifier
        }

        if let bundleIdentifier = Bundle.main.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
           !bundleIdentifier.isEmpty {
            return bundleIdentifier
        }

        guard let executableURL = resolvedExecutableURL() else {
            return nil
        }

        var current = executableURL.deletingLastPathComponent().standardizedFileURL
        while true {
            if current.pathExtension == "app",
               let bundleIdentifier = Bundle(url: current)?.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
               !bundleIdentifier.isEmpty {
                return bundleIdentifier
            }

            if current.lastPathComponent == "Contents" {
                let appURL = current.deletingLastPathComponent().standardizedFileURL
                if appURL.pathExtension == "app",
                   let bundleIdentifier = Bundle(url: appURL)?.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !bundleIdentifier.isEmpty {
                    return bundleIdentifier
                }
            }

            guard let parent = parentSearchURL(for: current) else {
                break
            }
            current = parent
        }

        return nil
    }

    func isRightSidebarCLIMode(_ value: String) -> Bool {
        switch value.lowercased() {
        case "files", "find", "vault", "sessions", "feed", "dock", "cloud", "machines", "vms", "devices", "device", "macs", "custom", "custom-sidebar":
            return true
        default:
            return false
        }
    }

    func normalizedRightSidebarCLIArgument(_ value: String) -> String {
        switch value.lowercased() {
        case "files", "find", "vault", "sessions", "feed", "dock", "machines", "custom", "custom-sidebar":
            return value.lowercased()
        case "cloud", "vms", "devices", "device", "macs":
            return "machines"
        default:
            return value
        }
    }
}
