import XCTest
import AppKit
import CmdrAppKitSupportUI
import CmdrFoundation
import Carbon.HIToolbox
import Darwin
import PDFKit
import Testing
import SwiftUI
import UniformTypeIdentifiers
import WebKit
import ObjectiveC.runtime
@testable import Bonsplit
import UserNotifications
// Selective imports: the app target also defines AppIconMode/StoredShortcut/etc.,
// so a blanket `import CmdrSettings` here makes those names ambiguous. Import only
// the settings symbols this file needs.
import struct CmdrSettings.AccountCatalogSection
import struct CmdrSettings.AppCatalogSection
import struct CmdrSettings.FileRouteSettingsStore

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

private final class FakeBonsplitTabItemRegionView: NSView, BonsplitTabItemHitRegionProviding {
    nonisolated(unsafe) var tabFrames: [CGRect] = []

    deinit {}

    nonisolated func containsBonsplitTabItemHit(localPoint: NSPoint) -> Bool {
        tabFrames.contains { $0.contains(localPoint) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

private final class FakeBonsplitTabBarRegionView: NSView {
    deinit {
        BonsplitTabBarHitRegionRegistry.unregister(self)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        BonsplitTabBarHitRegionRegistry.unregister(self)
        if window != nil {
            BonsplitTabBarHitRegionRegistry.register(self)
        }
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        if superview == nil {
            BonsplitTabBarHitRegionRegistry.unregister(self)
        } else if window != nil {
            BonsplitTabBarHitRegionRegistry.register(self)
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

@MainActor
final class WindowGlassEffectTests: XCTestCase {
    func testRemoveRestoresOriginalContentHierarchy() {
        _ = NSApplication.shared

        let originalContentView = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 200))
        let window = NSWindow(
            contentRect: originalContentView.bounds,
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentView = originalContentView

        let glassEffect = WindowGlassEffect()
        glassEffect.apply(to: window, tintColor: .systemBlue)

        if glassEffect.isAvailable {
            XCTAssertFalse(window.contentView === originalContentView)
            XCTAssertTrue(glassEffect.originalContentView(for: window) === originalContentView)
            XCTAssertTrue(originalContentView.superview === glassEffect.foregroundContainer(for: window))
            XCTAssertNotNil(glassEffect.portalInstallationTarget(for: window))
        } else {
            XCTAssertTrue(window.contentView === originalContentView)
            XCTAssertNil(glassEffect.originalContentView(for: window))
            XCTAssertNil(glassEffect.foregroundContainer(for: window))
            XCTAssertNil(glassEffect.portalInstallationTarget(for: window))
        }
        XCTAssertTrue(Self.windowContainsGlassBackground(window))

        glassEffect.remove(from: window)

        XCTAssertTrue(window.contentView === originalContentView)
        XCTAssertNil(glassEffect.foregroundContainer(for: window))
        XCTAssertNil(glassEffect.originalContentView(for: window))
        XCTAssertFalse(Self.windowContainsGlassBackground(window))
    }

    func testNativeGlassTintFollowsWindowKeyNotifications() throws {
        let glassEffect = WindowGlassEffect()
        guard glassEffect.isAvailable else {
            throw XCTSkip("NSGlassEffectView is unavailable on this macOS version")
        }
        _ = NSApplication.shared

        let originalContentView = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 200))
        let window = NSWindow(
            contentRect: originalContentView.bounds,
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentView = originalContentView

        glassEffect.apply(to: window, tintColor: .black, style: .clear)

        guard let backgroundView = Self.glassBackgroundView(in: window.contentView),
              let tintOverlay = backgroundView.subviews.last else {
            XCTFail("Expected glass background tint overlay")
            return
        }

        XCTAssertGreaterThan(tintOverlay.alphaValue, 0)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        XCTAssertEqual(tintOverlay.alphaValue, 0, accuracy: 0.001)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        XCTAssertGreaterThan(tintOverlay.alphaValue, 0)
    }

    private static func windowContainsGlassBackground(_ window: NSWindow) -> Bool {
        guard let contentView = window.contentView else { return false }
        let root = contentView.superview ?? contentView
        return glassBackgroundView(in: root) != nil
    }

    private static func glassBackgroundView(in view: NSView?) -> NSView? {
        guard let view else { return nil }
        if view.identifier == WindowGlassEffect().backgroundViewIdentifier {
            return view
        }
        return view.subviews.lazy.compactMap(glassBackgroundView(in:)).first
    }
}

@MainActor
final class WindowAccessorTests: XCTestCase {
    func testSameWindowDedupeAllowsRefreshIDChanges() {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 200),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        let coordinator = WindowAccessor.Coordinator()

        XCTAssertTrue(coordinator.shouldInvoke(window: window, dedupeByWindow: true, refreshID: "glass-off"))
        XCTAssertFalse(coordinator.shouldInvoke(window: window, dedupeByWindow: true, refreshID: "glass-off"))
        XCTAssertTrue(coordinator.shouldInvoke(window: window, dedupeByWindow: true, refreshID: "glass-clear"))
        XCTAssertFalse(coordinator.shouldInvoke(window: window, dedupeByWindow: true, refreshID: "glass-clear"))
    }

    func testDedupeDisabledAlwaysInvokesForSameWindow() {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 200),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        let coordinator = WindowAccessor.Coordinator()

        XCTAssertTrue(coordinator.shouldInvoke(window: window, dedupeByWindow: false, refreshID: "same"))
        XCTAssertTrue(coordinator.shouldInvoke(window: window, dedupeByWindow: false, refreshID: "same"))
    }

}

@MainActor
@Suite("Window accessor")
struct WindowAccessorSwiftTestingTests {
    @Test func resetAllowsSameWindowAfterDetach() {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 200),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        let coordinator = WindowAccessor.Coordinator()

        #expect(coordinator.shouldInvoke(window: window, dedupeByWindow: true, refreshID: "same"))
        coordinator.reset()
        #expect(coordinator.shouldInvoke(window: window, dedupeByWindow: true, refreshID: "same"))
    }
}

@MainActor
final class MainWindowFocusRedrawTests: XCTestCase {
    func testKeyRegainInvalidatesRootContentView() {
        _ = NSApplication.shared

        let appDelegate = AppDelegate()
        let tabManager = TabManager(autoWelcomeIfNeeded: false)
        let windowId = appDelegate.registerMainWindowContextForTesting(tabManager: tabManager)
        defer {
            appDelegate.unregisterMainWindowContextForTesting(windowId: windowId)
        }

        let contentView = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 420))
        let splitView = NSSplitView(frame: contentView.bounds)
        splitView.isVertical = true
        splitView.autoresizingMask = [.width, .height]
        splitView.dividerStyle = .thin

        let sidebar = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 420))
        let main = NSView(frame: NSRect(x: 221, y: 0, width: 419, height: 420))
        splitView.addArrangedSubview(sidebar)
        splitView.addArrangedSubview(main)
        contentView.addSubview(splitView)
        splitView.setPosition(220, ofDividerAt: 0)

        let window = CmdrMainWindow(
            contentRect: contentView.bounds,
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.identifier = NSUserInterfaceItemIdentifier("cmdr.main.\(windowId.uuidString)")
        window.contentView = contentView
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }

        contentView.layoutSubtreeIfNeeded()
        splitView.adjustSubviews()

        contentView.needsDisplay = false

        appDelegate.handleCmdrWindowResignedKey(
            Notification(name: NSWindow.didResignKeyNotification, object: window)
        )
        appDelegate.handleCmdrWindowBecameKey(
            Notification(name: NSWindow.didBecomeKeyNotification, object: window)
        )

        XCTAssertTrue(
            contentView.needsDisplay,
            "Regaining key focus must invalidate the root content view."
        )
    }
}

@MainActor
final class AppDelegateWindowContextRoutingTests: XCTestCase {
    private func makeMainWindow(id: UUID) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 320),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.identifier = NSUserInterfaceItemIdentifier("cmdr.main.\(id.uuidString)")
        return window
    }








}


/// `AppDelegate.init` installs the new delegate as `AppDelegate.shared`, and
/// many tests build a throwaway one without putting the host's back. The next
/// test in the same host then ran against the leftover: detached-inspector
/// Cmd-W tests failed on main whenever the shard layout placed them after
/// AppDelegateWindowContextRoutingTests. XCTest runs these two in name order.
@MainActor
final class AppDelegateSharedIsolationTests: XCTestCase {
    private static var sharedBeforeLeak: AppDelegate??

    func test1ConstructingAnAppDelegateReplacesShared() {
        Self.sharedBeforeLeak = .some(AppDelegate.shared)
        let leaked = AppDelegate()
        XCTAssertTrue(AppDelegate.shared === leaked)
    }

    func test2NextTestStartsWithTheHostSharedDelegate() throws {
        guard let expected = Self.sharedBeforeLeak else {
            throw XCTSkip("Runs after test1ConstructingAnAppDelegateReplacesShared in the same host")
        }
        XCTAssertTrue(
            AppDelegate.shared === expected,
            "A delegate a previous test constructed must not stay installed as AppDelegate.shared"
        )
    }
}

@MainActor
final class AppDelegateLaunchServicesRegistrationTests: XCTestCase {

    func testScheduleLaunchServicesRegistrationDefersRegisterWork() {
        _ = NSApplication.shared
        let previousAppDelegate = AppDelegate.shared
        let app = AppDelegate()
        defer {
            // The temporary delegate must not replace the running test host's
            // delegate while its installed shortcut monitor still owns events.
            AppDelegate.shared = previousAppDelegate
            if let previousAppDelegate {
                GhosttyApp.terminalSurfaceRegistry.attachRouteRetirer(previousAppDelegate)
            }
        }

        var scheduledWork: (@Sendable () -> Void)?
        var registerCallCount = 0

        app.scheduleLaunchServicesBundleRegistrationForTesting(
            bundleURL: URL(fileURLWithPath: "/tmp/../tmp/cmdr-launch-services-test.app"),
            scheduler: { work in
                scheduledWork = work
            },
            register: { _ in
                registerCallCount += 1
                return noErr
            }
        )

        XCTAssertEqual(registerCallCount, 0, "Registration should not run inline on the startup call path")
        XCTAssertNotNil(scheduledWork, "Registration work should be handed to the scheduler")

        scheduledWork?()

        XCTAssertEqual(registerCallCount, 1)
    }
}

final class TerminalDefaultFileOpenRequestTests: XCTestCase {







}


final class FocusFlashPatternTests: XCTestCase {


    func testPulseSegmentsCoverThePulse() {
        let pulse = FocusFlashPattern.pulse
        let segments = pulse.segments
        XCTAssertEqual(segments.count, 2)

        XCTAssertEqual(segments[0].delay, 0.0, accuracy: 0.0001)
        XCTAssertEqual(segments[0].duration, 0.18, accuracy: 0.0001)
        XCTAssertEqual(segments[0].targetOpacity, 1, accuracy: 0.0001)
        XCTAssertEqual(segments[0].curve, .easeOut)

        XCTAssertEqual(segments[1].delay, 0.18, accuracy: 0.0001)
        XCTAssertEqual(segments[1].duration, 0.42, accuracy: 0.0001)
        XCTAssertEqual(segments[1].targetOpacity, 0, accuracy: 0.0001)
        XCTAssertEqual(segments[1].curve, .easeIn)
        XCTAssertEqual(pulse.opacity(at: 0.18), 1, accuracy: 0.0001)
        XCTAssertEqual(pulse.opacity(at: 0.6), 0, accuracy: 0.0001)
    }
}


