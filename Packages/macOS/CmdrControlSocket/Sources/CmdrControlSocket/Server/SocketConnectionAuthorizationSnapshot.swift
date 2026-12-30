internal import CmdrSettings
internal import Foundation

/// Mutable fields protected by ``SocketConnectionAuthorizationState``.
struct SocketConnectionAuthorizationSnapshot: Sendable {
    var accessMode: SocketControlMode = .cmdrOnly
    var isRunning = false
    var passwordFingerprint: Data?
    var generation = SocketConnectionAuthorizationGeneration(
        number: 0,
        revocationSignal: SocketAuthorizationRevocationSignal()
    )
}
