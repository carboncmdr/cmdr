import CmdrCore
import CmdrSettings
import Foundation
import Testing
#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif
/// Each resource owner receives its own forced-preference resolver. No test
/// can replace another test's policy, or bypass the production resolver.
@MainActor
struct ManagedCapabilityPolicyGateTests {
    private func policy(_ key: ManagedDevicePolicyKey, disabled: Bool) -> ManagedDevicePolicy {
        ManagedDevicePolicy(releaseDomainDefaults: nil, forcedObject: { _, candidate in
            candidate == key.rawValue ? disabled : nil
        })
    }



    @Test func theObserverEndsLiveRemoteConnectionsOnActivationOnly() throws {
        let suite = "ManagedCapabilityPolicyGateTests.observer.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let resolver = ManagedDevicePolicy(defaults: defaults, releaseDomainDefaults: nil, forcedObject: { store, key in
            store.object(forKey: key)
        })
        let center = NotificationCenter()
        let recorder = RemoteConnectionsEnforcementRecorder()
        let token = center.addObserver(
            forName: ManagedDevicePolicy.didChangeNotification,
            object: nil,
            queue: nil
        ) { _ in recorder.recordChangeSignal() }
        defer { center.removeObserver(token) }
        var socketPolicy = SocketControlPolicyResolution(mode: .allowAll, configuredMode: .allowAll, source: .userDefaults)
        var socketReconciliations = 0
        let observer = ManagedPolicyEnforcementObserver(
            notificationCenter: center,
            isBrowserDisabledByPolicy: { false },
            isRemoteControlDisabledByPolicy: { false },
            isCloudDisabledByPolicy: { false },
            isIrohDisabledByPolicy: { false },
            socketControlPolicy: { socketPolicy },
            capabilityPolicy: resolver,
            enforceBrowserPolicy: {},
            enforceBrowserURLAllowlistPolicy: {},
            enforceRemoteControlPolicy: {},
            enforceRemoteConnectionsPolicy: { recorder.recordEnforcement() },
            enforceSocketControlPolicy: { socketReconciliations += 1 }
        )
        #expect(recorder.enforcements == 0)

        defaults.set(true, forKey: ManagedDevicePolicyKey.disableRemoteConnections.rawValue)
        observer.reevaluate()
        #expect(recorder.enforcements == 1)
        #expect(recorder.changeSignals == 1)
        observer.reevaluate()
        #expect(recorder.enforcements == 1)

        defaults.removeObject(forKey: ManagedDevicePolicyKey.disableRemoteConnections.rawValue)
        observer.reevaluate()
        #expect(recorder.enforcements == 1)
        #expect(recorder.changeSignals == 2)

        defaults.set(true, forKey: ManagedDevicePolicyKey.disableFileTransfer.rawValue)
        observer.reevaluate()
        #expect(recorder.enforcements == 1)
        #expect(recorder.changeSignals == 3)
        socketPolicy = SocketControlPolicyResolution(mode: .cmdrOnly, configuredMode: .allowAll, source: .managedReleaseDomain, forcedValueStatus: "valid")
        observer.reevaluate()
        #expect(socketReconciliations == 1)
        #expect(recorder.changeSignals == 4)
        observer.reevaluate(); #expect(socketReconciliations == 1)
        withExtendedLifetime(observer) {}
    }
    @Test func aProfileForcedBeforeLaunchEndsRemoteConnectionsAtConstruction() {
        let recorder = RemoteConnectionsEnforcementRecorder()
        let observer = ManagedPolicyEnforcementObserver(
            notificationCenter: NotificationCenter(),
            isBrowserDisabledByPolicy: { false },
            isRemoteControlDisabledByPolicy: { false },
            isCloudDisabledByPolicy: { false },
            isIrohDisabledByPolicy: { false },
            capabilityPolicy: policy(.disableRemoteConnections, disabled: true),
            enforceBrowserPolicy: {},
            enforceBrowserURLAllowlistPolicy: {},
            enforceRemoteControlPolicy: {},
            enforceRemoteConnectionsPolicy: { recorder.recordEnforcement() }
        )
        #expect(recorder.enforcements == 1)
        observer.reevaluate()
        #expect(recorder.enforcements == 1)
        withExtendedLifetime(observer) {}
    }






    @Test func settingsVisiblePoliciesPostChangeSignalsAndReapplyComputerUse() throws {
        let suite = "ManagedCapabilityPolicyGateTests.visible.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let resolver = ManagedDevicePolicy(defaults: defaults, releaseDomainDefaults: nil, forcedObject: { store, key in
            store.object(forKey: key)
        })
        let center = NotificationCenter()
        let recorder = RemoteConnectionsEnforcementRecorder()
        let token = center.addObserver(
            forName: ManagedDevicePolicy.didChangeNotification,
            object: nil,
            queue: nil
        ) { _ in recorder.recordChangeSignal() }
        defer { center.removeObserver(token) }
        let observer = ManagedPolicyEnforcementObserver(
            notificationCenter: center,
            isBrowserDisabledByPolicy: { false },
            isRemoteControlDisabledByPolicy: { false },
            isCloudDisabledByPolicy: { false },
            isIrohDisabledByPolicy: { false },
            capabilityPolicy: resolver,
            enforceBrowserPolicy: {},
            enforceBrowserURLAllowlistPolicy: {},
            enforceRemoteControlPolicy: {},
            enforceComputerUsePolicy: { recorder.recordEnforcement() }
        )
        #expect(recorder.enforcements == 0)

        // A telemetry push is Settings-visible only.
        defaults.set(true, forKey: ManagedDevicePolicyKey.disableTelemetry.rawValue)
        observer.reevaluate()
        #expect(recorder.changeSignals == 1)
        #expect(recorder.enforcements == 0)

        // Computer Use re-applies on both directions.
        defaults.set(true, forKey: ManagedDevicePolicyKey.disableComputerUse.rawValue)
        observer.reevaluate()
        #expect(recorder.enforcements == 1)
        #expect(recorder.changeSignals == 2)
        defaults.removeObject(forKey: ManagedDevicePolicyKey.disableComputerUse.rawValue)
        observer.reevaluate()
        #expect(recorder.enforcements == 2)
        observer.reevaluate()
        #expect(recorder.enforcements == 2)
        #expect(recorder.changeSignals == 3)
        withExtendedLifetime(observer) {}
    }




}

/// A policy switch a test flips between calls of an injected resolver.
private final class PolicyFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Bool
    init(value: Bool) { stored = value }
    var value: Bool {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

/// Counts process spawns the custom upload runner attempted.
private final class SpawnRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var spawnCount = 0
    var count: Int { lock.withLock { spawnCount } }
    func record() { lock.withLock { spawnCount += 1 } }
}

/// Counts remote-connections enforcement runs and Settings change signals.
private final class RemoteConnectionsEnforcementRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var enforcementCount = 0
    private var changeSignalCount = 0

    var enforcements: Int { lock.withLock { enforcementCount } }
    var changeSignals: Int { lock.withLock { changeSignalCount } }

    func recordEnforcement() { lock.withLock { enforcementCount += 1 } }
    func recordChangeSignal() { lock.withLock { changeSignalCount += 1 } }
}
