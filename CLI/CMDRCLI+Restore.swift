import Foundation

extension CMDRCLI {
    var restoreCommandUsageLine: String {
        String(
            localized: "cli.help.restore",
            defaultValue: "restore [--surface <id|ref>] <kind> <checkpoint-id> | restore --surface [id|ref]"
        )
    }
}
