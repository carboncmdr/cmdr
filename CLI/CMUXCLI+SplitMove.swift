import Foundation

extension CMUXCLI {
    /// `cmux split-move` 的选项（语义照搬 `~/.pi/agent/patch/split-move/move.sh`）。
    struct SplitMoveOptions: Equatable {
        /// 目标方向，默认 right。
        var direction: String = "right"
        /// 去空白后的 surface 引用；为空时解析阶段已报错。
        var surface: String = ""
        /// 用于解析引用 / 校验布局的 workspace（显式 --workspace 或 $CMUX_WORKSPACE_ID）。
        var workspace: String?
        /// 仅显式指定且非空时才传给 split-off 的 workspace。
        var explicitWorkspace: String?
        /// 搬完是否聚焦被搬的 surface，默认 true。
        var focus: Bool = true
        /// 只校验并打印将执行的命令，不动布局。
        var dryRun: Bool = false
    }

    struct SplitMovePaneMatch: Equatable {
        let ref: String
        let surfaceCount: Int
    }

    static let splitMoveUsage = """
    用法: split-move [left|right|up|down] [选项]（方向默认 right）

    把一个已有 tab 搬到指定方向的新分屏，原 pane 保留其余 tab（不新建空终端）。

    选项:
      --surface <id|ref>    要搬的 surface，默认 $CMUX_SURFACE_ID
      --workspace <id|ref>  解析引用 / 校验用的 workspace，默认 $CMUX_WORKSPACE_ID
      --focus <true|false>  搬完是否聚焦被搬的 surface，默认 true
      --dry-run             只校验并打印将执行的命令，不动布局
      -h, --help            打印本帮助

    示例:
      split-move                                       # 当前 tab 搬到右边（默认），焦点跟随
      split-move left                                  # 搬到左边
      split-move --surface surface:7 --focus false     # 搬文档到右边，自己留在原处

    退出码: 0 成功 / 2 参数错 / 3 找不到 surface 或 cmux / 4 源 pane 只剩一个 tab / 5 cmux 失败
    """

    /// 在连接 socket 之前校验参数（未知参数 / 非法 focus 退出 2，surface 为空退出 3），
    /// 与 move.sh 的报错顺序保持一致：这些错误不该等应用起来才暴露。
    func validateSplitMoveCommandBeforeSocket(command: String, commandArgs: [String]) throws {
        guard command == "split-move" else { return }
        _ = try Self.parseSplitMoveOptions(commandArgs)
    }

