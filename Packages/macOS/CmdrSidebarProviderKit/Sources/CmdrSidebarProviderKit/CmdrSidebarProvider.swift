import Foundation

/// In-process sidebar provider used by CMDR-owned sidebar presentations.
public protocol CmdrSidebarProvider: Sendable {
    /// Stable metadata describing the provider in selection UI.
    var descriptor: CmdrSidebarProviderDescriptor { get }

    /// Builds a render model from the latest sidebar snapshot.
    func render(snapshot: CmdrSidebarProviderSnapshot) -> CmdrSidebarProviderRenderModel
}