@available(macOS 26.0, *)
private struct DragConfigurationOperationsSnapshot: Equatable {
    let allowCopy: Bool
    let allowMove: Bool
    let allowDelete: Bool
    let allowAlias: Bool
}

@available(macOS 26.0, *)
private enum DragConfigurationSnapshotError: Error {
    case missingBoolField(primary: String, fallback: String?)
}

@available(macOS 26.0, *)
private func dragConfigurationOperationsSnapshot<T>(from operations: T) throws -> DragConfigurationOperationsSnapshot {
    let mirror = Mirror(reflecting: operations)

    func readBool(_ primary: String, fallback: String? = nil) throws -> Bool {
        if let value = mirror.descendant(primary) as? Bool {
            return value
        }
        if let fallback, let value = mirror.descendant(fallback) as? Bool {
            return value
        }
        throw DragConfigurationSnapshotError.missingBoolField(primary: primary, fallback: fallback)
    }

    return try DragConfigurationOperationsSnapshot(
        allowCopy: readBool("allowCopy", fallback: "_allowCopy"),
        allowMove: readBool("allowMove", fallback: "_allowMove"),
        allowDelete: readBool("allowDelete", fallback: "_allowDelete"),
        allowAlias: readBool("allowAlias", fallback: "_allowAlias")
    )
}

#if compiler(>=6.2)
@MainActor
final class InternalTabDragConfigurationTests: XCTestCase {
    func testDisablesExternalOperationsForInternalTabDrags() throws {
        guard #available(macOS 26.0, *) else {
            throw XCTSkip("Requires macOS 26 drag configuration APIs")
        }

        let configuration = InternalTabDragConfigurationProvider.value
        let withinApp = try dragConfigurationOperationsSnapshot(from: configuration.operationsWithinApp)
        let outsideApp = try dragConfigurationOperationsSnapshot(from: configuration.operationsOutsideApp)

        XCTAssertEqual(
            withinApp,
            DragConfigurationOperationsSnapshot(
                allowCopy: false,
                allowMove: true,
                allowDelete: false,
                allowAlias: false
            )
        )

        XCTAssertEqual(
            outsideApp,
            DragConfigurationOperationsSnapshot(
                allowCopy: false,
                allowMove: false,
                allowDelete: false,
                allowAlias: false
            )
        )
    }
}


@MainActor
final class InternalTabDragBundleDeclarationTests: XCTestCase {
    private func exportedTypeIdentifiers(bundle: Bundle) -> Set<String> {
        let declarations = (bundle.object(forInfoDictionaryKey: "UTExportedTypeDeclarations") as? [[String: Any]]) ?? []
        return Set(declarations.compactMap { $0["UTTypeIdentifier"] as? String })
    }

    func testAppBundleExportsInternalDragTypes() {
        let exported = exportedTypeIdentifiers(bundle: Bundle(for: AppDelegate.self))

        XCTAssertTrue(
            exported.contains("com.splittabbar.tabtransfer"),
            "Expected app bundle to export bonsplit tab-transfer type, got \(exported)"
        )
        XCTAssertTrue(
            exported.contains("com.cmdr.sidebar-tab-reorder"),
            "Expected app bundle to export sidebar tab-reorder type, got \(exported)"
        )
    }
}
#endif


