import Foundation

extension CMDRCLI {
    /// Serializes a captured launch command for the socket payload without
    /// depending on the deleted CMDRAgentLaunch module.
    func controlAgentLaunchCommandPayload(_ command: Any) -> [String: Any] {
        if let payload = command as? [String: Any] {
            return payload
        }
        let mirror = Mirror(reflecting: command)
        var payload: [String: Any] = [:]
        for child in mirror.children {
            guard let label = child.label else { continue }
            let value = unwrapOptional(child.value)
            guard let value, !(value is NSNull) else { continue }
            let key: String
            switch label {
            case "externalLauncher": key = "external_launcher"
            case "executablePath": key = "executable_path"
            case "workingDirectory": key = "working_directory"
            case "verificationHome": key = "verification_home"
            case "capturedAt": key = "captured_at"
            case "launcherPrefix": key = "launcher_prefix"
            default: key = label
            }
            payload[key] = value
        }
        return payload
    }

    private func unwrapOptional(_ value: Any) -> Any? {
        let mirror = Mirror(reflecting: value)
        guard mirror.displayStyle == .optional else { return value }
        guard let first = mirror.children.first else { return nil }
        return unwrapOptional(first.value)
    }
}
