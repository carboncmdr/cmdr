import XCTest
import CmdrSidebar
import Darwin

#if canImport(cmdr_DEV)
@testable import cmdr_DEV
#elseif canImport(cmdr)
@testable import cmdr
#endif

final class CmdrEventBusTests: XCTestCase {
    private static func currentResidentBytes() throws -> UInt64 {
        var info = proc_taskinfo()
        let size = proc_pidinfo(
            getpid(),
            PROC_PIDTASKINFO,
            0,
            &info,
            Int32(MemoryLayout<proc_taskinfo>.stride)
        )
        guard size == Int32(MemoryLayout<proc_taskinfo>.stride) else {
            throw XCTSkip("Unable to sample current resident memory")
        }
        return UInt64(info.pti_resident_size)
    }

    func testSubscribeReplaysEventsAfterSequenceAndReportsAck() throws {
        let bus = CmdrEventBus(retainedEventLimit: 4)
        bus.publish(
            name: "workspace.created",
            category: "workspace",
            source: "test",
            workspaceId: "w1",
            payload: ["value": "one"]
        )
        bus.publish(
            name: "notification.created",
            category: "notification",
            source: "test",
            workspaceId: "w1",
            payload: ["title": "Done"]
        )

        let snapshot = bus.subscribe(afterSequence: 1, names: [], categories: [])
        defer { bus.unsubscribe(snapshot.subscription) }

        XCTAssertEqual(snapshot.replay.count, 1)
        XCTAssertEqual(snapshot.replay.first?["name"] as? String, "notification.created")
        XCTAssertEqual(snapshot.ack["type"] as? String, "ack")
        XCTAssertEqual(snapshot.ack["replay_count"] as? Int, 1)

        let resume = try XCTUnwrap(snapshot.ack["resume"] as? [String: Any])
        XCTAssertEqual((resume["latest_seq"] as? NSNumber)?.int64Value, 2)
        XCTAssertEqual(resume["gap"] as? Bool, false)
    }

    func testSubscribeReportsGapWhenCursorFallsOutOfRetention() throws {
        let bus = CmdrEventBus(retainedEventLimit: 2)
        bus.publish(name: "a", category: "test", source: "test")
        bus.publish(name: "b", category: "test", source: "test")
        bus.publish(name: "c", category: "test", source: "test")

        let snapshot = bus.subscribe(afterSequence: 0, names: [], categories: [])
        defer { bus.unsubscribe(snapshot.subscription) }

        let resume = try XCTUnwrap(snapshot.ack["resume"] as? [String: Any])
        XCTAssertEqual(resume["gap"] as? Bool, true)
        XCTAssertEqual(snapshot.replay.compactMap { $0["name"] as? String }, ["b", "c"])
    }

    func testSubscribeReportsGapWhenCursorIsNewerThanProcess() throws {
        let bus = CmdrEventBus(retainedEventLimit: 2)
        let snapshot = bus.subscribe(afterSequence: 42, names: [], categories: [])
        defer { bus.unsubscribe(snapshot.subscription) }

        let resume = try XCTUnwrap(snapshot.ack["resume"] as? [String: Any])
        XCTAssertEqual(resume["gap"] as? Bool, true)
        XCTAssertEqual((resume["latest_seq"] as? NSNumber)?.int64Value, 0)
        XCTAssertNotNil(snapshot.ack["boot_id"] as? String)
    }

    func testNewBusRestoresDurableEventWindowAndContinuesSequence() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-event-replay-\(UUID().uuidString)", isDirectory: true)
        let logURL = directory.appendingPathComponent("events.jsonl")
        defer { try? FileManager.default.removeItem(at: directory) }

        let firstBus = CmdrEventBus(retainedEventLimit: 4, eventLogURL: logURL)
        await firstBus.waitUntilRestored()
        firstBus.publish(name: "one", category: "test", source: "first")
        firstBus.publish(name: "two", category: "test", source: "first")
        firstBus.flushEventLogForTesting()