@MainActor
final class WindowDragHandleHitTests: XCTestCase {
    private final class CapturingView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? {
            bounds.contains(point) ? self : nil
        }
    }

    private final class HostContainerView: NSView {}
    private final class BlockingTopHitContainerView: NSView {
        var hitCount = 0

        override func hitTest(_ point: NSPoint) -> NSView? {
            hitCount += 1
            return bounds.contains(point) ? self : nil
        }
    }
    private final class PassThroughProbeView: NSView {
        var onHitTest: (() -> Void)?

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard bounds.contains(point) else { return nil }
            onHitTest?()
            return nil
        }
    }
    private final class PassiveHostContainerView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard bounds.contains(point) else { return nil }
            return super.hitTest(point) ?? self
        }
    }


    private final class MutatingSiblingView: NSView {
        weak var container: NSView?
        private var didMutate = false

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard bounds.contains(point) else { return nil }
            guard !didMutate, let container else { return nil }
            didMutate = true
            let transient = NSView(frame: .zero)
            container.addSubview(transient)
            transient.removeFromSuperview()
            return nil
        }
    }

    private final class ReentrantDragHandleView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? {
            let shouldCapture = windowDragHandleShouldCaptureHit(point, in: self, eventType: .leftMouseDown, eventWindow: self.window)
            return shouldCapture ? self : nil
        }
    }

    private final class RecordingTitlebarActionWindow: NSWindow {
        var zoomCallCount = 0
        var miniaturizeCallCount = 0

        override func zoom(_ sender: Any?) {
            zoomCallCount += 1
        }

        override func miniaturize(_ sender: Any?) {
            miniaturizeCallCount += 1
        }
    }

    /// A sibling view whose hitTest re-enters windowDragHandleShouldCaptureHit,
    /// simulating the crash path where sibling.hitTest triggers a SwiftUI layout
    /// pass that calls back into the drag handle's hit resolution.
    private final class ReentrantSiblingView: NSView {
        weak var dragHandle: NSView?
        var reenteredResult: Bool?

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard bounds.contains(point), let dragHandle else { return nil }
            // Simulate the re-entry: during sibling hit test, SwiftUI layout
            // calls windowDragHandleShouldCaptureHit on the drag handle again.
            reenteredResult = windowDragHandleShouldCaptureHit(
                point, in: dragHandle, eventType: .leftMouseDown, eventWindow: dragHandle.window
            )
            return nil
        }
    }

    private static func firstSubview(
        in view: NSView,
        matching predicate: (NSView) -> Bool
    ) -> NSView? {
        if predicate(view) {
            return view
        }

        for subview in view.subviews {
            if let match = firstSubview(in: subview, matching: predicate) {
                return match
            }
        }

        return nil
    }

    private static func firstCapturableTitlebarPoint(
        in dragHandle: NSView,
        window: NSWindow
    ) -> NSPoint? {
        let bounds = dragHandle.bounds.insetBy(dx: 4, dy: 4)
        guard bounds.width > 0, bounds.height > 0 else { return nil }

        let yCandidates = [
            bounds.midY,
            bounds.minY + bounds.height * 0.25,
            bounds.minY + bounds.height * 0.75
        ]

        for y in yCandidates {
            var x = bounds.maxX
            while x >= bounds.minX {
                let point = NSPoint(x: x, y: y)
                if windowDragHandleShouldCaptureHit(
                    point,
                    in: dragHandle,
                    eventType: .leftMouseDown,
                    eventWindow: window
                ) {
                    return point
                }
                x -= 4
            }
        }

        return nil
    }

    func testDragHandleCapturesHitWhenNoSiblingClaimsPoint() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 36))
        let dragHandle = NSView(frame: container.bounds)
        container.addSubview(dragHandle)

        XCTAssertTrue(
            windowDragHandleShouldCaptureHit(NSPoint(x: 180, y: 18), in: dragHandle, eventType: .leftMouseDown),
            "Empty titlebar space should drag the window"
        )
    }

    func testDragHandleYieldsWhenSiblingClaimsPoint() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 36))
        let dragHandle = NSView(frame: container.bounds)
        container.addSubview(dragHandle)

        let folderIconHost = CapturingView(frame: NSRect(x: 10, y: 10, width: 16, height: 16))
        container.addSubview(folderIconHost)

        XCTAssertFalse(
            windowDragHandleShouldCaptureHit(NSPoint(x: 14, y: 14), in: dragHandle, eventType: .leftMouseDown),
            "Interactive titlebar controls should receive the mouse event"
        )
        XCTAssertTrue(windowDragHandleShouldCaptureHit(NSPoint(x: 180, y: 18), in: dragHandle, eventType: .leftMouseDown))
    }





    func testTitlebarChromeSettingsUseDefaultsAndStoredOverrides() {
        let suiteName = "WindowDragHandleHitTests.titlebarChromeSettings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let snapshot = MinimalModeTitlebarDebugSettings.snapshot(defaults: defaults)
        XCTAssertEqual(
            snapshot.leftControlsLeadingInset,
            MinimalModeTitlebarDebugSettings.defaultLeftControlsLeadingInset,
            accuracy: 0.001
        )
        XCTAssertEqual(
            snapshot.leftControlsTopInset,
            MinimalModeTitlebarDebugSettings.defaultLeftControlsTopInset,
            accuracy: 0.001
        )
        XCTAssertEqual(
            MinimalModeTitlebarDebugSettings.leftControlsLeadingInset(defaults: defaults),
            CGFloat(MinimalModeTitlebarDebugSettings.defaultLeftControlsLeadingInset),
            accuracy: 0.001
        )
        XCTAssertEqual(
            MinimalModeSidebarTitlebarControlsMetrics.topInset(defaults: defaults),
            CGFloat(MinimalModeTitlebarDebugSettings.defaultLeftControlsTopInset),
            accuracy: 0.001
        )

        defaults.set(44.5, forKey: MinimalModeTitlebarDebugSettings.leftControlsLeadingInsetKey)
        defaults.set(6.5, forKey: MinimalModeTitlebarDebugSettings.leftControlsTopInsetKey)
        defaults.set(12.0, forKey: "titlebarDebug.trafficLightsXOffset")
        defaults.set(-3.0, forKey: "titlebarDebug.trafficLightsYOffset")
        defaults.set(88.0, forKey: MinimalModeTitlebarDebugSettings.trafficLightTabBarInsetKey)
        defaults.set(92.0, forKey: MinimalModeTitlebarDebugSettings.trafficLightTitlebarLeadingInsetKey)

        let storedSnapshot = MinimalModeTitlebarDebugSettings.snapshot(defaults: defaults)
        XCTAssertEqual(storedSnapshot.leftControlsLeadingInset, 44.5, accuracy: 0.001)
        XCTAssertEqual(storedSnapshot.leftControlsTopInset, 6.5, accuracy: 0.001)
        XCTAssertEqual(storedSnapshot.trafficLightTabBarLeadingInset, 88.0, accuracy: 0.001)
        XCTAssertEqual(storedSnapshot.trafficLightTitlebarLeadingInset, 92.0, accuracy: 0.001)

        defaults.set(999.0, forKey: MinimalModeTitlebarDebugSettings.leftControlsLeadingInsetKey)
        XCTAssertEqual(
            MinimalModeTitlebarDebugSettings.leftControlsLeadingInset(defaults: defaults),
            CGFloat(MinimalModeTitlebarDebugSettings.horizontalInsetRange.upperBound),
            accuracy: 0.001
        )
    }

    func testTitlebarChromeSettingsIgnoreLegacyNativeTrafficLightOffsets() {
        let suiteName = "WindowDragHandleHitTests.titlebarChromeLegacyTrafficLights.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(44.0, forKey: "titlebarDebug.trafficLightsXOffset")
        defaults.set(-12.0, forKey: "titlebarDebug.trafficLightsYOffset")

        let snapshot = MinimalModeTitlebarDebugSettings.snapshot(defaults: defaults)
        XCTAssertEqual(
            snapshot,
            MinimalModeTitlebarDebugSnapshot(
                leftControlsLeadingInset: MinimalModeTitlebarDebugSettings.defaultLeftControlsLeadingInset,
                leftControlsTopInset: MinimalModeTitlebarDebugSettings.defaultLeftControlsTopInset,
                trafficLightTabBarLeadingInset: MinimalModeTitlebarDebugSettings.defaultTrafficLightTabBarInset,
                trafficLightTitlebarLeadingInset: MinimalModeTitlebarDebugSettings.defaultTrafficLightTitlebarLeadingInset
            )
        )
    }

    func testTitlebarChromeSettingsMigrateDottedKeysFromBeforeIssue13930() {
        let suiteName = "WindowDragHandleHitTests.titlebarChromeDottedKeys.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // The on-disk keys builds before #13930 wrote.
        let legacyKeys = [
            "titlebarDebug.leftControlsLeadingInset",
            "titlebarDebug.leftControlsTopInset",
            "titlebarDebug.trafficLightTabBarInset",
            "titlebarDebug.trafficLightTitlebarLeadingInset",
        ]
        defaults.set(44.5, forKey: legacyKeys[0])
        defaults.set(6.5, forKey: legacyKeys[1])
        defaults.set(88.0, forKey: legacyKeys[2])
        defaults.set(92.0, forKey: legacyKeys[3])
        // A value already stored under the flat key wins over the legacy one.
        defaults.set(10.0, forKey: MinimalModeTitlebarDebugSettings.leftControlsTopInsetKey)

        MinimalModeTitlebarDebugSettings.migrateLegacyKeysIfNeeded(defaults: defaults)

        XCTAssertEqual(
            MinimalModeTitlebarDebugSettings.snapshot(defaults: defaults),
            MinimalModeTitlebarDebugSnapshot(
                leftControlsLeadingInset: 44.5,
                leftControlsTopInset: 10.0,
                trafficLightTabBarLeadingInset: 88.0,
                trafficLightTitlebarLeadingInset: 92.0
            )
        )
        for legacyKey in legacyKeys {
            XCTAssertNil(defaults.object(forKey: legacyKey), legacyKey)
        }
    }

    func testDragHandleIgnoresHiddenSiblingWhenResolvingHit() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 36))
        let dragHandle = NSView(frame: container.bounds)
        container.addSubview(dragHandle)

        let hidden = CapturingView(frame: NSRect(x: 10, y: 10, width: 16, height: 16))
        hidden.isHidden = true
        container.addSubview(hidden)

        XCTAssertTrue(windowDragHandleShouldCaptureHit(NSPoint(x: 14, y: 14), in: dragHandle, eventType: .leftMouseDown))
    }

    func testDragHandleDoesNotCaptureOutsideBounds() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 36))
        let dragHandle = NSView(frame: container.bounds)
        container.addSubview(dragHandle)

        XCTAssertFalse(windowDragHandleShouldCaptureHit(NSPoint(x: 240, y: 18), in: dragHandle, eventType: .leftMouseDown))
    }

    func testDragHandleSkipsCaptureForPassivePointerEvents() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 36))
        let dragHandle = NSView(frame: container.bounds)
        container.addSubview(dragHandle)

        let point = NSPoint(x: 180, y: 18)
        XCTAssertFalse(windowDragHandleShouldCaptureHit(point, in: dragHandle, eventType: .mouseMoved))
        XCTAssertFalse(windowDragHandleShouldCaptureHit(point, in: dragHandle, eventType: .cursorUpdate))
        XCTAssertFalse(windowDragHandleShouldCaptureHit(point, in: dragHandle, eventType: nil))
        XCTAssertTrue(windowDragHandleShouldCaptureHit(point, in: dragHandle, eventType: .leftMouseDown))
    }

    func testDragHandleNeverCapturesRegisteredBonsplitPaneTab() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 120),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        defer { window.orderOut(nil) }
        guard let contentView = window.contentView else {
            XCTFail("Expected content view")
            return
        }

        let container = NSView(frame: contentView.bounds)
        contentView.addSubview(container)

        let dragHandle = NSView(frame: container.bounds)
        container.addSubview(dragHandle)

        let tabRegion = FakeBonsplitTabItemRegionView(frame: NSRect(x: 20, y: 82, width: 220, height: 30))
        tabRegion.tabFrames = [CGRect(x: 8, y: 0, width: 96, height: 30)]
        container.addSubview(tabRegion)
        BonsplitTabItemHitRegionRegistry.register(tabRegion)
        defer { BonsplitTabItemHitRegionRegistry.unregister(tabRegion) }

        let tabWindowPoint = tabRegion.convert(NSPoint(x: 48, y: 15), to: nil)
        let tabDragHandlePoint = dragHandle.convert(tabWindowPoint, from: nil)
        XCTAssertFalse(
            windowDragHandleShouldCaptureHit(
                tabDragHandlePoint,
                in: dragHandle,
                eventType: .leftMouseDown,
                eventWindow: window
            ),
            "A visible pane tab must own its mouse-down; the titlebar drag handle must not turn it into a window drag"
        )

        let emptyWindowPoint = tabRegion.convert(NSPoint(x: 180, y: 15), to: nil)
        let emptyDragHandlePoint = dragHandle.convert(emptyWindowPoint, from: nil)
        XCTAssertTrue(
            windowDragHandleShouldCaptureHit(
                emptyDragHandlePoint,
                in: dragHandle,
                eventType: .leftMouseDown,
                eventWindow: window
            ),
            "Empty tab-strip chrome should remain available for app-window dragging"
        )
    }

    func testMinimalModeDragHandleYieldsToReparentedPaneTabBarWithoutItemRegion() {
        let savedMode = UserDefaults.standard.object(forKey: WorkspacePresentationModeSettings.modeKey)
        UserDefaults.standard.set(
            WorkspacePresentationModeSettings.Mode.minimal.rawValue,
            forKey: WorkspacePresentationModeSettings.modeKey
        )
        defer {
            if let savedMode {
                UserDefaults.standard.set(savedMode, forKey: WorkspacePresentationModeSettings.modeKey)
            } else {
                UserDefaults.standard.removeObject(forKey: WorkspacePresentationModeSettings.modeKey)
            }
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 120),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        defer { window.orderOut(nil) }
        guard let contentView = window.contentView else {
            XCTFail("Expected content view")
            return
        }

        let firstContainer = NSView(frame: contentView.bounds)
        let tabBar = FakeBonsplitTabBarRegionView(
            frame: NSRect(x: 20, y: 82, width: 220, height: 30)
        )
        let dragHandle = NSView(frame: contentView.bounds)

        contentView.addSubview(firstContainer)
        firstContainer.addSubview(tabBar)
        contentView.addSubview(tabBar)
        contentView.addSubview(dragHandle)
        window.makeKeyAndOrderFront(nil)

        let tabWindowPoint = tabBar.convert(NSPoint(x: 80, y: 15), to: nil)
        let dragHandlePoint = dragHandle.convert(tabWindowPoint, from: nil)
        BonsplitTabBarHitRegionRegistry.unregister(tabBar)
        tabBar.viewDidMoveToSuperview()
        #expect(
            BonsplitTabBarHitRegionRegistry.containsWindowPoint(tabWindowPoint, in: window),
            "The tab-bar region must be restored after a same-window reparent"
        )
        BonsplitTabItemHitRegionRegistry.unregister(tabBar)
        defer { BonsplitTabBarHitRegionRegistry.unregister(tabBar) }

        XCTAssertFalse(
            windowDragHandleShouldCaptureHit(
                dragHandlePoint,
                in: dragHandle,
                eventType: .leftMouseDown,
                eventWindow: window
            ),
            "Minimal-mode pane chrome must own the press while its tab-item registry is between lifecycle updates"
        )
    }

    func testTabBarEmptyChromeOverlayNeverCapturesRegisteredBonsplitPaneTabWhenFrameCacheIsEmpty() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 120),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        defer { window.orderOut(nil) }
        guard let contentView = window.contentView else {
            XCTFail("Expected content view")
            return
        }

        let dragZone = TabBarDragZoneView.DragNSView(frame: NSRect(x: 0, y: 72, width: 320, height: 30))
        dragZone.hitRegion = .trailingEmptyChrome(tabFrames: [], reservedTrailingWidth: 48)
        dragZone.hitTestEventTypeOverride = .leftMouseDown
        contentView.addSubview(dragZone)

        let tabRegion = FakeBonsplitTabItemRegionView(frame: NSRect(x: 10, y: 72, width: 90, height: 30))
        tabRegion.tabFrames = [tabRegion.bounds]
        contentView.addSubview(tabRegion)
        BonsplitTabItemHitRegionRegistry.register(tabRegion)
        defer { BonsplitTabItemHitRegionRegistry.unregister(tabRegion) }

        XCTAssertNil(
            dragZone.hitTest(NSPoint(x: 40, y: 15)),
            "The empty-chrome overlay must not turn a pane-tab mouse-down into an app-window drag while tab frames are still populating"
        )
        XCTAssertIdentical(
            dragZone.hitTest(NSPoint(x: 140, y: 15)),
            dragZone,
            "Empty tab-strip chrome after the registered tab should still be available for app-window dragging"
        )
    }

    func testDragHandleSkipsForeignLeftMouseDownDuringLaunch() {
        let point = NSPoint(x: 180, y: 18)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 36),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        defer { window.orderOut(nil) }
        guard let contentView = window.contentView else {
            XCTFail("Expected content view")
            return
        }

        let container = NSView(frame: contentView.bounds)
        container.autoresizingMask = [.width, .height]
        contentView.addSubview(container)

        let dragHandle = NSView(frame: container.bounds)
        dragHandle.autoresizingMask = [.width, .height]
        container.addSubview(dragHandle)

        let foreignWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 36),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        defer { foreignWindow.orderOut(nil) }

        XCTAssertFalse(
            windowDragHandleShouldCaptureHit(
                point,
                in: dragHandle,
                eventType: .leftMouseDown,
                eventWindow: nil
            ),
            "Launch activation events without a matching window should not trigger drag-handle hierarchy walk"
        )

        XCTAssertFalse(
            windowDragHandleShouldCaptureHit(
                point,
                in: dragHandle,
                eventType: .leftMouseDown,
                eventWindow: foreignWindow
            ),
            "Left mouse-down events for a different window should be treated as passive"
        )

        XCTAssertTrue(
            windowDragHandleShouldCaptureHit(
                point,
                in: dragHandle,
                eventType: .leftMouseDown,
                eventWindow: window
            ),
            "Left mouse-down events for this window should still capture empty titlebar space"
        )
    }

    func testPassiveHostingTopHitClassification() {
        XCTAssertTrue(windowDragHandleShouldTreatTopHitAsPassiveHost(HostContainerView(frame: .zero)))
        XCTAssertFalse(windowDragHandleShouldTreatTopHitAsPassiveHost(NSButton(frame: .zero)))
    }

    func testMinimalModeTitlebarControlRegionRegistryMatchesVisibleRegisteredView() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 240, height: 120),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        defer { window.orderOut(nil) }
        guard let contentView = window.contentView else {
            XCTFail("Expected content view")
            return
        }

        let controlRegion = NSView(frame: NSRect(x: 72, y: 88, width: 124, height: 28))
        contentView.addSubview(controlRegion)
        MinimalModeTitlebarControlHitRegionRegistry.register(controlRegion)
        defer { MinimalModeTitlebarControlHitRegionRegistry.unregister(controlRegion) }

        XCTAssertTrue(isMinimalModeTitlebarControlHit(window: window, locationInWindow: NSPoint(x: 100, y: 100)))
        XCTAssertFalse(isMinimalModeTitlebarControlHit(window: window, locationInWindow: NSPoint(x: 20, y: 100)))

        controlRegion.isHidden = true
        XCTAssertFalse(isMinimalModeTitlebarControlHit(window: window, locationInWindow: NSPoint(x: 100, y: 100)))
    }

    func testMinimalModeTitlebarControlRegionCanLimitHitsInsideRegisteredView() {
        final class ButtonOnlyRegion: NSView, MinimalModeTitlebarControlHitRegionProviding {
            nonisolated func containsMinimalModeTitlebarControlHit(localPoint: NSPoint) -> Bool {
                localPoint.x >= 24 && localPoint.x <= 48
            }
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 240, height: 120),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        defer { window.orderOut(nil) }
        guard let contentView = window.contentView else {
            XCTFail("Expected content view")
            return
        }

        let controlRegion = ButtonOnlyRegion(frame: NSRect(x: 72, y: 88, width: 124, height: 28))
        contentView.addSubview(controlRegion)
        MinimalModeTitlebarControlHitRegionRegistry.register(controlRegion)
        defer { MinimalModeTitlebarControlHitRegionRegistry.unregister(controlRegion) }

        XCTAssertTrue(
            isMinimalModeTitlebarControlHit(window: window, locationInWindow: NSPoint(x: 100, y: 100)),
            "Expected points inside the provider's button range to suppress titlebar double-click handling."
        )
        XCTAssertFalse(
            isMinimalModeTitlebarControlHit(window: window, locationInWindow: NSPoint(x: 136, y: 100)),
            "Expected gaps inside the registered view to keep behaving like titlebar chrome."
        )
    }



    func testSuppressedTitlebarDoubleClickConsumesWithoutWindowAction() {
        XCTAssertEqual(
            handleTitlebarDoubleClick(window: nil, behavior: .suppress),
            .suppressed
        )
        XCTAssertEqual(
            handleTitlebarDoubleClick(window: nil, behavior: .standardAction),
            .ignored
        )
        XCTAssertTrue(TitlebarDoubleClickHandlingResult.suppressed.consumesEvent)
        XCTAssertFalse(TitlebarDoubleClickHandlingResult.ignored.consumesEvent)
    }

    func testMinimalModeDoubleClickHandlerOnlyHandlesTopStripDoubleClicks() {
        let bounds = NSRect(x: 0, y: 0, width: 400, height: 300)

        XCTAssertTrue(
            shouldHandleMinimalModeTitlebarDoubleClick(
                isEnabled: true,
                clickCount: 2,
                point: NSPoint(x: 200, y: 292),
                bounds: bounds,
                topStripHeight: 30
            )
        )
        XCTAssertFalse(
            shouldHandleMinimalModeTitlebarDoubleClick(
                isEnabled: true,
                clickCount: 2,
                point: NSPoint(x: 200, y: 240),
                bounds: bounds,
                topStripHeight: 30
            )
        )
        XCTAssertFalse(
            shouldHandleMinimalModeTitlebarDoubleClick(
                isEnabled: false,
                clickCount: 2,
                point: NSPoint(x: 200, y: 292),
                bounds: bounds,
                topStripHeight: 30
            )
        )
        XCTAssertFalse(
            shouldHandleMinimalModeTitlebarDoubleClick(
                isEnabled: true,
                clickCount: 1,
                point: NSPoint(x: 200, y: 292),
                bounds: bounds,
                topStripHeight: 30
            )
        )
    }

    func testMinimalModeWindowDoubleClickRequiresMainTopStrip() {
        let bounds = NSRect(x: 0, y: 0, width: 400, height: 300)

        XCTAssertTrue(
            shouldHandleMinimalModeWindowTitlebarDoubleClick(
                isMinimalMode: true,
                isFullScreen: false,
                isMainWindow: true,
                clickCount: 2,
                locationInWindow: NSPoint(x: 200, y: 292),
                contentBounds: bounds,
                titlebarBandHeight: 30
            )
        )
        XCTAssertFalse(
            shouldHandleMinimalModeWindowTitlebarDoubleClick(
                isMinimalMode: false,
                isFullScreen: false,
                isMainWindow: true,
                clickCount: 2,
                locationInWindow: NSPoint(x: 200, y: 292),
                contentBounds: bounds,
                titlebarBandHeight: 30
            )
        )
        XCTAssertFalse(
            shouldHandleMinimalModeWindowTitlebarDoubleClick(
                isMinimalMode: true,
                isFullScreen: true,
                isMainWindow: true,
                clickCount: 2,
                locationInWindow: NSPoint(x: 200, y: 292),
                contentBounds: bounds,
                titlebarBandHeight: 30
            )
        )
        XCTAssertFalse(
            shouldHandleMinimalModeWindowTitlebarDoubleClick(
                isMinimalMode: true,
                isFullScreen: false,
                isMainWindow: false,
                clickCount: 2,
                locationInWindow: NSPoint(x: 200, y: 292),
                contentBounds: bounds,
                titlebarBandHeight: 30
            )
        )
        XCTAssertFalse(
            shouldHandleMinimalModeWindowTitlebarDoubleClick(
                isMinimalMode: true,
                isFullScreen: false,
                isMainWindow: true,
                clickCount: 2,
                locationInWindow: NSPoint(x: 200, y: 240),
                contentBounds: bounds,
                titlebarBandHeight: 30
            )
        )
    }

    func testMinimalModeTitlebarConsecutiveClicksCanFormDoubleClick() {
        let previous = MinimalModeTitlebarClickRecord(
            windowNumber: 42,
            timestamp: 10,
            locationInWindow: NSPoint(x: 200, y: 292)
        )

        XCTAssertTrue(
            minimalModeTitlebarClickFormsDoubleClick(
                clickCount: 1,
                timestamp: 10.2,
                locationInWindow: NSPoint(x: 201, y: 291),
                windowNumber: 42,
                previous: previous,
                doubleClickInterval: 0.5
            )
        )
        XCTAssertFalse(
            minimalModeTitlebarClickFormsDoubleClick(
                clickCount: 1,
                timestamp: 10.65,
                locationInWindow: NSPoint(x: 201, y: 291),
                windowNumber: 42,
                previous: previous,
                doubleClickInterval: 0.5
            )
        )
        XCTAssertTrue(
            minimalModeTitlebarClickFormsDoubleClick(
                clickCount: 1,
                timestamp: 10.62,
                locationInWindow: NSPoint(x: 201, y: 291),
                windowNumber: 42,
                previous: previous,
                doubleClickInterval: 0.5,
                doubleClickIntervalTolerance: 0.15
            )
        )
        XCTAssertTrue(
            minimalModeTitlebarClickFormsDoubleClick(
                clickCount: 2,
                timestamp: 20,
                locationInWindow: NSPoint(x: 20, y: 20),
                windowNumber: 99,
                previous: nil,
                doubleClickInterval: 0.5
            )
        )
        XCTAssertFalse(
            minimalModeTitlebarClickFormsDoubleClick(
                clickCount: 1,
                timestamp: 10.8,
                locationInWindow: NSPoint(x: 201, y: 291),
                windowNumber: 42,
                previous: previous,
                doubleClickInterval: 0.5
            )
        )
        XCTAssertFalse(
            minimalModeTitlebarClickFormsDoubleClick(
                clickCount: 1,
                timestamp: 10.2,
                locationInWindow: NSPoint(x: 240, y: 292),
                windowNumber: 42,
                previous: previous,
                doubleClickInterval: 0.5
            )
        )
        XCTAssertFalse(
            minimalModeTitlebarClickFormsDoubleClick(
                clickCount: 1,
                timestamp: 10.2,
                locationInWindow: NSPoint(x: 201, y: 291),
                windowNumber: 43,
                previous: previous,
                doubleClickInterval: 0.5
            )
        )
    }

    func testDragHandleIgnoresPassiveHostSiblingHit() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 36))
        let dragHandle = NSView(frame: container.bounds)
        container.addSubview(dragHandle)

        let passiveHost = PassiveHostContainerView(frame: container.bounds)
        container.addSubview(passiveHost)

        XCTAssertTrue(
            windowDragHandleShouldCaptureHit(NSPoint(x: 180, y: 18), in: dragHandle, eventType: .leftMouseDown),
            "Passive host wrappers should not block titlebar drag capture"
        )
    }

    func testDragHandleRespectsInteractiveChildInsidePassiveHost() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 36))
        let dragHandle = NSView(frame: container.bounds)
        container.addSubview(dragHandle)

        let passiveHost = PassiveHostContainerView(frame: container.bounds)
        let folderControl = CapturingView(frame: NSRect(x: 10, y: 10, width: 16, height: 16))
        passiveHost.addSubview(folderControl)
        container.addSubview(passiveHost)

        XCTAssertFalse(
            windowDragHandleShouldCaptureHit(NSPoint(x: 14, y: 14), in: dragHandle, eventType: .leftMouseDown),
            "Interactive controls inside passive host wrappers should still receive hits"
        )
    }

    func testTopHitResolutionStateIsScopedPerWindow() {
        let point = NSPoint(x: 100, y: 18)

        let outerWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 36),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        defer { outerWindow.orderOut(nil) }
        guard let outerContentView = outerWindow.contentView else {
            XCTFail("Expected outer content view")
            return
        }
        let outerContainer = NSView(frame: outerContentView.bounds)
        outerContainer.autoresizingMask = [.width, .height]
        outerContentView.addSubview(outerContainer)
        let outerDragHandle = NSView(frame: outerContainer.bounds)
        outerDragHandle.autoresizingMask = [.width, .height]
        outerContainer.addSubview(outerDragHandle)

        let nestedWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 36),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        defer { nestedWindow.orderOut(nil) }
        guard let nestedContentView = nestedWindow.contentView else {
            XCTFail("Expected nested content view")
            return
        }
        let nestedContainer = NSView(frame: nestedContentView.bounds)
        nestedContainer.autoresizingMask = [.width, .height]
        nestedContentView.addSubview(nestedContainer)
        let nestedDragHandle = NSView(frame: nestedContainer.bounds)
        nestedDragHandle.autoresizingMask = [.width, .height]
        nestedContainer.addSubview(nestedDragHandle)
        let nestedBlockingOverlay = BlockingTopHitContainerView(frame: nestedContainer.bounds)
        nestedBlockingOverlay.autoresizingMask = [.width, .height]
        nestedContainer.addSubview(nestedBlockingOverlay)

        XCTAssertFalse(
            windowDragHandleShouldCaptureHit(point, in: nestedDragHandle, eventType: .leftMouseDown, eventWindow: nestedWindow),
            "Nested window drag handle should be blocked by top-hit titlebar container"
        )
        XCTAssertEqual(nestedBlockingOverlay.hitCount, 1)

        var nestedCaptureResult: Bool?
        let probe = PassThroughProbeView(frame: outerContainer.bounds)
        probe.autoresizingMask = [.width, .height]
        probe.onHitTest = {
            nestedCaptureResult = windowDragHandleShouldCaptureHit(point, in: nestedDragHandle, eventType: .leftMouseDown, eventWindow: nestedWindow)
        }
        outerContainer.addSubview(probe)

        _ = windowDragHandleShouldCaptureHit(point, in: outerDragHandle, eventType: .leftMouseDown, eventWindow: outerWindow)

        XCTAssertEqual(
            nestedCaptureResult,
            false,
            "Top-hit recursion in one window must not disable top-hit resolution in another window"
        )
        XCTAssertEqual(
            nestedBlockingOverlay.hitCount,
            2,
            "Nested window should resolve its own blocking sibling while another window is resolving hits"
        )
    }

    func testDragHandleRemainsStableWhenSiblingMutatesSubviewsDuringHitTest() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 36))
        let dragHandle = NSView(frame: container.bounds)
        container.addSubview(dragHandle)

        let mutatingSibling = MutatingSiblingView(frame: container.bounds)
        mutatingSibling.container = container
        container.addSubview(mutatingSibling)

        XCTAssertTrue(
            windowDragHandleShouldCaptureHit(NSPoint(x: 180, y: 18), in: dragHandle, eventType: .leftMouseDown),
            "Subview mutations during hit testing should not crash or break drag-handle capture"
        )
    }

    func testDragHandleSiblingHitTestReentrancyDoesNotCrash() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 36))
        let dragHandle = NSView(frame: container.bounds)
        container.addSubview(dragHandle)

        let reentrantSibling = ReentrantSiblingView(frame: container.bounds)
        reentrantSibling.dragHandle = dragHandle
        container.addSubview(reentrantSibling)

        // The outer call enters the sibling walk, which calls
        // reentrantSibling.hitTest(), which re-enters
        // windowDragHandleShouldCaptureHit. Without the re-entrancy guard
        // this would trigger a Swift exclusive-access violation (SIGABRT).
        let outerResult = windowDragHandleShouldCaptureHit(
            NSPoint(x: 110, y: 18), in: dragHandle, eventType: .leftMouseDown
        )
        XCTAssertTrue(outerResult, "Outer call should still capture when sibling returns nil")
        XCTAssertEqual(
            reentrantSibling.reenteredResult, false,
            "Re-entrant call should bail out (return false) instead of crashing"
        )
    }

    func testDragHandleTopHitResolutionSurvivesSameWindowReentrancy() {
        let point = NSPoint(x: 180, y: 18)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 36),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        defer { window.orderOut(nil) }
        guard let contentView = window.contentView else {
            XCTFail("Expected content view")
            return
        }

        let container = NSView(frame: contentView.bounds)
        container.autoresizingMask = [.width, .height]
        contentView.addSubview(container)

        let dragHandle = ReentrantDragHandleView(frame: container.bounds)
        dragHandle.autoresizingMask = [.width, .height]
        container.addSubview(dragHandle)

        XCTAssertTrue(
            windowDragHandleShouldCaptureHit(point, in: dragHandle, eventType: .leftMouseDown, eventWindow: window),
            "Reentrant same-window top-hit resolution should not trigger exclusivity crashes"
        )
    }

}

