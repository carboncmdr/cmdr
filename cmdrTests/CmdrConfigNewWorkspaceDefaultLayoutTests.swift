import Foundation
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

/// Default workspace layout for new workspaces: persisting
/// `ui.newWorkspace.action` through the comment-preserving JSONC editors
/// (set/replace/unset, fail-closed on malformed config), resolving the
/// saved default through `CmdrConfigStore`, and the plus-menu
/// default-layout submenu model.
struct CmdrConfigNewWorkspaceDefaultLayoutTests {
    private func temporaryRoot(_ label: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(
            "cmdr-workspace-action-\(label)-\(UUID().uuidString)",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }






    @Test func setNewWorkspaceDefaultActionFailsClosedForMalformedConfig() throws {
        let root = try temporaryRoot("default-fail-closed")
        defer { try? FileManager.default.removeItem(at: root) }
        let brokenPath = root.appendingPathComponent("broken.json").path
        let broken = "{ \"ui\": tru }\n"
        try broken.write(toFile: brokenPath, atomically: true, encoding: .utf8)

        #expect(throws: (any Error).self) {
            try CmdrConfigActionSaver.setNewWorkspaceDefaultAction(id: "layout", globalConfigPath: brokenPath)
        }
        #expect(try String(contentsOfFile: brokenPath, encoding: .utf8) == broken)

        let nonObjectPath = root.appendingPathComponent("non-object.json").path
        let nonObject = "{\n  \"ui\": \"not an object\"\n}\n"
        try nonObject.write(toFile: nonObjectPath, atomically: true, encoding: .utf8)

        #expect(throws: (any Error).self) {
            try CmdrConfigActionSaver.setNewWorkspaceDefaultAction(id: "layout", globalConfigPath: nonObjectPath)
        }
        #expect(try String(contentsOfFile: nonObjectPath, encoding: .utf8) == nonObject)
    }


    @Test func newWorkspaceDefaultLayoutMenuModelBuildsSortedState() throws {
        let zebra = try #require(CmdrResolvedConfigAction.fromDefinition(
            id: "zebra",
            definition: CmdrConfigActionDefinition(
                action: .workspace(CmdrWorkspaceDefinition(name: "Zebra"), restart: nil),
                title: "Zebra"
            ),
            sourcePath: nil
        ))
        let alphaTwo = try #require(CmdrResolvedConfigAction.fromDefinition(
            id: "alpha-2",
            definition: CmdrConfigActionDefinition(
                action: .workspace(CmdrWorkspaceDefinition(name: "Alpha"), restart: nil),
                title: "Alpha"
            ),
            sourcePath: nil
        ))
        let alphaOne = try #require(CmdrResolvedConfigAction.fromDefinition(
            id: "alpha-1",
            definition: CmdrConfigActionDefinition(
                action: .workspace(CmdrWorkspaceDefinition(name: "Alpha"), restart: nil),
                title: "Alpha"
            ),
            sourcePath: nil
        ))

        let none = NewWorkspaceDefaultLayoutMenuModel.build(
            loadedActions: [zebra, alphaTwo, alphaOne],
            newWorkspaceActionID: nil
        )
        #expect(none.entries.map(\.id) == ["alpha-1", "alpha-2", "zebra"])
        #expect(none.entries.allSatisfy { !$0.isCurrent })
        #expect(!none.hasDefault)

        let current = NewWorkspaceDefaultLayoutMenuModel.build(
            loadedActions: [zebra, alphaTwo, alphaOne],
            newWorkspaceActionID: "alpha-2"
        )
        #expect(current.hasDefault)
        #expect(current.entries.map(\.id) == ["alpha-1", "alpha-2", "zebra"])
        #expect(current.entries.map(\.isCurrent) == [false, true, false])

        let dangling = NewWorkspaceDefaultLayoutMenuModel.build(
            loadedActions: [zebra, alphaTwo, alphaOne],
            newWorkspaceActionID: "missing"
        )
        #expect(dangling.hasDefault)
        #expect(dangling.entries.allSatisfy { !$0.isCurrent })
    }

    @Test func newWorkspaceDefaultLayoutMenuModelListsOnlyWorkspaceLayouts() throws {
        let layout = try #require(CmdrResolvedConfigAction.fromDefinition(
            id: "layout",
            definition: CmdrConfigActionDefinition(
                action: .workspace(CmdrWorkspaceDefinition(name: "Layout"), restart: nil),
                title: "Layout"
            ),
            sourcePath: nil
        ))
        let workspaceCommand = try #require(CmdrResolvedConfigAction.fromDefinition(
            id: "ws-dev",
            definition: CmdrConfigActionDefinition(
                action: .workspaceCommand("dev"),
                title: "Dev"
            ),
            sourcePath: nil
        ))
        let commandAction = try #require(CmdrResolvedConfigAction.fromDefinition(
            id: "claudia",
            definition: CmdrConfigActionDefinition(
                action: .command("claudia"),
                title: "claudia"
            ),
            sourcePath: nil
        ))
        let builtIn = CmdrResolvedConfigAction.builtIn(.splitRight)

        let model = NewWorkspaceDefaultLayoutMenuModel.build(
            loadedActions: [builtIn, commandAction, workspaceCommand, layout],
            newWorkspaceActionID: nil
        )
        #expect(model.entries.map(\.id) == ["ws-dev", "layout"])

        // A hand-edited default pointing at a non-layout action still
        // surfaces, checked, so the submenu reflects the real state.
        let handEdited = NewWorkspaceDefaultLayoutMenuModel.build(
            loadedActions: [builtIn, commandAction, workspaceCommand, layout],
            newWorkspaceActionID: "claudia"
        )
        #expect(handEdited.hasDefault)
        #expect(handEdited.entries.map(\.id) == ["ws-dev", "layout", "claudia"])
        #expect(handEdited.entries.map(\.isCurrent) == [false, false, true])
    }


}
