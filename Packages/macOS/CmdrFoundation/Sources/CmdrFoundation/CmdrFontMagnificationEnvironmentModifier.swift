public import SwiftUI

/// Injects the stored cmdr font magnification percent into a SwiftUI subtree.
struct CmdrFontMagnificationEnvironmentModifier: ViewModifier {
    @AppStorage(GlobalFontMagnification.percentKey) private var percent = GlobalFontMagnification.defaultPercent

    func body(content: Content) -> some View {
        content.environment(\.cmdrGlobalFontMagnificationPercent, percent)
    }
}
