import Foundation

@_spi(CmdrHostTransport)
/// Result returned by CMDR for a sidebar host action request.
public struct CmdrSidebarActionResult: Codable, Equatable, Sendable {
    /// Whether CMDR accepted and applied the action.
    public var accepted: Bool

    /// Optional host-supplied result or rejection message.
    public var message: String?

    /// Structured reason when the action was rejected.
    public var rejectionReason: CmdrSidebarActionRejectionReason?

    /// Creates an action result.
    public init(
        accepted: Bool,
        message: String? = nil,
        rejectionReason: CmdrSidebarActionRejectionReason? = nil
    ) {
        self.accepted = accepted
        self.message = message
        self.rejectionReason = accepted ? nil : rejectionReason
    }

    /// Successful action result.
    public static let accepted = CmdrSidebarActionResult(accepted: true)

    /// Creates a rejected action result with a displayable message.
    public static func rejected(
        _ message: String,
        reason: CmdrSidebarActionRejectionReason = .rejected
    ) -> CmdrSidebarActionResult {
        CmdrSidebarActionResult(accepted: false, message: message, rejectionReason: reason)
    }

    /// Rejected action result used when the caller cancels an in-flight request.
    public static let cancelled = CmdrSidebarActionResult(
        accepted: false,
        message: "Extension action was cancelled",
        rejectionReason: .cancelled
    )
}

@_spi(CmdrHostTransport)
/// Machine-readable reason CMDR rejected a sidebar action.
public enum CmdrSidebarActionRejectionReason: String, Codable, Equatable, Sendable {
    /// Generic host rejection.
    case rejected

    /// The caller cancelled the action before the host completed it.
    case cancelled
}

/// Error thrown by typed `CmdrSidebarHost` action helpers.
public enum CmdrSidebarActionError: Error, Equatable, Sendable {
    /// CMDR rejected the action with a displayable message.
    case rejected(String)

    /// The caller cancelled the action before completion.
    case cancelled
}
