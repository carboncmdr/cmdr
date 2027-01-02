import AppKit
import CmdrSettings
import CmdrTerminal

struct ShortcutEventFocusContext {
    /// The focused text file preview's editor owns the responder. Preview zoom
    /// and Canvas zoom routing use this narrow scope.
    let filePreviewTextEditorFocused: Bool
    /// Any file editor owns the responder. File-editor actions such as word
    /// wrap use it.
    let fileEditorFocused: Bool
    let simulatorFocused: Bool
    let simulatorTextEditorFocused: Bool
    let rightSidebarFocused: Bool
    /// The full context snapshot a ``ShortcutWhenClause`` evaluates against.
    let shortcutContext: ShortcutContext

    init(
        filePreviewTextEditorFocused: Bool,
        fileEditorFocused: Bool = false,
        simulatorFocused: Bool = false,
        simulatorTextEditorFocused: Bool = false,
        rightSidebarFocused: Bool,
        shortcutContext: ShortcutContext
    ) {
        self.filePreviewTextEditorFocused = filePreviewTextEditorFocused
        self.fileEditorFocused = fileEditorFocused || filePreviewTextEditorFocused
        self.simulatorFocused = simulatorFocused
        self.simulatorTextEditorFocused = simulatorTextEditorFocused
        self.rightSidebarFocused = rightSidebarFocused
        self.shortcutContext = shortcutContext
    }

    var allowsSimulatorShortcutRouting: Bool {
        simulatorFocused && !simulatorTextEditorFocused
    }

    /// Projects the runtime focus snapshot onto the atoms a
    /// ``ShortcutWhenClause`` evaluates against.
    var focusState: ShortcutFocusState {
        ShortcutFocusState(
            browser: false,
            markdown: false,
            sidebar: rightSidebarFocused,
            filePreviewTextEditor: filePreviewTextEditorFocused,
            simulator: simulatorFocused
        )
    }

    /// ``shortcutContext`` with any focused file editor projected onto the
    /// file-editor atom, so a file-editor action's `when` clause holds in
    /// editors outside a text file preview.
    var fileEditorShortcutContext: ShortcutContext {
        guard fileEditorFocused, !filePreviewTextEditorFocused else { return shortcutContext }
        var context = shortcutContext
        context.setBool(ShortcutFocusAtom.filePreviewTextEditorFocus.rawValue, true)
        context.setBool(ShortcutFocusAtom.terminalFocus.rawValue, false)
        return context
    }

    /// The context `action`'s `when` clause evaluates against: file-editor
    /// actions see every file editor, everything else the narrow preview scope.
    func whenClauseContext(for action: KeyboardShortcutSettings.Action) -> ShortcutContext {
        action.shortcutContext == .filePreviewTextEditor ? fileEditorShortcutContext : shortcutContext
    }
}

func shortcutResponderAcceptsTextEditing(_ responder: NSResponder) -> Bool {
    if let textView = responder as? NSTextView {
        return textView.isEditable || textView.isSelectable || textView.isFieldEditor
    }
    if let textField = responder as? NSTextField {
        return textField.isEditable || textField.isSelectable
    }
    return false
}

struct ShortcutEventFocusContextCache {
    let event: NSEvent
    let context: ShortcutEventFocusContext
}

/// The alternate-screen state read for one key event, so several actions whose
/// clauses name `terminalAlternateScreen` share a single viewport read.
struct ShortcutEventAlternateScreenCache {
    let event: NSEvent
    let isActive: Bool
}

extension AppDelegate {
    func shortcutEventFocusContext(_ event: NSEvent) -> ShortcutEventFocusContext {
        if let cache = shortcutEventFocusContextCache, cache.event === event {
            return cache.context
        }

        let shortcutWindow = shortcutResolvedEventWindow(event) ?? NSApp.keyWindow ?? NSApp.mainWindow
        let simulatorFocused = false
        let simulatorTextEditorFocused = false
        let fileEditorFocused = false
        let filePreviewTextEditorFocused = false
        let rightSidebarFocused = shortcutWindow.map {
            shouldRouteRightSidebarModeShortcut(in: $0)
        } ?? false
        let focusState = ShortcutFocusState(
            browser: false,
            markdown: false,
            sidebar: rightSidebarFocused,
            filePreviewTextEditor: filePreviewTextEditorFocused,
            simulator: simulatorFocused
        )
        let context = ShortcutEventFocusContext(
            filePreviewTextEditorFocused: filePreviewTextEditorFocused,
            fileEditorFocused: fileEditorFocused,
            simulatorFocused: simulatorFocused,
            simulatorTextEditorFocused: simulatorTextEditorFocused,
            rightSidebarFocused: rightSidebarFocused,
            shortcutContext: buildShortcutContext(focusState: focusState, window: shortcutWindow)
        )
        shortcutEventFocusContextCache = ShortcutEventFocusContextCache(event: event, context: context)
        return context
    }