#if DEBUG


@MainActor
final class DraggableFolderHitTests: XCTestCase {
    func testFolderHitTestReturnsContainerWhenInsideBounds() {
        let folderView = DraggableFolderNSView(target: .directory("/tmp"))
        folderView.frame = NSRect(x: 0, y: 0, width: 16, height: 16)

        guard let hit = folderView.hitTest(NSPoint(x: 8, y: 8)) else {
            XCTFail("Expected folder icon to capture inside hit")
            return
        }
        XCTAssertTrue(hit === folderView)
    }

    func testFolderHitTestReturnsNilOutsideBounds() {
        let folderView = DraggableFolderNSView(target: .directory("/tmp"))
        folderView.frame = NSRect(x: 0, y: 0, width: 16, height: 16)

        XCTAssertNil(folderView.hitTest(NSPoint(x: 20, y: 8)))
    }

    func testFolderIconDisablesWindowMoveBehavior() {
        let folderView = DraggableFolderNSView(target: .directory("/tmp"))
        XCTAssertFalse(folderView.mouseDownCanMoveWindow)
    }
}


@MainActor
@Suite struct MainWindowHostingViewTests {
    @Test func testReportsPolicyMinimumInsteadOfChildMinimum() {
        _ = NSApplication.shared

        let root = HStack(spacing: 0) {
            Color.clear
                .frame(width: 900, height: 240)
        }
            .frame(
                minWidth: CGFloat(SessionPersistencePolicy.minimumWindowWidth),
                minHeight: CGFloat(SessionPersistencePolicy.minimumWindowHeight)
            )
        let hostingView = MainWindowHostingView(rootView: root)
        let expectedMinimumWidth = CGFloat(SessionPersistencePolicy.minimumWindowWidth)

        for width in [520, 1_200] as [CGFloat] {
            hostingView.frame = NSRect(x: 0, y: 0, width: width, height: 500)
            hostingView.layoutSubtreeIfNeeded()

            #expect(
                abs(hostingView.fittingSize.width - expectedMinimumWidth) <= 0.001,
                "Main window AppKit fitting width must equal minimumWindowWidth at \(width)pt."
            )
            #expect(
                abs(hostingView.intrinsicContentSize.width - expectedMinimumWidth) <= 0.001,
                "Main window AppKit intrinsic width must equal minimumWindowWidth at \(width)pt."
            )
        }
    }

    @Test func testStandardFrameKeepsAppKitDefaultFrameWhenLargerThanPolicyMinimum() {
        let defaultFrame = NSRect(x: 20, y: 40, width: 1_000, height: 700)

        #expect(CmdrMainWindow.standardFrame(forDefaultFrame: defaultFrame) == defaultFrame)
    }

    @Test func testStandardFrameDoesNotShrinkBelowPolicyMinimum() {
        let tinyDefaultFrame = NSRect(x: 20, y: 40, width: 100, height: 80)
        let standardFrame = CmdrMainWindow.standardFrame(forDefaultFrame: tinyDefaultFrame)

        #expect(standardFrame.origin == tinyDefaultFrame.origin)
        #expect(standardFrame.width == CGFloat(SessionPersistencePolicy.minimumWindowWidth))
        #expect(standardFrame.height == CGFloat(SessionPersistencePolicy.minimumWindowHeight))
    }
}

