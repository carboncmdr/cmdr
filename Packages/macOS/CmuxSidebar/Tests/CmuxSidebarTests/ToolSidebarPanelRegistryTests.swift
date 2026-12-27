import CoreGraphics
import Testing
@testable import CmuxSidebar

@Suite("ToolSidebarPanelRegistry")
struct ToolSidebarPanelRegistryTests {
    private func descriptor(
        _ id: String,
        canOpenAsPane: Bool = false,
        origin: ToolSidebarPanelOrigin = .builtIn
    ) -> ToolSidebarPanelDescriptor {
        ToolSidebarPanelDescriptor(
            id: id,
            titleKey: "toolPanel.\(id).title",
            defaultTitle: id.capitalized,
            symbolName: "folder",
            minimumWidth: 295,
            maximumWidth: 1_200,
            canOpenAsPane: canOpenAsPane,
            origin: origin
        )
    }

    @Test func registryKeepsDeclarationOrderAndLooksUpByID() {
        let registry = ToolSidebarPanelRegistry(descriptors: [
            descriptor("files", canOpenAsPane: true),
            descriptor("find", canOpenAsPane: true),
            descriptor("dock"),
        ])

        #expect(registry.descriptors.map(\.id) == ["files", "find", "dock"])
        #expect(registry.descriptor(id: "find")?.defaultTitle == "Find")
        #expect(registry.descriptor(id: "missing") == nil)
        #expect(registry.duplicateIDs.isEmpty)
    }

    @Test func duplicateIdentifiersAreRejectedAndTheFirstOneWins() {
        let first = descriptor("files", canOpenAsPane: true)
        let duplicate = descriptor("files", canOpenAsPane: false, origin: .external)
        let registry = ToolSidebarPanelRegistry(descriptors: [first, duplicate])

        #expect(registry.descriptors == [first])
        #expect(registry.duplicateIDs == ["files"])
    }

    @Test func emptyIdentifiersAreRejected() {
        let registry = ToolSidebarPanelRegistry(descriptors: [
            descriptor(""),
            descriptor("files"),
        ])

        #expect(registry.descriptors.map(\.id) == ["files"])
        #expect(registry.duplicateIDs == [""])
    }

    @Test func registeringAppendsAndRefusesDuplicates() {
        var registry = ToolSidebarPanelRegistry(descriptors: [descriptor("files", canOpenAsPane: true)])

        #expect(registry.register(descriptor("dock", origin: .firstParty)))
        #expect(!registry.register(descriptor("files")))
        #expect(!registry.register(descriptor("")))

        #expect(registry.descriptors.map(\.id) == ["files", "dock"])
        #expect(registry.descriptor(id: "dock")?.origin == .firstParty)
    }

    @Test func unregisteringRemovesThePanelAndAllowsReRegistration() {
        var registry = ToolSidebarPanelRegistry(descriptors: [
            descriptor("files", canOpenAsPane: true),
            descriptor("dock"),
        ])

        #expect(registry.unregister(id: "files"))
        #expect(!registry.unregister(id: "files"))
        #expect(!registry.unregister(id: "missing"))
        #expect(registry.descriptors.map(\.id) == ["dock"])

        #expect(registry.register(descriptor("files", canOpenAsPane: false, origin: .firstParty)))
        #expect(registry.descriptor(id: "files")?.canOpenAsPane == false)
    }

    @Test func paneCapabilityFollowsTheDescriptorAndUnknownIDsAreFalse() {
        let registry = ToolSidebarPanelRegistry(descriptors: [
            descriptor("files", canOpenAsPane: true),
            descriptor("find", canOpenAsPane: true),
            descriptor("sessions", canOpenAsPane: true),
            descriptor("feed"),
            descriptor("dock"),
            descriptor("machines", canOpenAsPane: true),
        ])

        #expect(registry.paneCapableIDs == ["files", "find", "sessions", "machines"])
        #expect(registry.canOpenAsPane(id: "files"))
        #expect(!registry.canOpenAsPane(id: "dock"))
        #expect(!registry.canOpenAsPane(id: "unknown"))
    }
}
