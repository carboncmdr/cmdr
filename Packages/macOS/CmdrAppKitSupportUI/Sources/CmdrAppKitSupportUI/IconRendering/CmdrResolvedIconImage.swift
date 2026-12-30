public import SwiftUI

/// SwiftUI bridge for appearance-resolved AppKit icons.
@MainActor
public struct CmdrResolvedIconImage: NSViewRepresentable {
    public let request: CmdrResolvedIconRequest?

    /// Creates a SwiftUI icon backed by ``CmdrResolvedIconImageView``.
    public init(request: CmdrResolvedIconRequest?) {
        self.request = request
    }

    public func makeNSView(context: Context) -> CmdrResolvedIconImageView {
        CmdrResolvedIconImageView(frame: .zero)
    }

    public func updateNSView(_ nsView: CmdrResolvedIconImageView, context: Context) {
        nsView.apply(request)
    }
}
