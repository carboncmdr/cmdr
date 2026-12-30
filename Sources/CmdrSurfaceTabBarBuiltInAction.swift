import Bonsplit
import Foundation

enum CmdrSurfaceTabBarBuiltInAction: String, Codable, Sendable, CaseIterable, Hashable {
    case newWorkspace = "cmdr.newWorkspace"
    case newAgentChat = "cmdr.newAgentChat"
    case cloudVM = "cmdr.cloudvm"
    case newCloudWorkspace = "cmdr.newCloudWorkspace"
    case newCloudMachine = "cmdr.newCloudMachine"
    case mobileConnect = "cmdr.mobileconnect"
    case newTerminal = "cmdr.newTerminal"
    case newBrowser = "cmdr.newBrowser"
    case newSimulator = "cmdr.newSimulator"
    case splitRight = "cmdr.splitRight"
    case splitDown = "cmdr.splitDown"
    case copyWorkingDirectory = "cmdr.copyWorkingDirectory"
    case copyProjectRoot = "cmdr.copyProjectRoot"
    case copyScreen = "cmdr.copyScreen"

    init?(configID: String) {
        switch configID {
        case "cmdr.newWorkspace", "newWorkspace":
            self = .newWorkspace
        case "cmdr.newAgentChat", "cmdr.agentChat", "newAgentChat", "new-agent-chat", "agentChat":
            self = .newAgentChat
        case "cmdr.cloudvm", "cmdr.cloudVM", "cloudVM", "cloudvm",
             "cmdr.newCloudVM", "cmdr.newCloudVm", "newCloudVM", "newCloudVm",
             "cmdr.startCloudVM", "cmdr.startCloudVm", "startCloudVM", "startCloudVm":
            self = .cloudVM
        case "cmdr.newCloudWorkspace", "newCloudWorkspace":
            self = .newCloudWorkspace
        case "cmdr.newCloudMachine", "newCloudMachine":
            self = .newCloudMachine
        case "cmdr.mobileconnect", "cmdr.mobileConnect", "mobileConnect", "mobileconnect",
             "cmdr.connectPhone", "connectPhone":
            self = .mobileConnect
        case "cmdr.newTerminal", "newTerminal":
            self = .newTerminal
        case "cmdr.newBrowser", "newBrowser":
            self = .newBrowser
        case "cmdr.newSimulator", "newSimulator", "new-simulator", "simulator":
            self = .newSimulator
        case "cmdr.splitRight", "splitRight":
            self = .splitRight
        case "cmdr.splitDown", "splitDown":
            self = .splitDown
        case "cmdr.copyWorkingDirectory", "copyWorkingDirectory":
            self = .copyWorkingDirectory
        case "cmdr.copyProjectRoot", "copyProjectRoot":
            self = .copyProjectRoot
        case "cmdr.copyScreen", "copyScreen":
            self = .copyScreen
        default:
            return nil
        }
    }

    var configID: String {
        rawValue
    }