    /// Builds the full ``ShortcutContext`` for a shortcut event: the focus atoms
    /// (via ``ShortcutFocusState/context``) plus the non-focus context keys read
    /// synchronously from the shortcut window's state. Called once per event (the
    /// result is cached in ``shortcutEventFocusContextCache``).
    private func buildShortcutContext(focusState: ShortcutFocusState, window: NSWindow?) -> ShortcutContext {
        var context = focusState.context
        context.setBool(
            ShortcutContextKnownKey.commandPaletteVisible.rawValue,
            window.map { isCommandPaletteEffectivelyVisible(for: $0) } ?? false
        )
        if let tabManager = shortcutContextTabManager(in: window) {
            context.setInt(ShortcutContextKnownKey.workspaceCount.rawValue, tabManager.tabs.count)
            if let workspace = tabManager.selectedWorkspace {
                context.setInt(ShortcutContextKnownKey.paneCount.rawValue, workspace.panels.count)
                context.setBool(ShortcutContextKnownKey.workspaceCanvasLayout.rawValue, workspace.layoutMode == .canvas)
                context.setBool(
                    ShortcutContextKnownKey.terminalFindVisible.rawValue,
                    workspace.focusedTerminalInputTarget()?.panel.searchState != nil
                )
            }
        }
        if let mode = window.flatMap({ keyboardFocusCoordinator(for: $0)?.activeRightSidebarMode }) {
            context.setString(ShortcutContextKnownKey.sidebarMode.rawValue, mode.rawValue)
        }
        return context
    }

    /// The ``TabManager`` driving the shortcut window, falling back to the app's
    /// current tab manager when the window is unknown.
    private func shortcutContextTabManager(in window: NSWindow?) -> TabManager? {
        if let context = shortcutMainWindowContext(in: window) {
            return context.tabManager
        }
        return tabManager
    }

    private func shortcutMainWindowContext(in window: NSWindow?) -> MainWindowContext? {
        guard let window else { return nil }
        return mainWindowContexts[ObjectIdentifier(window)] ??
            mainWindowContexts.values.first(where: { $0.window === window })
    }

    func clearShortcutEventFocusContextCache(for event: NSEvent) {
        if shortcutEventFocusContextCache?.event === event {
            shortcutEventFocusContextCache = nil
        }
        if shortcutEventAlternateScreenCache?.event === event {
            shortcutEventAlternateScreenCache = nil
        }
    }

    /// The context `action`'s `when` clause evaluates against for `event`.
    ///
    /// Adds `terminalAlternateScreen` only when `clause` reads it and the event
    /// could trigger `action`, because the value comes from serializing the
    /// focused terminal's viewport.
    func shortcutWhenClauseContext(
        for action: KeyboardShortcutSettings.Action,
        clause: ShortcutWhenClause,
        event: NSEvent
    ) -> ShortcutContext {
        var context = shortcutEventFocusContext(event).whenClauseContext(for: action)
        let key = ShortcutContextKnownKey.terminalAlternateScreen.rawValue
        guard clause.references(key: key) else { return context }
        let isActive = shortcutEventMayTriggerAction(event, action: action)
            && shortcutEventTerminalAlternateScreenActive(event)
        context.setBool(key, isActive)
        return context
    }

    /// A conservative pre-check for whether `event` could trigger `action`.
    private func shortcutEventMayTriggerAction(
        _ event: NSEvent,
        action: KeyboardShortcutSettings.Action
    ) -> Bool {
        guard event.type == .keyDown else { return true }
        let shortcut = KeyboardShortcutSettings.shortcut(for: action)
        guard !shortcut.isUnbound else { return false }
        let stroke: ShortcutStroke
        if let prefix = activeConfiguredShortcutChordPrefixForCurrentEvent {
            guard shortcut.firstStroke == prefix, let secondStroke = shortcut.secondStroke else {
                return false
            }
            stroke = secondStroke
        } else {
            stroke = shortcut.firstStroke
        }
        guard ShortcutStroke.normalizedModifierFlags(from: event.modifierFlags) == stroke.modifierFlags else {
            return false
        }
        if action.usesNumberedDigitMatching {
            return true
        }
        if event.keyCode == 48 {
            return true
        }
        return matchShortcutStroke(event: event, stroke: stroke)
    }

    /// Whether the terminal that would receive `event` is on the alternate
    /// screen. Memoized per event; `false` when no terminal owns the responder.
    private func shortcutEventTerminalAlternateScreenActive(_ event: NSEvent) -> Bool {
        if let cache = shortcutEventAlternateScreenCache, cache.event === event {
            return cache.isActive
        }
        let window = shortcutResolvedEventWindow(event) ?? NSApp.keyWindow ?? NSApp.mainWindow
        let terminalView = window?.firstResponder.cmdrTerminalFocusOwningGhosttyView()
        let isActive = terminalView?.terminalSurface?.isAlternateScreenActive() ?? false
        shortcutEventAlternateScreenCache = ShortcutEventAlternateScreenCache(event: event, isActive: isActive)
        return isActive
    }

    private func shortcutResolvedEventWindow(_ event: NSEvent) -> NSWindow? {
        if event.windowNumber > 0 {
            if let window = NSApp.window(withWindowNumber: event.windowNumber) {
                return window
            }
        }
        return event.window
    }
}
