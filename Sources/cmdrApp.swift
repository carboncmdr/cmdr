import CmdrExtensionKit
import AppKit
import CmdrAppKitSupportUI
import CmdrFoundation
import CmdrPanes
import CmdrSettings
import CmdrSettingsUI
import CmdrWorkspaces
import SwiftUI
import Observation
import Darwin
import Bonsplit
import UniformTypeIdentifiers
import CmdrTerminal
struct cmdrApp: App {
    /// App-owned settings graph, injected into each SwiftUI hosting root.
    private let settingsRuntime: SettingsRuntime
    @StateObject private var tabManager: TabManager
    @StateObject private var sidebarState: SidebarState
    @State private var keyboardShortcutSettingsObserver = KeyboardShortcutSettingsObserver.shared
    @AppStorage(AppearanceSettings.appearanceModeKey) private var appearanceMode = AppearanceSettings.defaultMode.rawValue
    @AppStorage(SocketControlSettings.appStorageKey) private var socketControlMode = SocketControlSettings.defaultMode.rawValue
    @State private var aboutWindowController: AboutWindowController?
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        LegacyIdentityMigration.runIfNeeded()
        CmdrBuiltinPlugins.register()
        let settingsCatalog = SettingCatalog()
        let configFileURL = CmdrConfigLocation().userConfigFile
        SocketControlPasswordStore.migrateLegacyApplicationSupportPasswordFileIfNeeded(fileManager: .default)
        let secretBaseDirectory = SocketControlPasswordStore.defaultPasswordFileURL(fileManager: .default)?
            .deletingLastPathComponent()
            ?? CmdrStateDirectory.url(homeDirectory: FileManager.default.homeDirectoryForCurrentUser)
        let secretStore = SecretFileStore(baseDirectory: secretBaseDirectory)
        let socketPasswordStore = SocketControlPasswordStore()
        let secretMigrationTimestamp: String = {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withYear, .withMonth, .withDay, .withTime]
            return formatter.string(from: Date())
                .replacingOccurrences(of: ":", with: "")
                .replacingOccurrences(of: "-", with: "")
        }()
        PlaintextSecretMigration.scrub(
            plaintextKeyPath: ["automation", "socketPassword"],
            configURL: configFileURL,
            loadCurrentSecret: { (try? socketPasswordStore.loadPassword()) ?? nil },
            saveSecret: { try socketPasswordStore.savePassword($0) },
            backupTimestamp: secretMigrationTimestamp
        )
        let sidebarState = SidebarState()
        RosettaNativeRelaunch.relaunchNativelyIfNeeded()
        CLIForwardingLaunchRouter.forwardToBundledCLIIfNeeded()
        StartupBreadcrumbLog.append("app.init.begin")
        UITestLaunchManifest.applyIfPresent()
        if SocketControlSettings.shouldBlockUntaggedDebugLaunch() {
            Self.terminateForMissingLaunchTag()
        }
        Self.configureGhosttyEnvironment()
        _ = KeyboardShortcutSettings.settingsFileStore
        LanguageSettingsStore(defaults: .standard, domainName: ProcessDefaultsDomain.name).reconcileLanguageOverrideAtLaunch()
        let settingsDefaultsStore = UserDefaultsSettingsStore(
            defaults: .standard,
            migrating: settingsCatalog.all
        )
        self.settingsRuntime = SettingsRuntime(
            catalog: settingsCatalog,
            userDefaultsStore: settingsDefaultsStore,
            jsonStore: JSONConfigStore(fileURL: configFileURL),
            secretStore: secretStore,
            errorLog: SettingsErrorLog(),
            shortcutDefaultResolver: Self.makeShortcutDefaultResolver()
        )
        let startupAppearance = AppearanceSettings.resolvedMode()
        Self.applyAppearance(startupAppearance, duringLaunch: true)
        let defaults = UserDefaults.standard
        CmdrExtensionSidebarSelection.clearStaleTemplatePreviewSelection(defaults: defaults)
        TerminalController.shared.prepareControlHandleRegistryForLaunch(defaults: defaults)
        let workspaceCustomizationStore = WorkspaceCustomizationStore(defaults: defaults)
        AppBundleIconPersistencePolicy.updateDisableDefault(
            defaults: defaults,
            launchArguments: ProcessInfo.processInfo.arguments
        )
        KeyboardShortcutSettings.settingsFileStore.applyDeferredManagedDefaultSideEffects()
        let tabManager = TabManager(workspaceCustomizationStore: workspaceCustomizationStore)
        _tabManager = StateObject(wrappedValue: tabManager)
        _sidebarState = StateObject(wrappedValue: sidebarState)
        if let stored = defaults.string(forKey: SocketControlSettings.appStorageKey) {
            let migrated = SocketControlSettings.migrateMode(stored)
            if migrated.rawValue != stored {
                defaults.set(migrated.rawValue, forKey: SocketControlSettings.appStorageKey)
            }
        }
        appDelegate.configure(
            tabManager: tabManager,
            sidebarState: sidebarState,
            settingsRuntime: settingsRuntime
        )
        StartupBreadcrumbLog.append("app.init.delegate.configured")
    }

    private static func makeShortcutDefaultResolver() -> CmdrSettings.ShortcutDefaultResolver {
        CmdrSettings.ShortcutDefaultResolver { action in
            guard let mode = RightSidebarMode.allCases.first(where: {
                $0.shortcutAction?.rawValue == action.rawValue
            }) else { return .useBuiltIn }
            guard let digit = RightSidebarMode.positionalDigit(for: mode) else {
                return .stroke(nil)
            }
            return .stroke(CmdrSettings.ShortcutStroke(key: String(digit), control: true))
        }
    }

    private static func terminateForMissingLaunchTag() -> Never {
        let message = "error: refusing to launch untagged cmdr DEV; start with ./scripts/reload.sh --tag <name> (or set CMDR_TAG for test harnesses)"
        fputs("\(message)\n", stderr)
        fflush(stderr)
        NSLog("%@", message)
        Darwin.exit(64)
    }

    private static func configureGhosttyEnvironment() {
        let fileManager = FileManager.default
        let currentResourcesDir = getenv("GHOSTTY_RESOURCES_DIR").flatMap { String(cString: $0) }
        if let resolvedResourcesDir = resolvedGhosttyResourcesDirectory(
            currentValue: currentResourcesDir,
            bundleResourceURL: Bundle.main.resourceURL,
            fileManager: fileManager
        ) {
            setenv("GHOSTTY_RESOURCES_DIR", resolvedResourcesDir, 1)
        }
        if getenv("TERMINFO") == nil,
           let terminfoURL = Bundle.main.resourceURL?.appendingPathComponent("terminfo"),
           fileManager.fileExists(atPath: terminfoURL.path) {
            setenv("TERMINFO", terminfoURL.path, 1)
        }
        if getenv("TERM") == nil { setenv("TERM", TerminalSurface.managedTerminalType, 1) }
        if getenv("COLORTERM") == nil { setenv("COLORTERM", TerminalSurface.managedColorTerm, 1) }
        if getenv("TERM_PROGRAM") == nil { setenv("TERM_PROGRAM", TerminalSurface.managedTerminalProgram, 1) }
        if let resourcesDir = getenv("GHOSTTY_RESOURCES_DIR").flatMap({ String(cString: $0) }) {
            let resourcesURL = URL(fileURLWithPath: resourcesDir)
            let resourcesParent = resourcesURL.deletingLastPathComponent()
            prependEnvPathIfMissing("XDG_DATA_DIRS", path: resourcesParent.path, defaultValue: "/usr/local/share:/usr/share")
            prependEnvPathIfMissing("MANPATH", path: resourcesParent.appendingPathComponent("man").path)
        }
    }

    static func resolvedGhosttyResourcesDirectory(
        currentValue: String?,
        bundleResourceURL: URL?,
        ghosttyAppResources: String = "/Applications/Ghostty.app/Contents/Resources/ghostty",
        fileManager: FileManager = .default
    ) -> String? {
        let bundledGhosttyURL = bundleResourceURL?.appendingPathComponent("ghostty")
        if let bundledGhosttyURL,
           fileManager.fileExists(atPath: bundledGhosttyURL.path),
           fileManager.fileExists(atPath: bundledGhosttyURL.appendingPathComponent("themes").path) {
            return bundledGhosttyURL.path
        }
        if let currentValue = currentValue?.trimmingCharacters(in: .whitespacesAndNewlines),
           !currentValue.isEmpty,
           fileManager.fileExists(atPath: currentValue) {
            return currentValue
        }
        if fileManager.fileExists(atPath: ghosttyAppResources) {
            return ghosttyAppResources
        }
        if let bundledGhosttyURL, fileManager.fileExists(atPath: bundledGhosttyURL.path) {
            return bundledGhosttyURL.path
        }
        return nil
    }

    private static func prependEnvPathIfMissing(_ key: String, path: String, defaultValue: String? = nil) {
        if path.isEmpty { return }
        var current = getenv(key).flatMap { String(cString: $0) } ?? ""
        if current.isEmpty, let defaultValue { current = defaultValue }
        if current.split(separator: ":").contains(Substring(path)) { return }
        let updated = current.isEmpty ? path : "\(path):\(current)"
        setenv(key, updated, 1)
    }

    var body: some Scene {
        WindowGroup {
            MainWindowBootstrapView()
                .settingsRuntime(settingsRuntime)
                .cmdrFontMagnificationEnvironment()
                .cmdrAppearanceColorScheme(appearanceMode)
                .onAppear {
                    bootstrapMainWindowScene()
                }
                .onChange(of: appearanceMode) { _ in
                    applyAppearance()
                }
                .onChange(of: socketControlMode) { _ in
                    updateSocketController()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .appSettings) {
                splitCommandButton(title: String(localized: "menu.app.settings", defaultValue: "Settings…"), shortcut: menuShortcut(for: .openSettings)) {
                    appDelegate.openPreferencesWindow(debugSource: "menu.cmdComma")
                }
                Button(String(localized: "menu.app.openCmdrSettingsFile", defaultValue: "Open cmdr.json")) {
                    openCmdrSettingsFileInEditor()
                }
                Button(String(localized: "menu.app.ghosttySettings", defaultValue: "Ghostty Settings…")) {
                    GhosttyApp.shared.openConfigurationInTextEdit()
                }
                splitCommandButton(title: String(localized: "menu.app.reloadConfiguration", defaultValue: "Reload Configuration"), shortcut: menuShortcut(for: .reloadConfiguration)) {
                    dispatchReloadConfigurationMenuCommand()
                }
                Divider()
                splitCommandButton(title: String(localized: "menu.app.lockScreen", defaultValue: "Lock Screen"), shortcut: menuShortcut(for: .lockScreen)) {
                    appDelegate.lockScreenNow()
                }
            }

            CommandGroup(replacing: .appInfo) {
                Button(String(localized: "menu.app.about", defaultValue: "About Cmdr")) {
                    showAboutPanel()
                }
            }

            CommandGroup(replacing: .appTermination) {
                splitCommandButton(title: String(localized: "menu.quitCmdr", defaultValue: "Quit cmdr"), shortcut: menuShortcut(for: .quit)) {
                    AppDelegate.requestApplicationTermination()
                }
            }

            CommandGroup(replacing: .newItem) {
                splitCommandButton(title: String(localized: "menu.file.newWindow", defaultValue: "New Window"), shortcut: menuShortcut(for: .newWindow)) {
                    appDelegate.openNewMainWindow(nil)
                }
                splitCommandButton(title: String(localized: "menu.file.newWorkspace", defaultValue: "New Workspace"), shortcut: menuShortcut(for: .newTab)) {
                    if let appDelegate = AppDelegate.shared {
                        appDelegate.performNewWorkspaceAction(
                            tabManager: activeTabManager,
                            debugSource: "menu.newWorkspace",
                            localOnly: true
                        )
                    } else {
                        activeTabManager.addWorkspaceIfActive()
                    }
                }
                splitCommandButton(title: String(localized: "menu.file.openFolder", defaultValue: "Open Folder…"), shortcut: menuShortcut(for: .openFolder)) {
                    AppDelegate.shared?.showOpenFolderPanel()
                }
            }

            CommandGroup(after: .newItem) {
                splitCommandButton(title: String(localized: "menu.file.closeTab", defaultValue: "Close Tab"), shortcut: menuShortcut(for: .closeTab)) {
                    closePanelOrWindow()
                }
                splitCommandButton(title: String(localized: "menu.file.closeOtherTabs", defaultValue: "Close Other Tabs in Pane"), shortcut: menuShortcut(for: .closeOtherTabsInPane)) {
                    closeOtherTabsInFocusedPane()
                }
                .disabled(!activeTabManager.canCloseOtherTabsInFocusedPane())
                splitCommandButton(title: String(localized: "menu.file.closeWorkspace", defaultValue: "Close Workspace"), shortcut: menuShortcut(for: .closeWorkspace)) {
                    closeTabOrWindow()
                }
            }

            CommandGroup(after: .textEditing) {
                Menu(String(localized: "menu.find.title", defaultValue: "Find")) {
                    splitCommandButton(title: String(localized: "menu.find.find", defaultValue: "Find…"), shortcut: menuShortcut(for: .find)) {
                        _ = AppDelegate.shared?.performFindShortcutInActiveMainWindow(
                            preferredWindow: NSApp.keyWindow ?? NSApp.mainWindow
                        )
                    }
                    splitCommandButton(title: String(localized: "menu.find.findNext", defaultValue: "Find Next"), shortcut: menuShortcut(for: .findNext)) {
                        activeTabManager.findNext()
                    }
                    splitCommandButton(title: String(localized: "menu.find.findPrevious", defaultValue: "Find Previous"), shortcut: menuShortcut(for: .findPrevious)) {
                        activeTabManager.findPrevious()
                    }
                    splitCommandButton(title: String(localized: "menu.find.hideFindBar", defaultValue: "Hide Find Bar"), shortcut: menuShortcut(for: .hideFind)) {
                        activeTabManager.hideFind()
                    }
                    .disabled(!activeTabManager.isFindVisible)
                }
            }

            windowAndViewCommands
        }

        Window(String(localized: "settings.config.windowTitle", defaultValue: "Config"), id: ConfigSettingsView.windowID) {
            ConfigSettingsView()
                .settingsRuntime(settingsRuntime)
                .cmdrFontMagnificationEnvironment()
                .cmdrAppearanceColorScheme(appearanceMode)
        }
    }

    @CommandsBuilder
    private var windowAndViewCommands: some Commands {
        helpCommands
        CommandGroup(after: .toolbar) {
            splitCommandButton(
                title: String(localized: "menu.view.toggleLeftSidebar", defaultValue: "Toggle Left Sidebar"),
                shortcut: menuShortcut(for: .toggleSidebar)
            ) {
                if SettingsWindowPresenter.handleSidebarToggleIfSettingsWindowIsKey(keyWindow: NSApp.keyWindow) { return }
                if AppDelegate.shared?.toggleSidebarInActiveMainWindow() != true {
                    sidebarState.toggle()
                }
            }
            surfaceNavigationCommandButtons()
            splitCommandButton(title: String(localized: "menu.view.nextWorkspace", defaultValue: "Next Workspace"), shortcut: menuShortcut(for: .nextSidebarTab)) {
                activeTabManager.selectNextTab()
            }
            splitCommandButton(title: String(localized: "menu.view.previousWorkspace", defaultValue: "Previous Workspace"), shortcut: menuShortcut(for: .prevSidebarTab)) {
                activeTabManager.selectPreviousTab()
            }
            splitCommandButton(title: String(localized: "menu.view.splitRight", defaultValue: "Split Right"), shortcut: menuShortcut(for: .splitRight)) {
                performSplitFromMenu(direction: .right)
            }
            splitCommandButton(title: String(localized: "menu.view.splitDown", defaultValue: "Split Down"), shortcut: menuShortcut(for: .splitDown)) {
                performSplitFromMenu(direction: .down)
            }
            equalizeSplitsCommandButton()
            paneSizingCommandButtons()
        }
    }

    private func showAboutPanel() {
        if aboutWindowController == nil {
            aboutWindowController = AboutWindowController(
                acknowledgments: AcknowledgmentsWindowController(),
                prepareWindow: { [appDelegate] window in appDelegate.applyWindowDecorations(to: window) },
                prepareTitlebar: { [appDelegate] window in
                    appDelegate.aboutTitlebarDebugStore.applyCurrentOptions(to: window, for: .about)
                }
            )
        }
        aboutWindowController?.show()
    }

    private func applyAppearance() {
        let mode = AppearanceSettings.applyStoredMode(
            rawValue: appearanceMode,
            source: "cmdrApp.appearanceModeChanged"
        )
        if appearanceMode != mode.rawValue {
            appearanceMode = mode.rawValue
        }
    }

    private static func applyAppearance(_ mode: AppearanceMode, duringLaunch: Bool = false) {
        AppearanceSettings.applyLiveMode(
            mode,
            source: duringLaunch ? "cmdrApp.launch" : "cmdrApp.applyAppearance",
            duringLaunch: duringLaunch,
            synchronizeTerminalTheme: !duringLaunch
        )
    }

    private func updateSocketController() {
        appDelegate.reconcileSocketListenerConfiguration(
            source: "settings.automation.socketControlMode.appStorage"
        )
    }

    private func bootstrapMainWindowScene() {
        appDelegate.adoptInitialMainWindowBootstrapManager(tabManager)
        appDelegate.scheduleInitialMainWindowBootstrap(debugSource: "swiftUIBootstrap")
        appDelegate.installReloadConfigurationMenuItemAction()
        applyAppearance()
    }

    func menuShortcut(for action: KeyboardShortcutSettings.Action) -> StoredShortcut {
        let _ = keyboardShortcutSettingsObserver.revision
        return KeyboardShortcutSettings.menuShortcut(for: action)
    }

    var activeTabManager: TabManager {
        AppDelegate.shared?.activeTabManagerForCommands(
            preferredWindow: NSApp.keyWindow ?? NSApp.mainWindow
        ) ?? tabManager
    }

    private func performSplitFromMenu(direction: SplitDirection) {
        if AppDelegate.shared?.performSplitShortcut(direction: direction) == true {
            return
        }
        tabManager.createSplit(direction: direction)
    }

    @ViewBuilder
    func splitCommandButton(title: String, shortcut: StoredShortcut, action: @escaping () -> Void) -> some View {
        if let key = shortcut.keyEquivalent {
            Button(title, action: action)
                .keyboardShortcut(key, modifiers: shortcut.eventModifiers)
        } else {
            Button(title, action: action)
        }
    }

    private func dispatchReloadConfigurationMenuCommand() {
        NSApp.sendAction(
            #selector(AppDelegate.reloadConfigurationMenuItem(_:)),
            to: appDelegate,
            from: nil
        )
    }

    private func closePanelOrWindow() {
        let window = NSApp.keyWindow ?? NSApp.mainWindow
        if let window, cmdrWindowShouldOwnCloseShortcut(window) { window.performClose(nil); return }
        activeTabManager.closeCurrentPanelWithConfirmation()
    }

    private func closeOtherTabsInFocusedPane() {
        activeTabManager.closeOtherTabsInFocusedPaneWithConfirmation()
    }

    private func closeTabOrWindow() {
        activeTabManager.closeCurrentTabWithConfirmation()
    }

    private func showNotificationsPopover() {
        AppDelegate.shared?.toggleNotificationsPopover(animated: false)
    }
}

