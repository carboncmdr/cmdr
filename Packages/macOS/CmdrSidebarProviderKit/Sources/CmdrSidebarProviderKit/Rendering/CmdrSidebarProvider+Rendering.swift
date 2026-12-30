import Foundation

public extension CmdrSidebarProvider {
    /// Builds the default empty render model for providers that do not implement rendering.
    func render(snapshot: CmdrSidebarProviderSnapshot) -> CmdrSidebarProviderRenderModel {
        CmdrSidebarProviderRenderModel(
            providerId: descriptor.id,
            snapshotSequence: snapshot.sequence,
            sections: []
        )
    }

    /// Builds a render model using contextual rendering when available.
    func render(
        snapshot: CmdrSidebarProviderSnapshot,
        context: CmdrSidebarProviderRenderContext
    ) -> CmdrSidebarProviderRenderModel {
        render(snapshot: snapshot)
    }
}