        let secondBus = CmdrEventBus(retainedEventLimit: 4, eventLogURL: logURL)
        await secondBus.waitUntilRestored()
        let snapshot = secondBus.subscribe(afterSequence: 0, names: [], categories: [])
        defer { secondBus.unsubscribe(snapshot.subscription) }
        XCTAssertEqual(snapshot.replay.compactMap { $0["name"] as? String }, ["one", "two"])
        XCTAssertEqual(snapshot.replay.compactMap { CmdrEventBus.int64($0["seq"]) }, [1, 2])
        XCTAssertEqual((snapshot.ack["resume"] as? [String: Any])?["gap"] as? Bool, false)
        secondBus.publish(name: "three", category: "test", source: "second")
        secondBus.flushEventLogForTesting()
        let expectedSequence = Int64(CmdrEventSequenceStore.defaultBlockSize + 1)
        XCTAssertEqual(secondBus.latestSequence, expectedSequence)
    }

    func testDurableReplayRebasesSequenceAfterAnOlderBootSegment() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-event-replay-segments-\(UUID().uuidString)", isDirectory: true)
        let logURL = directory.appendingPathComponent("events.jsonl")
        defer { try? FileManager.default.removeItem(at: directory) }

        let lines: [[String: Any]] = [
            ["type": "event", "boot_id": "boot-a", "seq": 1, "id": "boot-a-1", "name": "one", "category": "test", "source": "test", "payload": [:]],
            ["type": "event", "boot_id": "boot-a", "seq": 2, "id": "boot-a-2", "name": "two", "category": "test", "source": "test", "payload": [:]],
            ["type": "event", "boot_id": "boot-b", "seq": 1, "id": "boot-b-1", "name": "three", "category": "test", "source": "test", "payload": [:]]
        ]
        let encoded = try lines.map { try XCTUnwrap(CmdrEventBus.encodeLine($0)) }.joined(separator: "\n") + "\n"
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try encoded.write(to: logURL, atomically: true, encoding: .utf8)

        let bus = CmdrEventBus(retainedEventLimit: 4, eventLogURL: logURL)
        await bus.waitUntilRestored()
        let replay = bus.subscribe(afterSequence: 0, names: [], categories: [])
        defer { bus.unsubscribe(replay.subscription) }

        XCTAssertEqual(replay.replay.compactMap { CmdrEventBus.int64($0["seq"]) }, [1, 2, 3])
        XCTAssertEqual(CmdrEventBus.int64(replay.replay[2]["legacy_seq"]), 1)
        XCTAssertEqual(bus.latestSequence, 3)

        let persistedSequences = try String(contentsOf: logURL, encoding: .utf8)
            .split(whereSeparator: \.isNewline)
            .compactMap { line -> Int64? in
                guard let data = String(line).data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    return nil
                }
                return CmdrEventBus.int64(object["seq"])
            }
        XCTAssertEqual(persistedSequences, [1, 2, 3])

        let secondBus = CmdrEventBus(retainedEventLimit: 4, eventLogURL: logURL)
        await secondBus.waitUntilRestored()
        let secondReplay = secondBus.subscribe(afterSequence: 0, names: [], categories: [])
        defer { secondBus.unsubscribe(secondReplay.subscription) }
        XCTAssertEqual(secondReplay.replay.compactMap { CmdrEventBus.int64($0["seq"]) }, [1, 2, 3])
    }

    func testDurableReplayReportsUnreadableRecordsAsAGap() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-event-replay-gap-\(UUID().uuidString)", isDirectory: true)
        let logURL = directory.appendingPathComponent("events.jsonl")
        defer { try? FileManager.default.removeItem(at: directory) }

        let valid = [
            "type": "event", "boot_id": "boot", "seq": 1, "id": "boot-1",
            "name": "one", "category": "test", "source": "test", "payload": [:]
        ] as [String: Any]
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let first = try XCTUnwrap(CmdrEventBus.encodeLine(valid))
        var second = valid
        second["seq"] = 2
        second["id"] = "boot-2"
        let secondLine = try XCTUnwrap(CmdrEventBus.encodeLine(second))
        try "\(first)\nnot-json\n\(secondLine)\n"
            .write(to: logURL, atomically: true, encoding: .utf8)

        let bus = CmdrEventBus(retainedEventLimit: 4, eventLogURL: logURL)
        await bus.waitUntilRestored()
        let replay = bus.subscribe(afterSequence: 0, names: [], categories: [])
        defer { bus.unsubscribe(replay.subscription) }

        let resume = try XCTUnwrap(replay.ack["resume"] as? [String: Any])
        XCTAssertEqual(resume["gap"] as? Bool, true)
        XCTAssertEqual(resume["restore_gap"] as? Bool, true)
        XCTAssertEqual(replay.replay.count, 2)
    }

    func testSubscriptionFiltersLiveEventsByCategory() {
        let bus = CmdrEventBus(retainedEventLimit: 8)
        let snapshot = bus.subscribe(afterSequence: nil, names: [], categories: ["notification"])
        defer { bus.unsubscribe(snapshot.subscription) }

        bus.publish(name: "workspace.created", category: "workspace", source: "test")
        bus.publish(name: "notification.created", category: "notification", source: "test")

        let event = snapshot.subscription.next(timeout: 0.2)
        XCTAssertEqual(event?["name"] as? String, "notification.created")
        XCTAssertNil(snapshot.subscription.next(timeout: 0.05))
    }

    func testSlowSubscriptionClosesWhenPendingQueueIsFull() {
        let bus = CmdrEventBus(retainedEventLimit: 8, maxPendingEventsPerSubscription: 2)
        let snapshot = bus.subscribe(afterSequence: nil, names: [], categories: [])
        defer { bus.unsubscribe(snapshot.subscription) }

        bus.publish(name: "one", category: "test", source: "test")
        bus.publish(name: "two", category: "test", source: "test")
        bus.publish(name: "three", category: "test", source: "test")

        XCTAssertTrue(snapshot.subscription.isClosed)
        XCTAssertEqual(snapshot.subscription.closeReason, "pending event buffer exceeded 2 events")
        XCTAssertNil(snapshot.subscription.next(timeout: 0.05))
    }

    func testRestoredReplayDoesNotUseLivePendingLimit() {
        let subscription = CmdrEventSubscription(names: [], categories: [], maxPendingEvents: 1)
        defer { subscription.close() }
        let events = (1...3).map { sequence in
            ["type": "event", "seq": sequence, "name": "event", "category": "test"] as [String: Any]
        }

        for event in events {
            XCTAssertTrue(subscription.enqueueReplay(event))
        }
        XCTAssertFalse(subscription.isClosed)
        let received = (1...3).compactMap { _ in
            subscription.next(timeout: 0.05).flatMap { CmdrEventBus.int64($0["seq"]) }
        }
        XCTAssertEqual(received, [1, 2, 3])
    }

    func testUnreadableSegmentUsesPersistedSequenceHighWater() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-event-replay-high-water-\(UUID().uuidString)", isDirectory: true)
        let logURL = directory.appendingPathComponent("events.jsonl")
        defer { try? FileManager.default.removeItem(at: directory) }

        let older = [
            "type": "event", "seq": 1, "id": "old-1",
            "name": "old", "category": "test", "source": "test", "payload": [:]
        ] as [String: Any]
        let olderLine = try XCTUnwrap(CmdrEventBus.encodeLine(older))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try olderLine.appending("\n").write(
            to: logURL.appendingPathExtension("1"),
            atomically: true,
            encoding: .utf8
        )
        try Data(repeating: 0x78, count: 512).write(to: logURL)
        try "100\n".write(
            to: logURL.appendingPathExtension("seq"),
            atomically: true,
            encoding: .utf8
        )

        let bus = CmdrEventBus(retainedEventLimit: 4, eventLogURL: logURL, maxEventLogBytes: 256)
        await bus.waitUntilRestored()
        bus.publish(name: "new", category: "test", source: "test")
        bus.flushEventLogForTesting()
        XCTAssertEqual(bus.latestSequence, 101)
        let snapshot = bus.subscribe(afterSequence: 100, names: [], categories: [])
        defer { bus.unsubscribe(snapshot.subscription) }
        XCTAssertEqual(snapshot.replay.compactMap { CmdrEventBus.int64($0["seq"]) }, [101])
    }

    func testEventEncodingIsSingleLineJSON() throws {
        let bus = CmdrEventBus(retainedEventLimit: 4)
        bus.publish(
            name: "surface.input_sent",
            category: "surface",
            source: "test",
            payload: ["text": "hello\nworld"]
        )

        let event = try XCTUnwrap(bus.retainedSnapshot().first)
        let line = try XCTUnwrap(CmdrEventBus.encodeLine(event))
        XCTAssertFalse(line.contains("\n"))

        let data = try XCTUnwrap(line.data(using: .utf8))
        let parsed = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(parsed["type"] as? String, "event")
        XCTAssertNotNil(parsed["boot_id"] as? String)
    }

    func testEncodingPreservesZeroAndOneNumbers() throws {
        let line = try XCTUnwrap(CmdrEventBus.encodeLine([
            "zero": NSNumber(value: Int64(0)),
            "one": NSNumber(value: Int64(1)),
            "truth": true
        ]))

        XCTAssertTrue(line.contains("\"zero\":0"))
        XCTAssertTrue(line.contains("\"one\":1"))
        XCTAssertTrue(line.contains("\"truth\":true"))
    }

    func testStrictSequenceParsingRejectsBooleanAndFloatFrames() throws {
        XCTAssertEqual(CmdrEventBus.int64(NSNumber(value: Int64(42))), 42)
        XCTAssertEqual(CmdrEventBus.int64("42"), 42)
        XCTAssertNil(CmdrEventBus.int64(true))
        XCTAssertNil(CmdrEventBus.int64(NSNumber(value: 1.5)))
    }

    func testOversizedEventPayloadIsTruncatedBeforeRetention() throws {
        let bus = CmdrEventBus(retainedEventLimit: 4, maxEventLineBytes: 1_024)

        bus.publish(
            name: "agent.log",
            category: "agent",
            source: "test",
            payload: ["message": String(repeating: "x", count: 20_000)]
        )

        let event = try XCTUnwrap(bus.retainedSnapshot().first)
        XCTAssertEqual(event["payload_truncated"] as? Bool, true)

        let line = try XCTUnwrap(CmdrEventBus.encodeLine(event))
        XCTAssertLessThanOrEqual(line.utf8.count, 1_024)
    }

    func testWindowLifecyclePayloadIncludesFocusState() throws {
        let bus = CmdrEventBus(retainedEventLimit: 4)
        let windowId = UUID()
        let workspaceId = UUID()

        bus.publishWindowLifecycle(
            name: "window.keyed",
            windowId: windowId,
            workspaceId: workspaceId,
            workspaceCount: 2,
            selectedWorkspaceIndex: 1,
            isKeyWindow: true,
            isMainWindow: true,
            origin: "unit"
        )

        let event = try XCTUnwrap(bus.retainedSnapshot().first)
        XCTAssertEqual(event["name"] as? String, "window.keyed")
        XCTAssertEqual(event["source"] as? String, "window.lifecycle")
        XCTAssertEqual(event["window_id"] as? String, windowId.uuidString)
        let payload = try XCTUnwrap(event["payload"] as? [String: Any])
        XCTAssertEqual(payload["workspace_id"] as? String, workspaceId.uuidString)
        XCTAssertEqual((payload["workspace_count"] as? NSNumber)?.intValue, 2)
        XCTAssertEqual(payload["is_key_window"] as? Bool, true)
        XCTAssertEqual(payload["is_main_window"] as? Bool, true)
    }

    func testProgramStatusChangePublishesAddressedAndCurrentRecords() throws {
        let bus = CmdrEventBus(retainedEventLimit: 4)
        let workspaceID = UUID()
        let surfaceID = UUID()
        var store = ProgramStatusRecordStore()
        let report = ProgramStatusReport(
            state: .blocked,
            kind: .permission,
            progress: 40,
            id: "deploy/eu",
            app: "terraform",
            title: "Apply",
            message: "Approve?"
        )
        store.apply(report)

        bus.publishProgramStatusChanged(
            workspaceId: workspaceID,
            surfaceId: surfaceID,
            report: report,
            store: store
        )

        let event = try XCTUnwrap(bus.retainedSnapshot().first)
        XCTAssertEqual(event["name"] as? String, "program_status.changed")
        XCTAssertEqual(event["category"] as? String, "terminal")
        XCTAssertEqual(event["workspace_id"] as? String, workspaceID.uuidString)
        XCTAssertEqual(event["surface_id"] as? String, surfaceID.uuidString)
        let payload = try XCTUnwrap(event["payload"] as? [String: Any])
        XCTAssertEqual(payload["event"] as? String, "report")
        XCTAssertEqual(payload["id"] as? String, "deploy/eu")
        let record = try XCTUnwrap(payload["record"] as? [String: Any])
        XCTAssertEqual(record["state"] as? String, "blocked")
        XCTAssertEqual(record["kind"] as? String, "permission")
        XCTAssertEqual((record["progress"] as? NSNumber)?.intValue, 40)
        XCTAssertNil(record["app"])
        XCTAssertNil(record["title"])
        XCTAssertNil(record["msg"])
        let records = try XCTUnwrap(payload["records"] as? [[String: Any]])
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records.first?["id"] as? String, "deploy/eu")
    }

    func testProgramStatusClearPublishesCurrentRecordsWithoutAddressedRecord() throws {
        let bus = CmdrEventBus(retainedEventLimit: 4)
        let workspaceID = UUID()
        let surfaceID = UUID()
        var store = ProgramStatusRecordStore()
        store.apply(ProgramStatusReport(state: .done, id: "lint"))
        let clear = ProgramStatusReport(state: .clear, id: "build")
        store.apply(clear)

        bus.publishProgramStatusChanged(
            workspaceId: workspaceID,
            surfaceId: surfaceID,
            report: clear,
            store: store
        )

        let event = try XCTUnwrap(bus.retainedSnapshot().first)
        let payload = try XCTUnwrap(event["payload"] as? [String: Any])
        XCTAssertEqual(payload["event"] as? String, "clear")
        XCTAssertEqual(payload["id"] as? String, "build")
        XCTAssertTrue(payload["record"] is NSNull)
        let records = try XCTUnwrap(payload["records"] as? [[String: Any]])
        XCTAssertEqual(records.map { $0["id"] as? String }, ["lint"])
    }

    func testProgramStatusLargeSnapshotIsChunkedBeforeEventLineLimit() throws {
        let bus = CmdrEventBus(retainedEventLimit: 32)
        let workspaceID = UUID()
        let surfaceID = UUID()
        var store = ProgramStatusRecordStore()
        for index in 0..<ProgramStatusRecordStore.recordLimit {
            store.apply(
                ProgramStatusReport(
                    state: .done,
                    id: String(format: "record-%03d", index)
                )
            )
        }
        let report = ProgramStatusReport(state: .working, progress: 50, id: "record-255")
        store.apply(report)

        bus.publishProgramStatusChanged(
            workspaceId: workspaceID,
            surfaceId: surfaceID,
            report: report,
            store: store
        )

        let events = bus.retainedSnapshot()
        let expectedChunkCount = (ProgramStatusRecordStore.recordLimit + 31) / 32
        XCTAssertEqual(events.count, expectedChunkCount)
        let snapshotIDs = try Set(events.map { event in
            try XCTUnwrap((event["payload"] as? [String: Any])?["snapshot_id"] as? String)
        })
        XCTAssertEqual(snapshotIDs.count, 1)

        var recordIDs: [String] = []
        for (index, event) in events.enumerated() {
            XCTAssertNil(event["payload_truncated"])
            let line = try XCTUnwrap(CmdrEventBus.encodeLine(event))
            XCTAssertLessThanOrEqual(line.utf8.count, CmdrEventBus.defaultMaxEventLineBytes)
            let payload = try XCTUnwrap(event["payload"] as? [String: Any])
            XCTAssertEqual((payload["records_total"] as? NSNumber)?.intValue, ProgramStatusRecordStore.recordLimit)
            XCTAssertEqual((payload["snapshot_index"] as? NSNumber)?.intValue, index)
            XCTAssertEqual((payload["snapshot_count"] as? NSNumber)?.intValue, expectedChunkCount)
            let records = try XCTUnwrap(payload["records"] as? [[String: Any]])
            recordIDs.append(contentsOf: records.compactMap { $0["id"] as? String })
        }
        XCTAssertEqual(recordIDs.count, ProgramStatusRecordStore.recordLimit)
        XCTAssertEqual(recordIDs, (0..<ProgramStatusRecordStore.recordLimit).map { String(format: "record-%03d", $0) })
    }

    func testWorkspaceReorderSocketMapperDoesNotDuplicateLifecycleEvent() throws {
        CmdrEventBus.shared.resetForTesting()
        let snapshot = CmdrEventBus.shared.subscribe(
            afterSequence: nil,
            names: ["workspace.reordered"],
            categories: []
        )
        defer {
            CmdrEventBus.shared.unsubscribe(snapshot.subscription)
            CmdrEventBus.shared.resetForTesting()
        }

        let windowId = UUID()
        let workspaceId = UUID()
        let commandObject: [String: Any] = [
            "id": "reorder-test",
            "method": "workspace.reorder",
            "params": ["workspace_id": workspaceId.uuidString]
        ]
        let responseObject: [String: Any] = [
            "id": "reorder-test",
            "ok": true,
            "result": [
                "dry_run": false,
                "events": [[
                    "workspace_id": workspaceId.uuidString,
                    "workspace_ref": "workspace:11",
                    "window_id": windowId.uuidString,
                    "window_ref": "window:1",
                    "from_index": 12,
                    "to_index": 1
                ]]
            ]
        ]
        let commandData = try JSONSerialization.data(withJSONObject: commandObject)
        let responseData = try JSONSerialization.data(withJSONObject: responseObject)
        let command = try XCTUnwrap(String(data: commandData, encoding: .utf8))
        let response = try XCTUnwrap(String(data: responseData, encoding: .utf8))

        CmdrSocketEventMapper.publish(command: command, response: response)

        XCTAssertNil(snapshot.subscription.next(timeout: 0.2))
    }

    func testPublishV2ReadTextResponseDoesNotAccumulateOnLongLivedThread() throws {
        CmdrEventBus.shared.resetForTesting()
        defer { CmdrEventBus.shared.resetForTesting() }

        let commandObject: [String: Any] = [
            "jsonrpc": "2.0",
            "id": "read-text-retention",
            "method": "surface.read_text",
            "params": [
                "workspace_id": UUID().uuidString,
                "surface_id": UUID().uuidString,
                "scrollback": true,
                "lines": 700
            ]
        ]
        let largeText = String(repeating: "x", count: 512 * 1_024)
        let responseObject: [String: Any] = [
            "id": "read-text-retention",
            "ok": true,
            "result": [
                "text": largeText,
                "base64": "",
                "workspace_id": UUID().uuidString,
                "surface_id": UUID().uuidString
            ]
        ]
        let commandData = try JSONSerialization.data(withJSONObject: commandObject)
        let responseData = try JSONSerialization.data(withJSONObject: responseObject)
        let command = try XCTUnwrap(String(data: commandData, encoding: .utf8))
        let response = try XCTUnwrap(String(data: responseData, encoding: .utf8))

        let before = try Self.currentResidentBytes()
        let didFinishLoop = DispatchSemaphore(value: 0)
        let releaseThread = DispatchSemaphore(value: 0)
        let iterations = 180

        Thread.detachNewThread {
            for _ in 0..<iterations {
                CmdrSocketEventMapper.publish(command: command, response: response)
            }
            didFinishLoop.signal()
            _ = releaseThread.wait(timeout: .now() + 10)
        }

        XCTAssertEqual(didFinishLoop.wait(timeout: .now() + 15), .success)
        let after = try Self.currentResidentBytes()
        releaseThread.signal()

        let growth = after > before ? after - before : 0
        XCTAssertLessThan(
            growth,
            // JSONSerialization and Foundation's allocator can retain a
            // thread-local high-water mark after the autorelease pool drains;
            // the bus invariant is the bounded retained snapshot below. Keep
            // enough headroom for that allocator cache while still detecting
            // an unbounded response retention.
            UInt64(64 * 1_024 * 1_024),
            "publishV2 retained \(growth) bytes after \(iterations) large surface.read_text responses on one socket worker thread"
        )
        XCTAssertTrue(CmdrEventBus.shared.retainedSnapshot().isEmpty)
    }




    func testNotificationSocketParamsRedactTextFields() throws {
        let redacted = CmdrSocketEventMapper.redactedNotificationParams([
            "title": "Secret title",
            "subtitle": "Private subtitle",
            "body": "Sensitive body",
            "redacted_fields": ["existing"],
            "workspace_id": "workspace"
        ])

        XCTAssertTrue(redacted["title"] is NSNull)
        XCTAssertTrue(redacted["subtitle"] is NSNull)
        XCTAssertTrue(redacted["body"] is NSNull)
        XCTAssertEqual(redacted["title_length"] as? Int, 12)
        XCTAssertEqual(redacted["subtitle_length"] as? Int, 16)
        XCTAssertEqual(redacted["body_length"] as? Int, 14)
        XCTAssertEqual(redacted["redacted_fields"] as? [String], ["existing", "title", "subtitle", "body"])
        XCTAssertEqual(redacted["workspace_id"] as? String, "workspace")
    }

    func testV1NotifySurfacePublishesSurfaceIdWithoutWorkspaceId() throws {
        let surfaceId = UUID()
        CmdrEventBus.shared.resetForTesting()
        defer { CmdrEventBus.shared.resetForTesting() }
        CmdrSocketEventMapper.publish(command: "notify_surface \(surfaceId.uuidString) done", response: "OK")
        CmdrEventBus.shared.flushEventLogForTesting()

        let event = try XCTUnwrap(CmdrEventBus.shared.retainedSnapshot().last)
        XCTAssertEqual(event["name"] as? String, "notification.requested")
        XCTAssertTrue(event["workspace_id"] is NSNull)
        XCTAssertEqual(event["surface_id"] as? String, surfaceId.uuidString)
        let payload = try XCTUnwrap(event["payload"] as? [String: Any])
        XCTAssertEqual(payload["surface_id"] as? String, surfaceId.uuidString)
    }

    func testV1MapperIgnoresNonSuccessResponses() throws {
        CmdrEventBus.shared.resetForTesting()
        defer { CmdrEventBus.shared.resetForTesting() }

        CmdrSocketEventMapper.publish(command: "notify title", response: "OKAY")
        CmdrSocketEventMapper.publish(command: "notify title", response: "queued")
        CmdrSocketEventMapper.publish(command: "notify title", response: "ERROR: failed")

        XCTAssertTrue(CmdrEventBus.shared.retainedSnapshot().isEmpty)
    }



    func testPublishAppendsDurableEventLog() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-event-log-\(UUID().uuidString)", isDirectory: true)
        let logURL = directory.appendingPathComponent("events.jsonl")
        let bus = CmdrEventBus(retainedEventLimit: 4, eventLogURL: logURL)
        await bus.waitUntilRestored()

        bus.publish(name: "workspace.created", category: "workspace", source: "test")
        bus.publish(name: "surface.created", category: "surface", source: "test")
        bus.flushEventLogForTesting()

        let lines = try String(contentsOf: logURL, encoding: .utf8)
            .split(separator: "\n")
            .map(String.init)
        XCTAssertEqual(lines.count, 2)

        let secondData = try XCTUnwrap(lines.last?.data(using: .utf8))
        let second = try XCTUnwrap(JSONSerialization.jsonObject(with: secondData) as? [String: Any])
        XCTAssertEqual(second["name"] as? String, "surface.created")
    }

    func testDurableEventLogDropsOldestPendingLinesUnderBackpressure() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-event-log-backpressure-\(UUID().uuidString)", isDirectory: true)
        let logURL = directory.appendingPathComponent("events.jsonl")
        let bus = CmdrEventBus(
            retainedEventLimit: 8,
            eventLogURL: logURL,
            maxPendingEventLogLines: 2
        )
        await bus.waitUntilRestored()

        bus.setEventLogFlushSuspendedForTesting(true)
        defer {
            bus.setEventLogFlushSuspendedForTesting(false)
            bus.flushEventLogForTesting()
        }

        for index in 0..<5 {
            bus.publish(
                name: "agent.log",
                category: "agent",
                source: "test",
                payload: ["index": index]
            )
        }
        bus.flushEventLogForTesting()
        let backlog = bus.eventLogBacklogSnapshotForTesting()
        XCTAssertEqual(backlog.pending, 2)
        XCTAssertEqual(backlog.dropped, 3)

        bus.setEventLogFlushSuspendedForTesting(false)
        bus.flushEventLogForTesting()

        let lines = try String(contentsOf: logURL, encoding: .utf8)
            .split(separator: "\n")
            .map(String.init)
        let indexes = try lines.map { line in
            let data = try XCTUnwrap(line.data(using: .utf8))
            let event = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let payload = try XCTUnwrap(event["payload"] as? [String: Any])
            return try XCTUnwrap(payload["index"] as? Int)
        }
        XCTAssertEqual(indexes, [3, 4])
    }

    func testDurableEventLogRotatesAtByteLimit() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("cmdr-event-log-rotation-\(UUID().uuidString)", isDirectory: true)
        let logURL = directory.appendingPathComponent("events.jsonl")
        let bus = CmdrEventBus(
            retainedEventLimit: 32,
            eventLogURL: logURL,
            maxEventLogBytes: 1_500,
            maxEventLineBytes: 1_024
        )
        await bus.waitUntilRestored()

        for index in 0..<20 {
            bus.publish(
                name: "agent.log",
                category: "agent",
                source: "test",
                payload: ["index": index, "message": String(repeating: "x", count: 120)]
            )
        }
        bus.flushEventLogForTesting()

        let rotatedURL = logURL.appendingPathExtension("1")
        XCTAssertTrue(FileManager.default.fileExists(atPath: logURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: rotatedURL.path))
        XCTAssertLessThanOrEqual(try fileSize(logURL), 1_500)
        XCTAssertLessThanOrEqual(try fileSize(rotatedURL), 1_500)
    }

    private func fileSize(_ url: URL) throws -> UInt64 {
        let size = try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber
        return try XCTUnwrap(size).uint64Value
    }
}