private struct MainWindowBootstrapView: View {
    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .background(WindowAccessor { window in
                window.identifier = NSUserInterfaceItemIdentifier("cmdr.bootstrap")
                window.isRestorable = false
                window.orderOut(nil)
                let windowIdentifier = ObjectIdentifier(window)
                Task { @MainActor in
                    guard let window = NSApp.windows.first(where: { ObjectIdentifier($0) == windowIdentifier }) else {
                        return
                    }
                    window.orderOut(nil)
                    window.close()
                }
            })
    }
}
private let cmdrAuxiliaryWindowIdentifiers: Set<String> = [
    "cmdr.newMachine",
    "cmdr.settings",
    "cmdr.about",
    "cmdr.cloud.welcome",
    "cmdr.licenses",
    "cmdr.browser-popup",
    "cmdr.browserProfilePopoverDebug",
    "cmdr.configEditor",
    "cmdr.computerUse.onboarding",
    "cmdr.defaultTerminalRegistrationError",
    "cmdr.featureFlags",
    "cmdr.feedButtonStyleDebug",
    "cmdr.feedPreview",
    "cmdr.feedTextEditorDebug",
    "cmdr.fileExplorerStyleDebug",
    "cmdr.folderDragIcon",
    "cmdr.pdfPreviewChromeDebug",
    "cmdr.proBadgeDebug",
    "cmdr.recentlyClosedHistory",
    "cmdr.tabBarBackdropLab",
    "cmdr.taskManager",
    "cmdr.aboutTitlebarDebug",
    "cmdr.debugWindowControls",
    "cmdr.browserImportHintDebug",
    "cmdr.extensionSidebarInspector",
    "cmdr.sidebarDebug",
    "cmdr.menubarDebug",
    "cmdr.spinnerGallery",
    "cmdr.cloudTreeStyleGallery",
    "cmdr.cloudSidebarDebugLab",
    "cmdr.backgroundDebug",
    "cmdr.startupAppearanceDebug",
    "cmdr.bonsplitTabBarDebug",
    "cmdr.titlebarLayoutDebug",
    "cmux.devWindowDisplay",
    "cmdr.mobilePairingWindow",
    "cmdr.sidebarFooterIconBalanceDebug",
    "cmdr.cloudPaneCreationFailure.card",
    "cmdr.cloudCreateTeam",
    "cmdr.sudo.approval",
]

