import CmdrTerminal
import AppKit
import Bonsplit
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@MainActor
@Suite(.serialized)
struct AppDelegateIssue2907RoutingTests {
    private let assertions = SwiftTestingAssertions()

    private func makeMainWindow(id: UUID) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 320),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.identifier = NSUserInterfaceItemIdentifier("cmdr.main.\(id.uuidString)")
        return window
    }

    private func decodeV2Response(_ response: String, file: StaticString = #filePath, line: UInt = #line) throws -> [String: Any] {
        let data = try assertions.require(response.data(using: .utf8), file: file, line: line)
        return try assertions.require(JSONSerialization.jsonObject(with: data) as? [String: Any], file: file, line: line)
    }

    private func v2Envelope(
        method: String,
        params: [String: Any] = [:],
        id: String? = nil,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> (raw: String, envelope: [String: Any]) {
        let request: [String: Any] = [
            "id": id ?? method,
            "method": method,
            "params": params
        ]
        let requestData = try JSONSerialization.data(withJSONObject: request)
        let requestLine = try assertions.require(String(data: requestData, encoding: .utf8), file: file, line: line)
        let raw = TerminalController.shared.handleSocketLine(requestLine)
        return (raw, try decodeV2Response(raw, file: file, line: line))
    }

    private func v2Result(
        method: String,
        params: [String: Any] = [:],
        id: String? = nil,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> [String: Any] {
        let (raw, envelope) = try v2Envelope(method: method, params: params, id: id, file: file, line: line)
        assertions.equal(envelope["ok"] as? Bool, true, raw, file: file, line: line)
        return try assertions.require(envelope["result"] as? [String: Any], raw, file: file, line: line)
    }

    private func v2Error(
        method: String,
        params: [String: Any] = [:],
        id: String? = nil,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> [String: Any] {
        let (raw, envelope) = try v2Envelope(method: method, params: params, id: id, file: file, line: line)
        assertions.equal(envelope["ok"] as? Bool, false, raw, file: file, line: line)
        return try assertions.require(envelope["error"] as? [String: Any], raw, file: file, line: line)
    }

    private func workspaceListPayload(surfaceId: UUID, file: StaticString = #filePath, line: UInt = #line) throws -> [String: Any] {
        try v2Result(
            method: "workspace.list",
            params: ["surface_id": surfaceId.uuidString],
            id: "workspace-list",
            file: file,
            line: line
        )
    }

    private func assertWorkspaceListContains(
        _ payload: [String: Any],
        workspaceId: UUID,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let workspaces = try assertions.require(payload["workspaces"] as? [[String: Any]], file: file, line: line)
        assertions.isTrue(
            workspaces.contains { ($0["id"] as? String) == workspaceId.uuidString },
            "workspace.list should include \(workspaceId.uuidString)",
            file: file,
            line: line
        )
    }


    @Test func testWorkspaceReorderManyRoutesByWorkspaceOwnerWhenWindowIsOmitted() throws {
        let previousAppDelegate = AppDelegate.shared
        let app = AppDelegate()
        defer {
            TerminalController.shared.setActiveTabManager(nil)
            AppDelegate.shared = previousAppDelegate
        }

        let managerA = TabManager(autoWelcomeIfNeeded: false)
        let managerB = TabManager(autoWelcomeIfNeeded: false)
        let windowAId = app.registerMainWindowContextForTesting(tabManager: managerA)
        let windowBId = app.registerMainWindowContextForTesting(tabManager: managerB)
        defer {
            app.unregisterMainWindowContextForTesting(windowId: windowAId)
            app.unregisterMainWindowContextForTesting(windowId: windowBId)
        }

        TerminalController.shared.setActiveTabManager(managerA)
        let originalAOrder = managerA.tabs.map(\.id)
        let firstB = try assertions.require(managerB.tabs.first)
        let secondB = managerB.addWorkspace(select: false, eagerLoadTerminal: false)
        let thirdB = managerB.addWorkspace(select: false, eagerLoadTerminal: false)

        let result = try v2Result(
            method: "workspace.reorder_many",
            params: [
                "workspace_ids": [thirdB.id.uuidString, firstB.id.uuidString]
            ]
        )

        assertions.equal(result["window_id"] as? String, windowBId.uuidString)
        assertions.equal(managerA.tabs.map(\.id), originalAOrder)
        assertions.equal(managerB.tabs.map(\.id), [thirdB.id, firstB.id, secondB.id])
    }

    @Test func testWorkspaceReorderManyRejectsEmptyOrderItems() throws {
        let previousAppDelegate = AppDelegate.shared
        let app = AppDelegate()
        defer {
            TerminalController.shared.setActiveTabManager(nil)
            AppDelegate.shared = previousAppDelegate
        }

        let manager = TabManager(autoWelcomeIfNeeded: false)
        let windowId = app.registerMainWindowContextForTesting(tabManager: manager)
        defer {
            app.unregisterMainWindowContextForTesting(windowId: windowId)
        }

        TerminalController.shared.setActiveTabManager(manager)
        let first = try assertions.require(manager.tabs.first)
        let second = manager.addWorkspace(select: false, eagerLoadTerminal: false)
        let originalOrder = manager.tabs.map(\.id)

        let orderError = try v2Error(
            method: "workspace.reorder_many",
            params: [
                "order": "\(first.id.uuidString),,\(second.id.uuidString)"
            ]
        )
        assertions.equal(orderError["code"] as? String, "invalid_params")
        assertions.equal(manager.tabs.map(\.id), originalOrder)

        let arrayError = try v2Error(
            method: "workspace.reorder_many",
            params: [
                "workspace_ids": [first.id.uuidString, " ", second.id.uuidString]
            ]
        )
        assertions.equal(arrayError["code"] as? String, "invalid_params")
        assertions.equal(manager.tabs.map(\.id), originalOrder)
    }

























}
