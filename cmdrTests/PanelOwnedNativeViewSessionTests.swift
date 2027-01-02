import AppKit
import Quartz
import Testing

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

@MainActor
@Suite("Panel-owned native view sessions")
struct PanelOwnedNativeViewSessionTests {
    private final class ProbeView: NSView {
        var isClosed = false
        var configureCount = 0
    }

    @Test
    func updateAfterCloseDoesNotReAdoptClosedNativeView() {
        var makeCount = 0
        let session = PanelOwnedNativeViewSession<ProbeView>(
            makeView: {
                makeCount += 1
                return ProbeView(frame: .zero)
            },
            closeView: { view in
                view.isClosed = true
                view.removeFromSuperview()
            }
        )

        let initialView = session.view { view in
            #expect(!view.isClosed)
            view.configureCount += 1
        }

        #expect(makeCount == 1)
        #expect(initialView.configureCount == 1)

        session.close()

        #expect(initialView.isClosed)

        session.update(initialView) { view in
            Issue.record("Closed native views must not be re-adopted or configured after the panel session closes")
            view.configureCount += 1
        }

        #expect(initialView.configureCount == 1)

        let replacementView = session.view { view in
            #expect(!view.isClosed)
            view.configureCount += 1
        }

        #expect(replacementView !== initialView)
        #expect(replacementView.configureCount == 1)
        #expect(makeCount == 2)
    }




}

@MainActor
@Suite("PDF preview sharing", .serialized)
struct FilePreviewPDFSharingTests {
    private final class SharingPickerProbe: NSSharingServicePicker {
        let sharedItems: [Any]
        let standardItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        private let dispatchedEventType: () -> NSEvent.EventType?
        private(set) weak var presentedView: NSView?
        private(set) var presentedRect: NSRect?
        private(set) var preferredEdge: NSRectEdge?
        private(set) var eventTypeDuringPresentation: NSEvent.EventType?
        private(set) var closeCount = 0

        init(
            items: [Any],
            dispatchedEventType: @escaping () -> NSEvent.EventType? = { nil }
        ) {
            sharedItems = items
            self.dispatchedEventType = dispatchedEventType
            super.init(items: items)
        }

        override func show(
            relativeTo positioningRect: NSRect,
            of positioningView: NSView,
            preferredEdge: NSRectEdge
        ) {
            presentedRect = positioningRect
            presentedView = positioningView
            self.preferredEdge = preferredEdge
            eventTypeDuringPresentation = dispatchedEventType()
        }

        override func close() {
            closeCount += 1
        }

        override var standardShareMenuItem: NSMenuItem {
            standardItem
        }
    }





    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }

}