/// Returns whether the given window should handle the standard close shortcut
/// as a standalone auxiliary window instead of routing it through workspace or
/// panel-close behavior.
func cmdrWindowShouldOwnCloseShortcut(_ window: NSWindow?) -> Bool {
    guard let identifier = window?.identifier?.rawValue else { return false }
    return cmdrAuxiliaryWindowIdentifiers.contains(identifier)
}

final class SidebarFooterIconBalanceDebugWindowController: ReleasingWindowController {
    private weak var decorator: (any WindowDecorating)?

    init(decorator: (any WindowDecorating)?) {
        self.decorator = decorator
        super.init()
    }

    override func makeWindow() -> NSWindow {
        let window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 720),
            styleMask: [.titled, .closable, .resizable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        window.title = String(
            localized: "debug.sidebarFooterIconBalance.title",
            defaultValue: "Footer Icon Balance Lab"
        )
        window.titleVisibility = .visible
        window.titlebarAppearsTransparent = false
        window.isMovableByWindowBackground = true
        window.identifier = NSUserInterfaceItemIdentifier("cmdr.sidebarFooterIconBalanceDebug")
        window.center()
        window.contentView = NSHostingView(rootView: SidebarFooterIconBalanceDebugView())
        decorator?.applyWindowDecorations(to: window)
        return window
    }

