import CloudKit
import CryptoKit
import Foundation
import XCTest
@testable import Runner

final class SnapshotCloudSyncTests: XCTestCase {
  func testDiagnosticFieldInventoryMeasuresAvailableValuesWithoutExposingThem() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try Data([1, 2, 3, 4]).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    let record = CKRecord(recordType: "DailySnapshot")
    record["text"] = "音楽" as CKRecordValue
    record["data"] = Data([1, 2, 3]) as CKRecordValue
    record["asset"] = CKAsset(fileURL: url)
    record["count"] = NSNumber(value: 12)
    record["names"] = ["音", "ab"] as CKRecordValue
    record["many"] = Array(repeating: "x", count: 257) as CKRecordValue
    record["assets"] = [CKAsset(fileURL: url)] as CKRecordValue
    record["date"] = Date(timeIntervalSince1970: 1) as CKRecordValue
    record["reference"] = CKRecord.Reference(recordID: CKRecord.ID(recordName: "other"), action: .none)
    let rows = SnapshotCloudSync.diagnosticFieldInventory(record)
    let fields = Dictionary(uniqueKeysWithValues: rows.map { ($0["name"] as! String, $0) })
    XCTAssertEqual(fields["text"]?["bytes"] as? Int, 6)
    XCTAssertEqual(fields["data"]?["bytes"] as? Int, 3)
    XCTAssertEqual(fields["asset"]?["bytes"] as? Int, 4)
    XCTAssertNil(fields["asset"]?["reason"])
    XCTAssertEqual(fields["count"]?["type"] as? String, "number")
    XCTAssertTrue(fields["count"]?["bytes"] is NSNull)
    XCTAssertEqual(fields["names"]?["bytes"] as? Int, 5)
    XCTAssertEqual(fields["assets"]?["bytes"] as? Int, 4)
    XCTAssertEqual(fields["many"]?["measuredBytes"] as? Int, 256)
    XCTAssertEqual(fields["many"]?["truncated"] as? Bool, true)
    XCTAssertTrue(fields["many"]?["bytes"] is NSNull)
    XCTAssertEqual(fields["date"]?["type"] as? String, "date")
    XCTAssertEqual(fields["reference"]?["type"] as? String, "reference")
    XCTAssertFalse(String(describing: rows).contains("音楽"))
    XCTAssertFalse(String(describing: rows).contains(url.path))
    XCTAssertTrue(JSONSerialization.isValidJSONObject(rows))
    let json = try JSONSerialization.data(withJSONObject: rows)
    let text = try XCTUnwrap(String(data: json, encoding: .utf8))
    XCTAssertFalse(text.contains("音楽"))
    XCTAssertFalse(text.contains(url.path))

