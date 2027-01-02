import AppKit
import Foundation
import Testing
import struct CmdrSettings.AppCatalogSection
import protocol CmdrWorkspaces.FileOpening

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@Suite("Terminal link open coordinator", .serialized)
struct TerminalLinkOpenCoordinatorTests {
    @Test("Only text and HTML Ghostty actions authorize local export files")
    func ghosttyOpenURLKindProvenance() {
        #expect(TerminalLinkOpenRequest.isLocalExportActionKind(GHOSTTY_ACTION_OPEN_URL_KIND_TEXT))
        #expect(TerminalLinkOpenRequest.isLocalExportActionKind(GHOSTTY_ACTION_OPEN_URL_KIND_HTML))
        #expect(!TerminalLinkOpenRequest.isLocalExportActionKind(GHOSTTY_ACTION_OPEN_URL_KIND_UNKNOWN))
    }







    /// Files that macOS would launch or render if handed to the system opener.
    private func makeLaunchableFixtures() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-remote-file-link-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory.appendingPathComponent("Tool.app/Contents", isDirectory: true),
            withIntermediateDirectories: true
        )
        for name in ["run.command", "notes.md", "index.html"] {
            try "echo fixture\n".write(
                to: directory.appendingPathComponent(name),
                atomically: true,
                encoding: .utf8
            )
        }
        return directory
    }

    private func launchableRawValues(in directory: URL) -> [String] {
        [
            directory.appendingPathComponent("Tool.app", isDirectory: true).absoluteString,
            directory.appendingPathComponent("run.command").absoluteString,
            directory.appendingPathComponent("run.command").path,
            directory.appendingPathComponent("notes.md").path,
            directory.appendingPathComponent("index.html").path
        ]
    }

    private func makeHTMLFixture(pathExtension: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-html-click-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileURL = directory.appendingPathComponent("index.\(pathExtension)")
        try "<h1>hello</h1><p style=\"color:green\">rendered</p>".write(
            to: fileURL,
            atomically: true,
            encoding: .utf8
        )
        return fileURL
    }
}

@MainActor
private final class RemotePreviewLinkContainer: TerminalLinkOpenContainer {
    var remoteLinks: [String] = []
    var sourcePanelIDs: [UUID] = []
    var terminalLinkContainerDebugName: String { "remote-preview-test" }
    func terminalLinkWorkingDirectory(for sourcePanelId: UUID) -> String? { "/remote/project" }
    func terminalLinkIsRemoteTerminal(_ sourcePanelId: UUID) -> Bool { true }
    func cloudTerminalLinkTarget(url: URL, sourcePanelId: UUID) -> CloudTerminalLinkTarget? { nil }
    func deferRemoteTerminalFileLinkOpen(sourcePanelId: UUID, rawValue: String) -> Bool {
        sourcePanelIDs.append(sourcePanelId)
        remoteLinks.append(rawValue)
        return true
    }
    func deferTerminalFileLinkOpen(
        sourcePanelId: UUID,
        filePath: String,
        fallback: @escaping @MainActor @Sendable () -> Void
    ) -> Bool {
        Issue.record("Remote file reached local file route")
        return false
    }
    func openTerminalBrowserLink(url: URL, sourcePanelId: UUID, focus: Bool) -> Bool { false }
}

/// A terminal that runs on this Mac.
@MainActor
private final class LocalLinkContainer: TerminalLinkOpenContainer {
    private(set) var deferredFilePaths: [String] = []
    var terminalLinkContainerDebugName: String { "local-test" }
    func terminalLinkWorkingDirectory(for sourcePanelId: UUID) -> String? { nil }
    func terminalLinkIsRemoteTerminal(_ sourcePanelId: UUID) -> Bool { false }
    func cloudTerminalLinkTarget(url: URL, sourcePanelId: UUID) -> CloudTerminalLinkTarget? { nil }
    func deferTerminalFileLinkOpen(
        sourcePanelId: UUID,
        filePath: String,
        fallback: @escaping @MainActor @Sendable () -> Void
    ) -> Bool {
        deferredFilePaths.append(filePath)
        return true
    }
    func openTerminalBrowserLink(url: URL, sourcePanelId: UUID, focus: Bool) -> Bool { false }
}

/// Records URLs handed to the coordinator's file-opening seam.
@MainActor
private final class RecordingFileOpener: FileOpening {
    private(set) var opened: [URL] = []

    func open(_ url: URL) {
        opened.append(url)
    }
}