@MainActor
final class MainWindowDragBehaviorTests: XCTestCase {
    func testMainWindowHostingViewCannotMoveWindowViaMouseDown() {
        let view = MainWindowHostingView(rootView: Color.clear)
        XCTAssertFalse(
            view.mouseDownCanMoveWindow,
            "Main content must never become an implicit AppKit window-drag region; explicit titlebar chrome owns app-window dragging"
        )
    }

    func testMainWindowDragBehaviorRequiresExplicitDragZones() {
        let window = CmdrMainWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        defer { window.orderOut(nil) }
        window.isMovable = true
        window.isMovableByWindowBackground = true

        configureCmdrMainWindowDragBehavior(window)

        XCTAssertFalse(
            window.isMovable,
            "Main windows must not use native AppKit titlebar dragging because pane tabs live in the titlebar band"
        )
        XCTAssertFalse(window.isMovableByWindowBackground)

        let previous = withTemporaryWindowMovableEnabled(window: window) {
            XCTAssertTrue(window.isMovable)
        }

        XCTAssertEqual(previous, false)
        XCTAssertFalse(
            window.isMovable,
            "Explicit chrome drag zones may temporarily enable movement, but the main window must return to pane-tab-safe immovable state"
        )
    }
}


@Suite("Custom titlebar leading padding")
struct CustomTitlebarLeadingPaddingTests {
    @Test func hiddenSidebarUsesMinimumSidebarTitleInset() {
        #expect(
            ContentView.customTitlebarLeadingPadding(
                isFullScreen: false,
                isSidebarVisible: false,
                sidebarWidth: 216,
                minimumSidebarWidth: 216,
                titlebarLeadingInset: 82
            ) == 228
        )
    }

    @Test func minimumWidthVisibleSidebarMatchesHiddenSidebarTitleInset() {
        let hidden = ContentView.customTitlebarLeadingPadding(
            isFullScreen: false,
            isSidebarVisible: false,
            sidebarWidth: 216,
            minimumSidebarWidth: 216,
            titlebarLeadingInset: 82
        )
        let visible = ContentView.customTitlebarLeadingPadding(
            isFullScreen: false,
            isSidebarVisible: true,
            sidebarWidth: 216,
            minimumSidebarWidth: 216,
            titlebarLeadingInset: 82
        )

        #expect(visible == hidden)
    }

    @Test func widerSidebarPushesTitlebarContentRight() {
        let hidden = ContentView.customTitlebarLeadingPadding(
            isFullScreen: false,
            isSidebarVisible: false,
            sidebarWidth: 216,
            minimumSidebarWidth: 216,
            titlebarLeadingInset: 82
        )
        let visible = ContentView.customTitlebarLeadingPadding(
            isFullScreen: false,
            isSidebarVisible: true,
            sidebarWidth: 320,
            minimumSidebarWidth: 216,
            titlebarLeadingInset: 82
        )

        #expect(visible > hidden)
        #expect(visible == 332)
    }

    @Test func fullscreenHiddenSidebarKeepsCompactInset() {
        #expect(
            ContentView.customTitlebarLeadingPadding(
                isFullScreen: true,
                isSidebarVisible: false,
                sidebarWidth: 216,
                minimumSidebarWidth: 216,
                titlebarLeadingInset: 82
            ) == 8
        )
    }

    // Regression: at the default (== minimum) sidebar width, toggling the sidebar
    // must not move the folder/title. The title tracks the actual width only when
    // the sidebar is wider than the minimum, so the default width must equal the
    // minimum for the visible and hidden insets to match.
    @Test func togglingSidebarAtDefaultWidthDoesNotMoveTitle() {
        let width = CGFloat(SessionPersistencePolicy.defaultSidebarWidth)
        let minimum = CGFloat(SessionPersistencePolicy.minimumSidebarWidth)
        let visible = ContentView.customTitlebarLeadingPadding(
            isFullScreen: false,
            isSidebarVisible: true,
            sidebarWidth: width,
            minimumSidebarWidth: minimum,
            titlebarLeadingInset: 82
        )
        let hidden = ContentView.customTitlebarLeadingPadding(
            isFullScreen: false,
            isSidebarVisible: false,
            sidebarWidth: width,
            minimumSidebarWidth: minimum,
            titlebarLeadingInset: 82
        )
        #expect(visible == hidden)
    }
}


