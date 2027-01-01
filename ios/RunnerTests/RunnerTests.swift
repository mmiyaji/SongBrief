import CloudKit
import Foundation
import MusicKit
import XCTest
@testable import Runner

final class RunnerTests: XCTestCase {
  func testCalendarSnapshotPeriodLoadsOnlyRequestedDatesAndNeighbors() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    try writeIndexedSnapshotHistory(in: dir, captureTimes: Array(repeating: 1, count: 20))
    let first = try XCTUnwrap(SnapshotFileStore.readSnapshotPeriodJSON(
      startKey: "2026-01-06", endKey: "2026-01-10",
      offset: 0, batchSize: 3, expectedRevision: nil, directoryOverride: dir
    ))
    let envelope = try XCTUnwrap(JSONSerialization.jsonObject(with: first) as? [String: Any])
    XCTAssertEqual(envelope["dates"] as? [String], ["2026-01-05", "2026-01-06", "2026-01-07"])
    let revision = try XCTUnwrap(envelope["revision"] as? String)
    let last = try XCTUnwrap(SnapshotFileStore.readSnapshotPeriodJSON(
      startKey: "2026-01-06", endKey: "2026-01-10",
      offset: 3, batchSize: 3, expectedRevision: revision, directoryOverride: dir
    ))
    let lastEnvelope = try XCTUnwrap(JSONSerialization.jsonObject(with: last) as? [String: Any])
    XCTAssertEqual(lastEnvelope["dates"] as? [String], ["2026-01-08", "2026-01-09", "2026-01-10"])
    XCTAssertTrue(lastEnvelope["next"] is NSNull)
    try FileManager.default.removeItem(at: dir.appendingPathComponent("2026-01-07.json"))
    XCTAssertNil(SnapshotFileStore.readSnapshotPeriodJSON(
      startKey: "2026-01-06", endKey: "2026-01-10",
      offset: 3, batchSize: 3, expectedRevision: revision, directoryOverride: dir
    ))
  }

  func testSnapshotBatchLoadsMoreDatesWithoutLosingTheRemainder() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer {
      SnapshotFileStore.releaseSnapshotHistoryReadCache()
      try? FileManager.default.removeItem(at: dir)
    }
    try writeIndexedSnapshotHistory(in: dir, captureTimes: Array(repeating: 1, count: 20))
    let first = try XCTUnwrap(SnapshotFileStore.readSnapshotHistoryJSON(
      detailedLimit: 400, offset: 0, batchSize: 100, expectedRevision: nil, directoryOverride: dir
    ))
    let envelope = try XCTUnwrap(JSONSerialization.jsonObject(with: first) as? [String: Any])
    XCTAssertEqual(envelope["dates"] as? [String], (1...16).map { String(format: "2026-01-%02d", $0) })
    XCTAssertEqual(envelope["next"] as? Int, 16)
    let revision = try XCTUnwrap(envelope["revision"] as? String)
    let last = try XCTUnwrap(SnapshotFileStore.readSnapshotHistoryJSON(
      detailedLimit: 400, offset: 16, batchSize: 100, expectedRevision: revision, directoryOverride: dir
    ))
    let lastEnvelope = try XCTUnwrap(JSONSerialization.jsonObject(with: last) as? [String: Any])
    XCTAssertEqual(lastEnvelope["dates"] as? [String], (17...20).map { String(format: "2026-01-%02d", $0) })
    XCTAssertTrue(lastEnvelope["next"] is NSNull)
  }

  func testSnapshotBatchContinuesWhenByteLimitSplitsDates() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer {
      SnapshotFileStore.releaseSnapshotHistoryReadCache()
      try? FileManager.default.removeItem(at: dir)
    }
    try writeIndexedSnapshotHistory(in: dir, captureTimes: [1, 1], paddingBytes: 4 * 1024 * 1024)
    let first = try XCTUnwrap(SnapshotFileStore.readSnapshotHistoryJSON(
      detailedLimit: 400, offset: 0, batchSize: 16, expectedRevision: nil, directoryOverride: dir
    ))
    let envelope = try XCTUnwrap(JSONSerialization.jsonObject(with: first) as? [String: Any])
    XCTAssertEqual(envelope["dates"] as? [String], ["2026-01-01"])
    XCTAssertEqual(envelope["next"] as? Int, 1)
    let revision = try XCTUnwrap(envelope["revision"] as? String)
    let last = try XCTUnwrap(SnapshotFileStore.readSnapshotHistoryJSON(
      detailedLimit: 400, offset: 1, batchSize: 16, expectedRevision: revision, directoryOverride: dir
    ))
    let lastEnvelope = try XCTUnwrap(JSONSerialization.jsonObject(with: last) as? [String: Any])
    XCTAssertEqual(lastEnvelope["dates"] as? [String], ["2026-01-02"])
    XCTAssertTrue(lastEnvelope["next"] is NSNull)
    let snapshot = try XCTUnwrap((lastEnvelope["snapshots"] as? [[String: Any]])?.first)
    XCTAssertEqual((snapshot["padding"] as? String)?.utf8.count, 4 * 1024 * 1024)
  }

  func testSnapshotBatchDetectsFileChangeBeforeLastBatch() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    try writeIndexedSnapshotHistory(in: dir)
    let first = try XCTUnwrap(SnapshotFileStore.readSnapshotHistoryJSON(
      detailedLimit: 400, offset: 0, batchSize: 1, expectedRevision: nil, directoryOverride: dir
    ))
    let envelope = try XCTUnwrap(JSONSerialization.jsonObject(with: first) as? [String: Any])
    let revision = try XCTUnwrap(envelope["revision"] as? String)
    XCTAssertEqual(envelope["next"] as? Int, 1)
    try FileManager.default.removeItem(at: dir.appendingPathComponent("2026-01-01.json"))
    XCTAssertNil(SnapshotFileStore.readSnapshotHistoryJSON(
      detailedLimit: 400, offset: 1, batchSize: 1, expectedRevision: revision, directoryOverride: dir
    ))
  }

  func testCloudDeletionWithoutMatchingSnapshotsPreservesPagedHistory() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer {
      SnapshotFileStore.releaseSnapshotHistoryReadCache()
      try? FileManager.default.removeItem(at: dir)
    }
    try writeIndexedSnapshotHistory(in: dir)
    let first = try XCTUnwrap(SnapshotFileStore.readSnapshotHistoryJSON(
      detailedLimit: 400, offset: 0, batchSize: 1, expectedRevision: nil, directoryOverride: dir
    ))
    let envelope = try XCTUnwrap(JSONSerialization.jsonObject(with: first) as? [String: Any])
    let revision = try XCTUnwrap(envelope["revision"] as? String)

    XCTAssertTrue(SnapshotFileStore.deleteSnapshots(
      olderThan: "2026-01-01", capturedAtOrBefore: nil, directoryOverride: dir
    ))

    let last = try XCTUnwrap(SnapshotFileStore.readSnapshotHistoryJSON(
      detailedLimit: 400, offset: 1, batchSize: 1, expectedRevision: revision, directoryOverride: dir
    ))
    let lastEnvelope = try XCTUnwrap(JSONSerialization.jsonObject(with: last) as? [String: Any])
    XCTAssertEqual(lastEnvelope["dates"] as? [String], ["2026-01-02"])
  }

  func testCloudTimestampCutoffDeletesThroughBoundaryAndUpdatesIndex() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    try writeIndexedSnapshotHistory(in: dir, captureTimes: [99, 100, 101])

    XCTAssertTrue(SnapshotFileStore.deleteSnapshots(
      olderThan: nil, capturedAtOrBefore: 100, directoryOverride: dir
    ))

    XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("2026-01-01.json").path))
    XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("2026-01-02.json").path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("2026-01-03.json").path))
    let data = try XCTUnwrap(SnapshotFileStore.readSnapshotHistoryJSON(
      detailedLimit: 0, offset: 0, batchSize: 4, expectedRevision: nil, directoryOverride: dir
    ))
    let envelope = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertEqual(envelope["dates"] as? [String], ["2026-01-03"])
  }

  func testCloudTimestampCutoffWithMissingTimestampLeavesFilesIntact() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    try writeIndexedSnapshotHistory(in: dir, captureTimes: [99, nil])
    let urls = ["2026-01-01.json", "2026-01-02.json", "_snapshot_index_v1.json"].map {
      dir.appendingPathComponent($0)
    }
    let original = try urls.map { try Data(contentsOf: $0) }

    XCTAssertFalse(SnapshotFileStore.deleteSnapshots(
      olderThan: nil, capturedAtOrBefore: 100, directoryOverride: dir
    ))

    XCTAssertEqual(try urls.map { try Data(contentsOf: $0) }, original)
  }

  func testCloudDeletionWithoutMatchingSnapshotsRepairsStaleIndex() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    try writeIndexedSnapshotHistory(in: dir)
    try FileManager.default.removeItem(at: dir.appendingPathComponent("2026-01-01.json"))
    XCTAssertNil(SnapshotFileStore.readSnapshotHistoryJSON(
      detailedLimit: 0, offset: 0, batchSize: 4, expectedRevision: nil, directoryOverride: dir
    ))

    XCTAssertTrue(SnapshotFileStore.deleteSnapshots(
      olderThan: "2026-01-01", capturedAtOrBefore: nil, directoryOverride: dir
    ))

    let data = try XCTUnwrap(SnapshotFileStore.readSnapshotHistoryJSON(
      detailedLimit: 0, offset: 0, batchSize: 4, expectedRevision: nil, directoryOverride: dir
    ))
    let envelope = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertEqual(envelope["dates"] as? [String], ["2026-01-02"])
  }

  private func writeIndexedSnapshotHistory(in dir: URL, captureTimes: [Int?] = [1, 1], paddingBytes: Int = 0) throws {
    var states: [[String: Any]] = []
    var summaries: [[String: Any]] = []
    for (index, capturedAt) in captureTimes.enumerated() {
      let date = String(format: "2026-01-%02d", index + 1)
      let url = dir.appendingPathComponent("\(date).json")
      var summary: [String: Any] = ["dateKey": date]
      if let capturedAt { summary["capturedAtMillis"] = capturedAt }
      var snapshot = summary
      snapshot["tracks"] = []
      if paddingBytes > 0 { snapshot["padding"] = String(repeating: "x", count: paddingBytes) }
      try JSONSerialization.data(withJSONObject: snapshot).write(to: url)
      let values = try url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
      states.append(["dateKey": date, "modifiedMillis": Int(try XCTUnwrap(values.contentModificationDate).timeIntervalSince1970 * 1000), "sizeBytes": try XCTUnwrap(values.fileSize)])
      summaries.append(summary)
    }
    let index: [String: Any] = ["version": 1, "files": states, "snapshots": summaries]
    try JSONSerialization.data(withJSONObject: index).write(to: dir.appendingPathComponent("_snapshot_index_v1.json"))
  }

  func testSnapshotBatchRejectsOversizedDetailBeforeReading() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("2026-01-01.json")
    XCTAssertTrue(FileManager.default.createFile(atPath: url.path, contents: nil))
    let handle = try FileHandle(forWritingTo: url)
    try handle.truncate(atOffset: 8 * 1024 * 1024 + 1)
    try handle.close()
    let values = try url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
    let states: [[String: Any]] = [["dateKey": "2026-01-01", "modifiedMillis": Int(try XCTUnwrap(values.contentModificationDate).timeIntervalSince1970 * 1000), "sizeBytes": try XCTUnwrap(values.fileSize)]]
    let index: [String: Any] = ["version": 1, "files": states, "snapshots": [["dateKey": "2026-01-01"]]]
    try JSONSerialization.data(withJSONObject: index).write(to: dir.appendingPathComponent("_snapshot_index_v1.json"))
    XCTAssertNil(SnapshotFileStore.readSnapshotHistoryJSON(
      detailedLimit: 400, offset: 0, batchSize: 4, expectedRevision: nil, directoryOverride: dir
    ))
  }

  func testSnapshotWriteDoesNotOverwriteCorruptFile() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("2026-01-01.json")
    let original = Data("{not-json".utf8)
    try original.write(to: url)
    XCTAssertFalse(SnapshotFileStore.write(
      snapshot: ["dateKey": "2026-01-01", "capturedAtMillis": 1, "tracks": []],
      directoryOverride: dir
    ))
    XCTAssertEqual(try Data(contentsOf: url), original)
  }

  func testDeletionPolicyDoesNotTreatUnknownTimestampAsOld() {
    XCTAssertNil(SnapshotFileStore.policyDeletionDecision(dateKey: "2026-01-02", capturedAt: nil, cutoffDateKey: nil, cutoffMillis: 100))
    XCTAssertEqual(SnapshotFileStore.policyDeletionDecision(dateKey: "2026-01-01", capturedAt: nil, cutoffDateKey: "2026-01-02", cutoffMillis: 100), true)
    XCTAssertEqual(SnapshotFileStore.policyDeletionDecision(dateKey: "2026-01-02", capturedAt: 101, cutoffDateKey: nil, cutoffMillis: 100), false)
    XCTAssertEqual(SnapshotFileStore.policyDeletionDecision(dateKey: "2026-01-02", capturedAt: 100, cutoffDateKey: nil, cutoffMillis: 100), true)
  }

  func testSnapshotBatchRejectsUnknownRevision() {
    XCTAssertNil(SnapshotFileStore.readSnapshotHistoryJSON(
      detailedLimit: 400, offset: 0, batchSize: 4, expectedRevision: UUID().uuidString
    ))
  }

  func testCloudDiagnosticOmitsUnapprovedDetailsAndPreservesBackgroundStatus() throws {
    let defaults = UserDefaults.standard
    let key = "flutter.songbrief_snapshot_detailed_logging_enabled_v1"
    let previous = defaults.object(forKey: key)
    defer {
      if let previous { defaults.set(previous, forKey: key) }
      else { defaults.removeObject(forKey: key) }
    }
    defaults.set(true, forKey: key)
    let lastEvent = SnapshotRefreshLogStore.summary()["lastEvent"] as? String
    let marker = UUID().uuidString
    SnapshotRefreshLogStore.record(
      event: "icloud_diagnostic",
      details: ["stage": marker, "payloadBytes": 123, "title": "private-song"],
      updateSummary: false
    )
    let line = try XCTUnwrap(SnapshotRefreshLogStore.exportJSONLines().split(separator: "\n").last {
      $0.contains(marker)
    })
    let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
    let details = try XCTUnwrap(object["details"] as? [String: Any])
    XCTAssertEqual(details["payloadBytes"] as? Int, 123)
    XCTAssertNil(details["title"])
    XCTAssertEqual(SnapshotRefreshLogStore.summary()["lastEvent"] as? String, lastEvent)
  }

  func testSupplementalCloudPayloadValidationAndRevisionDecision() {
    XCTAssertTrue(SnapshotCloudSync.validateSupplementalPayload("{\"version\":1,\"entries\":[]}"))
    XCTAssertFalse(SnapshotCloudSync.validateSupplementalPayload("{\"version\":2,\"entries\":[]}"))
    XCTAssertTrue(SnapshotCloudSync.validateSupplementalPayload("{\"version\":2,\"clearedThroughMicros\":1795000000000000,\"entries\":[]}"))
    XCTAssertFalse(SnapshotCloudSync.validateSupplementalPayload("{\"version\":2,\"clearedThroughMicros\":0,\"entries\":[]}"))
    XCTAssertFalse(SnapshotCloudSync.validateSupplementalPayload("{\"version\":1}"))
    XCTAssertFalse(SnapshotCloudSync.validateSupplementalPayload("not json"))
    XCTAssertTrue(SnapshotCloudSync.supplementalRevisionMatches(expected: nil, current: nil))
    XCTAssertTrue(SnapshotCloudSync.supplementalRevisionMatches(expected: "tag", current: "tag"))
    XCTAssertFalse(SnapshotCloudSync.supplementalRevisionMatches(expected: nil, current: "tag"))
    XCTAssertFalse(SnapshotCloudSync.supplementalRevisionMatches(expected: "tag", current: nil))
    XCTAssertFalse(SnapshotCloudSync.supplementalRevisionMatches(expected: "old", current: "new"))
    let recordID = CKRecord.ID(recordName: SnapshotCloudSync.supplementalHistoryRecordName)
    let partialConflict = CKError(.partialFailure, userInfo: [
      CKPartialErrorsByItemIDKey: [recordID: CKError(.serverRecordChanged)],
    ])
    XCTAssertTrue(SnapshotCloudSync.isSupplementalSaveConflict(partialConflict, recordID: recordID))
    XCTAssertFalse(SnapshotCloudSync.isSupplementalSaveConflict(CKError(.networkFailure), recordID: recordID))
  }

  func testSupplementalCloudPayloadCompressesLargeLedgersAndRejectsInvalidCompression() throws {
    let rawPayload = "{\"version\":1,\"entries\":[" + String(repeating: " ", count: 800_000) + "]}"

    let storedPayload = try SnapshotCloudSync.cloudSupplementalPayload(for: rawPayload)

    XCTAssertLessThanOrEqual(storedPayload.utf8.count, SnapshotCloudSync.maximumInlinePayloadBytes)
    XCTAssertNotEqual(storedPayload, rawPayload)
    XCTAssertEqual(SnapshotCloudSync.supplementalPayload(fromCloud: storedPayload), rawPayload)
    XCTAssertNil(SnapshotCloudSync.supplementalPayload(fromCloud: "songbrief:supplemental:zlib:v1:not-base64"))
  }
  func testRecentlyPlayedMappingPreservesActualLastPlayedDateWithoutInventingCounts() {
    let track = MusicLibraryBridge.recentlyPlayedTrackMap(
      musicItemID: "12345", title: " Song ", artist: " Artist ",
      albumTitle: " Album ", duration: 180.6, genre: " Pop ",
      lastPlayedDate: Date(timeIntervalSince1970: 1_800_000_000)
    )

    XCTAssertEqual(track["id"] as? String, "musickit:12345")
    XCTAssertEqual(track["appleMusicStoreId"] as? String, "12345")
    XCTAssertEqual(track["title"] as? String, "Song")
    XCTAssertEqual(track["artist"] as? String, "Artist")
    XCTAssertEqual(track["albumTitle"] as? String, "Album")
    XCTAssertEqual(track["genre"] as? String, "Pop")
    XCTAssertEqual(track["durationSeconds"] as? Int, 181)
    XCTAssertEqual(track["lastPlayedAtMillis"] as? Int, 1_800_000_000_000)
    XCTAssertEqual(track["playCount"] as? Int, 0)
    XCTAssertEqual(track["skipCount"] as? Int, 0)
    XCTAssertEqual(track["isCloudItem"] as? Bool, true)
  }

  func testRecentlyPlayedMappingLeavesUnknownTimestampAbsent() {
    let track = MusicLibraryBridge.recentlyPlayedTrackMap(
      musicItemID: "12345", title: "", artist: " ",
      albumTitle: nil, duration: nil, genre: nil, lastPlayedDate: nil
    )

    XCTAssertNil(track["lastPlayedAtMillis"])
    XCTAssertNil(track["genre"])
    XCTAssertNil(track["albumArtist"])
    XCTAssertEqual(track["title"] as? String, "Untitled")
    XCTAssertEqual(track["artist"] as? String, "Unknown Artist")
    XCTAssertEqual(track["albumTitle"] as? String, "Unknown Album")
    XCTAssertEqual(track["durationSeconds"] as? Int, 0)
  }

  func testRecentlyPlayedMappingKeepsOpaqueIdentityWithoutInventingCatalogID() {
    let track = MusicLibraryBridge.recentlyPlayedTrackMap(
      musicItemID: "i.opaque-library-id", title: "Song", artist: "Artist",
      albumTitle: nil, duration: nil, genre: nil, lastPlayedDate: nil,
      appleMusicUrl: URL(string: "https://music.apple.com/us/song/song/12345")
    )

    XCTAssertEqual(track["id"] as? String, "musickit:i.opaque-library-id")
    XCTAssertNil(track["appleMusicStoreId"])
    XCTAssertEqual(track["appleMusicUrl"] as? String,
                   "https://music.apple.com/us/song/song/12345")
  }

  func testStoreIDValidationAcceptsOnlyPositiveDecimalIdentifiers() {
    XCTAssertEqual(MusicLibraryBridge.validAppleMusicStoreID("12345"), "12345")
    XCTAssertNil(MusicLibraryBridge.validAppleMusicStoreID("0"))
    XCTAssertNil(MusicLibraryBridge.validAppleMusicStoreID("not-a-store-id"))
    XCTAssertNil(MusicLibraryBridge.validAppleMusicStoreID("12x"))
  }

  func testPlaybackMappingKeepsLibraryAndCatalogIdentifiersDistinct() {
    let valid = MusicLibraryBridge.playbackMap(
      persistentID: 77, playbackStoreID: "12345", title: "Song",
      artist: "Artist", albumTitle: "Album", duration: 120
    )
    XCTAssertEqual(valid["trackId"] as? String, "77")
    XCTAssertEqual(valid["appleMusicStoreId"] as? String, "12345")

    for storeID in ["0", "invalid"] {
      let invalid = MusicLibraryBridge.playbackMap(
        persistentID: 77, playbackStoreID: storeID, title: nil,
        artist: nil, albumTitle: nil, duration: nil
      )
      XCTAssertEqual(invalid["trackId"] as? String, "77")
      XCTAssertNil(invalid["appleMusicStoreId"])
    }
  }

  func testRecentlyPlayedAccessReportsUnsupportedAndUnauthorizedSeparately() {
    XCTAssertEqual(MusicLibraryBridge.recentlyPlayedAccessError(
      isSupported: false, authorizationStatus: .authorized
    )?.code, "music_recently_played_unsupported")
    let statuses: [MusicAuthorization.Status] = [.notDetermined, .denied, .restricted]
    for status in statuses {
      XCTAssertEqual(MusicLibraryBridge.recentlyPlayedAccessError(
        isSupported: true, authorizationStatus: status
      )?.code, "music_recently_played_not_authorized")
    }
    XCTAssertNil(MusicLibraryBridge.recentlyPlayedAccessError(
      isSupported: true, authorizationStatus: .authorized
    ))
  }

  func testFailedMusicQueryIsNotTreatedAsAnEmptyLibrary() throws {
    let unavailable: [Int]? = nil
    XCTAssertThrowsError(try MusicLibraryBridge.requireQueryResult(unavailable))
    XCTAssertEqual(try MusicLibraryBridge.requireQueryResult([Int]()), [])
    XCTAssertEqual(try MusicLibraryBridge.requireQueryResult([1, 2]), [1, 2])
  }

  func testBackgroundDateKeyUsesGregorianLocalDay() {
    let formatter = ISO8601DateFormatter()
    let date = formatter.date(from: "2026-09-20T16:00:00Z")!
    XCTAssertEqual(
      SongBriefSnapshotRefresh.dateKey(for: date, timeZone: TimeZone(secondsFromGMT: 0)!),
      "2026-09-20"
    )
    XCTAssertEqual(
      SongBriefSnapshotRefresh.dateKey(for: date, timeZone: TimeZone(identifier: "Asia/Tokyo")!),
      "2026-09-21"
    )
  }

  func testSnapshotRefreshReplacesOnlyRequestsBeyondTheSixHourWindow() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    XCTAssertFalse(
      SongBriefSnapshotRefresh.shouldReplacePendingRequest(
        earliestBeginDate: nil,
        now: now
      )
    )
    XCTAssertFalse(
      SongBriefSnapshotRefresh.shouldReplacePendingRequest(
        earliestBeginDate: now.addingTimeInterval(6 * 60 * 60),
        now: now
      )
    )
    XCTAssertFalse(
      SongBriefSnapshotRefresh.shouldReplacePendingRequest(
        earliestBeginDate: now.addingTimeInterval(6 * 60 * 60 + 5 * 60),
        now: now
      )
    )
    XCTAssertTrue(
      SongBriefSnapshotRefresh.shouldReplacePendingRequest(
        earliestBeginDate: now.addingTimeInterval(6 * 60 * 60 + 5 * 60 + 1),
        now: now
      )
    )
  }

  func testSnapshotRefreshHistoryKeepsOnlyUserFacingOutcomes() {
    XCTAssertEqual(
      SnapshotRefreshLogStore.recentEventName("schedule_kept"),
      "ios_execution_waiting"
    )
    XCTAssertEqual(
      SnapshotRefreshLogStore.recentEventName("capture_succeeded"),
      "record_updated"
    )
    XCTAssertEqual(
      SnapshotRefreshLogStore.recentEventName(
        "cloud_upload_completed",
        details: ["uploaded": true]
      ),
      "icloud_sync_completed"
    )
    XCTAssertEqual(
      SnapshotRefreshLogStore.recentEventName(
        "cloud_upload_completed",
        details: ["uploaded": false]
      ),
      "icloud_sync_deferred"
    )
    XCTAssertNil(SnapshotRefreshLogStore.recentEventName("task_completed"))
    XCTAssertNil(SnapshotRefreshLogStore.recentEventName("cloud_upload_started"))
  }

  func testSnapshotRefreshHistoryCoalescesAndMigratesRawEvents() {
    let events = SnapshotRefreshLogStore.normalizedRecentEvents([
      ["event": "schedule_kept", "timestampMillis": 1_000],
      ["event": "schedule_kept", "timestampMillis": 2_000],
      ["event": "capture_succeeded", "timestampMillis": 3_000],
      ["event": "cloud_upload_started", "timestampMillis": 4_000],
      ["event": "task_expired", "timestampMillis": 5_000],
      ["event": "task_completed", "timestampMillis": 6_000],
    ])

    XCTAssertEqual(events.count, 3)
    XCTAssertEqual(events[0]["event"] as? String, "ios_execution_waiting")
    XCTAssertEqual(events[1]["event"] as? String, "record_updated")
    XCTAssertEqual(events[2]["event"] as? String, "icloud_sync_deferred")
  }

  func testSnapshotOperationCoordinatorRunsAsyncWorkInFIFOOrder() {
    let coordinator = SnapshotOperationCoordinator(
      label: "app.songbrief.tests.snapshot-operation-coordinator"
    )
    let firstStarted = expectation(description: "first operation started")
    let secondStarted = expectation(description: "second operation started")
    let lock = NSLock()
    var starts: [String] = []
    var finishFirst: (() -> Void)?

    coordinator.enqueue { finished in
      lock.lock()
      starts.append("first")
      finishFirst = finished
      lock.unlock()
      firstStarted.fulfill()
    }
    coordinator.enqueue { finished in
      lock.lock()
      starts.append("second")
      lock.unlock()
      secondStarted.fulfill()
      finished()
    }

    wait(for: [firstStarted], timeout: 1)
    lock.lock()
    XCTAssertEqual(starts, ["first"])
    let release = finishFirst
    lock.unlock()

    release?()
    wait(for: [secondStarted], timeout: 1)
    lock.lock()
    XCTAssertEqual(starts, ["first", "second"])
    lock.unlock()
  }

  func testSnapshotMergeKeepsMonotonicCountersForSameFilterProfile() {
    let older = snapshot(capturedAt: 100, signature: "same", plays: 8)
    let newer = snapshot(capturedAt: 200, signature: "same", plays: 3)

    let merged = SnapshotMerge.merge(older, newer)

    XCTAssertEqual(number(merged["totalPlayCount"]), 8)
    XCTAssertEqual(merged["filterSignature"] as? String, "same")
  }

  func testSnapshotMergeKeepsCorrectedSecondsWithTheirPlayCount() throws {
    let older = snapshot(capturedAt: 100, signature: "same", plays: 100)
    var newer = snapshot(capturedAt: 200, signature: "same", plays: 101)
    var tracks = try XCTUnwrap(newer["tracks"] as? [[String: Any]])
    tracks[0]["listeningSeconds"] = 101 * 170
    newer["tracks"] = tracks
    for merged in [SnapshotMerge.merge(older, newer), SnapshotMerge.merge(newer, older)] {
      let track = try XCTUnwrap((merged["tracks"] as? [[String: Any]])?.first)
      XCTAssertEqual(number(track["playCount"]), 101)
      XCTAssertEqual(number(track["listeningSeconds"]), 101 * 170)
    }
  }

  func testSnapshotMergeUsesConservativeCountersWhenFilterProfileChanges() {
    let unfiltered = snapshot(capturedAt: 100, signature: "old", plays: 8)
    let filtered = snapshot(capturedAt: 200, signature: "new", plays: 3)

    let merged = SnapshotMerge.merge(unfiltered, filtered)

    XCTAssertEqual(number(merged["totalPlayCount"]), 3)
    XCTAssertEqual(merged["filterSignature"] as? String, "new")
    let tracks = merged["tracks"] as? [[String: Any]]
    XCTAssertEqual(tracks?.count, 1)
    XCTAssertEqual(tracks?.first?["id"] as? String, "track-new")
  }

  func testSnapshotMergePrefersTheActiveFilterProfileOverNewerLegacyData() {
    let filtered = snapshot(capturedAt: 100, signature: "filtered", plays: 3)
    let unfiltered = snapshot(capturedAt: 200, signature: "unfiltered", plays: 8)

    let merged = SnapshotMerge.merge(
      filtered,
      unfiltered,
      preferredFilterSignature: "filtered"
    )

    XCTAssertEqual(number(merged["totalPlayCount"]), 3)
    XCTAssertEqual(merged["filterSignature"] as? String, "filtered")
  }

  func testSnapshotMergeAllowsAnIntentionalChangeToTheActiveProfile() {
    let filtered = snapshot(capturedAt: 100, signature: "filtered", plays: 3)
    let unfiltered = snapshot(capturedAt: 200, signature: "unfiltered", plays: 8)

    let merged = SnapshotMerge.merge(
      filtered,
      unfiltered,
      preferredFilterSignature: "unfiltered"
    )

    XCTAssertEqual(number(merged["totalPlayCount"]), 8)
    XCTAssertEqual(merged["filterSignature"] as? String, "unfiltered")
  }

  func testSnapshotMergePrefersSignedDataToLegacyUnsignedData() {
    let filtered = snapshot(capturedAt: 100, signature: "filtered", plays: 3)
    var legacy = snapshot(capturedAt: 200, signature: "legacy", plays: 8)
    legacy.removeValue(forKey: "filterSignature")

    let merged = SnapshotMerge.merge(filtered, legacy)

    XCTAssertEqual(number(merged["totalPlayCount"]), 3)
    XCTAssertEqual(merged["filterSignature"] as? String, "filtered")
  }

  func testCloudOnlyImportRejectsAProfileMismatchWhenExclusionsAreActive() {
    let unfiltered = snapshot(capturedAt: 200, signature: "unfiltered", plays: 8)

    XCTAssertFalse(
      SnapshotMerge.canImportCloudOnlySnapshot(
        unfiltered,
        activeFilterSignature: "filtered",
        hasActiveExclusions: true
      )
    )
    XCTAssertTrue(
      SnapshotMerge.canImportCloudOnlySnapshot(
        unfiltered,
        activeFilterSignature: "unfiltered",
        hasActiveExclusions: true
      )
    )
    XCTAssertTrue(
      SnapshotMerge.canImportCloudOnlySnapshot(
        unfiltered,
        activeFilterSignature: "filtered",
        hasActiveExclusions: false
      )
    )
  }

  func testWidgetDailyTrendKeepsMissingDaysDistinctFromZeroGrowth() {
    let snapshots = [
      widgetSnapshot(dateKey: "2026-07-18", plays: 10),
      widgetSnapshot(dateKey: "2026-07-19", plays: 10),
      widgetSnapshot(dateKey: "2026-07-21", plays: 15),
      widgetSnapshot(dateKey: "2026-07-22", plays: 18),
    ]

    let values = SongBriefWidgetDataStore.dailyPlayDeltas(from: snapshots)

    XCTAssertEqual(values.count, 7)
    XCTAssertEqual(values.last?["dateKey"] as? String, "2026-07-22")
    XCTAssertEqual(values.last?["hasData"] as? Bool, true)
    XCTAssertEqual(number(values.last?["playDelta"]), 3)
    XCTAssertEqual(number(values.last?["listeningSecondsDelta"]), 180)
    XCTAssertEqual(values[3]["dateKey"] as? String, "2026-07-19")
    XCTAssertEqual(values[3]["hasData"] as? Bool, true)
    XCTAssertEqual(number(values[3]["playDelta"]), 0)
    XCTAssertEqual(values[5]["dateKey"] as? String, "2026-07-21")
    XCTAssertEqual(values[5]["hasData"] as? Bool, false)
  }

  func testWidgetDailyTrendDoesNotCompareDifferentFilterProfiles() {
    let snapshots = [
      widgetSnapshot(dateKey: "2026-07-21", plays: 10, signature: "before"),
      widgetSnapshot(dateKey: "2026-07-22", plays: 18, signature: "after"),
    ]

    let values = SongBriefWidgetDataStore.dailyPlayDeltas(from: snapshots)

    XCTAssertEqual(values.last?["hasData"] as? Bool, false)
    XCTAssertEqual(number(values.last?["playDelta"]), 0)
  }

  private func snapshot(
    capturedAt: Int,
    signature: String,
    plays: Int
  ) -> [String: Any] {
    [
      "dateKey": "2026-07-10",
      "capturedAtMillis": capturedAt,
      "source": "foreground",
      "filterSignature": signature,
      "trackCount": 1,
      "totalPlayCount": plays,
      "totalSkipCount": 0,
      "totalListeningSeconds": plays * 180,
      "tracks": [[
        "id": "track-\(signature)",
        "title": "Track",
        "artist": "Artist",
        "albumTitle": "Album",
        "playCount": plays,
        "skipCount": 0,
        "listeningSeconds": plays * 180,
      ]],
    ]
  }

  private func widgetSnapshot(
    dateKey: String,
    plays: Int,
    signature: String = "same"
  ) -> [String: Any] {
    [
      "dateKey": dateKey,
      "filterSignature": signature,
      "totalPlayCount": plays,
      "totalListeningSeconds": plays * 60,
      "tracks": [[
        "id": "track-1",
        "playCount": plays,
        "listeningSeconds": plays * 60,
      ]],
    ]
  }

  private func number(_ value: Any?) -> Int {
    (value as? NSNumber)?.intValue ?? 0
  }
}
