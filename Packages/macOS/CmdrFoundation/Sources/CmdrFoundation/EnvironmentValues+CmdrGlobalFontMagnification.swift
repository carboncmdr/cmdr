public import SwiftUI

/// Adds cmdr font magnification values to SwiftUI environment lookups.
public extension EnvironmentValues {
    /// The current clamped global font magnification percent.
    ///
    /// cmdr scene roots should inject this value with
    /// ``View/cmdrFontMagnificationEnvironment()`` so repeated row labels can
    /// read a pure environment value instead of each subscribing to
    /// `UserDefaults`.
    var cmdrGlobalFontMagnificationPercent: Int {
        get { self[CmdrGlobalFontMagnificationPercentKey.self] }
        set { self[CmdrGlobalFontMagnificationPercentKey.self] = GlobalFontMagnification.clamp(newValue) }
    }
}
