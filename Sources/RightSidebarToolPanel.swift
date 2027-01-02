import AppKit
import Combine
import SwiftUI

@MainActor
final class RightSidebarToolPanel: Panel, ObservableObject {
    let id: UUID
    let stableSurfaceIdentity = PanelStableSurfaceIdentity()
    let panelType: PanelType = .rightSidebarTool
    let mode: RightSidebarMode

    @Published private(set) var focusFlashToken: Int = 0

    private weak var workspace: Workspace?

    init(workspace: Workspace, mode: RightSidebarMode) {
        self.id = UUID()
        self.mode = mode
        self.workspace = workspace
    }

    var displayTitle: String { mode.label }
    var displayIcon: String? { mode.symbolName }

    var isFocusedInWorkspace: Bool {
        workspace?.focusedPanelId == id
    }

    func reattach(to workspace: Workspace) {
        self.workspace = workspace
    }

    func close() {
        workspace = nil
    }

    func focus() {}

    func unfocus() {}

    func triggerFlash(reason: WorkspaceAttentionFlashReason) {
        _ = reason
        focusFlashToken += 1
    }
}

struct RightSidebarToolPanelView: View {
    @ObservedObject var panel: RightSidebarToolPanel
    let isFocused: Bool
    let isVisibleInUI: Bool
    let resolvedChromeBackgroundColor: NSColor
    let onRequestPanelFocus: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            Text(panel.mode.label)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: resolvedChromeBackgroundColor))
        .contentShape(Rectangle())
        .onTapGesture { onRequestPanelFocus() }
    }
}

struct RightSidebarToolFocusAnchor: NSViewRepresentable {
    let onViewChange: (RightSidebarToolFocusAnchorView?) -> Void

    func makeNSView(context: Context) -> RightSidebarToolFocusAnchorView {
        let view = RightSidebarToolFocusAnchorView()
        onViewChange(view)
        return view
    }

    func updateNSView(_ nsView: RightSidebarToolFocusAnchorView, context: Context) {
        onViewChange(nsView)
    }

    static func dismantleNSView(_ nsView: RightSidebarToolFocusAnchorView, coordinator: ()) {
        _ = nsView
    }
}

final class RightSidebarToolFocusAnchorView: NSView {
    override var acceptsFirstResponder: Bool { true }

    func ownsKeyboardFocus(_ responder: NSResponder) -> Bool {
        responder === self
    }
}