    try FileManager.default.removeItem(at: url)
    let missing = SnapshotCloudSync.diagnosticFieldInventory(record)
      .first { $0["name"] as? String == "asset" }
    XCTAssertTrue(missing?["bytes"] is NSNull)
    XCTAssertEqual(missing?["reason"] as? String, "asset_file_unavailable")
    let missingArray = SnapshotCloudSync.diagnosticFieldInventory(record)
      .first { $0["name"] as? String == "assets" }
    XCTAssertEqual(missingArray?["complete"] as? Bool, false)
    XCTAssertTrue(missingArray?["bytes"] is NSNull)
  }

  func testInventoryCompletenessRequiresEveryZoneAndPageToSucceed() {
    let drained: [String: Any] = ["status": "drained", "hasMore": false, "recordErrors": 0, "truncated": false, "unknownPayloadTypes": 0]
    XCTAssertTrue(SnapshotCloudSync.inventoryPagesDrained(zoneEnumerationSucceeded: true, zones: [drained, drained]))
    XCTAssertFalse(SnapshotCloudSync.inventoryPagesDrained(zoneEnumerationSucceeded: false, zones: [drained]))
    XCTAssertFalse(SnapshotCloudSync.inventoryPagesDrained(zoneEnumerationSucceeded: true, zones: []))
    let failures: [[String: Any]] = [
      ["status": "error", "hasMore": NSNull(), "recordErrors": 0, "truncated": false], // cursor unknown: index, permission, network
      ["status": "limited", "hasMore": true, "recordErrors": 0, "truncated": true], // cursor remains
      ["status": "timed_out", "hasMore": NSNull(), "recordErrors": 0, "truncated": false],
      ["status": "partial", "hasMore": false, "recordErrors": 1, "truncated": false], // per-record failure
      ["status": "drained", "hasMore": true, "recordErrors": 0, "truncated": false],
      ["status": "drained", "hasMore": false, "recordErrors": 0, "truncated": true],
      ["status": "drained", "hasMore": false, "truncated": false], // missing error count is not success
    ]
    for failed in failures {
      XCTAssertFalse(SnapshotCloudSync.inventoryPagesDrained(zoneEnumerationSucceeded: true, zones: [drained, failed]))
      var incomplete = failed
      incomplete["unknownPayloadTypes"] = 0
      XCTAssertFalse(SnapshotCloudSync.inventoryPayloadSizesComplete(zones: [drained, incomplete]))
    }
    XCTAssertTrue(SnapshotCloudSync.inventoryPayloadSizesComplete(zones: [drained]))
    XCTAssertFalse(SnapshotCloudSync.inventoryPayloadSizesComplete(zones: []))
    XCTAssertFalse(SnapshotCloudSync.inventoryPayloadSizesComplete(zones: [drained, ["unknownPayloadTypes": 1]]))
    XCTAssertFalse(SnapshotCloudSync.inventoryPayloadSizesComplete(zones: [[:]]))
  }

  func testInventoryRetriesOnlyTransientErrorsAndRespectsRetryAfter() {
    func cloudError(_ code: CKError.Code, _ retryAfter: Any? = nil) -> NSError {
      var info: [String: Any] = [:]
      if let retryAfter { info[CKErrorRetryAfterKey] = retryAfter }
      return NSError(domain: CKErrorDomain, code: code.rawValue, userInfo: info)
    }
    // CloudKit exposes retry-after as NSNumber in NSError.userInfo. Exercise
    // both integer and floating representations rather than a synthetic CKError
    // whose computed retryAfterSeconds does not expose these test values.
    XCTAssertEqual(SnapshotCloudSync.inventoryRetryDelay(cloudError(.requestRateLimited, NSNumber(value: 5)), attempt: 0), 5)
    XCTAssertEqual(SnapshotCloudSync.inventoryRetryDelay(cloudError(.serviceUnavailable, NSNumber(value: 2.5)), attempt: 0), 2.5)
    XCTAssertEqual(SnapshotCloudSync.inventoryRetryDelay(cloudError(.zoneBusy, NSNumber(value: 3)), attempt: 1), 3)
    XCTAssertEqual(SnapshotCloudSync.inventoryRetryDelay(cloudError(.zoneBusy), attempt: 1), 2)
    XCTAssertEqual(SnapshotCloudSync.inventoryRetryDelay(cloudError(.requestRateLimited, NSNumber(value: 0.25)), attempt: 0), 1)
    XCTAssertNil(SnapshotCloudSync.inventoryRetryDelay(cloudError(.requestRateLimited, NSNumber(value: 5)), attempt: 2))
    XCTAssertNil(SnapshotCloudSync.inventoryRetryDelay(cloudError(.serviceUnavailable, NSNumber(value: 31)), attempt: 0))
    XCTAssertNil(SnapshotCloudSync.inventoryRetryDelay(cloudError(.requestRateLimited, NSNumber(value: Double.nan)), attempt: 0))
    XCTAssertNil(SnapshotCloudSync.inventoryRetryDelay(cloudError(.requestRateLimited, NSNumber(value: -1)), attempt: 0))
    XCTAssertNil(SnapshotCloudSync.inventoryRetryDelay(cloudError(.requestRateLimited, NSNumber(value: true)), attempt: 0))
    XCTAssertNil(SnapshotCloudSync.inventoryRetryDelay(cloudError(.requestRateLimited, "5"), attempt: 0))
    XCTAssertNil(SnapshotCloudSync.inventoryRetryDelay(cloudError(.permissionFailure), attempt: 0))
    XCTAssertNil(SnapshotCloudSync.inventoryRetryDelay(NSError(domain: "OtherDomain", code: CKError.Code.requestRateLimited.rawValue), attempt: 0))
  }

  func testMissingItemClassificationRejectsEmptyAndMixedPartialErrors() {
    let id = CKRecord.ID(recordName: "2026-11-28")
    let empty: [CKRecord.ID: Error] = [:]
    let noDetails = CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: empty])
    XCTAssertFalse(SnapshotCloudSync.isMissingItemError(noDetails))
    let missing = CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: [id: CKError(.unknownItem)]])
    XCTAssertTrue(SnapshotCloudSync.isMissingItemError(missing))
    let other = CKRecord.ID(recordName: "2026-11-27")
    let mixed = CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: [id: CKError(.unknownItem), other: CKError(.permissionFailure)]])
    XCTAssertFalse(SnapshotCloudSync.isMissingItemError(mixed))
  }

  func testDiagnosticRecordCallbacksDetectIndividualFailures() {
    XCTAssertNil(SnapshotCloudSync.diagnosticRecordFetchError(nil, hasRecord: true, hasRecordID: true))
    XCTAssertNil(SnapshotCloudSync.diagnosticRecordFetchError(CKError(.unknownItem), hasRecord: false, hasRecordID: true))
    XCTAssertNotNil(SnapshotCloudSync.diagnosticRecordFetchError(CKError(.unknownItem), hasRecord: false, hasRecordID: false))
    XCTAssertNotNil(SnapshotCloudSync.diagnosticRecordFetchError(CKError(.unknownItem), hasRecord: true, hasRecordID: true))
    XCTAssertNotNil(SnapshotCloudSync.diagnosticRecordFetchError(CKError(.permissionFailure), hasRecord: false, hasRecordID: true))
    XCTAssertNotNil(SnapshotCloudSync.diagnosticRecordFetchError(nil, hasRecord: false, hasRecordID: true))
    XCTAssertNotNil(SnapshotCloudSync.diagnosticRecordFetchError(nil, hasRecord: true, hasRecordID: false))
  }

  func testSyncFetchRequiresAValidOutcomeForEveryRequestedRecord() {
    let first = CKRecord.ID(recordName: "2026-11-27")
    let second = CKRecord.ID(recordName: "2026-11-28")
    let firstRecord = CKRecord(recordType: "DailySnapshot", recordID: first)
    let missingError = CKError(.unknownItem)

    var complete = SnapshotCloudSync.RecordFetchValidation(ids: [first, second])
    XCTAssertTrue(complete.observe(record: firstRecord, recordID: first, error: nil))
    XCTAssertTrue(complete.observe(record: nil, recordID: second, error: missingError))
    XCTAssertNil(complete.resultError(operationError: nil))
    let partial = CKError(.partialFailure, userInfo: [CKPartialErrorsByItemIDKey: [second: missingError]])
    XCTAssertNil(complete.resultError(operationError: partial))

    var failed = SnapshotCloudSync.RecordFetchValidation(ids: [first, second])
    XCTAssertTrue(failed.observe(record: firstRecord, recordID: first, error: nil))
    XCTAssertFalse(failed.observe(record: nil, recordID: second, error: CKError(.permissionFailure)))
    XCTAssertNotNil(failed.resultError(operationError: nil))

    var omitted = SnapshotCloudSync.RecordFetchValidation(ids: [first, second])
    XCTAssertTrue(omitted.observe(record: firstRecord, recordID: first, error: nil))
    XCTAssertNotNil(omitted.resultError(operationError: nil))
    XCTAssertNotNil(omitted.resultError(operationError: partial))

    var duplicate = SnapshotCloudSync.RecordFetchValidation(ids: [first])
    XCTAssertTrue(duplicate.observe(record: firstRecord, recordID: first, error: nil))
    XCTAssertFalse(duplicate.observe(record: firstRecord, recordID: first, error: nil))
    XCTAssertNotNil(duplicate.resultError(operationError: nil))

    var mismatched = SnapshotCloudSync.RecordFetchValidation(ids: [second])
    XCTAssertFalse(mismatched.observe(record: firstRecord, recordID: second, error: nil))
    XCTAssertNotNil(mismatched.resultError(operationError: nil))

    let operationFailure = CKError(.invalidArguments)
    var rejectedLegacy = SnapshotCloudSync.RecordFetchValidation(ids: [first])
    XCTAssertFalse(rejectedLegacy.observe(record: nil, recordID: nil, error: operationFailure))
    XCTAssertEqual((rejectedLegacy.resultError(operationError: operationFailure) as? CKError)?.code, .invalidArguments)
  }

  func testSupplementalSaveFetchRejectsAmbiguousOrFailedResults() {
    let id = CKRecord.ID(recordName: "supplemental-history")
    let record = CKRecord(recordType: "DailySnapshot", recordID: id)
    let other = CKRecord(recordType: "DailySnapshot", recordID: CKRecord.ID(recordName: "other"))
    XCTAssertNil(SnapshotCloudSync.singleRecordFetchError(record: record, expectedID: id, error: nil))
    XCTAssertNil(SnapshotCloudSync.singleRecordFetchError(record: nil, expectedID: id, error: CKError(.unknownItem)))
    XCTAssertNotNil(SnapshotCloudSync.singleRecordFetchError(record: nil, expectedID: id, error: nil))
    XCTAssertNotNil(SnapshotCloudSync.singleRecordFetchError(record: record, expectedID: id, error: CKError(.unknownItem)))
    XCTAssertNotNil(SnapshotCloudSync.singleRecordFetchError(record: nil, expectedID: id, error: CKError(.permissionFailure)))
    XCTAssertNotNil(SnapshotCloudSync.singleRecordFetchError(record: other, expectedID: id, error: nil))
  }

  func testDiagnosticFetchCoverageRejectsMissingDuplicateUnexpectedAndMismatchedCallbacks() {
    XCTAssertFalse(SnapshotCloudSync.diagnosticRecordNameIsValid(""))
    XCTAssertTrue(SnapshotCloudSync.diagnosticRecordNameIsValid("2026-11-28"))
    let first = CKRecord.ID(recordName: "2026-11-27")
    let second = CKRecord.ID(recordName: "2026-11-28")
    let unexpected = CKRecord.ID(recordName: "2026-11-29")
    var complete = SnapshotCloudSync.DiagnosticFetchCoverage(ids: [first, second])
    XCTAssertTrue(complete.observe(callbackID: first, returnedRecordID: first))
    // An identified unknownItem callback has no returned record and is still a response.
    XCTAssertTrue(complete.observe(callbackID: second, returnedRecordID: nil))
    XCTAssertTrue(complete.isComplete)

    var missing = SnapshotCloudSync.DiagnosticFetchCoverage(ids: [first, second])
    XCTAssertTrue(missing.observe(callbackID: first, returnedRecordID: first))
    XCTAssertFalse(missing.isComplete)

    var duplicate = SnapshotCloudSync.DiagnosticFetchCoverage(ids: [first])
    XCTAssertTrue(duplicate.observe(callbackID: first, returnedRecordID: first))
    XCTAssertFalse(duplicate.observe(callbackID: first, returnedRecordID: first))
    XCTAssertFalse(duplicate.isComplete)

    var extra = SnapshotCloudSync.DiagnosticFetchCoverage(ids: [first])
    XCTAssertFalse(extra.observe(callbackID: unexpected, returnedRecordID: unexpected))
    XCTAssertTrue(extra.observe(callbackID: first, returnedRecordID: first))
    XCTAssertFalse(extra.isComplete)

    var mismatch = SnapshotCloudSync.DiagnosticFetchCoverage(ids: [first])
    XCTAssertFalse(mismatch.observe(callbackID: first, returnedRecordID: second))
    XCTAssertFalse(mismatch.observe(callbackID: nil, returnedRecordID: nil))
    XCTAssertFalse(mismatch.isComplete)

    var repeatedRequest = SnapshotCloudSync.DiagnosticFetchCoverage(ids: [first, first])
    XCTAssertTrue(repeatedRequest.observe(callbackID: first, returnedRecordID: first))
    XCTAssertFalse(repeatedRequest.isComplete)
  }

  func testCloudControlRecordNamesAndLegacyPolicyMerge() throws {
    XCTAssertFalse(SnapshotCloudSync.supplementalHistoryRecordName.hasPrefix("_"))
    XCTAssertFalse(SnapshotCloudSync.deletionPolicyRecordName.hasPrefix("_"))
    func record(_ name: String, _ cutoff: Int64) throws -> CKRecord {
      let record = CKRecord(recordType: "DailySnapshot", recordID: CKRecord.ID(recordName: name))
      let policy = SnapshotDeletionPolicy(deletedBeforeDateKey: nil, deleteAllThroughMillis: cutoff)
      let data = try JSONSerialization.data(withJSONObject: policy.payload(kind: "songbriefDeletionPolicy"))
      record["payload"] = String(decoding: data, as: UTF8.self) as CKRecordValue
      return record
    }
    let current = try record(SnapshotCloudSync.deletionPolicyRecordName, 100)
    let legacy = try record("_songbrief_deletion_policy_v1", 200)
    let merged = SnapshotCloudSync.mergedDeletionPolicy(records: [current.recordID: current, legacy.recordID: legacy])
    XCTAssertEqual(merged?.deleteAllThroughMillis, 200)
    legacy["payload"] = "invalid" as CKRecordValue
    XCTAssertNil(SnapshotCloudSync.mergedDeletionPolicy(records: [legacy.recordID: legacy]))
    let rejected = CKError(.partialFailure, userInfo: [
      CKPartialErrorsByItemIDKey: [legacy.recordID: CKError(.invalidArguments)],
    ])
    XCTAssertTrue(SnapshotCloudSync.isRejectedLegacyName(rejected, recordID: legacy.recordID))
    XCTAssertFalse(SnapshotCloudSync.isRejectedLegacyName(CKError(.networkFailure), recordID: legacy.recordID))
  }
  func testDeletionPolicyMergesBothMonotonicFrontiers() {
    let first = SnapshotDeletionPolicy(
      deletedBeforeDateKey: "2026-01-01",
      deleteAllThroughMillis: 100
    )
    let second = SnapshotDeletionPolicy(
      deletedBeforeDateKey: "2025-01-01",
      deleteAllThroughMillis: 200
    )

    let merged = first.merged(with: second)

    XCTAssertEqual(merged.deletedBeforeDateKey, "2026-01-01")
    XCTAssertEqual(merged.deleteAllThroughMillis, 200)
  }

  func testPendingPolicySubsumptionKeepsNewerDeletionRequests() {
    let pushed = SnapshotDeletionPolicy(
      deletedBeforeDateKey: "2026-01-01",
      deleteAllThroughMillis: 200
    )
    let covered = SnapshotDeletionPolicy(
      deletedBeforeDateKey: "2025-06-01",
      deleteAllThroughMillis: 100
    )
    let newer = SnapshotDeletionPolicy(
      deletedBeforeDateKey: nil,
      deleteAllThroughMillis: 300
    )

    XCTAssertTrue(pushed.subsumes(covered))
    XCTAssertTrue(pushed.subsumes(.empty))
    XCTAssertFalse(pushed.subsumes(newer))
  }

  func testCandidateWindowIsThrottledAfterARecentFullSync() {
    let now = Date()
    let recent = now.addingTimeInterval(-60 * 60)
    let stale = now.addingTimeInterval(-SnapshotCloudSync.fullSyncInterval - 1)
    let future = now.addingTimeInterval(60)

    XCTAssertEqual(
      SnapshotCloudSync.candidateWindowDays(
        lastFullSyncAt: recent, now: now, forceFull: false
      ),
      SnapshotCloudSync.incrementalWindowDays
    )
    XCTAssertEqual(
      SnapshotCloudSync.candidateWindowDays(
        lastFullSyncAt: nil, now: now, forceFull: false
      ),
      SnapshotCloudSync.maxTrackedDays
    )
    XCTAssertEqual(
      SnapshotCloudSync.candidateWindowDays(
        lastFullSyncAt: stale, now: now, forceFull: false
      ),
      SnapshotCloudSync.maxTrackedDays
    )
    XCTAssertEqual(
      SnapshotCloudSync.candidateWindowDays(
        lastFullSyncAt: future, now: now, forceFull: false
      ),
      SnapshotCloudSync.maxTrackedDays
    )
    XCTAssertEqual(
      SnapshotCloudSync.candidateWindowDays(
        lastFullSyncAt: recent, now: now, forceFull: true
      ),
      SnapshotCloudSync.maxTrackedDays
    )
  }

  func testDeleteAllFrontierAllowsALaterCaptureOnTheSameDay() {
    let policy = SnapshotDeletionPolicy(
      deletedBeforeDateKey: nil,
      deleteAllThroughMillis: 200
    )

    XCTAssertTrue(
      policy.deletes(snapshot(dateKey: "2026-09-21", capturedAtMillis: 200))
    )
    XCTAssertFalse(
      policy.deletes(snapshot(dateKey: "2026-09-21", capturedAtMillis: 201))
    )
  }

  func testDateFrontierAlwaysDeletesOlderDays() {
    let policy = SnapshotDeletionPolicy(
      deletedBeforeDateKey: "2026-09-21",
      deleteAllThroughMillis: nil
    )

    XCTAssertTrue(
      policy.deletes(snapshot(dateKey: "2026-09-20", capturedAtMillis: 999))
    )
    XCTAssertFalse(
      policy.deletes(snapshot(dateKey: "2026-09-21", capturedAtMillis: 1))
    )
  }

  func testDeletionPolicyPayloadRoundTripsWithoutNewCloudKitFields() {
    let policy = SnapshotDeletionPolicy(
      deletedBeforeDateKey: "2026-01-01",
      deleteAllThroughMillis: 123
    )

    let decoded = SnapshotDeletionPolicy(
      payload: policy.payload(kind: "songbriefDeletionPolicy"),
      expectedKind: "songbriefDeletionPolicy"
    )

    XCTAssertEqual(decoded, policy)
  }

  func testDeletionPolicyRejectsMalformedControlPayload() {
    XCTAssertNil(
      SnapshotDeletionPolicy(
        payload: [
          "kind": "songbriefDeletionPolicy",
          "version": 1,
          "deletedBeforeDateKey": 123,
        ],
        expectedKind: "songbriefDeletionPolicy"
      )
    )
    XCTAssertNil(
      SnapshotDeletionPolicy(
        payload: [
          "kind": "songbriefDeletionPolicy",
          "version": 2,
          "deleteAllThroughMillis": 123,
        ],
        expectedKind: "songbriefDeletionPolicy"
      )
    )
  }

  func testConflictRetriesKeepReplacementPolicyAcrossMultipleStaleServers() throws {
    let policy = SnapshotDeletionPolicy(
      deletedBeforeDateKey: nil,
      deleteAllThroughMillis: 200
    )
    var fresh = cloudSnapshot(capturedAtMillis: 300, plays: 3)
    fresh["_replacesDeletionPolicy"] = policy.payload(kind: "songbriefDeletionPolicy")
    let firstClient = cloudRecord(snapshot: fresh)
    let firstStaleServer = cloudRecord(
      snapshot: cloudSnapshot(capturedAtMillis: 100, plays: 100)
    )

    let firstRetry = try XCTUnwrap(
      SnapshotCloudSync.mergeConflict(client: firstClient, server: firstStaleServer)
    )
    let secondStaleServer = cloudRecord(
      snapshot: cloudSnapshot(capturedAtMillis: 150, plays: 200)
    )
    let secondRetry = try XCTUnwrap(
      SnapshotCloudSync.mergeConflict(client: firstRetry, server: secondStaleServer)
    )
    let resolved = try decodedSnapshot(from: secondRetry)

    XCTAssertEqual((resolved["totalPlayCount"] as? NSNumber)?.intValue, 3)
    XCTAssertNotNil(resolved["_replacesDeletionPolicy"])
  }

  func testServerReplacementPolicyRejectsAStaleClientConflict() throws {
    let policy = SnapshotDeletionPolicy(
      deletedBeforeDateKey: nil,
      deleteAllThroughMillis: 200
    )
    var fresh = cloudSnapshot(capturedAtMillis: 300, plays: 3)
    fresh["_replacesDeletionPolicy"] = policy.payload(kind: "songbriefDeletionPolicy")
    let freshServer = cloudRecord(snapshot: fresh)
    let staleClient = cloudRecord(
      snapshot: cloudSnapshot(capturedAtMillis: 100, plays: 100)
    )

    let resolvedRecord = try XCTUnwrap(
      SnapshotCloudSync.mergeConflict(client: staleClient, server: freshServer)
    )
    let resolved = try decodedSnapshot(from: resolvedRecord)

    XCTAssertEqual((resolved["totalPlayCount"] as? NSNumber)?.intValue, 3)
  }

  func testFreshConflictPreservesPolicyForALaterStaleConflict() throws {
    let olderPolicy = SnapshotDeletionPolicy(
      deletedBeforeDateKey: nil,
      deleteAllThroughMillis: 150
    )
    let newerPolicy = SnapshotDeletionPolicy(
      deletedBeforeDateKey: nil,
      deleteAllThroughMillis: 200
    )
    var firstFresh = cloudSnapshot(capturedAtMillis: 300, plays: 3)
    firstFresh["_replacesDeletionPolicy"] = newerPolicy.payload(
      kind: "songbriefDeletionPolicy"
    )
    var secondFresh = cloudSnapshot(capturedAtMillis: 350, plays: 4)
    secondFresh["_replacesDeletionPolicy"] = olderPolicy.payload(
      kind: "songbriefDeletionPolicy"
    )

    let firstResolution = try XCTUnwrap(
      SnapshotCloudSync.mergeConflict(
        client: cloudRecord(snapshot: firstFresh),
        server: cloudRecord(snapshot: secondFresh)
      )
    )
    let stale = cloudRecord(snapshot: cloudSnapshot(capturedAtMillis: 100, plays: 100))
    let secondResolution = try XCTUnwrap(
      SnapshotCloudSync.mergeConflict(client: stale, server: firstResolution)
    )
    let resolved = try decodedSnapshot(from: secondResolution)

    XCTAssertEqual((resolved["totalPlayCount"] as? NSNumber)?.intValue, 4)
    let payload = try XCTUnwrap(resolved["_replacesDeletionPolicy"] as? [String: Any])
    let retainedPolicy = try XCTUnwrap(
      SnapshotDeletionPolicy(
        payload: payload,
        expectedKind: "songbriefDeletionPolicy"
      )
    )
    XCTAssertEqual(retainedPolicy.deleteAllThroughMillis, 200)
  }

  func testNewerDeletionRedactsAnOlderProtectedRecapture() throws {
    let olderPolicy = SnapshotDeletionPolicy(
      deletedBeforeDateKey: nil,
      deleteAllThroughMillis: 200
    )
    let newerPolicy = SnapshotDeletionPolicy(
      deletedBeforeDateKey: nil,
      deleteAllThroughMillis: 400
    )
    var recapture = cloudSnapshot(capturedAtMillis: 300, plays: 3)
    recapture["_replacesDeletionPolicy"] = olderPolicy.payload(
      kind: "songbriefDeletionPolicy"
    )
    var redaction = cloudSnapshot(capturedAtMillis: 150, plays: 0)
    redaction["source"] = "cloudDeletionRedaction"
    redaction["filterSignature"] = "songbriefDeletionRedactionV1"
    redaction["tracks"] = []
    redaction["_deletionPolicy"] = newerPolicy.payload(kind: "songbriefDeletionPolicy")

    let resolvedRecord = try XCTUnwrap(
      SnapshotCloudSync.mergeConflict(
        client: cloudRecord(snapshot: recapture),
        server: cloudRecord(snapshot: redaction)
      )
    )
    let resolved = try decodedSnapshot(from: resolvedRecord)

    XCTAssertEqual(resolved["source"] as? String, "cloudDeletionRedaction")
    XCTAssertEqual((resolved["totalPlayCount"] as? NSNumber)?.intValue, 0)
  }

  func testMergeRetainsTracksSelectedByTheNewerCapture() {
    let olderTracks: [[String: Any]] = (0..<500).map { index in
      [
        "id": "old-\(index)",
        "playCount": 1_000 - index,
        "skipCount": 0,
        "listeningSeconds": 10_000,
      ]
    }
    let newerTrack: [String: Any] = [
      "id": "new-low-count",
      "playCount": 1,
      "skipCount": 0,
      "listeningSeconds": 60,
    ]
    let older = librarySnapshot(capturedAtMillis: 100, tracks: olderTracks)
    let newer = librarySnapshot(capturedAtMillis: 200, tracks: [newerTrack])

    let merged = SnapshotMerge.merge(older, newer)
    let tracks = merged["tracks"] as? [[String: Any]]

    XCTAssertEqual(tracks?.count, 501)
    XCTAssertTrue(tracks?.contains { $0["id"] as? String == "new-low-count" } == true)
  }

  func testMergeMaxesCountersForATrackRetainedByTheNewerCapture() {
    let older = librarySnapshot(
      capturedAtMillis: 100,
      tracks: [["id": "same", "playCount": 10, "listeningSeconds": 600]]
    )
    let newer = librarySnapshot(
      capturedAtMillis: 200,
      tracks: [["id": "same", "playCount": 3, "listeningSeconds": 180]]
    )

    let merged = SnapshotMerge.merge(older, newer)
    let track = (merged["tracks"] as? [[String: Any]])?.first

    XCTAssertEqual((track?["playCount"] as? NSNumber)?.intValue, 10)
    XCTAssertEqual((track?["listeningSeconds"] as? NSNumber)?.intValue, 600)
  }

  func testNormalizationPreservesEveryTrackAndAggregate() throws {
    let tracks = (0..<1200).map { ["id": "track-\($0)", "playCount": $0] as [String: Any] }
    let original = librarySnapshot(capturedAtMillis: 100, tracks: tracks)
    let normalized = SnapshotMerge.normalized(original)
    let data = try JSONSerialization.data(withJSONObject: normalized)
    let decoded = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertEqual((decoded["tracks"] as? [[String: Any]])?.count, 1200)
    XCTAssertEqual((decoded["trackCount"] as? NSNumber)?.intValue, 1200)
    XCTAssertEqual((decoded["totalPlayCount"] as? NSNumber)?.intValue, 10)
  }

  func testLargeMergeRetainsUnionAndUsesNewMetadataWithMaximumCounters() throws {
    let olderTracks = (0..<800).map {
      ["id": String(format: "%04d", $0), "playCount": 20, "title": "Old"] as [String: Any]
    }
    let newerTracks = (400..<1200).map {
      ["id": String(format: "%04d", $0), "playCount": 3, "title": "New"] as [String: Any]
    }
    let older = librarySnapshot(capturedAtMillis: 100, tracks: olderTracks)
    let newer = librarySnapshot(capturedAtMillis: 200, tracks: newerTracks)
    let merged = SnapshotMerge.merge(older, newer)
    let tracks = try XCTUnwrap(merged["tracks"] as? [[String: Any]])
    XCTAssertEqual(tracks.count, 1200)
    XCTAssertEqual(tracks.compactMap { $0["id"] as? String }, (0..<1200).map { String(format: "%04d", $0) })
    XCTAssertEqual(tracks[500]["title"] as? String, "New")
    XCTAssertEqual((tracks[500]["playCount"] as? NSNumber)?.intValue, 20)
    XCTAssertEqual((tracks[1000]["playCount"] as? NSNumber)?.intValue, 3)
    let reversed = SnapshotMerge.merge(newer, older)
    XCTAssertTrue(NSDictionary(dictionary: merged).isEqual(to: reversed))
  }

  func testCloudPayloadPreservesLargeSnapshotUsingCompression() throws {
    let tracks = (0..<12000).map {
      ["id": "track-\($0)", "playCount": $0, "title": String(repeating: "Long title ", count: 10)] as [String: Any]
    }
    let original = librarySnapshot(capturedAtMillis: 100, tracks: tracks)
    let payload = try SnapshotCloudSync.cloudPayload(for: original)
    XCTAssertTrue(payload.hasPrefix("songbrief:zlib:v1:"))
    XCTAssertLessThanOrEqual(payload.utf8.count, SnapshotCloudSync.maximumInlinePayloadBytes)
    let record = cloudRecord(snapshot: original)
    record["payload"] = payload as CKRecordValue
    let decoded = try XCTUnwrap(SnapshotCloudSync.snapshot(from: record))
    XCTAssertEqual((decoded["tracks"] as? [[String: Any]])?.count, 12000)
    XCTAssertEqual((decoded["trackCount"] as? NSNumber)?.intValue, 12000)
    XCTAssertTrue(NSDictionary(dictionary: SnapshotMerge.normalized(original)).isEqual(to: decoded))
  }

  func testCloudCompressionRoundTripsTwoIndependentIDFamiliesWithoutLoss() throws {
    // Reproduces the two ID families observed in the user's history without
    // assuming that similarly named tracks represent the same recording.
    let tracks: [[String: Any]] = (0..<5425).flatMap { index in
      ["a", "b"].map { family in
        ["id": "\(family)-\(index)", "playCount": index % 100,
         "title": "Track \(index)", "artist": "Artist"] as [String: Any]
      }
    }
    let original = librarySnapshot(capturedAtMillis: 100, tracks: tracks)
    let payload = try SnapshotCloudSync.cloudPayload(for: original)
    XCTAssertTrue(payload.hasPrefix("songbrief:zlib:v1:"))
    let record = cloudRecord(snapshot: original)
    record["payload"] = payload as CKRecordValue
    let decoded = try XCTUnwrap(SnapshotCloudSync.snapshot(from: record))
    let decodedTracks = try XCTUnwrap(decoded["tracks"] as? [[String: Any]])
    XCTAssertEqual(decodedTracks.count, 10850)
    XCTAssertEqual(Set(decodedTracks.compactMap { $0["id"] as? String }).count, 10850)
    XCTAssertTrue(NSDictionary(dictionary: SnapshotMerge.normalized(original)).isEqual(to: decoded))
  }

  func testSortedCloudPayloadIsDeterministicAndPreservesAllSnapshotFields() throws {
    let tracks: [[String: Any]] = (0..<1500).map { index in
      ["id": "id-\(index)", "playCount": index % 25, "skipCount": index % 3,
       "title": "Song \(index)", "artist": "Artist", "albumTitle": "Album",
       "albumArtist": "Artist", "genre": "Pop", "listeningSeconds": index * 120,
       "lastPlayedAtMillis": 1_000_000 + index] as [String: Any]
    }
    var original = librarySnapshot(capturedAtMillis: 100, tracks: tracks)
    original["futureField"] = ["unknown": "preserve"]
    let normalized = SnapshotMerge.normalized(original)
    let first = try SnapshotCloudSync.cloudPayload(for: original)
    let second = try SnapshotCloudSync.cloudPayload(for: original)
    XCTAssertEqual(first, second)
    XCTAssertTrue(first.hasPrefix("songbrief:zlib:v1:"))
    let prefix = "songbrief:zlib:v1:"
    let compressed = try XCTUnwrap(Data(base64Encoded: String(first.dropFirst(prefix.count))))
    let bytes = try (compressed as NSData).decompressed(using: .zlib) as Data
    let canonical = try JSONSerialization.data(withJSONObject: normalized, options: [.sortedKeys])
    let wireSnapshot = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
    XCTAssertTrue(NSDictionary(dictionary: SnapshotMerge.normalized(wireSnapshot)).isEqual(to: normalized))
    XCTAssertLessThan(first.utf8.count, canonical.count / 2)
    let record = cloudRecord(snapshot: original)
    record["payload"] = first as CKRecordValue
    let decoded = try XCTUnwrap(SnapshotCloudSync.snapshot(from: record))
    XCTAssertTrue(NSDictionary(dictionary: normalized).isEqual(to: decoded))
    XCTAssertEqual((decoded["tracks"] as? [[String: Any]])?.count, 1500)
  }

  func testGroupingForCompressionPreservesBothIDFamiliesAndAllFields() throws {
    let tracks: [[String: Any]] = ["a", "b"].flatMap { family in
      (0..<1200).map { index in
        ["id": "\(family)-\(String(format: "%04d", index))",
         "title": "Distinct track \(index)", "artist": "Performer \(index % 19)",
         "albumTitle": "Collection \(index % 37)", "playCount": index % 83,
         "skipCount": index % 7, "unknownField": "preserve-\(family)-\(index)"] as [String: Any]
      }
    }
    var original = librarySnapshot(capturedAtMillis: 100, tracks: tracks)
    original["filterSignature"] = "filter-v1"
    original["_replacesDeletionPolicy"] = "preserve"
    let normalized = SnapshotMerge.normalized(original)
    let canonical = try JSONSerialization.data(withJSONObject: normalized, options: [.sortedKeys])
    let ordinary = try (canonical as NSData).compressed(using: .zlib) as Data
    let payload = try SnapshotCloudSync.cloudPayload(for: original, optimizeGrouping: true)
    let prefix = "songbrief:zlib:v1:"
    XCTAssertTrue(payload.hasPrefix(prefix))
    let compressed = try XCTUnwrap(Data(base64Encoded: String(payload.dropFirst(prefix.count))))
    XCTAssertLessThan(compressed.count, ordinary.count)
    let record = cloudRecord(snapshot: original)
    record["payload"] = payload as CKRecordValue
    let decoded = try XCTUnwrap(SnapshotCloudSync.snapshot(from: record))
    XCTAssertTrue(NSDictionary(dictionary: normalized).isEqual(to: decoded))
    let decodedTracks = try XCTUnwrap(decoded["tracks"] as? [[String: Any]])
    XCTAssertEqual(decodedTracks.count, 2400)
    XCTAssertEqual(Set(decodedTracks.compactMap { $0["id"] as? String }).count, 2400)
    // The sync's semantic comparison must not interpret wire order as a change.
    XCTAssertTrue(NSDictionary(dictionary: decoded).isEqual(to: normalized))
  }

  func testCompressionDoesNotReorderDuplicateOrMissingTrackIDs() throws {
    for duplicate in [true, false] {
      var tracks: [[String: Any]] = ["a", "b"].flatMap { family in
        (0..<400).map { index in
          ["id": "\(family)-\(String(format: "%04d", index))",
           "title": "Distinct track \(index)", "artist": "Performer \(index % 19)",
           "albumTitle": "Collection \(index % 37)", "playCount": index % 83,
           "unknownField": "preserve-\(family)-\(index)"] as [String: Any]
        }
      }
      if duplicate {
        tracks[1]["id"] = tracks[0]["id"]
      } else {
        tracks[1].removeValue(forKey: "id")
      }
      let original = librarySnapshot(capturedAtMillis: 100, tracks: tracks)
      let canonical = try JSONSerialization.data(
        withJSONObject: SnapshotMerge.normalized(original), options: [.sortedKeys]
      )
      // Prove grouping would otherwise be chosen, so this test fails if the
      // duplicate/missing ID guard is accidentally removed.
      var grouped = SnapshotMerge.normalized(original)
      grouped["tracks"] = tracks.sorted { a, b in
        for key in ["artist", "albumTitle", "title", "id"] {
          let left = a[key] as? String ?? ""
          let right = b[key] as? String ?? ""
          if left != right { return left < right }
        }
        return false
      }
      let groupedData = try JSONSerialization.data(withJSONObject: grouped, options: [.sortedKeys])
      let groupedCompressed = try (groupedData as NSData).compressed(using: .zlib) as Data
      let canonicalCompressed = try (canonical as NSData).compressed(using: .zlib) as Data
      XCTAssertLessThan(groupedCompressed.count, canonicalCompressed.count)
      let payload = try SnapshotCloudSync.cloudPayload(for: original, optimizeGrouping: true)
      let prefix = "songbrief:zlib:v1:"
      XCTAssertTrue(payload.hasPrefix(prefix))
      let compressed = try XCTUnwrap(Data(base64Encoded: String(payload.dropFirst(prefix.count))))
      let bytes = try (compressed as NSData).decompressed(using: .zlib) as Data
      XCTAssertEqual(bytes, canonical)
    }
  }

  func testDefaultCompressionKeepsIDOrderForBackgroundAndBulkSaves() throws {
    let tracks: [[String: Any]] = (0..<600).map { index in
      ["id": "id-\(index)", "title": "Track \(600 - index)",
       "artist": "Artist \(index % 20)", "playCount": index] as [String: Any]
    }
    let original = librarySnapshot(capturedAtMillis: 100, tracks: tracks)
    let canonical = try JSONSerialization.data(
      withJSONObject: SnapshotMerge.normalized(original), options: [.sortedKeys]
    )
    let payload = try SnapshotCloudSync.cloudPayload(for: original)
    let prefix = "songbrief:zlib:v1:"
    XCTAssertTrue(payload.hasPrefix(prefix))
    let compressed = try XCTUnwrap(Data(base64Encoded: String(payload.dropFirst(prefix.count))))
    let bytes = try (compressed as NSData).decompressed(using: .zlib) as Data
    XCTAssertEqual(bytes, canonical)
  }

  func testRequiredGroupingKeepsOversizeConflictRetryUploadable() throws {
    // Deterministic high-entropy titles, repeated under independent ID
    // families: normal ID-order compression exceeds the inline limit, but
    // grouping the same observations fits without dropping any data.
    let titles = (0..<2500).map { index in
      (0..<5).map { part in
        SHA256.hash(data: Data("\(index)-\(part)".utf8))
          .map { String(format: "%02x", $0) }.joined()
      }.joined()
    }
    let tracks: [[String: Any]] = ["a", "b"].flatMap { family in
      (0..<2500).map { index in
        ["id": "\(family)-\(String(format: "%04d", index))",
         "title": titles[index], "artist": "Artist \(index % 19)",
         "albumTitle": "Album \(index % 37)", "playCount": index % 83] as [String: Any]
      }
    }
    let original = librarySnapshot(capturedAtMillis: 100, tracks: tracks)
    let canonical = try JSONSerialization.data(
      withJSONObject: SnapshotMerge.normalized(original), options: [.sortedKeys]
    )
    let compressed = try (canonical as NSData).compressed(using: .zlib) as Data
    let prefixBytes = "songbrief:zlib:v1:".utf8.count
    XCTAssertGreaterThan(canonical.count, SnapshotCloudSync.maximumInlinePayloadBytes)
    XCTAssertGreaterThan(prefixBytes + ((compressed.count + 2) / 3) * 4,
                         SnapshotCloudSync.maximumInlinePayloadBytes)

    // The default is also the conflict-retry mode. It may try grouping only
    // when the ordinary representation cannot be uploaded.
    let payload = try SnapshotCloudSync.cloudPayload(for: original)
    XCTAssertLessThanOrEqual(payload.utf8.count, SnapshotCloudSync.maximumInlinePayloadBytes)
    let record = cloudRecord(snapshot: original)
    record["payload"] = payload as CKRecordValue
    let decoded = try XCTUnwrap(SnapshotCloudSync.snapshot(from: record))
    XCTAssertTrue(NSDictionary(dictionary: SnapshotMerge.normalized(original)).isEqual(to: decoded))

    // Never reorder ambiguous IDs just to force the record under the limit.
    var ambiguousTracks = tracks
    ambiguousTracks[1]["id"] = ambiguousTracks[0]["id"]
    let ambiguous = librarySnapshot(capturedAtMillis: 100, tracks: ambiguousTracks)
    XCTAssertThrowsError(try SnapshotCloudSync.cloudPayload(for: ambiguous))
    XCTAssertEqual((ambiguous["tracks"] as? [[String: Any]])?.count, 5000)
  }

  func testExpiredBackgroundSaveDoesNotEnqueueOrReplacePreparedPayload() throws {
    let tracks: [[String: Any]] = (0..<800).map { index in
      ["id": "id-\(index)", "title": "Song \(index)", "playCount": index] as [String: Any]
    }
    let original = librarySnapshot(capturedAtMillis: 100, tracks: tracks)
    let record = cloudRecord(snapshot: original)
    let initialPayload = try XCTUnwrap(record["payload"] as? String)
    var checks = 0
    XCTAssertThrowsError(try SnapshotCloudSync.prepareRecordsForSave(
      [record], optimizeGrouping: true, shouldContinue: {
        checks += 1
        return checks < 3 // Expires after encoding but before assigning it.
      }
    )) { error in
      XCTAssertEqual((error as NSError).domain, "SongBriefSnapshotCloudSync")
      XCTAssertEqual((error as NSError).code, 3)
    }
    XCTAssertEqual(checks, 3)
    XCTAssertEqual(record["payload"] as? String, initialPayload)

    var enqueueCount = 0
    XCTAssertFalse(SnapshotCloudSync.enqueueIfActive({ false }) { enqueueCount += 1 })
    XCTAssertEqual(enqueueCount, 0)
    XCTAssertTrue(SnapshotCloudSync.enqueueIfActive({ true }) { enqueueCount += 1 })
    XCTAssertEqual(enqueueCount, 1)
  }

  func testExpirationBetweenPreparationAndEnqueueLeavesUploadUnsent() throws {
    let original = cloudSnapshot(capturedAtMillis: 100, plays: 4)
    let record = cloudRecord(snapshot: original)
    try SnapshotCloudSync.prepareRecordsForSave([record], optimizeGrouping: false) { true }
    var submitted = false
    XCTAssertFalse(SnapshotCloudSync.enqueueIfActive({ false }) { submitted = true })
    XCTAssertFalse(submitted)
    let decoded = try XCTUnwrap(SnapshotCloudSync.snapshot(from: record))
    XCTAssertTrue(NSDictionary(dictionary: SnapshotMerge.normalized(original)).isEqual(to: decoded))
  }

  func testExpiredCloudCompletionPreservesSuccessAndOriginalFailure() throws {
    var expiryChecks = 0
    let success = try XCTUnwrap(SnapshotCloudSync.terminalCloudSaveResult(
      savedCount: 1, error: nil, shouldContinue: { expiryChecks += 1; return false }
    ))
    XCTAssertEqual(success.savedCount, 1)
    XCTAssertNil(success.error)
    XCTAssertEqual(expiryChecks, 0)

    let quota = NSError(domain: CKErrorDomain, code: CKError.Code.quotaExceeded.rawValue)
    let failure = try XCTUnwrap(SnapshotCloudSync.terminalCloudSaveResult(
      savedCount: 0, error: quota, shouldContinue: { false }
    ))
    XCTAssertEqual(failure.savedCount, 0)
    XCTAssertEqual((failure.error as NSError?)?.domain, CKErrorDomain)
    XCTAssertEqual((failure.error as NSError?)?.code, CKError.Code.quotaExceeded.rawValue)
    XCTAssertNil(SnapshotCloudSync.terminalCloudSaveResult(
      savedCount: 0, error: quota, shouldContinue: { true }
    ))
  }

  func testCloudPayloadPreservesSmallSnapshotsWithoutIncreasingSize() throws {
    let original = cloudSnapshot(capturedAtMillis: 100, plays: 20)
    let payload = try SnapshotCloudSync.cloudPayload(for: original)
    let raw = try JSONSerialization.data(withJSONObject: SnapshotMerge.normalized(original))
    XCTAssertLessThanOrEqual(payload.utf8.count, raw.count)
    let record = cloudRecord(snapshot: original)
    record["payload"] = payload as CKRecordValue
    let decoded = try XCTUnwrap(SnapshotCloudSync.snapshot(from: record))
    XCTAssertTrue(NSDictionary(dictionary: SnapshotMerge.normalized(original)).isEqual(to: decoded))
  }

  func testCloudPayloadCompressesMediumSnapshots() throws {
    let tracks = (0..<1000).map {
      ["id": "track-\($0)", "playCount": $0, "title": String(repeating: "Title ", count: 12)] as [String: Any]
    }
    let original = librarySnapshot(capturedAtMillis: 100, tracks: tracks)
    let raw = try JSONSerialization.data(withJSONObject: SnapshotMerge.normalized(original))
    XCTAssertLessThan(raw.count, SnapshotCloudSync.maximumInlinePayloadBytes)
    let payload = try SnapshotCloudSync.cloudPayload(for: original)
    XCTAssertTrue(payload.hasPrefix("songbrief:zlib:v1:"))
    XCTAssertLessThan(payload.utf8.count, raw.count)
    let record = cloudRecord(snapshot: original)
    record["payload"] = payload as CKRecordValue
    let decoded = try XCTUnwrap(SnapshotCloudSync.snapshot(from: record))
    XCTAssertTrue(NSDictionary(dictionary: SnapshotMerge.normalized(original)).isEqual(to: decoded))
  }

  func testLegacyPlainAndCompressedCloudPayloadsRemainReadable() throws {
    let original = librarySnapshot(capturedAtMillis: 100, tracks: [
      ["id": "first", "playCount": 2, "title": "Same"],
      ["id": "second", "playCount": 3, "title": "Same"],
    ])
    let normalized = SnapshotMerge.normalized(original)
    let legacyBytes = try JSONSerialization.data(withJSONObject: normalized)
    let compressed = try (legacyBytes as NSData).compressed(using: .zlib) as Data
    let variants = [
      try XCTUnwrap(String(data: legacyBytes, encoding: .utf8)),
      "songbrief:zlib:v1:" + compressed.base64EncodedString(),
    ]
    for payload in variants {
      let record = cloudRecord(snapshot: original)
      record["payload"] = payload as CKRecordValue
      let decoded = try XCTUnwrap(SnapshotCloudSync.snapshot(from: record))
      XCTAssertTrue(NSDictionary(dictionary: normalized).isEqual(to: decoded))
      let tracks = try XCTUnwrap(decoded["tracks"] as? [[String: Any]])
      XCTAssertEqual(Set(tracks.compactMap { $0["id"] as? String }), ["first", "second"])
    }
  }

  func testMalformedCompressedCloudPayloadIsRejected() {
    let record = cloudRecord(snapshot: cloudSnapshot(capturedAtMillis: 100, plays: 20))
    record["payload"] = "songbrief:zlib:v1:invalid-base64" as CKRecordValue
    XCTAssertNil(SnapshotCloudSync.snapshot(from: record))
    record["payload"] = ("songbrief:zlib:v1:" + Data("invalid zlib".utf8).base64EncodedString()) as CKRecordValue
    XCTAssertNil(SnapshotCloudSync.snapshot(from: record))
  }

  func testCloudPayloadReportsOversizeInsteadOfDroppingTracks() {
    // Random UUIDs remain large after compression, unlike repeated titles.
    let title = (0..<40000).map { _ in UUID().uuidString }.joined()
    let original = librarySnapshot(
      capturedAtMillis: 100, tracks: [["id": "one", "title": title]]
    )
    XCTAssertThrowsError(try SnapshotCloudSync.cloudPayload(for: original)) { error in
      XCTAssertEqual((error as NSError).domain, "SongBriefSnapshotCloudSync")
      XCTAssertEqual((error as NSError).code, 1)
    }
    XCTAssertEqual((original["tracks"] as? [[String: Any]])?.count, 1)
  }

  private func snapshot(dateKey: String, capturedAtMillis: Int64) -> [String: Any] {
    [
      "dateKey": dateKey,
      "capturedAtMillis": capturedAtMillis,
    ]
  }

  private func librarySnapshot(
    capturedAtMillis: Int,
    tracks: [[String: Any]]
  ) -> [String: Any] {
    [
      "dateKey": "2026-09-21",
      "capturedAtMillis": capturedAtMillis,
      "source": "background",
      "filterSignature": "same",
      "trackCount": tracks.count,
      "totalPlayCount": 10,
      "totalSkipCount": 0,
      "totalListeningSeconds": 600,
      "tracks": tracks,
    ]
  }

  private func cloudSnapshot(capturedAtMillis: Int, plays: Int) -> [String: Any] {
    [
      "dateKey": "2026-09-21",
      "capturedAtMillis": capturedAtMillis,
      "source": "background",
      "filterSignature": "same",
      "trackCount": 1,
      "totalPlayCount": plays,
      "totalSkipCount": 0,
      "totalListeningSeconds": plays * 60,
      "tracks": [[
        "id": "track",
        "playCount": plays,
        "skipCount": 0,
        "listeningSeconds": plays * 60,
      ]],
    ]
  }

  private func cloudRecord(snapshot: [String: Any]) -> CKRecord {
    let record = CKRecord(
      recordType: SnapshotCloudSync.recordType,
      recordID: CKRecord.ID(recordName: "2026-09-21")
    )
    let data = try! JSONSerialization.data(withJSONObject: snapshot)
    record["payload"] = String(data: data, encoding: .utf8)! as CKRecordValue
    record["capturedAtMillis"] =
      ((snapshot["capturedAtMillis"] as? NSNumber)?.int64Value ?? 0) as CKRecordValue
    return record
  }

  private func decodedSnapshot(from record: CKRecord) throws -> [String: Any] {
    let payload = try XCTUnwrap(record["payload"] as? String)
    let data = try XCTUnwrap(payload.data(using: .utf8))
    return try XCTUnwrap(
      JSONSerialization.jsonObject(with: data) as? [String: Any]
    )
  }
}
