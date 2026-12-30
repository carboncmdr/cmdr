import Foundation

/// Provider that renders with explicit render context.
public protocol CmdrContextualSidebarProvider: CmdrSidebarProvider {
    /// Builds a render model from a sidebar snapshot and render context.
    func render(snapshot: CmdrSidebarProviderSnapshot, context: CmdrSidebarProviderRenderContext) -> CmdrSidebarProviderRenderModel
}