@Suite("Fullscreen titlebar controls placement")
struct FullscreenControlsPlacementTests {
    @Test func notShownOutsideFullscreen() {
        #expect(
            ContentView.fullscreenControlsPlacement(
                isFullScreen: false,
                isSidebarVisible: true
            ) == nil
        )
        #expect(
            ContentView.fullscreenControlsPlacement(
                isFullScreen: false,
                isSidebarVisible: false
            ) == nil
        )
    }

    // Regression: in fullscreen, toggling the sidebar used to shift the accessory
    // bar a few pixels left and up because the controls were mounted in two
    // anchors with different padding. Placement must be identical regardless of
    // sidebar visibility.
    @Test func placementIsIndependentOfSidebarVisibility() {
        let visible = ContentView.fullscreenControlsPlacement(
            isFullScreen: true,
            isSidebarVisible: true
        )
        let hidden = ContentView.fullscreenControlsPlacement(
            isFullScreen: true,
            isSidebarVisible: false
        )

        #expect(visible != nil)
        #expect(visible == hidden)
    }
}


@MainActor
final class FolderWindowMoveSuppressionTests: XCTestCase {
    private func makeWindow() -> NSWindow {
        NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
    }

    func testSuppressionTracksMovableWindowWithoutChangingMovability() {
        let window = makeWindow()
        window.isMovable = true

        let depth = beginWindowDragSuppression(window: window)

        XCTAssertEqual(depth, 1)
        XCTAssertTrue(isWindowDragSuppressed(window: window))
        XCTAssertTrue(window.isMovable)
    }

    func testSuppressionTracksImmovableWindowWithoutChangingMovability() {
        let window = makeWindow()
        window.isMovable = false

        let depth = beginWindowDragSuppression(window: window)

        XCTAssertEqual(depth, 1)
        XCTAssertTrue(isWindowDragSuppressed(window: window))
        XCTAssertFalse(window.isMovable)
    }

    func testEndingSuppressionDoesNotRestoreStaleMovability() {
        let window = makeWindow()
        window.isMovable = false

        XCTAssertEqual(beginWindowDragSuppression(window: window), 1)
        XCTAssertFalse(window.isMovable)

        window.isMovable = true

        XCTAssertEqual(endWindowDragSuppression(window: window), 0)
        XCTAssertFalse(isWindowDragSuppressed(window: window))
        XCTAssertTrue(window.isMovable)
    }

    func testClearWindowDragSuppressionRemovesAllDepth() {
        let window = makeWindow()
        window.isMovable = false

        XCTAssertEqual(beginWindowDragSuppression(window: window), 1)
        XCTAssertEqual(beginWindowDragSuppression(window: window), 2)
        XCTAssertEqual(windowDragSuppressionDepth(window: window), 2)

        XCTAssertEqual(clearWindowDragSuppression(window: window), 0)
        XCTAssertEqual(windowDragSuppressionDepth(window: window), 0)
        XCTAssertFalse(window.isMovable)
    }

    func testClearWindowDragSuppressionFinishesActiveMoveSequence() {
        let window = makeWindow()
        window.isMovable = true

        XCTAssertEqual(
            beginWindowMoveSuppressionSequence(window: window, reason: .bonsplitPaneTabDrag),
            .bonsplitPaneTabDrag
        )
        XCTAssertFalse(window.isMovable)
        XCTAssertEqual(activeWindowMoveSuppressionSequenceReason(window: window), .bonsplitPaneTabDrag)

        XCTAssertEqual(clearWindowDragSuppression(window: window), 0)

        XCTAssertNil(activeWindowMoveSuppressionSequenceReason(window: window))
        XCTAssertEqual(windowDragSuppressionDepth(window: window), 0)
        XCTAssertFalse(isWindowDragSuppressed(window: window))
        XCTAssertTrue(window.isMovable)
    }

    func testWindowDragSuppressionDepthLifecycle() {
        let window = makeWindow()
        XCTAssertEqual(windowDragSuppressionDepth(window: window), 0)
        XCTAssertFalse(isWindowDragSuppressed(window: window))

        XCTAssertEqual(beginWindowDragSuppression(window: window), 1)
        XCTAssertEqual(windowDragSuppressionDepth(window: window), 1)
        XCTAssertTrue(isWindowDragSuppressed(window: window))

        XCTAssertEqual(endWindowDragSuppression(window: window), 0)
        XCTAssertEqual(windowDragSuppressionDepth(window: window), 0)
        XCTAssertFalse(isWindowDragSuppressed(window: window))
    }

    func testWindowDragSuppressionIsReferenceCounted() {
        let window = makeWindow()
        XCTAssertEqual(beginWindowDragSuppression(window: window), 1)
        XCTAssertEqual(beginWindowDragSuppression(window: window), 2)
        XCTAssertEqual(windowDragSuppressionDepth(window: window), 2)
        XCTAssertTrue(isWindowDragSuppressed(window: window))

        XCTAssertEqual(endWindowDragSuppression(window: window), 1)
        XCTAssertEqual(windowDragSuppressionDepth(window: window), 1)
        XCTAssertTrue(isWindowDragSuppressed(window: window))

        XCTAssertEqual(endWindowDragSuppression(window: window), 0)
        XCTAssertEqual(windowDragSuppressionDepth(window: window), 0)
        XCTAssertFalse(isWindowDragSuppressed(window: window))
    }

    func testTemporaryWindowMovableEnableRestoresImmovableWindow() {
        let window = makeWindow()
        window.isMovable = false

        let previous = withTemporaryWindowMovableEnabled(window: window) {
            XCTAssertTrue(window.isMovable)
        }

        XCTAssertEqual(previous, false)
        XCTAssertFalse(window.isMovable)
    }

    func testTemporaryWindowMovableEnablePreservesMovableWindow() {
        let window = makeWindow()
        window.isMovable = true

        let previous = withTemporaryWindowMovableEnabled(window: window) {
            XCTAssertTrue(window.isMovable)
        }

        XCTAssertEqual(previous, true)
        XCTAssertTrue(window.isMovable)
    }
}


@MainActor
final class WindowMoveSuppressionHitPathTests: XCTestCase {
    private func makeWindowWithContentView() -> (NSWindow, NSView) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        let contentView = NSView(frame: window.contentRect(forFrameRect: window.frame))
        window.contentView = contentView
        return (window, contentView)
    }

    private func makeMouseEvent(type: NSEvent.EventType, location: NSPoint, window: NSWindow) -> NSEvent {
        guard let event = NSEvent.mouseEvent(
            with: type,
            location: location,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1.0
        ) else {
            fatalError("Failed to create \(type) mouse event")
        }
        return event
    }

    func testSuppressionHitPathRecognizesFolderView() {
        let folderView = DraggableFolderNSView(target: .directory("/tmp"))
        XCTAssertTrue(shouldSuppressWindowMoveForFolderDrag(hitView: folderView))
    }

    func testSuppressionHitPathRecognizesDescendantOfFolderView() {
        let folderView = DraggableFolderNSView(target: .directory("/tmp"))
        let child = NSView(frame: .zero)
        folderView.addSubview(child)
        XCTAssertTrue(shouldSuppressWindowMoveForFolderDrag(hitView: child))
    }

    func testSuppressionHitPathIgnoresUnrelatedViews() {
        XCTAssertFalse(shouldSuppressWindowMoveForFolderDrag(hitView: NSView(frame: .zero)))
        XCTAssertFalse(shouldSuppressWindowMoveForFolderDrag(hitView: nil))
    }

    func testSuppressionEventPathRecognizesFolderHitInsideWindow() {
        let (window, contentView) = makeWindowWithContentView()
        window.isMovable = true
        let folderView = DraggableFolderNSView(target: .directory("/tmp"))
        folderView.frame = NSRect(x: 10, y: 10, width: 16, height: 16)
        contentView.addSubview(folderView)

        let event = makeMouseEvent(type: .leftMouseDown, location: NSPoint(x: 14, y: 14), window: window)

        XCTAssertTrue(shouldSuppressWindowMoveForFolderDrag(window: window, event: event))
    }

    func testSuppressionEventPathRejectsNonFolderAndNonMouseDownEvents() {
        let (window, contentView) = makeWindowWithContentView()
        window.isMovable = true
        let plainView = NSView(frame: NSRect(x: 0, y: 0, width: 40, height: 40))
        contentView.addSubview(plainView)

        let down = makeMouseEvent(type: .leftMouseDown, location: NSPoint(x: 20, y: 20), window: window)
        XCTAssertFalse(shouldSuppressWindowMoveForFolderDrag(window: window, event: down))

        let dragged = makeMouseEvent(type: .leftMouseDragged, location: NSPoint(x: 20, y: 20), window: window)
        XCTAssertFalse(shouldSuppressWindowMoveForFolderDrag(window: window, event: dragged))
    }

    func testBonsplitPaneTabMouseDownSuppressesWindowMove() {
        let (window, contentView) = makeWindowWithContentView()
        window.isMovable = true
        let tabRegion = FakeBonsplitTabItemRegionView(frame: NSRect(x: 20, y: 132, width: 240, height: 30))
        tabRegion.tabFrames = [CGRect(x: 8, y: 0, width: 96, height: 30)]
        contentView.addSubview(tabRegion)
        BonsplitTabItemHitRegionRegistry.register(tabRegion)
        defer { BonsplitTabItemHitRegionRegistry.unregister(tabRegion) }

        let tabPoint = tabRegion.convert(NSPoint(x: 28, y: 15), to: nil)
        let event = makeMouseEvent(type: .leftMouseDown, location: tabPoint, window: window)

        XCTAssertTrue(shouldSuppressWindowMoveForBonsplitPaneTabDrag(window: window, event: event))
        XCTAssertEqual(windowMoveSuppressionReason(window: window, event: event), .bonsplitPaneTabDrag)
    }

    func testBonsplitPaneTabDragSequenceKeepsWindowImmovableUntilMouseUp() {
        let (window, contentView) = makeWindowWithContentView()
        window.isMovable = true
        let tabRegion = FakeBonsplitTabItemRegionView(frame: NSRect(x: 20, y: 132, width: 240, height: 30))
        tabRegion.tabFrames = [CGRect(x: 8, y: 0, width: 96, height: 30)]
        contentView.addSubview(tabRegion)
        BonsplitTabItemHitRegionRegistry.register(tabRegion)
        defer {
            _ = finishWindowMoveSuppressionSequence(window: window)
            BonsplitTabItemHitRegionRegistry.unregister(tabRegion)
        }

        let tabPoint = tabRegion.convert(NSPoint(x: 28, y: 15), to: nil)
        let down = makeMouseEvent(type: .leftMouseDown, location: tabPoint, window: window)

        XCTAssertEqual(beginOrContinueWindowMoveSuppressionSequenceForEvent(window: window, event: down), .bonsplitPaneTabDrag)
        XCTAssertFalse(window.isMovable)
        XCTAssertTrue(isWindowDragSuppressed(window: window))
        XCTAssertEqual(activeWindowMoveSuppressionSequenceReason(window: window), .bonsplitPaneTabDrag)

        let draggedOutsideTab = makeMouseEvent(
            type: .leftMouseDragged,
            location: NSPoint(x: contentView.bounds.midX, y: contentView.bounds.midY),
            window: window
        )
        XCTAssertEqual(
            beginOrContinueWindowMoveSuppressionSequenceForEvent(window: window, event: draggedOutsideTab),
            .bonsplitPaneTabDrag
        )
        XCTAssertFalse(window.isMovable, "Window must remain immovable for the whole tab-drag mouse sequence")
        XCTAssertFalse(shouldFinishWindowMoveSuppressionSequenceAfterDispatch(window: window, event: draggedOutsideTab))

        let up = makeMouseEvent(type: .leftMouseUp, location: tabPoint, window: window)
        XCTAssertEqual(beginOrContinueWindowMoveSuppressionSequenceForEvent(window: window, event: up), .bonsplitPaneTabDrag)
        XCTAssertTrue(shouldFinishWindowMoveSuppressionSequenceAfterDispatch(window: window, event: up))
        XCTAssertEqual(finishWindowMoveSuppressionSequence(window: window), .bonsplitPaneTabDrag)
        XCTAssertTrue(window.isMovable)
        XCTAssertFalse(isWindowDragSuppressed(window: window))
        XCTAssertNil(activeWindowMoveSuppressionSequenceReason(window: window))
    }

    func testBonsplitPaneTabSuppressionRestoresImmovableMainWindow() {
        let (window, contentView) = makeWindowWithContentView()
        window.isMovable = false
        let tabRegion = FakeBonsplitTabItemRegionView(frame: NSRect(x: 20, y: 132, width: 240, height: 30))
        tabRegion.tabFrames = [CGRect(x: 8, y: 0, width: 96, height: 30)]
        contentView.addSubview(tabRegion)
        BonsplitTabItemHitRegionRegistry.register(tabRegion)
        defer {
            _ = finishWindowMoveSuppressionSequence(window: window)
            BonsplitTabItemHitRegionRegistry.unregister(tabRegion)
        }

        let tabPoint = tabRegion.convert(NSPoint(x: 28, y: 15), to: nil)
        let down = makeMouseEvent(type: .leftMouseDown, location: tabPoint, window: window)

        XCTAssertEqual(beginOrContinueWindowMoveSuppressionSequenceForEvent(window: window, event: down), .bonsplitPaneTabDrag)
        XCTAssertFalse(window.isMovable)
        XCTAssertEqual(finishWindowMoveSuppressionSequence(window: window), .bonsplitPaneTabDrag)
        XCTAssertFalse(
            window.isMovable,
            "Tab-drag suppression must not restore native AppKit window dragging when the main window baseline is immovable"
        )
    }

    func testNewMouseDownReevaluatesAfterStaleBonsplitPaneTabSuppression() {
        let (window, contentView) = makeWindowWithContentView()
        window.isMovable = true
        let tabRegion = FakeBonsplitTabItemRegionView(frame: NSRect(x: 20, y: 132, width: 240, height: 30))
        tabRegion.tabFrames = [CGRect(x: 8, y: 0, width: 96, height: 30)]
        contentView.addSubview(tabRegion)
        BonsplitTabItemHitRegionRegistry.register(tabRegion)
        defer {
            _ = finishWindowMoveSuppressionSequence(window: window)
            BonsplitTabItemHitRegionRegistry.unregister(tabRegion)
        }

        let tabPoint = tabRegion.convert(NSPoint(x: 28, y: 15), to: nil)
        let down = makeMouseEvent(type: .leftMouseDown, location: tabPoint, window: window)
        XCTAssertEqual(beginOrContinueWindowMoveSuppressionSequenceForEvent(window: window, event: down), .bonsplitPaneTabDrag)
        XCTAssertFalse(window.isMovable)

        let emptyChromePoint = tabRegion.convert(NSPoint(x: 180, y: 15), to: nil)
        let nextDown = makeMouseEvent(type: .leftMouseDown, location: emptyChromePoint, window: window)
        XCTAssertNil(
            beginOrContinueWindowMoveSuppressionSequenceForEvent(
                window: window,
                event: nextDown,
                pressedMouseButtons: 1
            ),
            "A fresh mouse-down must end stale tab suppression and re-check the actual hit target"
        )
        XCTAssertTrue(window.isMovable)
        XCTAssertFalse(isWindowDragSuppressed(window: window))
        XCTAssertNil(activeWindowMoveSuppressionSequenceReason(window: window))
    }

    func testBonsplitPaneTabSuppressionLeavesEmptyTabChromeDraggable() {
        let (window, contentView) = makeWindowWithContentView()
        window.isMovable = true
        let tabRegion = FakeBonsplitTabItemRegionView(frame: NSRect(x: 20, y: 132, width: 240, height: 30))
        tabRegion.tabFrames = [CGRect(x: 8, y: 0, width: 96, height: 30)]
        contentView.addSubview(tabRegion)
        BonsplitTabItemHitRegionRegistry.register(tabRegion)
        defer { BonsplitTabItemHitRegionRegistry.unregister(tabRegion) }

        let emptyChromePoint = tabRegion.convert(NSPoint(x: 180, y: 15), to: nil)
        let event = makeMouseEvent(type: .leftMouseDown, location: emptyChromePoint, window: window)

        XCTAssertFalse(shouldSuppressWindowMoveForBonsplitPaneTabDrag(window: window, event: event))
        XCTAssertNil(windowMoveSuppressionReason(window: window, event: event))
    }
}

