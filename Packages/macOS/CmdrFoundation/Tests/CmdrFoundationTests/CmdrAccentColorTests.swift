import AppKit
import Foundation
import Testing

@testable import CmdrFoundation

@Suite struct CmdrAccentColorTests {
    @Test func cmdrModeUsesTheCmdrBlues() {
        let accent = CmdrAccentColor(mode: .cmdr)
        #expect(rgbBytes(accent.nsColor(isDark: false)) == [0, 136, 255])
        #expect(rgbBytes(accent.nsColor(isDark: true)) == [0, 145, 255])
    }

    @Test func systemModeUsesTheResolvedControlAccent() throws {
        let accent = CmdrAccentColor(mode: .system)
        for isDark in [false, true] {
            let appearance = try #require(NSAppearance(named: isDark ? .darkAqua : .aqua))
            var expected: [Int] = []
            appearance.performAsCurrentDrawingAppearance {
                expected = rgbBytes(NSColor.controlAccentColor)
            }
            #expect(!expected.isEmpty)
            #expect(rgbBytes(accent.nsColor(isDark: isDark)) == expected)
        }
    }

    @Test func storedModeParsesAndFallsBackToCmdr() throws {
        let suite = "CmdrAccentColorTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(CmdrAccentColorMode.stored(in: defaults) == .cmdr)
        for mode in CmdrAccentColorMode.allCases {
            defaults.set(mode.rawValue, forKey: CmdrAccentColorMode.userDefaultsKey)
            #expect(CmdrAccentColorMode.stored(in: defaults) == mode)
        }
        defaults.set("purple", forKey: CmdrAccentColorMode.userDefaultsKey)
        #expect(CmdrAccentColorMode.stored(in: defaults) == .cmdr)
    }

    @Test func customModeDrawsTheStoredColorInBothSchemes() throws {
        let suite = "CmdrAccentColorTests.custom.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        defaults.set(CmdrAccentColorMode.custom.rawValue, forKey: CmdrAccentColorMode.userDefaultsKey)
        defaults.set(" ff6a00 ", forKey: CmdrAccentColorMode.customHexUserDefaultsKey)
        let accent = CmdrAccentColor.stored(in: defaults)
        #expect(accent.mode == .custom)
        #expect(accent.customHex == "#FF6A00")
        #expect(rgbBytes(accent.nsColor(isDark: false)) == [255, 106, 0])
        #expect(rgbBytes(accent.nsColor(isDark: true)) == [255, 106, 0])
    }

    @Test func customModeWithoutAValidColorFallsBackToCmdrBlue() {
        for hex in [nil, "", "not-a-color", "#FF6A00AA"] {
            let accent = CmdrAccentColor(mode: .custom, customHex: hex)
            #expect(accent.customHex == nil)
            #expect(rgbBytes(accent.nsColor(isDark: false)) == [0, 136, 255])
            #expect(rgbBytes(accent.nsColor(isDark: true)) == [0, 145, 255])
        }
    }

    @MainActor
    @Test func observerPostsWhenTheCustomColorChanges() throws {
        let suite = "CmdrAccentColorTests.customObserver.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(CmdrAccentColorMode.custom.rawValue, forKey: CmdrAccentColorMode.userDefaultsKey)
        defaults.set("#FF6A00", forKey: CmdrAccentColorMode.customHexUserDefaultsKey)

        let observer = CmdrAccentColorObserver(defaults: defaults, center: NotificationCenter())
        #expect(observer.current.customHex == "#FF6A00")
        defaults.set("#00FF00", forKey: CmdrAccentColorMode.customHexUserDefaultsKey)
        #expect(observer.refresh() == true)
        #expect(rgbBytes(observer.current.nsColor(isDark: true)) == [0, 255, 0])
        #expect(observer.refresh() == false)
    }