    /// 解析并校验 `split-move` 参数；退出码：2 参数错，3 拿不到 surface。
    static func parseSplitMoveOptions(
        _ args: [String],
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> SplitMoveOptions {
        var direction = "right"
        var surfaceRaw: String?
        var workspace = environment["CMUX_WORKSPACE_ID"] ?? ""
        var explicitWorkspace: String?
        var focusRaw = "true"
        var dryRun = false

        var index = 0
        while index < args.count {
            let arg = args[index]
            switch arg {
            case "left", "right", "up", "down":
                direction = arg
                index += 1
            case "--surface":
                guard index + 1 < args.count else {
                    throw CLIError(message: splitMoveUsage, exitCode: 2)
                }
                surfaceRaw = args[index + 1]
                index += 2
            case "--workspace":
                guard index + 1 < args.count else {
                    throw CLIError(message: splitMoveUsage, exitCode: 2)
                }
                let value = args[index + 1]
                workspace = value
                explicitWorkspace = value.isEmpty ? nil : value
                index += 2
            case "--focus":
                guard index + 1 < args.count else {
                    throw CLIError(message: splitMoveUsage, exitCode: 2)
                }
                focusRaw = args[index + 1]
                index += 2
            case "--dry-run":
                dryRun = true
                index += 1
            default:
                throw CLIError(message: "未知参数：\(arg)\n\n\(splitMoveUsage)", exitCode: 2)
            }
        }

        let focus: Bool
        switch focusRaw {
        case "true":
            focus = true
        case "false":
            focus = false
        default:
            throw CLIError(message: "--focus 只接受 true 或 false，收到：\(focusRaw)", exitCode: 2)
        }

        let surface = (surfaceRaw ?? environment["CMUX_SURFACE_ID"] ?? "")
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
        guard !surface.isEmpty else {
            throw CLIError(
                message: "拿不到要搬的 surface：没有 --surface，环境变量 CMUX_SURFACE_ID 也是空的（不在 cmux 终端里？）",
                exitCode: 3
            )
        }

        return SplitMoveOptions(
            direction: direction,
            surface: surface,
            workspace: workspace.isEmpty ? nil : workspace,
            explicitWorkspace: explicitWorkspace,
            focus: focus,
            dryRun: dryRun
        )
    }

    func runSplitMove(
        commandArgs: [String],
        client: SocketClient,
        jsonOutput: Bool,
        idFormat: CLIIDFormat
    ) throws {
        let options = try Self.parseSplitMoveOptions(commandArgs)

        // ── 搬前校验：确认 surface 在哪个 pane、pane 里是否还有别的 tab ──────────
        // 纯数字（索引）无法稳定匹配，交给 cmux 自己解析。
        var paneMatch: SplitMovePaneMatch?
        if let workspace = options.workspace, !Self.isNumericSurfaceReference(options.surface) {
            if let panes = splitMovePaneRows(workspaceRaw: workspace, client: client) {
                guard let match = Self.findSplitMovePane(in: panes, surface: options.surface) else {
                    throw CLIError(
                        message: "在 workspace \(workspace) 里找不到 surface \(options.surface)；它可能在别的 workspace（用 --workspace 指定），或不在当前窗口。",
                        exitCode: 3
                    )
                }
                paneMatch = match
            }
        }

        if let paneMatch, paneMatch.surfaceCount < 2 {
            throw CLIError(message: """
            ✗ 源 pane（\(paneMatch.ref)）只有 1 个 tab，split-off 会拒绝搬走（原处会留下空 pane）。
            两条出路：
              1. 先在源 pane 里再开一个 tab：cmux new-surface --type terminal --pane \(paneMatch.ref)
              2. 改用内置快捷键 ⌥⇧⌘→（Move Surface to Pane on Right）：允许搬走并在原处补一个新终端
            """, exitCode: 4)
        }

        // ── 执行 ──────────────────────────────────────────────────────────────
        let focusText = options.focus ? "true" : "false"
        var commandParts = [
            "cmux", "split-off", "--surface", options.surface, options.direction, "--focus", focusText
        ]
        if let explicitWorkspace = options.explicitWorkspace {
            commandParts += ["--workspace", explicitWorkspace]
        }

        if options.dryRun {
            print("将执行: " + commandParts.map { Self.splitMoveShellQuote($0) }.joined(separator: " "))
            if let paneMatch {
                print("校验通过: surface \(options.surface) 在 \(paneMatch.ref)（该 pane 共 \(paneMatch.surfaceCount) 个 tab）")
            }
            return
        }

        let payload: [String: Any]
        do {
            var params: [String: Any] = ["direction": options.direction]
            let workspaceHandle = try normalizeWorkspaceHandle(options.explicitWorkspace, client: client)
            if let workspaceHandle { params["workspace_id"] = workspaceHandle }
            let surfaceHandle = try normalizeSurfaceHandle(
                options.surface,
                client: client,
                workspaceHandle: workspaceHandle
            )
            if let surfaceHandle { params["surface_id"] = surfaceHandle }
            params["focus"] = options.focus
            payload = try client.sendV2(method: "surface.split_off", params: params)
        } catch {
            let text = (error as? CLIError)?.message ?? String(describing: error)
            throw CLIError(message: "cmux split-off 失败：\(text)", exitCode: 5)
        }

        let summary = v2OKSummary(payload, idFormat: idFormat, kinds: ["surface", "pane", "workspace", "window"])
        printV2Payload(payload, jsonOutput: jsonOutput, idFormat: idFormat, fallbackText: summary)

        // ── 搬完回读布局，确认分屏真的生效 ──────────────────────────────────────
        if let workspace = options.workspace,
           let panes = splitMovePaneRows(workspaceRaw: workspace, client: client) {
            for pane in Self.sortedSplitMovePanes(panes) {
                let ref = (pane["ref"] as? String) ?? "?"
                let count = (pane["surface_count"] as? Int)
                    ?? (pane["surface_ids"] as? [String] ?? []).count
                let selected = (pane["selected_surface_ref"] as? String) ?? "null"
                print("  \(ref)  tabs=\(count)  selected=\(selected)")
            }
        }
    }

    /// `list-panes --workspace <ws> --json` 的等价读取；任何失败都返回 nil（move.sh 里是 `2>/dev/null || true`）。
    private func splitMovePaneRows(workspaceRaw: String, client: SocketClient) -> [[String: Any]]? {
        let workspaceHandle: String?
        do {
            workspaceHandle = try normalizeWorkspaceHandle(workspaceRaw, client: client)
        } catch {
            return nil
        }
        var params: [String: Any] = [:]
        if let workspaceHandle { params["workspace_id"] = workspaceHandle }
        guard let payload = try? client.sendV2(method: "pane.list", params: params) else {
            return nil
        }
        return payload["panes"] as? [[String: Any]] ?? []
    }

    /// 在 list-panes 的 panes 里按 surface id / ref（忽略大小写）找到所在 pane。
    static func findSplitMovePane(in panes: [[String: Any]], surface: String) -> SplitMovePaneMatch? {
        let needle = surface.lowercased()
        for pane in panes {
            let ids = (pane["surface_ids"] as? [String] ?? []).map { $0.lowercased() }
            let refs = (pane["surface_refs"] as? [String] ?? []).map { $0.lowercased() }
            guard ids.contains(needle) || refs.contains(needle) else { continue }
            let ref = (pane["ref"] as? String) ?? ""
            let count = (pane["surface_count"] as? Int) ?? ids.count
            return SplitMovePaneMatch(ref: ref, surfaceCount: count)
        }
        return nil
    }

    static func sortedSplitMovePanes(_ panes: [[String: Any]]) -> [[String: Any]] {
        panes.sorted { lhs, rhs in
            let leftIndex = (lhs["index"] as? Int) ?? Int.max
            let rightIndex = (rhs["index"] as? Int) ?? Int.max
            return leftIndex < rightIndex
        }
    }

    /// 纯数字索引交给 cmux 自己解析，搬前校验跳过它。
    static func isNumericSurfaceReference(_ value: String) -> Bool {
        !value.isEmpty && value.unicodeScalars.allSatisfy { $0.value >= 48 && $0.value <= 57 }
    }

    /// dry-run 输出的 shell 安全形式（普通引用原样输出，含空白 / 特殊字符时加单引号）。
    static func splitMoveShellQuote(_ value: String) -> String {
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_./:@+-")
        if !value.isEmpty, value.unicodeScalars.allSatisfy({ safe.contains($0) }) {
            return value
        }
        return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
