import Foundation

/// The terminal startup plan shared by every session resume entry point.
struct SessionEntryResumeLaunch: Sendable {
    /// How the terminal starts the selected session.
    enum Strategy: Sendable, Equatable {
        /// Resolve structured argv and environment through `cmdr restore`.
        case restoreVerb
        /// Type the quarantined copyable command for an unsupported registration.
        case legacyCommand
    }

    /// The selected structured or compatibility launch strategy.
    let strategy: Strategy
    /// Input queued into the new terminal, including its trailing return.
    let initialInput: String
    /// The directory requested for the new terminal surface.
    let workingDirectory: String?
}