    @Test func settingsFileValueRoundTripsEveryMode() throws {
        #expect(CmdrAccentColorMode.settingsFileValue(mode: .cmdr, customHex: "#FF6A00") == "cmdr")
        #expect(CmdrAccentColorMode.settingsFileValue(mode: .system, customHex: nil) == "system")
        #expect(CmdrAccentColorMode.settingsFileValue(mode: .custom, customHex: "ff6a00") == "#FF6A00")
        #expect(CmdrAccentColorMode.settingsFileValue(mode: .custom, customHex: nil) == nil)

        for (mode, hex) in [(CmdrAccentColorMode.cmdr, nil), (.system, nil), (.custom, "#FF6A00")] as [(CmdrAccentColorMode, String?)] {
            let value = try #require(CmdrAccentColorMode.settingsFileValue(mode: mode, customHex: hex))
            let parsed = try #require(CmdrAccentColorMode.parseSettingsFileValue(value))
            #expect(parsed.mode == mode)
            #expect(parsed.customHex == hex)
        }
        for invalid in ["custom", "purple", "#FF6A", "#FF6A00AA", ""] {
            #expect(CmdrAccentColorMode.parseSettingsFileValue(invalid) == nil)
        }
    }

    @Test func appearanceResolvesToMatchingScheme() throws {
        let dark = try #require(NSAppearance(named: .darkAqua))
        let aqua = try #require(NSAppearance(named: .aqua))
        for accent in CmdrAccentColorMode.allCases.map(CmdrAccentColor.init(mode:)) {
            #expect(rgbBytes(accent.nsColor(for: dark)) == rgbBytes(accent.nsColor(isDark: true)))
            #expect(rgbBytes(accent.nsColor(for: aqua)) == rgbBytes(accent.nsColor(isDark: false)))
            #expect(rgbBytes(accent.nsColor(for: nil)) == rgbBytes(accent.nsColor(isDark: false)))
        }
    }

    @Test func dynamicColorFollowsDrawingAppearance() throws {
        let dark = try #require(NSAppearance(named: .darkAqua))
        let aqua = try #require(NSAppearance(named: .aqua))
        let accent = CmdrAccentColor(mode: .cmdr)
        var darkBytes: [Int] = []
        var lightBytes: [Int] = []
        dark.performAsCurrentDrawingAppearance {
            darkBytes = rgbBytes(accent.dynamicNSColor)
        }
        aqua.performAsCurrentDrawingAppearance {
            lightBytes = rgbBytes(accent.dynamicNSColor)
        }
        #expect(darkBytes == [0, 145, 255])
        #expect(lightBytes == [0, 136, 255])
    }

    @Test func builtInAgentStatusBlueResolvesToTheAccent() {
        for accent in CmdrAccentColorMode.allCases.map(CmdrAccentColor.init(mode:)) {
            for hex in ["#4C8DFF", "#4c8dff", " #4C8DFF "] {
                let color = accent.statusEntryColor(hex: hex, isDark: true)
                #expect(color.map(rgbBytes) == rgbBytes(accent.nsColor(isDark: true)))
            }
        }
    }

    @Test func otherStatusColorsStayAsWritten() {
        let accent = CmdrAccentColor(mode: .system)
        #expect(accent.statusEntryColor(hex: "#00FF00", isDark: false).map(rgbBytes) == [0, 255, 0])
        #expect(accent.statusEntryColor(hex: nil, isDark: false) == nil)
        #expect(accent.statusEntryColor(hex: "not-a-color", isDark: false) == nil)
    }

    @MainActor
    @Test func observerResolvesOnceAndPostsOnlyOnChange() throws {
        let suite = "CmdrAccentColorTests.observer.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let center = NotificationCenter()
        var posts = 0
        let token = center.addObserver(forName: CmdrAccentColor.didChangeNotification, object: nil, queue: nil) { _ in
            posts += 1
        }
        defer { center.removeObserver(token) }

        let observer = CmdrAccentColorObserver(defaults: defaults, center: center)
        #expect(observer.current.mode == .cmdr)
        #expect(observer.refresh() == false)

        defaults.set(CmdrAccentColorMode.system.rawValue, forKey: CmdrAccentColorMode.userDefaultsKey)
        #expect(observer.current.mode == .cmdr)
        #expect(observer.refresh() == true)
        #expect(observer.current.mode == .system)
        #expect(observer.refresh() == false)

        defaults.set(CmdrAccentColorMode.cmdr.rawValue, forKey: CmdrAccentColorMode.userDefaultsKey)
        #expect(observer.refresh() == true)
        #expect(posts == 2)
    }

    private func rgbBytes(_ color: NSColor) -> [Int] {
        guard let srgb = color.usingColorSpace(.sRGB) else { return [] }
        return [srgb.redComponent, srgb.greenComponent, srgb.blueComponent]
            .map { Int(($0 * 255).rounded()) }
    }
}