private final class FilePreviewPDFChromeNotificationFlag: @unchecked Sendable {
    var didNotify = false
}


@MainActor
final class FilePreviewPDFChromeTests: XCTestCase {

    #if DEBUG
    #endif











    private func isView(_ view: NSView?, inside container: NSView) -> Bool {
        var current = view
        while let next = current {
            if next === container {
                return true
            }
            current = next.superview
        }
        return false
    }

    private func makePDFDocument(pageCount: Int) throws -> PDFDocument {
        try makePDFDocument(pageSizes: Array(repeating: NSSize(width: 80, height: 80), count: pageCount))
    }

    private func makePDFDocument(pageSizes: [NSSize]) throws -> PDFDocument {
        let document = PDFDocument()
        for (pageIndex, pageSize) in pageSizes.enumerated() {
            let image = NSImage(size: pageSize)
            image.lockFocus()
            NSColor(
                calibratedHue: CGFloat(pageIndex) / CGFloat(max(pageSizes.count, 1)),
                saturation: 0.5,
                brightness: 0.8,
                alpha: 1
            ).setFill()
            NSBezierPath(rect: NSRect(origin: .zero, size: pageSize)).fill()
            image.unlockFocus()
            let page = try XCTUnwrap(PDFPage(image: image))
            document.insert(page, at: pageIndex)
        }
        return document
    }

    private func thumbnailItemSelectedState(_ item: NSCollectionViewItem) throws -> Bool {
        try XCTUnwrap(Mirror(reflecting: item.view).descendant("isSelectedForPreview") as? Bool)
    }
}

private final class FilePreviewFocusTestView: NSView {
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
}

@MainActor
final class FilePreviewFocusCoordinatorTests: XCTestCase {

}


@MainActor
final class FilePreviewDragPasteboardWriterTests: XCTestCase {
    override func setUp() {
        super.setUp()
        NSPasteboard(name: .drag).clearContents()
    }

    override func tearDown() {
        NSPasteboard(name: .drag).clearContents()
        super.tearDown()
    }


    func testFileURLCleanupRequiresTheEndedPreviewGeneration() throws {
        let pasteboard = NSPasteboard(
            name: NSPasteboard.Name("file-preview-generation-(UUID().uuidString)")
        )
        pasteboard.clearContents()
        let markerType = DragOverlayRoutingPolicy.filePreviewTransferType
        let oldMarker = Data("old-preview".utf8)
        let newerMarker = Data("new-preview".utf8)
        let fileURL = URL(fileURLWithPath: "/tmp/same-preview.txt").standardizedFileURL.absoluteString
        XCTAssertTrue(pasteboard.setData(oldMarker, forType: markerType))
        XCTAssertTrue(pasteboard.setString(fileURL, forType: .fileURL))

        // A newer preview can reuse the same path while publishing a new
        // private generation marker. The old completion must leave its URL.
        XCTAssertTrue(pasteboard.setData(newerMarker, forType: markerType))
        DragPasteboardCapabilityCleaner().remove(
            type: .fileURL,
            capabilityValue: fileURL,
            from: pasteboard,
            requiring: markerType,
            markerData: oldMarker
        )
        XCTAssertEqual(pasteboard.string(forType: .fileURL), fileURL)

        XCTAssertTrue(pasteboard.setData(oldMarker, forType: markerType))
        DragPasteboardCapabilityCleaner().remove(
            type: .fileURL,
            capabilityValue: fileURL,
            from: pasteboard,
            requiring: markerType,
            markerData: oldMarker
        )
        XCTAssertNil(pasteboard.string(forType: .fileURL))
        pasteboard.clearContents()
    }



}


@MainActor
final class FilePreviewPanelTextSavingTests: XCTestCase {






















    func testCmdClickSupportedFileRoutingDefaultsToReadableRegularFilesOnly() throws {
        let suiteName = "cmdr.file-preview-routing.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let fileURL = try temporaryTextFile(contents: "preview me", encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let directoryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }

        XCTAssertTrue(FileRouteSettingsStore(defaults: defaults).supportedFileRouteEnabled)
        XCTAssertTrue(FileRouteSettingsStore(defaults: defaults).shouldRouteSupportedFile(path: fileURL.path))
        XCTAssertFalse(FileRouteSettingsStore(defaults: defaults).shouldRouteSupportedFile(path: directoryURL.path))

        defaults.set(false, forKey: AppCatalogSection().openSupportedFilesInCmdr.userDefaultsKey)
        XCTAssertFalse(FileRouteSettingsStore(defaults: defaults).shouldRouteSupportedFile(path: fileURL.path))
    }

    func testCmdClickMarkdownRoutingDoesNotRequireSupportedFileRoutingSetting() throws {
        let suiteName = "cmdr.markdown-preview-routing.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let fileURL = try temporaryTextFile(contents: "# preview me", encoding: .utf8, pathExtension: "md")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        defaults.set(true, forKey: AppCatalogSection().openMarkdownInCmdrViewer.userDefaultsKey)
        defaults.set(false, forKey: AppCatalogSection().openSupportedFilesInCmdr.userDefaultsKey)

        XCTAssertTrue(FileRouteSettingsStore(defaults: defaults).shouldRouteMarkdown(path: fileURL.path))
        XCTAssertFalse(FileRouteSettingsStore(defaults: defaults).shouldRouteSupportedFile(path: fileURL.path))
    }

    func testCmdClickMarkdownRoutingDefaultsToReadableMarkdownFiles() throws {
        let suiteName = "cmdr.markdown-preview-default-routing.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let fileURL = try temporaryTextFile(contents: "# preview me", encoding: .utf8, pathExtension: "md")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        XCTAssertTrue(FileRouteSettingsStore(defaults: defaults).markdownRouteEnabled)
        XCTAssertTrue(FileRouteSettingsStore(defaults: defaults).shouldRouteMarkdown(path: fileURL.path))
    }

