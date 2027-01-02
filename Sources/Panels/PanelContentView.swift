import CmdrFoundation
import SwiftUI
import Foundation
import Bonsplit
import AppKit
import CmdrAppKitSupportUI

/// View that renders the appropriate panel view based on panel type
struct PanelContentView: View {
    let panel: any Panel
    let workspaceId: UUID
    let paneId: PaneID
    let isFocused: Bool
    let isSelectedInPane: Bool
    let isVisibleInUI: Bool
    let allowsPointerInput: Bool
    var pointerEntryEventFilter: (@MainActor (NSEvent) -> Bool)? = nil
    let portalPriority: Int
    let isSplit: Bool
    let appearance: PanelAppearance
    let windowAppearance: WindowAppearanceSnapshot
    let customSidebarTabManager: TabManager?
    let hasUnreadNotification: Bool
    let terminalAgentContext: String
    /// Appearance inherited from the host before this view injects the
    /// surface-resolved scheme for its rendered panel subtree. Browser WebKit
    /// system theming may observe this value; browser chrome must not.
    @Environment(\.colorScheme) private var inheritedColorScheme
    /// Explicit browser pane-ownership signal for hosts whose panels live outside
    /// the main `Workspace` tree (the Dock). `nil` keeps the main-area behavior.
    var paneOwnershipOverride: Bool? = nil
    /// Live terminal pane ownership. Portal callbacks invoke this again instead
    /// of trusting the SwiftUI snapshot captured before a cross-container move.
    var terminalPaneOwnershipResolver: (@MainActor () -> Bool)? = nil
    let onFocus: () -> Void
    let onRequestPanelFocus: () -> Void
    let onResumeAgentHibernation: () -> Void
    let onAutoResumeAgentHibernation: () -> Void
    let onTriggerFlash: () -> Void
    /// Owner action used to materialize a deferred browser after its host reports visibility.
    let onRequestDeferredBrowserMaterialization: () -> Void

    var body: some View {
        renderedPanel
            .environment(\.colorScheme, windowAppearance.resolvedColorScheme)
            .overlay {
                paneDropTargetOverlay
            }
    }

    @ViewBuilder
    private var renderedPanel: some View {
        switch panel.panelType {
        case .terminal:
            if let terminalPanel = panel as? TerminalPanel {
                TerminalPanelView(
                    panel: terminalPanel,
                    paneId: paneId,
                    isFocused: isFocused,
                    isVisibleInUI: isVisibleInUI,
                    portalPaneOwnershipResolver: terminalPaneOwnershipResolver,
                    portalPriority: portalPriority,
                    isSplit: isSplit,
                    appearance: appearance,
                    hasUnreadNotification: hasUnreadNotification,
                    terminalAgentContext: terminalAgentContext,
                    onFocus: onFocus,
                    onResumeAgentHibernation: onResumeAgentHibernation,
                    onAutoResumeAgentHibernation: onAutoResumeAgentHibernation,
                    onTriggerFlash: onTriggerFlash
                )
            } else {
                TerminalPanelUnavailableView(appearance: appearance)
            }
        case .rightSidebarTool:
            if let rightSidebarToolPanel = panel as? RightSidebarToolPanel {
                RightSidebarToolPanelView(
                    panel: rightSidebarToolPanel,
                    isFocused: isFocused,
                    isVisibleInUI: isVisibleInUI,
                    resolvedChromeBackgroundColor: windowAppearance.resolvedChromeBackgroundColor,
                    onRequestPanelFocus: onRequestPanelFocus
                )
            } else {
                TerminalPanelUnavailableView(appearance: appearance)
            }
        case .extensionBrowser:
            if let extensionBrowserPanel = panel as? CMDRSidebarExtensionBrowserPanel {
                CMDRSidebarExtensionBrowserPanelView(
                    panel: extensionBrowserPanel,
                    onRequestPanelFocus: onRequestPanelFocus
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TerminalPanelUnavailableView(appearance: appearance)
            }
        case .browser, .markdown, .filePreview, .customSidebar, .simulator,
             .agentSession, .project, .workspaceTodo, .coderouterGuide,
             .notifications, .cloudVMLoading, .mobilePairing, .accountSignIn,
             .cloudVPNSetup:
            // These panel kinds belonged to features removed from the core
            // build. Old session snapshots may still reference them, so show
            // the unavailable placeholder instead of dropping the view tree.
            TerminalPanelUnavailableView(appearance: appearance)
        }
    }

    @ViewBuilder
    private var paneDropTargetOverlay: some View {
        if shouldInstallPaneDropTarget {
            PaneDropTargetRepresentable(dropContext: PaneDropContext(
                workspaceId: workspaceId,
                panelId: panel.id,
                paneId: paneId
            ))
        }
    }

    private var shouldInstallPaneDropTarget: Bool {
        guard isVisibleInUI else { return false }
        switch panel.panelType {
        case .markdown, .filePreview, .rightSidebarTool, .customSidebar, .simulator, .agentSession, .project, .extensionBrowser, .workspaceTodo, .coderouterGuide, .notifications, .cloudVMLoading, .mobilePairing, .accountSignIn, .cloudVPNSetup:
            return true
        case .terminal, .browser:
            return false
        }
    }
}



struct PanelFilePathHeader<TrailingContent: View>: View {
    let iconSystemName: String
    let filePath: String
    let foregroundColor: NSColor
    @ViewBuilder let trailingContent: () -> TrailingContent

    var body: some View {
        HStack(spacing: 8) {
            CmdrSystemSymbolImage(
                systemName: iconSystemName,
                pointSize: RightSidebarChromeMetrics.contentIconFrameSize,
                tint: .secondary
            )
            .frame(width: RightSidebarChromeMetrics.contentIconFrameSize)
            Text(filePath)
                .cmdrFont(size: 11, design: .monospaced)
                .foregroundStyle(Color(nsColor: foregroundColor).opacity(0.68))
                .lineLimit(1)
                .truncationMode(.middle)
                .copyOnlyTextSelection(for: filePath)
            Spacer(minLength: 8)
            trailingContent()
        }
        .padding(.horizontal, RightSidebarChromeMetrics.contentIconLeadingPadding)
        .frame(height: RightSidebarChromeMetrics.secondaryBarHeight)
        .background(Color.clear)
    }
}

struct PanelHeaderIconButton: View {
    let systemName: String
    let label: String
    var isDisabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            PanelHeaderIconGlyph(systemName: systemName)
        }
        .buttonStyle(.plain)
        .foregroundColor(.secondary)
        .disabled(isDisabled)
        .help(label)
        .accessibilityLabel(label)
    }
}

struct PanelHeaderIconGlyph: View {
    let systemName: String

    var body: some View {
        CmdrSystemSymbolImage(
            systemName: systemName,
            pointSize: RightSidebarChromeMetrics.headerIconSize,
            tint: .secondary
        )
        .frame(
            width: RightSidebarChromeMetrics.headerControlSize,
            height: RightSidebarChromeMetrics.headerControlSize,
            alignment: .center
        )
            .contentShape(Rectangle())
    }
}