    var resolvedConfigMetadata: (title: String, keywords: [String]) {
        switch self {
        case .newWorkspace:
            return (String(localized: "command.newWorkspace.title", defaultValue: "New Workspace"), ["create", "new", "workspace"])
        case .newAgentChat:
            return (String(localized: "command.newAgentChat.title", defaultValue: "New agent chat"), ["create", "new", "agent", "chat", "browser", "codex", "claude"])
        case .cloudVM:
            return (String(localized: "command.cloudVM.title", defaultValue: "Open Base"), ["base", "cloud", "vm", "virtual", "machine", "remote"])
        case .newCloudWorkspace:
            return (String(localized: "command.newCloudWorkspace.title", defaultValue: "New Cloud Workspace"), ["new", "create", "cloud", "vm", "machine", "workspace", "remote"])
        case .newCloudMachine:
            return (String(localized: "command.newCloudMachine.title", defaultValue: "New Cloud Machine"), ["new", "create", "cloud", "vm", "machine", "workspace", "remote"])
        case .mobileConnect:
            return (
                String(localized: "command.mobileConnect.title", defaultValue: "Open Mobile Pairing"),
                ["tailscale", "iroh", "iphone", "ipad", "mobile", "phone", "pair", "connect", "qr"]
            )
        case .newTerminal:
            return (String(localized: "command.newTerminalTab.title", defaultValue: "New Terminal Tab"), ["new", "terminal", "tab", "surface"])
        case .newBrowser:
            return (String(localized: "command.newBrowserTab.title", defaultValue: "New Browser Tab"), ["new", "browser", "tab", "surface"])
        case .newSimulator:
            return (String(localized: "command.newSimulatorPane.title", defaultValue: "New Simulator Pane"), ["new", "simulator", "iphone", "ipad", "ios", "surface"])
        case .splitRight:
            return (String(localized: "command.terminalSplitRight.title", defaultValue: "Split Right"), ["terminal", "split", "right"])
        case .splitDown:
            return (String(localized: "command.terminalSplitDown.title", defaultValue: "Split Down"), ["terminal", "split", "down"])
        case .copyWorkingDirectory:
            return (String(localized: "command.copyWorkingDirectory.title", defaultValue: "Copy Working Directory"), ["copy", "clipboard", "path", "directory", "cwd", "pwd"])
        case .copyProjectRoot:
            return (String(localized: "command.copyProjectRoot.title", defaultValue: "Copy Project Root"), ["copy", "clipboard", "project", "git", "root", "repository", "path"])
        case .copyScreen:
            return (String(localized: "command.copyScreen.title", defaultValue: "Copy Visible Screen"), ["copy", "clipboard", "screen", "output", "terminal", "visible"])
        }
    }

    var defaultIcon: String {
        switch self {
        case .newWorkspace:
            return "plus.square"
        case .newAgentChat:
            return "message"
        case .cloudVM:
            return "cloud"
        case .newCloudWorkspace:
            return "cloud.fill"
        case .newCloudMachine:
            return "cloud"
        case .mobileConnect:
            return "iphone"
        case .newTerminal:
            return "terminal"
        case .newBrowser:
            return "globe"
        case .newSimulator:
            return "iphone.gen3"
        case .splitRight:
            return "square.split.2x1"
        case .splitDown:
            return "square.split.1x2"
        case .copyWorkingDirectory:
            return "doc.on.doc"
        case .copyProjectRoot:
            return "arrow.triangle.branch"
        case .copyScreen:
            return "text.viewfinder"
        }
    }

    var bonsplitAction: BonsplitConfiguration.SplitActionButton.Action? {
        switch self {
        case .newWorkspace, .newAgentChat, .cloudVM, .newCloudWorkspace, .newCloudMachine, .mobileConnect, .newSimulator,
             .copyWorkingDirectory, .copyProjectRoot, .copyScreen:
            return nil
        case .newTerminal:
            return .newTerminal
        case .newBrowser:
            return .newBrowser
        case .splitRight:
            return .splitRight
        case .splitDown:
            return .splitDown
        }
    }
}

extension CmdrSurfaceTabBarBuiltInAction {
    /// The user-editable shortcut that triggers the same behavior as this
    /// built-in action. Menus that list built-in actions read the live
    /// `KeyboardShortcutSettings` value through this mapping, so a rebind or
    /// an unbind in Settings or `cmdr.json` shows up the next time the menu
    /// opens. Actions with no cmdr-owned shortcut return nil.
    var shortcutAction: KeyboardShortcutSettings.Action? {
        switch self {
        case .newWorkspace: return .newTab
        case .newCloudWorkspace: return .newCloudWorkspace
        case .newCloudMachine: return .newCloudMachine
        case .newTerminal: return .newSurface
        case .newBrowser: return .openBrowser
        case .splitRight: return .splitRight
        case .splitDown: return .splitDown
        case .newAgentChat, .cloudVM, .mobileConnect, .newSimulator,
             .copyWorkingDirectory, .copyProjectRoot, .copyScreen: return nil
        }
    }

}