    func show() {
        showManagedWindow(activateApplication: true)
    }
}

private struct SidebarFooterHelpIconVariant: Identifiable {
    let id: String
    let pointSize: Double
    let weight: SidebarFooterHelpIconDebugWeight

    static let all: [SidebarFooterHelpIconVariant] =
        SidebarFooterHelpIconDebugWeight.allCases.flatMap { weight in
            [13.0, 14.0, 15.0, 16.0, 17.0].map { pointSize in
                SidebarFooterHelpIconVariant(
                    id: "\(Int(pointSize))-\(weight.rawValue)",
                    pointSize: pointSize,
                    weight: weight
                )
            }
        }
}

private enum SidebarFooterOpticalBalanceDebugSettings {
    static let blurRadiusKey = "debug.sidebarFooterIconBalance.blurRadius"
    static let showsCellGuidesKey = "debug.sidebarFooterIconBalance.showsCellGuides"
    static let defaultBlurRadius = 4.0
    static let defaultShowsCellGuides = true
}

private struct SidebarFooterIconBalanceDebugView: View {
    private static let columns = Array(
        repeating: GridItem(.flexible(minimum: 150), spacing: 10),
        count: 5
    )

    @AppStorage(SidebarFooterHelpIconDebugSettings.sizeKey)
    private var selectedPointSize = SidebarFooterHelpIconDebugSettings.defaultSize
    @AppStorage(SidebarFooterHelpIconDebugSettings.weightKey)
    private var selectedWeight = SidebarFooterHelpIconDebugSettings.defaultWeight.rawValue
    @AppStorage(SidebarFooterProfileIconDebugSettings.iconKey)
    private var selectedProfileIcon = SidebarFooterProfileIconDebugSettings.defaultIcon.rawValue
    @AppStorage(SidebarFooterProfileIconDebugSettings.sizeKey)
    private var profileIconSize = SidebarFooterProfileIconDebugSettings.defaultSize
    @AppStorage(SidebarFooterProfileDisplayDebugSettings.displayKey)
    private var selectedProfileDisplay = SidebarFooterProfileDisplayDebugSettings.defaultDisplay.rawValue
    @AppStorage(SidebarFooterMobileIconDebugSettings.sizeKey)
    private var mobileIconSize = SidebarFooterMobileIconDebugSettings.defaultSize
    @AppStorage(SidebarFooterHelpIconDebugSettings.iconKey)
    private var selectedHelpIcon = SidebarFooterHelpIconDebugSettings.defaultIcon.rawValue
    @AppStorage(SidebarFooterIconButtonDebugSettings.hoverOpacityKey)
    private var hoverOpacity = SidebarFooterIconButtonDebugSettings.defaultHoverOpacity
    @AppStorage(SidebarFooterOpticalBalanceDebugSettings.blurRadiusKey)
    private var blurRadius = SidebarFooterOpticalBalanceDebugSettings.defaultBlurRadius
    @AppStorage(SidebarFooterOpticalBalanceDebugSettings.showsCellGuidesKey)
    private var showsCellGuides = SidebarFooterOpticalBalanceDebugSettings.defaultShowsCellGuides

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SidebarFooterIconBalanceDebugHeader(
                    selectedPointSize: selectedPointSize,
                    selectedWeight: SidebarFooterHelpIconDebugWeight(rawValue: selectedWeight)
                        ?? SidebarFooterHelpIconDebugSettings.defaultWeight,
                    onReset: resetSelection
                )