    func testCmdClickFilePreviewRoutingReusesRightSidePane() throws {
        let sourceURL = try temporaryTextFile(contents: "source", encoding: .utf8)
        let firstURL = try temporaryTextFile(contents: "first", encoding: .utf8)
        let secondURL = try temporaryTextFile(contents: "second", encoding: .utf8)
        defer {
            try? FileManager.default.removeItem(at: sourceURL)
            try? FileManager.default.removeItem(at: firstURL)
            try? FileManager.default.removeItem(at: secondURL)
        }

        let workspace = Workspace()
        defer { workspace.teardownAllPanels() }

        let sourcePane = try XCTUnwrap(workspace.bonsplitController.allPaneIds.first)
        let sourcePanel = try XCTUnwrap(workspace.newFilePreviewSurface(
            inPane: sourcePane,
            filePath: sourceURL.path,
            focus: true
        ))

        let firstPanel = try XCTUnwrap(workspace.openOrFocusFilePreviewSplit(
            from: sourcePanel.id,
            filePath: firstURL.path
        ))
        let rightPane = try XCTUnwrap(workspace.paneId(forPanelId: firstPanel.id))
        let paneCountAfterFirstOpen = workspace.bonsplitController.allPaneIds.count
        let rightTabsAfterFirstOpen = workspace.bonsplitController.tabs(inPane: rightPane).count

        let secondPanel = try XCTUnwrap(workspace.openOrFocusFilePreviewSplit(
            from: sourcePanel.id,
            filePath: secondURL.path
        ))

        XCTAssertEqual(workspace.bonsplitController.allPaneIds.count, paneCountAfterFirstOpen)
        XCTAssertEqual(workspace.paneId(forPanelId: secondPanel.id)?.id, rightPane.id)
        XCTAssertEqual(workspace.bonsplitController.tabs(inPane: rightPane).count, rightTabsAfterFirstOpen + 1)
    }

    func testCmdClickMarkdownRoutingReusesRightSidePane() throws {
        let sourceURL = try temporaryTextFile(contents: "source", encoding: .utf8)
        let firstURL = try temporaryTextFile(contents: "# first", encoding: .utf8, pathExtension: "md")
        let secondURL = try temporaryTextFile(contents: "# second", encoding: .utf8, pathExtension: "md")
        defer {
            try? FileManager.default.removeItem(at: sourceURL)
            try? FileManager.default.removeItem(at: firstURL)
            try? FileManager.default.removeItem(at: secondURL)
        }

        let workspace = Workspace()
        defer { workspace.teardownAllPanels() }

        let sourcePane = try XCTUnwrap(workspace.bonsplitController.allPaneIds.first)
        let sourcePanel = try XCTUnwrap(workspace.newFilePreviewSurface(
            inPane: sourcePane,
            filePath: sourceURL.path,
            focus: true
        ))

        let firstPanel = try XCTUnwrap(workspace.openOrFocusMarkdownSplit(
            from: sourcePanel.id,
            filePath: firstURL.path
        ))
        let rightPane = try XCTUnwrap(workspace.paneId(forPanelId: firstPanel.id))
        let paneCountAfterFirstOpen = workspace.bonsplitController.allPaneIds.count
        let rightTabsAfterFirstOpen = workspace.bonsplitController.tabs(inPane: rightPane).count

        let secondPanel = try XCTUnwrap(workspace.openOrFocusMarkdownSplit(
            from: sourcePanel.id,
            filePath: secondURL.path
        ))

        XCTAssertEqual(workspace.bonsplitController.allPaneIds.count, paneCountAfterFirstOpen)
        XCTAssertEqual(workspace.paneId(forPanelId: secondPanel.id)?.id, rightPane.id)
        XCTAssertEqual(workspace.bonsplitController.tabs(inPane: rightPane).count, rightTabsAfterFirstOpen + 1)
    }

    private func temporaryTextFile(
        contents: String,
        encoding: String.Encoding,
        pathExtension: String = "txt"
    ) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(pathExtension)
        try contents.write(to: url, atomically: true, encoding: encoding)
        return url
    }




    private func closeWindow(_ window: NSWindow) {
        window.contentView = nil
        window.close()
    }

    private func windowHosting(_ textView: NSTextView) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 320),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        // AppKit releases a closed window unless the owner opts out, and callers close
        // this window. Without this the close over-releases and kills the test host,
        // losing this suite's verdict and its shard-mates' along with it.
        window.isReleasedWhenClosed = false
        let scrollView = NSScrollView(frame: window.contentView?.bounds ?? .zero)
        scrollView.autoresizingMask = [.width, .height]
        window.contentView?.addSubview(scrollView)
        scrollView.documentView = textView
        return window
    }
}


@MainActor
final class BonsplitTabDragPayloadTests: XCTestCase {
    func testRejectsStaleCurrentProcessPayloadAfterSourceEnded() throws {
        let pasteboard = try makeBonsplitPayloadPasteboard(kind: nil)
        let registry = TabDragTransferRegistry()

        XCTAssertNil(
            BonsplitTabDragPayload.transfer(from: pasteboard, registry: registry),
            "A residual same-process payload must not resurrect a completed pane drag"
        )
    }

    func testRejectsFilePreviewCompatibilityPayload() throws {
        let context = try makeLiveBonsplitPayloadPasteboard(
            kind: "filePreview",
            includesFilePreviewTransferType: true
        )
        defer { context.registry.end(context.registration) }

        XCTAssertNil(
            BonsplitTabDragPayload.transfer(
                from: context.pasteboard,
                registry: context.registry
            ),
            "Sidebar workspace drop targets should ignore file-preview drags instead of treating them as movable tabs"
        )
    }

    func testAcceptsRealFilePreviewTabPayload() throws {
        let context = try makeLiveBonsplitPayloadPasteboard(kind: "filePreview")
        defer { context.registry.end(context.registration) }

        XCTAssertNotNil(
            BonsplitTabDragPayload.transfer(
                from: context.pasteboard,
                registry: context.registry
            ),
            "Existing file-preview tabs should still move through normal Bonsplit tab drag paths"
        )
    }

    func testAcceptsRegularCurrentProcessTabPayload() throws {
        let context = try makeLiveBonsplitPayloadPasteboard(kind: "terminal")
        defer { context.registry.end(context.registration) }

        XCTAssertNotNil(
            BonsplitTabDragPayload.transfer(
                from: context.pasteboard,
                registry: context.registry
            )
        )
    }

    func testWorkspaceDropRoutingAcceptsLiveTabTransferType() throws {
        let registry = TabDragTransferRegistry()
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("cmdr.test.bonsplit.route.\(UUID().uuidString)"))
        let registration = try XCTUnwrap(
            registry.register(
                TabDragTransfer(tab: Tab(title: "Test"), sourcePaneId: PaneID())
            )
        )
        XCTAssertTrue(registration.write(to: pasteboard))
        defer { registry.end(registration) }
        XCTAssertTrue(
            BonsplitTabDragPayload.canRouteWorkspaceDrop(
                pasteboardTypes: pasteboard.types,
                registry: registry,
                pasteboard: pasteboard
            )
        )
    }

    func testWorkspaceDropRoutingRejectsFilePreviewCompatibilityTransfer() {
        XCTAssertFalse(
            BonsplitTabDragPayload.canRouteWorkspaceDrop(
                pasteboardTypes: [
                    DragOverlayRoutingPolicy.filePreviewTransferType,
                    DragOverlayRoutingPolicy.bonsplitTabTransferType,
                ]
            )
        )
    }

    private func makeBonsplitPayloadPasteboard(
        kind: String?,
        includesFilePreviewTransferType: Bool = false
    ) throws -> NSPasteboard {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("cmdr.test.bonsplit.\(UUID().uuidString)"))
        pasteboard.clearContents()

        var tab: [String: Any] = ["id": UUID().uuidString]
        if let kind {
            tab["kind"] = kind
        }
        let payload: [String: Any] = [
            "tab": tab,
            "sourcePaneId": UUID().uuidString,
            "sourceProcessId": Int(ProcessInfo.processInfo.processIdentifier)
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        pasteboard.setData(data, forType: NSPasteboard.PasteboardType(BonsplitTabDragPayload.typeIdentifier))
        if includesFilePreviewTransferType {
            pasteboard.setData(data, forType: DragOverlayRoutingPolicy.filePreviewTransferType)
        }
        return pasteboard
    }

    private func makeLiveBonsplitPayloadPasteboard(
        kind: String?,
        includesFilePreviewTransferType: Bool = false
    ) throws -> (
        pasteboard: NSPasteboard,
        registry: TabDragTransferRegistry,
        registration: TabDragTransferRegistration
    ) {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("cmdr.test.bonsplit.live.\(UUID().uuidString)"))
        pasteboard.clearContents()
        let registry = TabDragTransferRegistry()
        let registration = try XCTUnwrap(
            registry.register(
                TabDragTransfer(
                    tab: Tab(title: "Test tab", kind: kind),
                    sourcePaneId: PaneID()
                )
            )
        )
        XCTAssertTrue(registration.write(to: pasteboard))
        if includesFilePreviewTransferType {
            pasteboard.setString(
                "file-preview",
                forType: DragOverlayRoutingPolicy.filePreviewTransferType
            )
        }
        return (pasteboard, registry, registration)
    }
}

@MainActor
final class TmuxWorkspacePaneOverlayTests: XCTestCase {





    func testAllFlashReasonsUseNotificationRingAccent() {
        let reasons: [WorkspaceAttentionFlashReason] = [
            .navigation,
            .notificationArrival,
            .notificationDismiss,
            .unreadIndicatorDismiss,
            .debug,
        ]

        for reason in reasons {
            XCTAssertEqual(
                WorkspaceAttentionCoordinator.flashStyle(for: reason).accent,
                WorkspaceAttentionCoordinator.notificationRingStyle.accent
            )
        }
    }

    func testFocusFlashUsesNotificationRingColor() {
        XCTAssertEqual(
            WorkspaceAttentionCoordinator.flashStyle(for: .navigation).accent.strokeColor(accent: CmdrAccentColor()).hexString(),
            WorkspaceAttentionCoordinator.notificationRingStyle.accent.strokeColor(accent: CmdrAccentColor()).hexString()
        )
    }

    func testTmuxWorkspacePaneExactRectReturnsContentRelativeFrameForDescendantView() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 400),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        defer { window.orderOut(nil) }

        guard let contentView = window.contentView else {
            XCTFail("Expected contentView")
            return
        }

        let targetView = NSView(frame: NSRect(x: 120, y: 48, width: 300, height: 200))
        contentView.addSubview(targetView)

        XCTAssertEqual(
            ContentView.tmuxWorkspacePaneExactRect(for: targetView, in: contentView),
            CGRect(x: 120, y: 48, width: 300, height: 200)
        )
    }

    func testPaneExactRectUsesOverlayReferenceCoordinates() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 400),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        defer { window.orderOut(nil) }
        let reference = NSView(frame: NSRect(x: 0, y: 32, width: 640, height: 368))
        let target = NSView(frame: NSRect(x: 10, y: 50, width: 300, height: 200))
        window.contentView?.addSubview(reference)
        window.contentView?.addSubview(target)

        XCTAssertEqual(
            ContentView.tmuxWorkspacePaneExactRect(for: target, in: reference),
            CGRect(x: 10, y: 18, width: 300, height: 200)
        )
    }

}
#endif
