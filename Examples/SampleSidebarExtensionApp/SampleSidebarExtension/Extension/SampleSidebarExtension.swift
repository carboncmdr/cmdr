import CmdrExtensionKit
import SwiftUI

@main
final class SampleSidebarExtension: @MainActor CmdrSidebarExtension {
    static let manifest = CmdrExtensionManifest(
        id: "co.manaflow.CMDRExtKitSampleSidebarApp.Extension",
        displayName: String(localized: "sampleSidebar.manifest.displayName", defaultValue: "CMDR Sample Sidebar Extension"),
        readScopes: [
            .workspaceList,
            .workspaceMetadata,
            .surfaceMetadata,
            .notifications,
            .networkPorts,
            .pullRequests,
        ],
        actionScopes: [
            .createSurface,
            .selectWorkspace,
            .selectSurface,
            .navigateWorkspace,
            .navigateSurface,
        ]
    )

    private let model = SidebarConnectionModel()

    required init() {}

    var body: some View {
        SampleSidebarView(model: model)
    }

    func update(context: CmdrSidebarContext) {
        model.update(context: context)
    }

    func connectionStatusDidChange(_ status: CmdrSidebarConnectionStatus) {
        model.connectionStatusDidChange(status)
    }
}