                SidebarFooterIconChoiceControls(
                    profileDisplay: $selectedProfileDisplay,
                    profileIcon: $selectedProfileIcon,
                    helpIcon: $selectedHelpIcon
                )

                SidebarFooterIconSizeControls(
                    profileSize: $profileIconSize,
                    mobileSize: $mobileIconSize,
                    helpSize: $selectedPointSize
                )

                SidebarFooterOpticalBalanceStudy(
                    profileDisplay: selectedProfileDisplay,
                    profileSize: profileIconSize,
                    mobileSize: mobileIconSize,
                    helpSize: selectedPointSize,
                    helpWeight: SidebarFooterHelpIconDebugWeight(rawValue: selectedWeight)
                        ?? SidebarFooterHelpIconDebugSettings.defaultWeight,
                    blurRadius: $blurRadius,
                    showsCellGuides: $showsCellGuides
                )

                SidebarFooterIconBalanceControls(
                    hoverOpacity: $hoverOpacity,
                    profileDisplay: selectedProfileDisplay,
                    profileSize: profileIconSize,
                    mobileSize: mobileIconSize,
                    selectedPointSize: selectedPointSize,
                    selectedWeight: SidebarFooterHelpIconDebugWeight(rawValue: selectedWeight)
                        ?? SidebarFooterHelpIconDebugSettings.defaultWeight
                )

                LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 10) {
                    ForEach(SidebarFooterHelpIconVariant.all) { variant in
                        SidebarFooterIconBalanceVariantCard(
                            variant: variant,
                            profileDisplay: selectedProfileDisplay,
                            profileSize: profileIconSize,
                            mobileSize: mobileIconSize,
                            isSelected: selectedPointSize == variant.pointSize
                                && selectedWeight == variant.weight.rawValue,
                            onSelect: {
                                selectedPointSize = variant.pointSize
                                selectedWeight = variant.weight.rawValue
                            }
                        )
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .accessibilityIdentifier("SidebarFooterIconBalanceDebugView")
    }

    private func resetSelection() {
        selectedPointSize = SidebarFooterHelpIconDebugSettings.defaultSize
        selectedWeight = SidebarFooterHelpIconDebugSettings.defaultWeight.rawValue
        selectedProfileIcon = SidebarFooterProfileIconDebugSettings.defaultIcon.rawValue
        selectedProfileDisplay = SidebarFooterProfileDisplayDebugSettings.defaultDisplay.rawValue
        profileIconSize = SidebarFooterProfileIconDebugSettings.defaultSize
        mobileIconSize = SidebarFooterMobileIconDebugSettings.defaultSize
        selectedHelpIcon = SidebarFooterHelpIconDebugSettings.defaultIcon.rawValue
        hoverOpacity = SidebarFooterIconButtonDebugSettings.defaultHoverOpacity
        blurRadius = SidebarFooterOpticalBalanceDebugSettings.defaultBlurRadius
        showsCellGuides = SidebarFooterOpticalBalanceDebugSettings.defaultShowsCellGuides
    }
}

private struct SidebarFooterIconBalanceDebugHeader: View {
    let selectedPointSize: Double
    let selectedWeight: SidebarFooterHelpIconDebugWeight
    let onReset: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(
                    String(
                        localized: "debug.sidebarFooterIconBalance.title",
                        defaultValue: "Footer Icon Balance Lab"
                    )
                )
                .cmdrFont(.headline)
                Text(
                    String(
                        localized: "debug.sidebarFooterIconBalance.description",
                        defaultValue: "Tune each icon live, compare sharp and squint previews, then use the cards to explore Help weights."
                    )
                )
                .cmdrFont(size: 11)
                .foregroundStyle(.secondary)
                Text(
                    String(
                        localized: "debug.sidebarFooterIconBalance.referenceNote",
                        defaultValue: "Cell guides show geometric alignment; the squint preview compares optical weight."
                    )
                )
                .cmdrFont(size: 11)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 8) {
                Text(verbatim: "\(Int(selectedPointSize)) pt · \(selectedWeight.displayName)")
                    .cmdrFont(size: 11, weight: .semibold)
                Button(
                    String(
                        localized: "debug.sidebarFooterIconBalance.reset",
                        defaultValue: "Reset Selection"
                    ),
                    action: onReset
                )
            }
        }
    }
}

