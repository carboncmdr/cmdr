import CmdrSidebarProviderKit
import Foundation

public enum SidebarExamples {
    public static let providers: [any CmdrSidebarProvider] = [
        ProjectWorktreeSidebar(),
        AttentionQueueSidebar(),
        DevServerSidebar(),
        LastPromptSidebar(),
        SuperCompactSidebar(),
        BrowserStackSidebar(onAsyncStateLoaded: {
            BrowserStackSidebar.postStateDidLoadNotification()
        }),
    ]
}

struct ExampleSidebarSection {
    var id: String
    var title: CmdrSidebarProviderLocalizedText
    var systemImageName: String
    var projectRootPath: String?
    var workspaces: [CmdrSidebarProviderWorkspace]

    func render(
        rowTitle: (CmdrSidebarProviderWorkspace) -> String = { $0.title },
        accessory: CmdrSidebarProviderRowAccessory? = .inspector,
        subtitle: (CmdrSidebarProviderWorkspace) -> CmdrSidebarProviderText? = { _ in nil },
        trailingText: (CmdrSidebarProviderWorkspace) -> CmdrSidebarProviderText? = { _ in nil },
        leadingIcon: (CmdrSidebarProviderWorkspace) -> CmdrSidebarProviderIcon? = { _ in nil }
    ) -> CmdrSidebarProviderSection {
        CmdrSidebarProviderSection(
            id: id,
            treeSection: CmdrSidebarProviderTreeSection(
                id: id,
                title: title.defaultValue,
                titleText: title,
                subtitle: nil,
                systemImageName: systemImageName,
                projectRootPath: projectRootPath,
                workspaceIds: workspaces.map(\.id)
            ),
            rows: workspaces.map { workspace in
                CmdrSidebarProviderRow(
                    id: workspace.id,
                    title: rowTitle(workspace),
                    workspaceId: workspace.id,
                    accessory: accessory,
                    subtitle: subtitle(workspace),
                    trailingText: trailingText(workspace),
                    leadingIcon: leadingIcon(workspace)
                )
            }
        )
    }
}

func localized(_ key: String, _ defaultValue: String) -> CmdrSidebarProviderLocalizedText {
    CmdrSidebarProviderLocalizedText(key: key, defaultValue: defaultValue)
}

func renderModel(
    providerId: String,
    snapshot: CmdrSidebarProviderSnapshot,
    sections: [CmdrSidebarProviderSection],
    presentation: CmdrSidebarProviderPresentation = .tree
) -> CmdrSidebarProviderRenderModel {
    CmdrSidebarProviderRenderModel(
        providerId: providerId,
        snapshotSequence: snapshot.sequence,
        sections: presentation == .browserStack ? sections : sections.filter { !$0.rows.isEmpty },
        presentation: presentation
    )
}

func trimmed(_ value: String?) -> String? {
    guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
          !trimmed.isEmpty else {
        return nil
    }
    return trimmed
}

func projectRoot(for workspace: CmdrSidebarProviderWorkspace) -> String? {
    trimmed(workspace.projectRootPath)
}

func displayName(for path: String) -> String {
    let url = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
    let name = url.lastPathComponent
    return name.isEmpty ? path : name
}