private struct SidebarFooterIconChoiceControls: View {
    @Binding var profileDisplay: String
    @Binding var profileIcon: String
    @Binding var helpIcon: String

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(
                    String(
                        localized: "debug.sidebarFooterIconBalance.profileDisplay",
                        defaultValue: "Profile display"
                    )
                )
                .cmdrFont(size: 11, weight: .semibold)
                Picker(
                    String(
                        localized: "debug.sidebarFooterIconBalance.profileDisplay",
                        defaultValue: "Profile display"
                    ),
                    selection: $profileDisplay
                ) {
                    ForEach(SidebarFooterProfileDisplayDebugChoice.allCases) { choice in
                        Text(choice.displayName)
                            .tag(choice.rawValue)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .accessibilityIdentifier("SidebarFooterProfileDisplayPicker")
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()
                .frame(height: 50)

            VStack(alignment: .leading, spacing: 6) {
                Text(
                    String(
                        localized: "debug.sidebarFooterIconBalance.profileIcon",
                        defaultValue: "Profile icon"
                    )
                )
                .cmdrFont(size: 11, weight: .semibold)
                Picker(
                    String(
                        localized: "debug.sidebarFooterIconBalance.profileIcon",
                        defaultValue: "Profile icon"
                    ),
                    selection: $profileIcon
                ) {
                    ForEach(SidebarFooterProfileIconDebugChoice.allCases) { choice in
                        Label {
                            Text(verbatim: choice.rawValue)
                        } icon: {
                            Image(systemName: choice.rawValue)
                        }
                        .tag(choice.rawValue)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .accessibilityIdentifier("SidebarFooterProfileIconPicker")
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()
                .frame(height: 50)

            VStack(alignment: .leading, spacing: 6) {
                Text(
                    String(
                        localized: "debug.sidebarFooterIconBalance.helpIcon",
                        defaultValue: "Help icon"
                    )
                )
                .cmdrFont(size: 11, weight: .semibold)
                Picker(
                    String(
                        localized: "debug.sidebarFooterIconBalance.helpIcon",
                        defaultValue: "Help icon"
                    ),
                    selection: $helpIcon
                ) {
                    ForEach(SidebarFooterHelpIconDebugChoice.allCases) { choice in
                        Label {
                            Text(verbatim: choice.rawValue)
                        } icon: {
                            Image(systemName: choice.rawValue)
                        }
                        .tag(choice.rawValue)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .accessibilityIdentifier("SidebarFooterHelpIconPicker")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        )
    }
}

private struct SidebarFooterIconSizeControls: View {
    @Binding var profileSize: Double
    @Binding var mobileSize: Double
    @Binding var helpSize: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(
                String(
                    localized: "debug.sidebarFooterIconBalance.iconSizes",
                    defaultValue: "Icon sizes"
                )
            )
            .cmdrFont(size: 11, weight: .semibold)

            SidebarFooterIconSizeSlider(
                title: String(
                    localized: "debug.sidebarFooterIconBalance.profileSize",
                    defaultValue: "Profile"
                ),
                value: $profileSize,
                range: 12...20,
                accessibilityIdentifier: "SidebarFooterProfileSizeSlider"
            )
            SidebarFooterIconSizeSlider(
                title: String(
                    localized: "debug.sidebarFooterIconBalance.mobileSize",
                    defaultValue: "Mobile"
                ),
                value: $mobileSize,
                range: 8...18,
                accessibilityIdentifier: "SidebarFooterMobileSizeSlider"
            )
            SidebarFooterIconSizeSlider(
                title: String(
                    localized: "debug.sidebarFooterIconBalance.helpSize",
                    defaultValue: "Help"
                ),
                value: $helpSize,
                range: 10...20,
                accessibilityIdentifier: "SidebarFooterHelpSizeSlider"
            )
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        )
    }
}

private struct SidebarFooterIconSizeSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let accessibilityIdentifier: String

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .cmdrFont(size: 11)
                .frame(width: 54, alignment: .leading)
            Slider(value: $value, in: range, step: 0.5)
                .accessibilityLabel(title)
                .accessibilityIdentifier(accessibilityIdentifier)
            Text(verbatim: String(format: "%.1f pt", value))
                .cmdrFont(size: 11, weight: .semibold)
                .monospacedDigit()
                .frame(width: 52, alignment: .trailing)
        }
    }
}

private struct SidebarFooterOpticalBalanceStudy: View {
    let profileDisplay: String
    let profileSize: Double
    let mobileSize: Double
    let helpSize: Double
    let helpWeight: SidebarFooterHelpIconDebugWeight
    @Binding var blurRadius: Double
    @Binding var showsCellGuides: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(
                String(
                    localized: "debug.sidebarFooterIconBalance.opticalBalance",
                    defaultValue: "Optical balance"
                )
            )
            .cmdrFont(size: 11, weight: .semibold)

            HStack(spacing: 10) {
                Text(
                    String(
                        localized: "debug.sidebarFooterIconBalance.squintRadius",
                        defaultValue: "Squint radius"
                    )
                )
                .cmdrFont(size: 11)
                Slider(value: $blurRadius, in: 0.5...4, step: 0.25)
                    .accessibilityIdentifier("SidebarFooterSquintRadiusSlider")
                Text(verbatim: String(format: "%.2f px", blurRadius))
                    .cmdrFont(size: 11, weight: .semibold)
                    .monospacedDigit()
                    .frame(width: 52, alignment: .trailing)
            }

            Toggle(
                String(
                    localized: "debug.sidebarFooterIconBalance.showCellGuides",
                    defaultValue: "Show 22 pt cell guides"
                ),
                isOn: $showsCellGuides
            )
            .toggleStyle(.checkbox)
            .cmdrFont(size: 11)

            Divider()

            SidebarFooterOpticalBalanceRow(
                title: String(
                    localized: "debug.sidebarFooterIconBalance.sharpPreview",
                    defaultValue: "Sharp"
                ),
                profileDisplay: profileDisplay,
                profileSize: profileSize,
                mobileSize: mobileSize,
                helpSize: helpSize,
                helpWeight: helpWeight,
                blurRadius: 0,
                showsCellGuides: showsCellGuides
            )
            SidebarFooterOpticalBalanceRow(
                title: String(
                    localized: "debug.sidebarFooterIconBalance.squintPreview",
                    defaultValue: "Squint"
                ),
                profileDisplay: profileDisplay,
                profileSize: profileSize,
                mobileSize: mobileSize,
                helpSize: helpSize,
                helpWeight: helpWeight,
                blurRadius: blurRadius,
                showsCellGuides: showsCellGuides
            )
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        )
        .accessibilityIdentifier("SidebarFooterOpticalBalanceStudy")
    }
}

private struct SidebarFooterOpticalBalanceRow: View {
    let title: String
    let profileDisplay: String
    let profileSize: Double
    let mobileSize: Double
    let helpSize: Double
    let helpWeight: SidebarFooterHelpIconDebugWeight
    let blurRadius: Double
    let showsCellGuides: Bool

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .cmdrFont(size: 11, weight: .semibold)
                .frame(width: 48, alignment: .leading)
            SidebarFooterIconBalanceStrip(
                profileDisplay: profileDisplay,
                profileSize: profileSize,
                mobileSize: mobileSize,
                helpSize: helpSize,
                helpWeight: helpWeight,
                blurRadius: blurRadius,
                showsCellGuides: showsCellGuides
            )
        }
    }
}

private struct SidebarFooterIconBalanceControls: View {
    @Binding var hoverOpacity: Double
    let profileDisplay: String
    let profileSize: Double
    let mobileSize: Double
    let selectedPointSize: Double
    let selectedWeight: SidebarFooterHelpIconDebugWeight

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(
                    String(
                        localized: "debug.sidebarFooterIconBalance.hoverIntensity",
                        defaultValue: "Hover intensity"
                    )
                )
                .cmdrFont(size: 11, weight: .semibold)
                Spacer(minLength: 0)
                Text(verbatim: "\(Int((hoverOpacity * 100).rounded()))%")
                    .cmdrFont(size: 11, weight: .semibold)
                    .monospacedDigit()
            }
            HStack(spacing: 10) {
                Slider(
                    value: $hoverOpacity,
                    in: 0...0.16,
                    step: 0.01
                ) {
                    Text(
                        String(
                            localized: "debug.sidebarFooterIconBalance.hoverIntensity",
                            defaultValue: "Hover intensity"
                        )
                    )
                }
                .accessibilityIdentifier("SidebarFooterIconBalanceHoverIntensitySlider")
                SidebarFooterHoverIntensityPreview(
                    profileDisplay: profileDisplay,
                    profileSize: profileSize,
                    mobileSize: mobileSize,
                    helpPointSize: selectedPointSize,
                    helpWeight: selectedWeight
                )
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        )
    }
}

private struct SidebarFooterHoverIntensityPreview: View {
    let profileDisplay: String
    let profileSize: Double
    let mobileSize: Double
    let helpPointSize: Double
    let helpWeight: SidebarFooterHelpIconDebugWeight

    private let accessibilityLabel = String(
        localized: "debug.sidebarFooterIconBalance.hoverPreview",
        defaultValue: "Hover preview"
    )

    var body: some View {
        HStack(spacing: 4) {
            Button(action: {}) {
                SidebarFooterProfileIconReference(
                    profileDisplay: profileDisplay,
                    size: profileSize
                )
            }
            .buttonStyle(SidebarFooterIconButtonStyle())
            .accessibilityLabel(accessibilityLabel)

            Button(action: {}) {
                CmdrSystemSymbolImage(systemName: "iphone", pointSize: CGFloat(mobileSize), weight: .medium, tint: Color(nsColor: .secondaryLabelColor))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(SidebarFooterIconButtonStyle())
            .accessibilityLabel(accessibilityLabel)

            Button(action: {}) {
                SidebarFooterHelpIcon(
                    pointSize: CGFloat(helpPointSize),
                    weight: helpWeight.fontWeight
                )
                .frame(width: 22, height: 22)
            }
            .buttonStyle(SidebarFooterIconButtonStyle())
            .accessibilityLabel(accessibilityLabel)
        }
        .safeHelp(accessibilityLabel)
        .accessibilityIdentifier("SidebarFooterHoverIntensityPreview")
    }
}

private struct SidebarFooterIconBalanceVariantCard: View {
    let variant: SidebarFooterHelpIconVariant
    let profileDisplay: String
    let profileSize: Double
    let mobileSize: Double
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    Text(verbatim: "\(Int(variant.pointSize)) pt · \(variant.weight.displayName)")
                        .cmdrFont(size: 10, weight: .semibold)
                }
                SidebarFooterIconBalanceStrip(
                    profileDisplay: profileDisplay,
                    profileSize: profileSize,
                    mobileSize: mobileSize,
                    helpSize: variant.pointSize,
                    helpWeight: variant.weight,
                    blurRadius: 0,
                    showsCellGuides: false
                )
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.accentColor.opacity(0.8) : Color(nsColor: .separatorColor), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("SidebarFooterIconBalanceVariant-\(variant.id)")
    }
}

private struct SidebarFooterIconBalanceStrip: View {
    let profileDisplay: String
    let profileSize: Double
    let mobileSize: Double
    let helpSize: Double
    let helpWeight: SidebarFooterHelpIconDebugWeight
    let blurRadius: Double
    let showsCellGuides: Bool

    var body: some View {
        HStack(spacing: 4) {
            SidebarFooterBalanceCell(showsGuide: showsCellGuides) {
                SidebarFooterProfileIconReference(
                    profileDisplay: profileDisplay,
                    size: profileSize
                )
                    .compositingGroup()
                    .blur(radius: CGFloat(blurRadius))
            }
            SidebarFooterBalanceCell(showsGuide: showsCellGuides) {
                SidebarFooterMobileIconReference(size: mobileSize)
                    .compositingGroup()
                    .blur(radius: CGFloat(blurRadius))
            }
            SidebarFooterBalanceCell(showsGuide: showsCellGuides) {
                SidebarFooterHelpIconReference(size: helpSize, weight: helpWeight)
                    .compositingGroup()
                    .blur(radius: CGFloat(blurRadius))
            }
            Text("PRO")
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .windowBackgroundColor))
        )
        .clipped()
    }
}

private struct SidebarFooterBalanceCell<Content: View>: View {
    let showsGuide: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .frame(width: 22, height: 22)
            .overlay {
                if showsGuide {
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(
                            Color.secondary.opacity(0.45),
                            style: StrokeStyle(lineWidth: 0.5, dash: [2, 2])
                        )
                }
            }
    }
}

private struct SidebarFooterProfileIconReference: View {
    let profileDisplay: String
    let size: Double

    var body: some View {
        let showsProfilePicture =
            SidebarFooterProfileDisplayDebugChoice(rawValue: profileDisplay) == .picture
        SidebarAccountAvatar(
            avatarURL: nil,
            displayName: "cmdr",
            email: "",
            isSignedIn: showsProfilePicture,
            size: showsProfilePicture
                ? SidebarFooterButtonMetrics.profilePictureSize
                : CGFloat(size)
        )
            .frame(width: 22, height: 22)
    }
}

private struct SidebarFooterMobileIconReference: View {
    let size: Double

    var body: some View {
        CmdrSystemSymbolImage(systemName: "iphone", pointSize: CGFloat(size), weight: .medium, tint: Color(nsColor: .secondaryLabelColor))
            .frame(width: 22, height: 22)
    }
}

private struct SidebarFooterHelpIconReference: View {
    let size: Double
    let weight: SidebarFooterHelpIconDebugWeight

    var body: some View {
        SidebarFooterHelpIcon(
            pointSize: CGFloat(size),
            weight: weight.fontWeight
        )
        .frame(width: 22, height: 22)
    }
}

enum AppIconMode: String, CaseIterable, Identifiable {
    case automatic
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .automatic: return String(localized: "appIcon.automatic", defaultValue: "Automatic")
        case .light: return String(localized: "appIcon.light", defaultValue: "Light")
        case .dark: return String(localized: "appIcon.dark", defaultValue: "Dark")
        }
    }

    var imageName: String? {
        switch self {
        case .automatic: return nil
        case .light: return "AppIconLight"
        case .dark: return "AppIconDark"
        }
    }
}

enum AppIconLaunchState {
    private static let lock = NSLock()
    private static var didFinishLaunching = false

    static func markDidFinishLaunching() {
        lock.lock()
        defer { lock.unlock() }
        didFinishLaunching = true
    }

    static func isApplicationFinishedLaunching() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let hasFinishedLaunching = didFinishLaunching
        return hasFinishedLaunching
    }
}

enum AppIconSettings {
    static let modeKey = "appIconMode"
    static let defaultMode: AppIconMode = .automatic
    private static let dockTileIconDidChangeNotification = Notification.Name("com.cmdrterm.appIconDidChange")
    private static var liveEnvironmentProvider: () -> Environment = { .live() }

    private static func isRunningUnderXCTest(_ env: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        if env["CMDR_TEST_PROCESS"] == "1" { return true }
        if env["XCTestConfigurationFilePath"] != nil { return true }
        if env["XCTestBundlePath"] != nil { return true }
        if env["XCTestSessionIdentifier"] != nil { return true }
        if env["XCInjectBundle"] != nil { return true }
        if env["XCInjectBundleInto"] != nil { return true }
        if env["DYLD_INSERT_LIBRARIES"]?.contains("libXCTest") == true { return true }
        if env.keys.contains(where: { $0.hasPrefix("CMDR_UI_TEST_") }) { return true }
        return false
    }

    struct Environment {
        let isApplicationFinishedLaunching: () -> Bool
        let imageForMode: (AppIconMode) -> NSImage?
        let setApplicationIconImage: (NSImage) -> Void
        let startAppearanceObservation: () -> Void
        let stopAppearanceObservation: () -> Void
        let notifyDockTilePlugin: () -> Void

        static func live() -> Self {
            Self(
                isApplicationFinishedLaunching: {
                    AppIconLaunchState.isApplicationFinishedLaunching()
                },
                imageForMode: { mode in
                    guard let imageName = mode.imageName else { return nil }
                    return NSImage(named: imageName)
                },
                setApplicationIconImage: { icon in
                    NSApplication.shared.applicationIconImage = icon
                },
                startAppearanceObservation: {
                    AppIconAppearanceObserver.shared.startObserving()
                },
                stopAppearanceObservation: {
                    AppIconAppearanceObserver.shared.stopObserving()
                },
                notifyDockTilePlugin: {
                    guard !AppIconSettings.isRunningUnderXCTest() else { return }
                    DistributedNotificationCenter.default().postNotificationName(
                        AppIconSettings.dockTileIconDidChangeNotification,
                        object: nil,
                        userInfo: nil,
                        deliverImmediately: true
                    )
                }
            )
        }
    }

    static func resolvedMode(defaults: UserDefaults = .standard) -> AppIconMode {
        guard let raw = defaults.string(forKey: modeKey),
              let mode = AppIconMode(rawValue: raw) else {
            return defaultMode
        }
        return mode
    }

    static func applyIcon(_ mode: AppIconMode, environment: Environment? = nil) {
        let environment = environment ?? liveEnvironmentProvider()
        // Tahoe can crash or wedge when app icon work runs during App.init(),
        // so leave settings replay to update defaults only and let AppDelegate
        // apply the resolved icon once didFinishLaunching begins.
        guard environment.isApplicationFinishedLaunching() else { return }

        switch mode {
        case .automatic:
            environment.startAppearanceObservation()
        case .light:
            environment.stopAppearanceObservation()
            guard let icon = environment.imageForMode(.light) else { return }
            environment.setApplicationIconImage(icon)
        case .dark:
            environment.stopAppearanceObservation()
            guard let icon = environment.imageForMode(.dark) else { return }
            environment.setApplicationIconImage(icon)
        }

        environment.notifyDockTilePlugin()
    }

    static func setLiveEnvironmentProviderForTesting(_ provider: @escaping () -> Environment) {
        liveEnvironmentProvider = provider
    }

    static func resetLiveEnvironmentProviderForTesting() {
        liveEnvironmentProvider = { .live() }
    }
}

final class AppIconAppearanceObserver: NSObject {
    struct Environment {
        let isApplicationFinishedLaunching: () -> Bool
        let startEffectiveAppearanceObservation: (@escaping () -> Void) -> EffectiveAppearanceObservation?
        let addDidFinishLaunchingObserver: (@escaping () -> Void) -> NSObjectProtocol
        let removeObserver: (NSObjectProtocol) -> Void
        let currentAppearanceIsDark: () -> Bool?
        let imageForName: (String) -> NSImage?
        let setApplicationIconImage: (NSImage) -> Void

        static func live() -> Self {
            Self(
                isApplicationFinishedLaunching: {
                    AppIconLaunchState.isApplicationFinishedLaunching()
                },
                startEffectiveAppearanceObservation: { handler in
                    guard let app = NSApp else { return nil }
                    return app.observe(\.effectiveAppearance, options: []) { _, _ in
                        DispatchQueue.main.async {
                            handler()
                        }
                    }
                },
                addDidFinishLaunchingObserver: { handler in
                    NotificationCenter.default.addObserver(
                        forName: NSApplication.didFinishLaunchingNotification,
                        object: nil,
                        queue: .main
                    ) { _ in
                        handler()
                    }
                },
                removeObserver: { observer in
                    NotificationCenter.default.removeObserver(observer)
                },
                currentAppearanceIsDark: {
                    guard let app = NSApp else { return nil }
                    return app.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                },
                imageForName: { imageName in
                    NSImage(named: imageName)
                },
                setApplicationIconImage: { icon in
                    NSApplication.shared.applicationIconImage = icon
                }
            )
        }
    }

    static let shared = AppIconAppearanceObserver()
    private let environment: Environment
    private var observation: EffectiveAppearanceObservation?
    private var launchObserver: NSObjectProtocol?
    private var hasDeferredStartPending = false
    private var lastAppliedImageName: String?

    init(environment: Environment = .live()) {
        self.environment = environment
        super.init()
    }
    func startObserving() {
        // Tahoe crashes if effectiveAppearance is touched during App.init(),
        // so defer the first automatic-icon apply until launch completes.
        if !environment.isApplicationFinishedLaunching() {
            deferStartUntilLaunchIfNeeded()
            return
        }

        cancelDeferredStart()
        applyIconForCurrentAppearance()
        guard observation == nil else { return }
        observation = environment.startEffectiveAppearanceObservation { [weak self] in
            guard let self, self.observation != nil else { return }
            self.applyIconForCurrentAppearance()
        }
    }

    func stopObserving() {
        observation?.invalidate()
        observation = nil
        lastAppliedImageName = nil
        cancelDeferredStart()
    }
    private func deferStartUntilLaunchIfNeeded() {
        hasDeferredStartPending = true
        guard launchObserver == nil else { return }
        launchObserver = environment.addDidFinishLaunchingObserver { [weak self] in
            guard let self, self.hasDeferredStartPending else { return }
            self.cancelDeferredStart()
            self.startObserving()
        }
    }

    private func cancelDeferredStart() {
        hasDeferredStartPending = false
        guard let launchObserver else { return }
        environment.removeObserver(launchObserver)
        self.launchObserver = nil
    }
    private func applyIconForCurrentAppearance() {
        guard environment.isApplicationFinishedLaunching() else { return }
        guard let isDark = environment.currentAppearanceIsDark() else { return }
        let imageName = isDark ? "AppIconDark" : "AppIconLight"
        guard imageName != lastAppliedImageName,
              let icon = environment.imageForName(imageName) else { return }
        environment.setApplicationIconImage(icon)
        lastAppliedImageName = imageName
    }
}

@MainActor
func openCmdrSettingsFileInEditor() {
    let url = KeyboardShortcutSettings.settingsFileStore.settingsFileURLForEditing()
    PreferredEditorService(defaults: .standard).open(url)
}
