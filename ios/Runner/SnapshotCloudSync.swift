import CloudKit
import CoreFoundation
import Foundation

/// Syncs daily listening-record snapshots with the user's private CloudKit
/// database. One record per day (recordName == dateKey) so devices on the
/// same Apple ID converge by max-merging monotonic counters.
enum SnapshotCloudSync {
  static let containerIdentifier = "iCloud.app.songbrief.songbrief"
  static let recordType = "DailySnapshot"
  private static let cloudSyncEnabledPreferenceKey =
    "flutter.songbrief_snapshot_cloud_sync_enabled_v1"
  private static let pendingUploadDateKeysPreferenceKey =
    "songbrief_snapshot_cloud_pending_date_keys_v1"
  private static let pendingDeletionPolicyPreferenceKey =
    "songbrief_snapshot_cloud_pending_deletion_policy_v1"
  private static let lastFullSyncAtPreferenceKey =
    "songbrief_snapshot_cloud_last_full_sync_at_v1"
  private static let lastFullSyncPolicyPreferenceKey =
    "songbrief_snapshot_cloud_last_full_sync_policy_v1"
  static let maxTrackedDays = 1095
  // After a successful full-window sync, syncs within this interval only
  // inspect local date keys plus the trailing `incrementalWindowDays`.
  static let incrementalWindowDays = 14
  static let fullSyncInterval: TimeInterval = 6 * 60 * 60
  private static let modifyBatchSize = 200
  private static let maxConflictRetryCount = 3
  private static let maxBackgroundUploadsPerRun = 2
  private static let pendingUploadLock = NSRecursiveLock()
  private static let pendingDeletionPolicyLock = NSRecursiveLock()
  private static let operationCoordinator = SnapshotOperationCoordinator(
    label: "app.songbrief.snapshot-cloud-operations"
  )
  // CloudKit callbacks hop here instead of the main queue, so the snapshot
  // file reads and writes done in completions never block the UI. Mutation of
  // fetch/save accumulators is serialized on this one queue.
  private static let cloudWorkQueue = DispatchQueue(
    label: "app.songbrief.snapshot-cloud-work",
    qos: .utility
  )

  private static let payloadField = "payload"
  // Leave room for summary fields and CloudKit record overhead below its 1 MB limit.
  static let maximumInlinePayloadBytes = 750_000
  private static let maximumSupplementalPayloadBytes = 20_000_000
  private static let supplementalCompressedPayloadPrefix = "songbrief:supplemental:zlib:v1:"
  private static let compressedPayloadPrefix = "songbrief:zlib:v1:"
  private static let capturedAtField = "capturedAtMillis"
  private static let trackCountField = "trackCount"
  private static let totalPlayField = "totalPlayCount"
  private static let totalSkipField = "totalSkipCount"
  private static let totalListeningField = "totalListeningSeconds"
  private static let filterSignatureField = "filterSignature"
  private static func diagnostic(_ stage: String, _ details: [String: Any] = [:]) {
    guard SnapshotRefreshLogStore.isEnabled else { return }
    var values = details
    values["stage"] = stage
    SnapshotRefreshLogStore.record(event: "icloud_diagnostic", details: values, updateSummary: false)
  }

  private static func errorDetails(_ error: Error) -> [String: Any] {
    let nsError = error as NSError
    if nsError.domain == CKErrorDomain {
      return ["errorKind": "cloudkit", "errorCode": nsError.code]
    }
    if nsError.domain == "SongBriefSnapshotCloudSync" || nsError.domain == "SongBriefSupplementalCloudSync" {
      return ["errorKind": "payload", "errorCode": nsError.code]
    }
    return ["errorKind": "other"]
  }
  static let deletionPolicyRecordName = "songbrief_deletion_policy_v1"
  private static let legacyDeletionPolicyRecordName = "_songbrief_deletion_policy_v1"
  private static let deletionPolicyKind = "songbriefDeletionPolicy"
  static let supplementalHistoryRecordName = "songbrief_supplemental_history_v1"
  static let legacySupplementalHistoryRecordName = "_songbrief_supplemental_history_v1"
  private static let deletionRedactionSignature = "songbriefDeletionRedactionV1"
  private static let summaryFields = [
    capturedAtField, trackCountField, totalPlayField, totalSkipField,
    totalListeningField, filterSignatureField,
  ]

  static var isEnabled: Bool {
    let defaults = UserDefaults.standard
    if defaults.object(forKey: cloudSyncEnabledPreferenceKey) == nil {
      return true
    }
    return defaults.bool(forKey: cloudSyncEnabledPreferenceKey)
  }

  static func validateSupplementalPayload(_ payload: String) -> Bool {
    guard payload.utf8.count <= maximumSupplementalPayloadBytes,
          let data = payload.data(using: .utf8),
          let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let version = object["version"] as? NSNumber,
          object["entries"] is [Any] else {
      return false
    }
    if object["clearedThroughMicros"] == nil {
      return version == 1
    }
    guard let cutoff = object["clearedThroughMicros"] as? Int64, cutoff > 0 else {
      return false
    }
    return version == 1 || version == 2
  }

  static func supplementalPayload(fromCloud storedPayload: String) -> String? {
    let rawPayload: String
    if storedPayload.hasPrefix(supplementalCompressedPayloadPrefix) {
      let encoded = String(storedPayload.dropFirst(supplementalCompressedPayloadPrefix.count))
      guard let compressed = Data(base64Encoded: encoded),
            let decompressed = try? (compressed as NSData).decompressed(using: .zlib),
            decompressed.length <= maximumSupplementalPayloadBytes else {
        return nil
      }
      rawPayload = String(decoding: decompressed as Data, as: UTF8.self)
    } else {
      rawPayload = storedPayload
    }
    return validateSupplementalPayload(rawPayload) ? rawPayload : nil
  }

  static func cloudSupplementalPayload(for rawPayload: String) throws -> String {
    guard validateSupplementalPayload(rawPayload) else {
      throw supplementalPayloadError("Invalid or oversized supplemental history payload.")
    }
    if rawPayload.utf8.count <= maximumInlinePayloadBytes {
      return rawPayload
    }
    let data = Data(rawPayload.utf8)
    let compressed = try (data as NSData).compressed(using: .zlib) as Data
    let storedPayload = supplementalCompressedPayloadPrefix + compressed.base64EncodedString()
    diagnostic("supplemental_payload", ["payloadBytes": rawPayload.utf8.count, "storedBytes": storedPayload.utf8.count])
    guard storedPayload.utf8.count <= maximumInlinePayloadBytes else {
      throw supplementalPayloadError(
        "Supplemental history exceeds the iCloud record size limit after compression. It remains saved on this device."
      )
    }
    return storedPayload
  }

  private static func supplementalPayloadError(_ message: String) -> NSError {
    NSError(
      domain: "SongBriefSupplementalCloudSync",
      code: 1,
      userInfo: [NSLocalizedDescriptionKey: message]
    )
  }

  static func supplementalRevisionMatches(expected: String?, current: String?) -> Bool {
    expected == current
  }

  static func isSupplementalSaveConflict(_ error: Error, recordID: CKRecord.ID) -> Bool {
    let recordError = itemError(for: recordID, in: error) ?? error
    return isServerRecordChangedError(recordError)
  }

  static func fetchSupplementalListeningHistory(
    completion callback: @escaping ([String: Any]) -> Void
  ) {
    let started = Date()
    let completion: ([String: Any]) -> Void = { response in
      let payload = response["payload"] as? String
      diagnostic("supplemental_fetch", ["status": response["status"] as? String ?? "error", "payloadBytes": payload?.utf8.count ?? 0, "durationMillis": Int(Date().timeIntervalSince(started) * 1000)])
      callback(response)
    }
    guard isEnabled else {
      completion(["status": "disabled", "payload": NSNull(), "revision": NSNull()])
      return
    }
    CKContainer(identifier: containerIdentifier).accountStatus { status, error in
      guard error == nil, status == .available else {
        cloudWorkQueue.async {
          if let error { diagnostic("supplemental_account_error", errorDetails(error)) }
          completion([
            "status": error == nil ? "unavailable" : "error",
            "payload": NSNull(),
            "revision": NSNull(),
          ])
        }
        return
      }
      let id = CKRecord.ID(recordName: supplementalHistoryRecordName)
      let legacyID = CKRecord.ID(recordName: legacySupplementalHistoryRecordName)
      fetchControlRecords(ids: [id], legacyID: legacyID) { records, fetchError in
          if let fetchError {
            diagnostic("supplemental_fetch_error", errorDetails(fetchError))
            completion([
              "status": "error",
              "payload": NSNull(),
              "revision": NSNull(),
              "message": fetchError.localizedDescription,
            ])
          } else {
            let record = records[id]
            let legacy = records[legacyID]
            func decodedPayload(_ record: CKRecord?) -> String? {
              guard let record, let stored = record[payloadField] as? String else { return nil }
              return supplementalPayload(fromCloud: stored)
            }
            let payload = decodedPayload(record)
            let legacyPayload = decodedPayload(legacy)
            guard (record == nil || payload != nil), (legacy == nil || legacyPayload != nil) else {
              diagnostic("supplemental_invalid_remote_payload")
              completion([
                "status": "error",
                "payload": NSNull(),
                "revision": record?.recordChangeTag as Any? ?? NSNull(),
                "message": "The cloud supplemental history payload is invalid.",
              ])
              return
            }
            completion([
              "status": "success",
              "payload": payload as Any? ?? NSNull(),
              "legacyPayload": legacyPayload as Any? ?? NSNull(),
              "revision": record?.recordChangeTag as Any? ?? NSNull(),
            ])
          }
      }
    }
  }

  static func saveSupplementalListeningHistory(
    payload: String,
    revision: String?,
    completion callback: @escaping ([String: Any]) -> Void
  ) {
    let started = Date()
    let completion: ([String: Any]) -> Void = { response in
      diagnostic("supplemental_save", ["status": response["status"] as? String ?? "error", "payloadBytes": payload.utf8.count, "durationMillis": Int(Date().timeIntervalSince(started) * 1000)])
      callback(response)
    }
    // JSON validation and compression can grow with the retained ledger.
    // Keep that work off Flutter's platform/UI thread.
    cloudWorkQueue.async {
      performSupplementalListeningHistorySave(
        payload: payload,
        revision: revision,
        completion: completion
      )
    }
  }

  private static func performSupplementalListeningHistorySave(
    payload: String,
    revision: String?,
    completion: @escaping ([String: Any]) -> Void
  ) {
    guard isEnabled else {
      completion(["status": "disabled", "revision": NSNull()])
      return
    }
    guard validateSupplementalPayload(payload) else {
      completion([
        "status": "error",
        "revision": NSNull(),
        "message": "Invalid or oversized supplemental history payload.",
      ])
      return
    }
    let storedPayload: String
    do {
      storedPayload = try cloudSupplementalPayload(for: payload)
    } catch {
      diagnostic("supplemental_encode_error", errorDetails(error))
      completion(["status": "error", "revision": NSNull(), "message": error.localizedDescription])
      return
    }
    CKContainer(identifier: containerIdentifier).accountStatus { status, error in
      guard error == nil, status == .available else {
        cloudWorkQueue.async {
          if let error { diagnostic("supplemental_account_error", errorDetails(error)) }
          completion([
            "status": error == nil ? "unavailable" : "error",
            "revision": NSNull(),
            "message": error?.localizedDescription ?? "CloudKit account is unavailable.",
          ])
        }
        return
      }
      let id = CKRecord.ID(recordName: supplementalHistoryRecordName)
      database.fetch(withRecordID: id) { record, fetchError in
        cloudWorkQueue.async {
          if let issue = singleRecordFetchError(record: record, expectedID: id, error: fetchError) {
            diagnostic("supplemental_save_fetch_error", errorDetails(issue))
            completion([
              "status": "error",
              "revision": NSNull(),
              "message": issue.localizedDescription,
            ])
            return
          }
          if let record {
            guard let storedPayload = record[payloadField] as? String,
                  supplementalPayload(fromCloud: storedPayload) != nil else {
              diagnostic("supplemental_invalid_remote_payload")
              completion([
                "status": "error",
                "revision": record.recordChangeTag as Any? ?? NSNull(),
                "message": "The cloud supplemental history payload is invalid.",
              ])
              return
            }
          }
          let revisionMatches = record == nil
            ? revision == nil
            : (revision != nil && record?.recordChangeTag != nil
              && supplementalRevisionMatches(expected: revision, current: record?.recordChangeTag))
          guard revisionMatches else {
            completion([
              "status": "conflict",
              "revision": record?.recordChangeTag as Any? ?? NSNull(),
            ])
            return
          }
          let target = record ?? CKRecord(recordType: recordType, recordID: id)
          target[payloadField] = storedPayload as CKRecordValue
          let save = CKModifyRecordsOperation(recordsToSave: [target], recordIDsToDelete: nil)
          save.savePolicy = .ifServerRecordUnchanged
          save.isAtomic = false
          save.qualityOfService = .utility
          save.modifyRecordsCompletionBlock = { saved, _, saveError in
            cloudWorkQueue.async {
              if let saveError {
                let recordError = itemError(for: id, in: saveError) ?? saveError
                diagnostic("supplemental_save_error", errorDetails(recordError))
                let isConflict = isSupplementalSaveConflict(saveError, recordID: id)
                completion([
                  "status": isConflict ? "conflict" : "error",
                  "revision": NSNull(),
                  "message": recordError.localizedDescription,
                ])
              } else {
                completion([
                  "status": "success",
                  "revision": saved?.first?.recordChangeTag as Any? ?? NSNull(),
                ])
              }
            }
          }
          guard isEnabled else {
            completion(["status": "disabled", "revision": NSNull()])
            return
          }
          database.add(save)
        }
      }
    }
  }

  private static var database: CKDatabase {
    CKContainer(identifier: containerIdentifier).privateCloudDatabase
  }

  /// A bounded inventory of the record type known to this app. CloudKit query
  /// indexes update asynchronously, so even fully drained pages are not a
  /// point-in-time or billing-complete inventory.
  static func inventoryPagesDrained(zoneEnumerationSucceeded: Bool, zones: [[String: Any]]) -> Bool {
    zoneEnumerationSucceeded && !zones.isEmpty && zones.allSatisfy {
      ($0["status"] as? String) == "drained"
        && ($0["hasMore"] as? Bool) == false
        && ($0["recordErrors"] as? Int) == 0
        && ($0["truncated"] as? Bool) == false
    }
  }

  static func inventoryPayloadSizesComplete(zones: [[String: Any]]) -> Bool {
    inventoryPagesDrained(zoneEnumerationSucceeded: true, zones: zones)
      && zones.allSatisfy { ($0["unknownPayloadTypes"] as? Int) == 0 }
  }

  /// Field lengths are diagnostic observations, not CloudKit billing sizes.
  /// Keep unknown or inaccessible values explicit rather than counting them as zero.
  static func diagnosticFieldInventory(_ record: CKRecord) -> [[String: Any]] {
    func describe(_ value: Any?, allowArray: Bool) -> [String: Any] {
      var row: [String: Any] = ["type": "unmeasured", "bytes": NSNull()]
      if let string = value as? String {
        row["type"] = "string"
        row["bytes"] = string.utf8.count
      } else if let data = value as? Data {
        row["type"] = "data"
        row["bytes"] = data.count
      } else if let asset = value as? CKAsset {
        row["type"] = "asset"
        row["reason"] = "asset_file_unavailable"
        if let url = asset.fileURL,
           let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
           attributes[.type] as? FileAttributeType == .typeRegular,
           let size = attributes[.size] as? NSNumber {
          row["bytes"] = size
          row.removeValue(forKey: "reason")
        }
      } else if value is NSNumber {
        row["type"] = "number"
      } else if value is Date {
        row["type"] = "date"
      } else if value is CKRecord.Reference {
        row["type"] = "reference"
      } else if let values = value as? [Any], allowArray {
        let elements = values.prefix(256).map { describe($0, allowArray: false) }
        row["type"] = "array"
        row["count"] = values.count
        row["truncated"] = values.count > elements.count
        row["elements"] = elements
        var total = 0
        var complete = values.count == elements.count
        for element in elements {
          guard let bytes = element["bytes"] as? Int else { complete = false; continue }
          let result = total.addingReportingOverflow(bytes)
          if result.overflow { complete = false } else { total = result.partialValue }
        }
        row["measuredBytes"] = total
        row["complete"] = complete
        if complete { row["bytes"] = total }
      }
      return row
    }
    return record.allKeys().sorted().map { key in
      var row = describe(record[key], allowArray: true)
      row["name"] = key
      return row
    }
  }

  /// Respect CloudKit's retry-after value; if the requested wait is too long
  /// for an interactive export, report partial and let the user retry later.
  static func inventoryRetryDelay(_ error: Error, attempt: Int) -> TimeInterval? {
    let nsError = error as NSError
    guard attempt >= 0, attempt < 2, nsError.domain == CKErrorDomain,
          nsError.code == CKError.Code.requestRateLimited.rawValue
            || nsError.code == CKError.Code.serviceUnavailable.rawValue
            || nsError.code == CKError.Code.zoneBusy.rawValue else {
      return nil
    }
    // Apple specifies CKErrorRetryAfterKey as NSNumber. Reading its
    // doubleValue handles both integer and fractional values, including NSError
    // instances bridged from CloudKit, without relying on a Swift Double cast.
    let reported: TimeInterval
    if let raw = nsError.userInfo[CKErrorRetryAfterKey] {
      guard let number = raw as? NSNumber,
            CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
      reported = number.doubleValue
      guard reported.isFinite, reported >= 0 else { return nil }
    } else {
      // An absent server hint gets a small exponential delay, never a busy loop.
      reported = attempt == 0 ? 1 : 2
    }
    let delay = max(1, reported)
    return delay <= 30 ? delay : nil
  }

  private static func inspectKnownCloudRecords(
    deadline: Date,
    writeRow: @escaping ([String: Any]) throws -> Void,
    completion: @escaping ([String: Any], Error?) -> Void
  ) {
    let maxPagesPerZone = 1_000
    let maxRecordsPerZone = 20_000
    let isoFormatter = ISO8601DateFormatter()
    guard deadline.timeIntervalSinceNow > 0 else {
      completion(["zoneEnumerationSucceeded": false, "queryPagesDrained": false,
                  "payloadSizesComplete": false, "completeness": "unverified",
                  "zoneError": "Interactive diagnostic deadline exceeded", "recordTypes": [recordType],
                  "scope": "Private database, known app record type only; excludes unknown types, other containers and backups.",
                  "zones": []], nil)
      return
    }
    let zonesOperation = CKFetchRecordZonesOperation.fetchAllRecordZonesOperation()
    configureDiagnosticTimeout(zonesOperation, deadline: deadline)
    zonesOperation.fetchRecordZonesCompletionBlock = { zoneDictionary, zoneError in
      cloudWorkQueue.async {
        let fetchedZones = zoneDictionary.map { Array($0.values) }
        guard zoneError == nil, let fetchedZones, !fetchedZones.isEmpty else {
          let errorDescription = zoneError.map { String(describing: $0) } ?? "No zones returned"
          completion([
            "zoneEnumerationSucceeded": false, "queryPagesDrained": false,
            "payloadSizesComplete": false, "completeness": "unverified", "zoneError": errorDescription,
            "recordTypes": [recordType], "zones": [],
            "scope": "Private database, known app record type only; excludes unknown types, other containers and backups. Query indexes are eventually consistent."
          ], nil)
          return
        }
        let zoneIDs = fetchedZones.map(\.zoneID).sorted {
          if $0.ownerName != $1.ownerName { return $0.ownerName < $1.ownerName }
          return $0.zoneName < $1.zoneName
        }
        var zoneReports: [[String: Any]] = []
        func runZone(_ zoneIndex: Int) {
          guard zoneIndex < zoneIDs.count else {
            completion([
              "zoneEnumerationSucceeded": true,
              "queryPagesDrained": inventoryPagesDrained(zoneEnumerationSucceeded: true, zones: zoneReports),
              "payloadSizesComplete": inventoryPayloadSizesComplete(zones: zoneReports),
              "completeness": "unverified", "zoneCount": zoneIDs.count,
              "recordTypes": [recordType], "zones": zoneReports,
              "scope": "Private database, known app record type only; excludes unknown types, other containers and backups. Query indexes are eventually consistent."
            ], nil)
            return
          }
          let zoneID = zoneIDs[zoneIndex]
          var pages = 0
          var attempts = 0
          var uniqueIDs = Set<CKRecord.ID>()
          var failedIDs = Set<CKRecord.ID>()
          var payloadBytes = 0
          var unknownPayloadTypes = 0
          var truncated = false
          func finishZone(status: String, hasMore: Bool?, error: Error? = nil) {
            var report: [String: Any] = [
              "zoneName": zoneID.zoneName, "ownerName": zoneID.ownerName,
              "recordType": recordType, "status": status, "pageCount": pages, "pageAttempts": attempts,
              "recordCount": uniqueIDs.count, "payloadBytes": payloadBytes,
              "recordErrors": failedIDs.subtracting(uniqueIDs).count, "unknownPayloadTypes": unknownPayloadTypes,
              "hasMore": hasMore as Any? ?? NSNull(), "truncated": truncated,
            ]
            if let error {
              report["errorDescription"] = String(describing: error)
              report["error"] = errorDetails(error)
              if let number = (error as NSError).userInfo[CKErrorRetryAfterKey] as? NSNumber,
                 CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.isFinite {
                report["retryAfterSeconds"] = number.doubleValue
              }
            }
            zoneReports.append(report)
            cloudWorkQueue.async { runZone(zoneIndex + 1) }
          }
          func readPage(_ cursor: CKQueryOperation.Cursor?, retryCount: Int = 0) {
            guard deadline.timeIntervalSinceNow > 0 else {
              finishZone(status: "timed_out", hasMore: nil)
              return
            }
            let operation: CKQueryOperation
            if let cursor {
              operation = CKQueryOperation(cursor: cursor)
            } else {
              operation = CKQueryOperation(query: CKQuery(recordType: recordType, predicate: NSPredicate(value: true)))
              operation.zoneID = zoneID
            }
            operation.desiredKeys = [payloadField]
            // Fetch at most 20 payloads in a page, bounding framework buffering.
            operation.resultsLimit = 20
            configureDiagnosticTimeout(operation, deadline: deadline)
            let callbackLock = NSLock()
            var writeError: Error?
            operation.recordMatchedBlock = { id, result in
              callbackLock.lock()
              defer { callbackLock.unlock() }
              guard writeError == nil else { return }
              switch result {
              case .failure(let error):
                guard failedIDs.insert(id).inserted else { return }
                do {
                  try writeRow([
                    "type": "inventoryRecordError", "recordType": recordType,
                    "zoneName": zoneID.zoneName, "ownerName": zoneID.ownerName,
                    "recordName": id.recordName, "error": errorDetails(error),
                    "errorDescription": String(describing: error),
                  ])
                } catch { writeError = error }
              case .success(let record):
                guard !uniqueIDs.contains(id) else { return }
                guard uniqueIDs.count < maxRecordsPerZone else { truncated = true; return }
                uniqueIDs.insert(id)
                let value = record[payloadField]
                let size: Int?
                if value == nil { size = 0 }
                else if let string = value as? String { size = string.utf8.count }
                else if let bytes = value as? Data { size = bytes.count }
                else { size = nil; unknownPayloadTypes += 1 }
                payloadBytes += size ?? 0
                do {
                  try writeRow([
                    "type": "inventoryRecord", "recordType": recordType,
                    "zoneName": zoneID.zoneName, "ownerName": zoneID.ownerName,
                    "recordName": id.recordName,
                    "payloadPresent": value != nil,
                    "payloadBytes": size as Any? ?? NSNull(),
                    "changeTag": record.recordChangeTag as Any? ?? NSNull(),
                    "modifiedAt": record.modificationDate.map { isoFormatter.string(from: $0) } as Any? ?? NSNull(),
                  ])
                } catch { writeError = error }
              }
            }
            operation.queryResultBlock = { result in
              cloudWorkQueue.async {
                attempts += 1
                callbackLock.lock()
                let outputError = writeError
                callbackLock.unlock()
                if let outputError { completion([:], outputError); return }
                switch result {
                case .failure(let error):
                  if deadline.timeIntervalSinceNow <= 0 {
                    finishZone(status: "timed_out", hasMore: nil, error: error)
                  } else if attempts < maxPagesPerZone, let delay = inventoryRetryDelay(error, attempt: retryCount),
                            deadline.timeIntervalSinceNow > delay {
                    cloudWorkQueue.asyncAfter(deadline: .now() + delay) { readPage(cursor, retryCount: retryCount + 1) }
                  } else {
                    finishZone(status: "error", hasMore: nil, error: error)
                  }
                case .success(let next):
                  pages += 1
                  if truncated || (next != nil && attempts >= maxPagesPerZone) {
                    truncated = true
                    finishZone(status: "limited", hasMore: true)
                  } else if let next {
                    readPage(next)
                  } else {
                    finishZone(status: failedIDs.subtracting(uniqueIDs).isEmpty ? "drained" : "partial", hasMore: false)
                  }
                }
              }
            }
            database.add(operation)
          }
          readPage(nil)
        }
        runZone(0)
      }
    }
    database.add(zonesOperation)
  }

  private static func configureDiagnosticTimeout(_ operation: CKOperation, deadline: Date) {
    let remaining = max(1, deadline.timeIntervalSinceNow)
    let configuration = CKOperation.Configuration()
    configuration.timeoutIntervalForRequest = min(30, remaining)
    configuration.timeoutIntervalForResource = min(60, remaining)
    operation.configuration = configuration
    // Resource timeouts begin once CloudKit executes the operation; cancel at
    // the shared deadline as well, including time spent waiting in its queue.
    cloudWorkQueue.asyncAfter(deadline: .now() + remaining) { [weak operation] in operation?.cancel() }
  }

  /// Private, read-only inspection. Payloads are fetched in small batches and
  /// never modified. CloudKit storage accounting may include other overhead.
  static func inspectCloudStorage(completion: @escaping ([String: Any]) -> Void) {
    let started = Date()
    let deadline = started.addingTimeInterval(180)
    let accountLock = NSLock()
    var accountResolved = false
    func claimAccountResult() -> Bool {
      accountLock.lock()
      defer { accountLock.unlock() }
      guard !accountResolved else { return false }
      accountResolved = true
      return true
    }
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 30) {
      if claimAccountResult() { completion(["status": "error", "phase": "account_timeout"]) }
    }
    CKContainer(identifier: containerIdentifier).accountStatus { status, error in
      guard claimAccountResult() else { return }
      guard error == nil, status == .available else {
        completion(["status": "unavailable", "phase": "account"])
        return
      }
      let ids = candidateRecordIDs(
        localDateKeys: Set(SnapshotFileStore.snapshotDateKeys()),
        trailingDays: maxTrackedDays
      )
      fetchRecords(ids: ids, desiredKeys: summaryFields, diagnosticDeadline: deadline) { summaries, fetchError in
        if let fetchError {
          completion(["status": "partial", "phase": "summaries", "error": errorDetails(fetchError),
                      "errorDescription": String(describing: fetchError)])
          return
        }
        let found = summaries.keys.sorted { $0.recordName < $1.recordName }
        var rows: [[String: Any]] = []
        var totalBytes = 0
        var unmeasuredPayloads = 0
        let fieldScope = "Non-nil fields from known daily IDs in the default zone and canonical control IDs only; query inventory fields are excluded. Bytes are logical sizes, not CloudKit billing. Unknown values and truncated arrays are incomplete."
        let archive = FileManager.default.temporaryDirectory.appendingPathComponent("songbrief-private-cloud-\(UUID().uuidString).jsonl")
        guard FileManager.default.createFile(atPath: archive.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: archive) else {
          completion(["status": "error", "phase": "create_archive"])
          return
        }
        func fail(_ report: [String: Any]) {
          try? handle.close()
          try? FileManager.default.removeItem(at: archive)
          completion(report)
        }
        func write(_ row: [String: Any]) throws {
          let data = try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys])
          try handle.write(contentsOf: data)
          try handle.write(contentsOf: Data([10]))
        }
        func finishPartial(_ detail: [String: Any]) {
          var report = detail
          report["status"] = "partial"
          report["candidateCount"] = ids.count
          report["completedRecords"] = rows.count
          report["payloadBytes"] = totalBytes
          report["unmeasuredPayloadCount"] = unmeasuredPayloads
          report["candidatePayloadSizesComplete"] = false
          report["fieldScope"] = fieldScope
          report["discoveryTrailingDays"] = maxTrackedDays
          report["durationMillis"] = Int(Date().timeIntervalSince(started) * 1000)
          report["scope"] = "Partial candidate scan; payload bytes exclude overhead and undiscovered records."
          do {
            try write(["type": "summary", "report": report])
            try handle.close()
            try FileManager.default.setAttributes(
              [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
              ofItemAtPath: archive.path
            )
            report["archivePath"] = archive.path
            completion(report)
          } catch {
            fail(["status": "error", "phase": "write_archive", "errorDescription": String(describing: error)])
          }
        }
        func readBatch(_ offset: Int) {
          guard offset < found.count else {
            let controls = [supplementalHistoryRecordName, deletionPolicyRecordName].map { CKRecord.ID(recordName: $0) }
            fetchRecords(ids: controls, desiredKeys: nil, diagnosticDeadline: deadline) { controlRecords, controlError in
              let controlRows: [[String: Any]] = controlRecords.map { id, record in
                ["recordName": id.recordName, "recordType": record.recordType,
                 "zoneName": id.zoneID.zoneName, "ownerName": id.zoneID.ownerName,
                 "payloadBytes": (record[payloadField] as? String)?.utf8.count as Any? ?? NSNull()]
              }
              var report: [String: Any] = [
                "status": controlError == nil ? "success" : "partial",
                "candidateCount": ids.count, "recordCount": rows.count,
                "payloadBytes": totalBytes, "unmeasuredPayloadCount": unmeasuredPayloads,
                "candidatePayloadSizesComplete": unmeasuredPayloads == 0,
                "discoveryTrailingDays": maxTrackedDays,
                "scope": "Local date keys plus the most recent 1095 days; payloadBytes and unmeasuredPayloadCount cover daily records only, exclude CloudKit overhead and may omit undiscovered records.",
                "fieldScope": fieldScope,
                "durationMillis": Int(Date().timeIntervalSince(started) * 1000),
                "records": rows, "controlRecords": controlRows,
              ]
              if let controlError { report["controlError"] = String(describing: controlError) }
              do {
                for (id, record) in controlRecords {
                  try write(["type": "control", "recordName": id.recordName,
                             "payload": record[payloadField] as? String as Any? ?? NSNull(),
                             "recordType": record.recordType, "zoneName": id.zoneID.zoneName,
                             "ownerName": id.zoneID.ownerName,
                             "fields": diagnosticFieldInventory(record)])
                }
              } catch {
                fail(["status": "error", "phase": "write_archive", "errorDescription": String(describing: error)])
                return
              }
              inspectKnownCloudRecords(deadline: deadline, writeRow: write) { inventory, inventoryWriteError in
                if let inventoryWriteError {
                  fail(["status": "error", "phase": "write_inventory", "errorDescription": String(describing: inventoryWriteError)])
                  return
                }
                report["candidateStatus"] = report["status"]
                report["inventory"] = inventory
                if report["status"] as? String == "success",
                   (inventory["queryPagesDrained"] as? Bool) != true
                    || (inventory["payloadSizesComplete"] as? Bool) != true { report["status"] = "partial" }
                report["durationMillis"] = Int(Date().timeIntervalSince(started) * 1000)
                do {
                  try write(["type": "summary", "report": report])
                  try handle.close()
                  try FileManager.default.setAttributes(
                    [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                    ofItemAtPath: archive.path
                  )
                  report["archivePath"] = archive.path
                  completion(report)
                } catch {
                  fail(["status": "error", "phase": "write_archive", "errorDescription": String(describing: error)])
                }
              }
            }
            return
          }
          let end = min(offset + 20, found.count)
          fetchRecords(ids: Array(found[offset..<end]), desiredKeys: nil, diagnosticDeadline: deadline) { records, batchError in
            if let batchError {
              finishPartial(["phase": "payloads", "error": errorDetails(batchError),
                             "errorDescription": String(describing: batchError)])
              return
            }
            // A record disappearing during inspection is not silently counted.
            guard records.count == end - offset else {
              let missing = found[offset..<end].filter { records[$0] == nil }.map(\.recordName)
              finishPartial(["phase": "records_changed", "missingRecordNames": missing])
              return
            }
            for id in found[offset..<end] {
              guard let record = records[id] else { continue }
              let payload = record[payloadField] as? String
              let size = payload?.utf8.count
              totalBytes += size ?? 0
              if size == nil { unmeasuredPayloads += 1 }
              let decoded = snapshot(from: record)
              let tracks = decoded?["tracks"] as? [[String: Any]]
              do {
                try write(["type": "snapshot", "recordName": id.recordName,
                           "payload": payload as Any? ?? NSNull(),
                           "recordType": record.recordType, "zoneName": id.zoneID.zoneName,
                           "ownerName": id.zoneID.ownerName,
                           "fields": diagnosticFieldInventory(record),
                           "changeTag": record.recordChangeTag as Any? ?? NSNull(),
                           "modifiedAt": record.modificationDate.map { ISO8601DateFormatter().string(from: $0) } as Any? ?? NSNull()])
              } catch {
                fail(["status": "error", "phase": "write_archive", "errorDescription": String(describing: error)])
                return
              }
              rows.append([
                "dateKey": id.recordName, "payloadBytes": size as Any? ?? NSNull(),
                "recordType": record.recordType, "zoneName": id.zoneID.zoneName,
                "ownerName": id.zoneID.ownerName,
                "compressed": payload?.hasPrefix(compressedPayloadPrefix) ?? false,
                "summaryTrackCount": int64Value(record[trackCountField]),
                "capturedAtMillis": int64Value(record[capturedAtField]),
                "totalPlayCount": int64Value(record[totalPlayField]),
                "totalSkipCount": int64Value(record[totalSkipField]),
                "storedCounterCount": tracks?.count as Any? ?? NSNull(),
                "decodable": decoded != nil,
              ])
            }
            readBatch(end)
          }
        }
        readBatch(0)
      }
    }
  }

  // MARK: - Full sync (foreground)

  /// Merges local and cloud snapshot histories in both directions.
  /// Completion payload: status plus downloaded/uploaded record counts.
  static func sync(completion: @escaping ([String: Any]) -> Void) {
    let started = Date()
    diagnostic("snapshot_sync_start")
    operationCoordinator.enqueue { finished in
      performSync { payload in
        diagnostic("snapshot_sync_finish", ["status": payload["status"] as? String ?? "error", "downloaded": payload["downloaded"] as? Int ?? 0, "uploaded": payload["uploaded"] as? Int ?? 0, "deleted": payload["deleted"] as? Int ?? 0, "durationMillis": Int(Date().timeIntervalSince(started) * 1000)])
        completion(payload)
        finished()
      }
    }
  }

  private static func performSync(completion: @escaping ([String: Any]) -> Void) {
    guard isEnabled else {
      finish(completion, status: "disabled")
      return
    }

    withAvailableAccountAfterPendingPush(completion) { deletionPolicyChanged in
      fetchDeletionPolicy { policy, _, policyError in
        if let policyError {
          finish(completion, status: "error", message: policyError.localizedDescription)
          return
        }

        let localCountBeforePolicy = SnapshotFileStore.snapshotCount()
        guard applyDeletionPolicyLocally(policy) else {
          finish(
            completion,
            status: "error",
            message: "The cloud deletion policy could not be applied to local history."
          )
          return
        }

        let localSnapshots = SongBriefSnapshotRefresh.localSnapshots()
        let locallyDeleted = max(0, localCountBeforePolicy - localSnapshots.count)
        let localByDateKey = snapshotsByDateKey(localSnapshots).filter {
          !policy.deletes($0.value)
        }
        let windowDays = candidateWindowDays(
          lastFullSyncAt: lastFullSyncDate(),
          now: Date(),
          forceFull: deletionPolicyChanged || policy != lastFullSyncPolicy()
        )
        let isFullWindow = windowDays >= maxTrackedDays
        let candidateIDs = candidateRecordIDs(
          localDateKeys: Set(localByDateKey.keys),
          trailingDays: windowDays
        )
        diagnostic("snapshot_candidates", ["itemCount": candidateIDs.count])

        fetchRecords(ids: candidateIDs, desiredKeys: summaryFields) { summaries, error in
          if let error {
            finish(
              completion,
              status: locallyDeleted > 0 ? "partial" : "error",
              deleted: locallyDeleted,
              message: error.localizedDescription
            )
            return
          }

          let staleSummaries = summaries.filter { recordID, record in
            policy.deletes(
              dateKey: recordID.recordName,
              capturedAtMillis: int64Value(record[capturedAtField])
            )
          }
          let activeSummaries = summaries.filter { staleSummaries[$0.key] == nil }
          let immediateRecordsToSave: [CKRecord] = staleSummaries.compactMap { recordID, record in
            if let local = localByDateKey[recordID.recordName] {
              return apply(
                snapshot: local,
                protectedBy: policy,
                to: record
              )
            }
            guard !isRedactedSummary(record) else {
              return nil
            }
            return apply(redactionFor: recordID.recordName, policy: policy, to: record)
          }

          var payloadFetchIDs: [CKRecord.ID] = []
          var uploadOnlyDateKeys: [String] = []
          for dateKey in Set(localByDateKey.keys).union(activeSummaries.keys.map(\.recordName)) {
            let local = localByDateKey[dateKey]
            let cloudSummary = activeSummaries[CKRecord.ID(recordName: dateKey)]
            switch (local, cloudSummary) {
            case (nil, .some):
              payloadFetchIDs.append(CKRecord.ID(recordName: dateKey))
            case (.some(let local), .some(let cloud)):
              if summariesDiffer(local: local, cloud: cloud) {
                payloadFetchIDs.append(CKRecord.ID(recordName: dateKey))
              }
            case (.some, nil):
              if staleSummaries[CKRecord.ID(recordName: dateKey)] == nil {
                uploadOnlyDateKeys.append(dateKey)
              }
            case (nil, nil):
              break
            }
          }

          fetchRecords(ids: payloadFetchIDs, desiredKeys: nil) { fullRecords, fetchError in
            if let fetchError {
              finish(
                completion,
                status: locallyDeleted > 0 ? "partial" : "error",
                deleted: locallyDeleted,
                message: fetchError.localizedDescription
              )
              return
            }

            var recordsToSave = immediateRecordsToSave
            var mergedForLocal: [[String: Any]] = []
            for (recordID, record) in fullRecords {
              let dateKey = recordID.recordName
              guard let cloudSnapshot = snapshot(from: record),
                    !policy.deletes(cloudSnapshot) else {
                continue
              }
              let merged: [String: Any]
              if let local = localByDateKey[dateKey] {
                merged = SnapshotMerge.merge(
                  local,
                  cloudSnapshot,
                  preferredFilterSignature: SongBriefSnapshotRefresh.activeFilterSignature
                )
              } else {
                guard SnapshotMerge.canImportCloudOnlySnapshot(
                  cloudSnapshot,
                  activeFilterSignature: SongBriefSnapshotRefresh.activeFilterSignature,
                  hasActiveExclusions: SongBriefSnapshotRefresh.hasActiveExclusions
                ) else {
                  continue
                }
                merged = cloudSnapshot
              }
              if !NSDictionary(dictionary: merged).isEqual(to: cloudSnapshot) {
                recordsToSave.append(apply(snapshot: merged, protectedBy: policy, to: record))
              }
              if localByDateKey[dateKey] == nil
                || !NSDictionary(dictionary: merged)
                  .isEqual(to: localByDateKey[dateKey] ?? [:]) {
                mergedForLocal.append(merged)
              }
            }
            let missingPayloadIDs = Set(payloadFetchIDs).subtracting(fullRecords.keys)
            for recordID in missingPayloadIDs {
              guard let local = localByDateKey[recordID.recordName],
                    !policy.deletes(local) else {
                continue
              }
              let record = CKRecord(recordType: recordType, recordID: recordID)
              recordsToSave.append(apply(snapshot: local, protectedBy: policy, to: record))
            }
            for dateKey in uploadOnlyDateKeys {
              guard let local = localByDateKey[dateKey], !policy.deletes(local) else {
                continue
              }
              let record = CKRecord(
                recordType: recordType,
                recordID: CKRecord.ID(recordName: dateKey)
              )
              recordsToSave.append(apply(snapshot: local, protectedBy: policy, to: record))
            }

            let downloaded = mergedForLocal.isEmpty
              ? 0 : SongBriefSnapshotRefresh.mergeExternalSnapshots(mergedForLocal)
            if downloaded < mergedForLocal.count {
              diagnostic("snapshot_local_write_error", ["itemCount": mergedForLocal.count, "downloaded": downloaded])
              finish(
                completion,
                status: downloaded > 0 || locallyDeleted > 0 ? "partial" : "error",
                downloaded: downloaded,
                deleted: locallyDeleted,
                message: "Some cloud history could not be written to local storage."
              )
              return
            }

            // Do not add CPU work to a large catch-up or Low Power Mode.
            let optimizeGrouping = recordsToSave.count <= 2
              && !ProcessInfo.processInfo.isLowPowerModeEnabled
            saveRecords(recordsToSave, optimizeGrouping: optimizeGrouping) { uploaded, saveError in
              if let saveError {
                finish(
                  completion,
                  status: downloaded > 0 || uploaded > 0 || locallyDeleted > 0
                    ? "partial" : "error",
                  downloaded: downloaded,
                  uploaded: uploaded,
                  deleted: locallyDeleted,
                  message: saveError.localizedDescription
                )
                return
              }
              if isFullWindow {
                recordFullSync(policy: policy)
              }
              finish(
                completion,
                status: downloaded > 0 || uploaded > 0 || locallyDeleted > 0
                  ? "synced" : "unchanged",
                downloaded: downloaded,
                uploaded: uploaded,
                deleted: locallyDeleted
              )
            }
          }
        }
      }
    }
  }

  // MARK: - Single-day upload (background task)

  /// Uploads the local snapshot for one dateKey, max-merging with any
  /// existing cloud record. Used by the background refresh task.
  static func uploadLocalSnapshot(
    dateKey: String,
    shouldContinue: @escaping () -> Bool = { true },
    completion: @escaping (Bool) -> Void
  ) {
    enqueuePendingUpload(dateKey)
    operationCoordinator.enqueue { finished in
      performPendingUploads(
        triggeringDateKey: dateKey,
        shouldContinue: shouldContinue
      ) { uploaded in
        completion(uploaded)
        finished()
      }
    }
  }

  private static func performPendingUploads(
    triggeringDateKey: String,
    shouldContinue: @escaping () -> Bool,
    completion: @escaping (Bool) -> Void
  ) {
    guard isEnabled else {
      completion(false)
      return
    }
    // A deferred local deletion must reach the cloud policy record before any
    // upload, so stale cloud records cannot be re-downloaded afterwards.
    pushPendingDeletionPolicyIfAccountAvailable { pushed in
      guard pushed else {
        completion(false)
        return
      }
      uploadPendingDateKeys(
        triggeringDateKey: triggeringDateKey,
        shouldContinue: shouldContinue,
        completion: completion
      )
    }
  }

  private static func uploadPendingDateKeys(
    triggeringDateKey: String,
    shouldContinue: @escaping () -> Bool,
    completion: @escaping (Bool) -> Void
  ) {
    let pending = pendingUploadDateKeys()
    var selected = [triggeringDateKey]
    if let oldest = pending.first(where: { $0 != triggeringDateKey }) {
      selected.append(oldest)
    }
    selected = Array(selected.prefix(maxBackgroundUploadsPerRun))

    func upload(at index: Int, triggeringDateUploaded: Bool) {
      guard index < selected.count else {
        completion(triggeringDateUploaded)
        return
      }
      guard shouldContinue(), isEnabled else {
        completion(triggeringDateUploaded)
        return
      }
      let dateKey = selected[index]
      performUploadLocalSnapshot(
        dateKey: dateKey,
        shouldContinue: shouldContinue
      ) { uploaded, removeFromQueue in
        if removeFromQueue {
          removePendingUpload(dateKey)
        }
        upload(
          at: index + 1,
          triggeringDateUploaded: triggeringDateUploaded || (dateKey == triggeringDateKey && uploaded)
        )
      }
    }
    upload(at: 0, triggeringDateUploaded: false)
  }

  private static func performUploadLocalSnapshot(
    dateKey: String,
    shouldContinue: @escaping () -> Bool,
    completion: @escaping (_ uploaded: Bool, _ removeFromQueue: Bool) -> Void
  ) {
    guard isEnabled, shouldContinue() else {
      completion(false, false)
      return
    }
    guard let local = SnapshotFileStore.readSnapshot(dateKey: dateKey) else {
      completion(false, true)
      return
    }
    let capturedAtBeforeUpload = int64Value(local["capturedAtMillis"])

    let policyID = CKRecord.ID(recordName: deletionPolicyRecordName)
    let legacyPolicyID = CKRecord.ID(recordName: legacyDeletionPolicyRecordName)
    let recordID = CKRecord.ID(recordName: dateKey)
    fetchControlRecords(ids: [policyID, recordID], legacyID: legacyPolicyID) { records, fetchError in
      guard fetchError == nil else {
        completion(false, false)
        return
      }
      guard let policy = mergedDeletionPolicy(records: records) else {
        completion(false, false)
        return
      }
      guard applyDeletionPolicyLocally(policy) else {
        completion(false, false)
        return
      }
      if policy.deletes(local) {
        completion(true, true)
        return
      }

      let merged: [String: Any]
      let record: CKRecord
      if let existing = records[recordID] {
        guard let cloudSnapshot = snapshot(from: existing) else {
          completion(false, false)
          return
        }
        if policy.deletes(cloudSnapshot) {
          merged = local
        } else {
          merged = SnapshotMerge.merge(
            local,
            cloudSnapshot,
            preferredFilterSignature: SongBriefSnapshotRefresh.activeFilterSignature
          )
        }
        record = existing
      } else {
        merged = local
        record = CKRecord(recordType: recordType, recordID: recordID)
      }
      guard isEnabled, shouldContinue() else {
        completion(false, false)
        return
      }
      let recordToSave = apply(snapshot: merged, protectedBy: policy, to: record)
      saveRecords([recordToSave], shouldContinue: shouldContinue) { uploaded, error in
        guard error == nil, uploaded > 0 else {
          completion(false, false)
          return
        }
        guard isEnabled, shouldContinue() else {
          completion(false, false)
          return
        }
        fetchControlRecords(ids: [policyID, recordID], legacyID: legacyPolicyID) {
          latestRecords, latestFetchError in
          guard latestFetchError == nil else {
            completion(false, false)
            return
          }
          guard let latestPolicy = mergedDeletionPolicy(records: latestRecords) else {
            completion(false, false)
            return
          }
          if latestPolicy.deletes(local) {
            let removedLocally = applyDeletionPolicyLocally(latestPolicy)
            guard let latestRecord = latestRecords[recordID],
                  let latestSnapshot = snapshot(from: latestRecord) else {
              completion(removedLocally, removedLocally)
              return
            }
            guard latestPolicy.deletes(latestSnapshot) else {
              completion(removedLocally, removedLocally)
              return
            }
            let redacted = apply(
              redactionFor: dateKey,
              policy: latestPolicy,
              to: latestRecord
            )
            saveRecords([redacted], shouldContinue: shouldContinue) { _, redactionError in
              let handled = removedLocally && redactionError == nil
              completion(handled, handled)
            }
            return
          }
          let latestLocal = SnapshotFileStore.readSnapshot(dateKey: dateKey)
          let captureIsUnchanged = latestLocal.map {
            int64Value($0["capturedAtMillis"]) == capturedAtBeforeUpload
          } ?? true
          completion(true, captureIsUnchanged)
        }
      }
    }
  }

  private static func enqueuePendingUpload(_ dateKey: String) {
    pendingUploadLock.lock()
    defer { pendingUploadLock.unlock() }
    var pending = Set(pendingUploadDateKeys())
    pending.insert(dateKey)
    UserDefaults.standard.set(pending.sorted(), forKey: pendingUploadDateKeysPreferenceKey)
  }

  private static func removePendingUpload(_ dateKey: String) {
    pendingUploadLock.lock()
    defer { pendingUploadLock.unlock() }
    let remaining = pendingUploadDateKeys().filter { $0 != dateKey }
    UserDefaults.standard.set(remaining, forKey: pendingUploadDateKeysPreferenceKey)
  }

  private static func pendingUploadDateKeys() -> [String] {
    pendingUploadLock.lock()
    defer { pendingUploadLock.unlock() }
    let stored = UserDefaults.standard.stringArray(
      forKey: pendingUploadDateKeysPreferenceKey
    ) ?? []
    return Array(Set(stored)).sorted()
  }

  // MARK: - Deletion propagation

  /// Deletes cloud snapshots so records removed on this device do not
  /// reappear after the next sync. A nil cutoff deletes every tracked day;
  /// otherwise days strictly before the cutoff dateKey are deleted.
  static func deleteCloudSnapshots(
    olderThan cutoffDateKey: String?,
    completion: @escaping ([String: Any]) -> Void
  ) {
    operationCoordinator.enqueue { finished in
      performDeleteCloudSnapshots(olderThan: cutoffDateKey) { payload in
        completion(payload)
        finished()
      }
    }
  }

  private static func performDeleteCloudSnapshots(
    olderThan cutoffDateKey: String?,
    completion: @escaping ([String: Any]) -> Void
  ) {
    let requestedPolicy = SnapshotDeletionPolicy(
      deletedBeforeDateKey: cutoffDateKey,
      deleteAllThroughMillis: cutoffDateKey == nil
        ? Int64(Date().timeIntervalSince1970 * 1000) : nil
    )
    if cutoffDateKey != nil, requestedPolicy.deletedBeforeDateKey == nil {
      finish(
        completion,
        status: "error",
        localDeletionCompleted: false,
        message: "The deletion cutoff date is invalid."
      )
      return
    }

    // Local deletion never depends on iCloud. Apply it first (this also
    // records the process-local policy that blocks in-flight captures), then
    // persist the policy so a deferred cloud push survives relaunches.
    let localDateKeysBeforePolicy = Set(SnapshotFileStore.snapshotDateKeys())
    guard applyDeletionPolicyLocally(requestedPolicy) else {
      finish(
        completion,
        status: "error",
        localDeletionCompleted: false,
        message: "Local snapshot history could not be deleted."
      )
      return
    }
    mergePendingDeletionPolicy(requestedPolicy)

    withAvailableAccount(completion, localDeletionCompleted: true) {
      pushPendingDeletionPolicy { mergedPolicy, policySaved, pushError in
        if let pushError {
          finish(
            completion,
            status: "partial",
            localDeletionCompleted: true,
            message: pushError.localizedDescription
          )
          return
        }

        let candidateIDs = candidateRecordIDs(
          localDateKeys: localDateKeysBeforePolicy,
          trailingDays: maxTrackedDays
        )
        fetchRecords(ids: candidateIDs, desiredKeys: summaryFields) { summaries, error in
          if let error {
            finish(
              completion,
              status: "partial",
              uploaded: policySaved,
              localDeletionCompleted: true,
              message: error.localizedDescription
            )
            return
          }
          let recordsToRedact: [CKRecord] = summaries.compactMap { recordID, record in
            guard !isRedactedSummary(record) else {
              return nil
            }
            return mergedPolicy.deletes(
              dateKey: recordID.recordName,
              capturedAtMillis: int64Value(record[capturedAtField])
            ) ? apply(
              redactionFor: recordID.recordName,
              policy: mergedPolicy,
              to: record
            ) : nil
          }
          saveRecords(recordsToRedact) { redacted, redactionError in
            if let redactionError {
              finish(
                completion,
                status: "partial",
                uploaded: policySaved,
                deleted: redacted,
                localDeletionCompleted: true,
                message: redactionError.localizedDescription
              )
              return
            }
            finish(
              completion,
              status: "synced",
              uploaded: policySaved,
              deleted: redacted,
              localDeletionCompleted: true
            )
          }
        }
      }
    }
  }

  // MARK: - Pending deletion policy

  /// Pushes a deletion policy that could not reach iCloud earlier (offline,
  /// signed out) by max-merging it into the cloud policy record. Completion
  /// carries the merged cloud policy (`.empty` when nothing was pending).
  /// The caller must already know the account is available.
  private static func pushPendingDeletionPolicy(
    completion: @escaping (
      _ mergedPolicy: SnapshotDeletionPolicy, _ saved: Int, _ error: Error?
    ) -> Void
  ) {
    let pending = pendingDeletionPolicy()
    guard !pending.isEmpty else {
      completion(.empty, 0, nil)
      return
    }
    fetchDeletionPolicy { existingPolicy, existingRecord, fetchError in
      if let fetchError {
        completion(pending, 0, fetchError)
        return
      }
      let mergedPolicy = existingPolicy.merged(with: pending)
      let canonicalPolicy = existingRecord.flatMap { deletionPolicy(from: $0) } ?? .empty
      guard !canonicalPolicy.subsumes(mergedPolicy) || existingRecord == nil else {
        clearPendingDeletionPolicy(subsumedBy: mergedPolicy)
        completion(mergedPolicy, 0, nil)
        return
      }
      let record = apply(
        deletionPolicy: mergedPolicy,
        to: existingRecord ?? CKRecord(
          recordType: recordType,
          recordID: CKRecord.ID(recordName: deletionPolicyRecordName)
        )
      )
      saveRecords([record]) { saved, saveError in
        if saveError == nil && saved > 0 {
          clearPendingDeletionPolicy(subsumedBy: mergedPolicy)
        }
        let resultError = saveError ?? (saved > 0 ? nil : NSError(
          domain: "SnapshotCloudSync", code: 2,
          userInfo: [NSLocalizedDescriptionKey: "The cloud deletion policy was not saved."]
        ))
        completion(mergedPolicy, saved, resultError)
      }
    }
  }

  /// Like `pushPendingDeletionPolicy`, but checks the account first. Reports
  /// true when nothing was pending or the push succeeded.
  private static func pushPendingDeletionPolicyIfAccountAvailable(
    completion: @escaping (Bool) -> Void
  ) {
    guard !pendingDeletionPolicy().isEmpty else {
      completion(true)
      return
    }
    CKContainer(identifier: containerIdentifier).accountStatus { status, _ in
      guard status == .available else {
        completion(false)
        return
      }
      pushPendingDeletionPolicy { _, _, error in
        completion(error == nil)
      }
    }
  }

  private static func pendingDeletionPolicy() -> SnapshotDeletionPolicy {
    pendingDeletionPolicyLock.lock()
    defer { pendingDeletionPolicyLock.unlock() }
    return storedPolicy(forKey: pendingDeletionPolicyPreferenceKey)
  }

  private static func mergePendingDeletionPolicy(_ policy: SnapshotDeletionPolicy) {
    pendingDeletionPolicyLock.lock()
    defer { pendingDeletionPolicyLock.unlock() }
    store(
      policy: storedPolicy(forKey: pendingDeletionPolicyPreferenceKey).merged(with: policy),
      forKey: pendingDeletionPolicyPreferenceKey
    )
  }

  /// Clears the pending policy only when the pushed policy covers it, so a
  /// deletion requested while a push was in flight is not lost.
  private static func clearPendingDeletionPolicy(subsumedBy pushed: SnapshotDeletionPolicy) {
    pendingDeletionPolicyLock.lock()
    defer { pendingDeletionPolicyLock.unlock() }
    let current = storedPolicy(forKey: pendingDeletionPolicyPreferenceKey)
    if pushed.subsumes(current) {
      store(policy: .empty, forKey: pendingDeletionPolicyPreferenceKey)
    }
  }

  private static func storedPolicy(forKey key: String) -> SnapshotDeletionPolicy {
    guard let payload = UserDefaults.standard.dictionary(forKey: key),
          let policy = SnapshotDeletionPolicy(
            payload: payload,
            expectedKind: deletionPolicyKind
          ) else {
      return .empty
    }
    return policy
  }

  private static func store(policy: SnapshotDeletionPolicy, forKey key: String) {
    if policy.isEmpty {
      UserDefaults.standard.removeObject(forKey: key)
    } else {
      UserDefaults.standard.set(policy.payload(kind: deletionPolicyKind), forKey: key)
    }
  }

  // MARK: - Full-sync throttling

  /// How many trailing days to inspect in CloudKit. A full window runs when no
  /// full sync succeeded yet, the last one is older than `fullSyncInterval`
  /// (or in the future), or the deletion policy changed since then.
  static func candidateWindowDays(
    lastFullSyncAt: Date?,
    now: Date,
    forceFull: Bool
  ) -> Int {
    guard !forceFull, let lastFullSyncAt else {
      return maxTrackedDays
    }
    let elapsed = now.timeIntervalSince(lastFullSyncAt)
    return elapsed >= 0 && elapsed < fullSyncInterval ? incrementalWindowDays : maxTrackedDays
  }

  private static func lastFullSyncDate() -> Date? {
    let defaults = UserDefaults.standard
    guard defaults.object(forKey: lastFullSyncAtPreferenceKey) != nil else {
      return nil
    }
    return Date(timeIntervalSince1970: defaults.double(forKey: lastFullSyncAtPreferenceKey))
  }

  private static func lastFullSyncPolicy() -> SnapshotDeletionPolicy {
    storedPolicy(forKey: lastFullSyncPolicyPreferenceKey)
  }

  private static func recordFullSync(policy: SnapshotDeletionPolicy) {
    UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastFullSyncAtPreferenceKey)
    store(policy: policy, forKey: lastFullSyncPolicyPreferenceKey)
  }

  // MARK: - Account and helpers

  private static func withAvailableAccount(
    _ completion: @escaping ([String: Any]) -> Void,
    localDeletionCompleted: Bool? = nil,
    then body: @escaping () -> Void
  ) {
    CKContainer(identifier: containerIdentifier).accountStatus { status, _ in
      switch status {
      case .available:
        body()
      case .noAccount:
        finish(completion, status: "noAccount", localDeletionCompleted: localDeletionCompleted)
      default:
        finish(completion, status: "unavailable", localDeletionCompleted: localDeletionCompleted)
      }
    }
  }

  /// Runs `body` once the account is available and any deferred deletion
  /// policy has been pushed. `deletionPolicyChanged` is true when a pending
  /// policy was just pushed, so the caller should inspect the full window.
  private static func withAvailableAccountAfterPendingPush(
    _ completion: @escaping ([String: Any]) -> Void,
    then body: @escaping (_ deletionPolicyChanged: Bool) -> Void
  ) {
    withAvailableAccount(completion) {
      pushPendingDeletionPolicy { pushedPolicy, _, pushError in
        if let pushError {
          finish(completion, status: "error", message: pushError.localizedDescription)
          return
        }
        body(!pushedPolicy.isEmpty)
      }
    }
  }

  /// Record IDs worth inspecting: every locally known day plus the trailing
  /// `trailingDays`, so queries need no CloudKit indexes.
  private static func candidateRecordIDs(
    localDateKeys: Set<String>,
    trailingDays: Int
  ) -> [CKRecord.ID] {
    var dateKeys = localDateKeys
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    let today = Date()
    for offset in 0..<trailingDays {
      guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else {
        continue
      }
      let components = calendar.dateComponents([.year, .month, .day], from: day)
      dateKeys.insert(
        String(
          format: "%04d-%02d-%02d",
          components.year ?? 0,
          components.month ?? 0,
          components.day ?? 0
        )
      )
    }
    return dateKeys.sorted().filter {
      $0 != deletionPolicyRecordName && $0 != legacyDeletionPolicyRecordName &&
        $0 != supplementalHistoryRecordName &&
        $0 != legacySupplementalHistoryRecordName
    }.map { CKRecord.ID(recordName: $0) }
  }

  private static func snapshotsByDateKey(
    _ snapshots: [[String: Any]]
  ) -> [String: [String: Any]] {
    var byDateKey: [String: [String: Any]] = [:]
    for snapshot in snapshots {
      if let dateKey = snapshot["dateKey"] as? String {
        byDateKey[dateKey] = snapshot
      }
    }
    return byDateKey
  }

  private static func fetchDeletionPolicy(
    migrationAttempts: Int = 0,
    completion: @escaping (SnapshotDeletionPolicy, CKRecord?, Error?) -> Void
  ) {
    let recordID = CKRecord.ID(recordName: deletionPolicyRecordName)
    let legacyID = CKRecord.ID(recordName: legacyDeletionPolicyRecordName)
    fetchControlRecords(ids: [recordID], legacyID: legacyID) { records, error in
      if let error {
        completion(.empty, nil, error)
        return
      }
      guard let policy = mergedDeletionPolicy(records: records) else {
        completion(
          .empty,
          records[recordID],
          NSError(
            domain: "SnapshotCloudSync",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "The cloud deletion policy is invalid."]
          )
        )
        return
      }
      let canonical = records[recordID]
      let canonicalPolicy = canonical.flatMap { deletionPolicy(from: $0) } ?? .empty
      if records[legacyID] != nil && !canonicalPolicy.subsumes(policy) {
        guard migrationAttempts < 3 else {
          completion(.empty, nil, NSError(domain: "SnapshotCloudSync", code: 3,
            userInfo: [NSLocalizedDescriptionKey: "Cloud deletion policy migration did not converge."]))
          return
        }
        let target = canonical ?? CKRecord(recordType: recordType, recordID: recordID)
        saveRecords([apply(deletionPolicy: policy, to: target)]) { saved, saveError in
          if let saveError {
            completion(.empty, nil, saveError)
          } else if saved != 1 {
            completion(.empty, nil, NSError(domain: "SnapshotCloudSync", code: 2,
              userInfo: [NSLocalizedDescriptionKey: "The cloud deletion policy was not saved."]))
          } else {
            fetchDeletionPolicy(migrationAttempts: migrationAttempts + 1, completion: completion)
          }
        }
        return
      }
      completion(policy, records[recordID], nil)
    }
  }

  static func mergedDeletionPolicy(records: [CKRecord.ID: CKRecord]) -> SnapshotDeletionPolicy? {
    var merged = SnapshotDeletionPolicy.empty
    for name in [deletionPolicyRecordName, legacyDeletionPolicyRecordName] {
      if let record = records[CKRecord.ID(recordName: name)] {
        guard let policy = deletionPolicy(from: record) else { return nil }
        merged = merged.merged(with: policy)
      }
    }
    return merged
  }

  private static func deletionPolicy(from record: CKRecord) -> SnapshotDeletionPolicy? {
    guard
      let payload = record[payloadField] as? String,
      let data = payload.data(using: .utf8),
      let decoded = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else {
      return nil
    }
    return SnapshotDeletionPolicy(payload: decoded, expectedKind: deletionPolicyKind)
  }

  private static func apply(
    deletionPolicy: SnapshotDeletionPolicy,
    to record: CKRecord
  ) -> CKRecord {
    let payload = deletionPolicy.payload(kind: deletionPolicyKind)
    if let data = try? JSONSerialization.data(withJSONObject: payload),
       let value = String(data: data, encoding: .utf8) {
      record[payloadField] = value as CKRecordValue
    }
    return record
  }

  private static func apply(
    redactionFor dateKey: String,
    policy: SnapshotDeletionPolicy,
    to record: CKRecord
  ) -> CKRecord {
    let capturedAtMillis = int64Value(record[capturedAtField])
    let redacted: [String: Any] = [
      "dateKey": dateKey,
      "capturedAtMillis": capturedAtMillis,
      "source": "cloudDeletionRedaction",
      "filterSignature": deletionRedactionSignature,
      "trackCount": 0,
      "totalPlayCount": 0,
      "totalSkipCount": 0,
      "totalListeningSeconds": 0,
      "tracks": [],
      "_deletionPolicy": policy.payload(kind: deletionPolicyKind),
    ]
    return apply(snapshot: redacted, to: record)
  }

  private static func redactionPolicy(
    from snapshot: [String: Any]
  ) -> SnapshotDeletionPolicy? {
    guard snapshot["source"] as? String == "cloudDeletionRedaction",
          let payload = snapshot["_deletionPolicy"] as? [String: Any] else {
      return nil
    }
    return SnapshotDeletionPolicy(payload: payload, expectedKind: deletionPolicyKind)
  }

  private static func applyDeletionPolicyLocally(_ policy: SnapshotDeletionPolicy) -> Bool {
    guard !policy.isEmpty else {
      return true
    }
    let countBefore = SnapshotFileStore.snapshotCount()
    let deleted = SnapshotFileStore.deleteSnapshots(
      olderThan: policy.deletedBeforeDateKey,
      capturedAtOrBefore: policy.deleteAllThroughMillis
    )
    if deleted, SnapshotFileStore.snapshotCount() < countBefore {
      let recent = SnapshotFileStore.readRecentSnapshots(limit: 15)
      let summary = SongBriefWidgetDataStore.buildSummary(
        from: recent,
        snapshotCount: SnapshotFileStore.snapshotCount()
      )
      SongBriefWidgetDataStore.update(summary: summary)
    }
    return deleted
  }

  private static func int64Value(_ value: Any?) -> Int64 {
    if let value = value as? NSNumber {
      return value.int64Value
    }
    return 0
  }

  private static func summariesDiffer(local: [String: Any], cloud: CKRecord) -> Bool {
    func intValue(_ value: Any?) -> Int {
      if let value = value as? Int {
        return value
      }
      if let value = value as? Int64 {
        return Int(value)
      }
      if let value = value as? NSNumber {
        return value.intValue
      }
      return 0
    }

    return intValue(local["capturedAtMillis"]) != intValue(cloud[capturedAtField])
      || intValue(local["trackCount"]) != intValue(cloud[trackCountField])
      || intValue(local["totalPlayCount"]) != intValue(cloud[totalPlayField])
      || intValue(local["totalSkipCount"]) != intValue(cloud[totalSkipField])
      || intValue(local["totalListeningSeconds"]) != intValue(cloud[totalListeningField])
      || (local["filterSignature"] as? String) != (cloud[filterSignatureField] as? String)
  }

  private static func isRedactedSummary(_ record: CKRecord) -> Bool {
    record[filterSignatureField] as? String == deletionRedactionSignature
  }

  static func snapshot(from record: CKRecord) -> [String: Any]? {
    guard let payload = record[payloadField] as? String else {
      return nil
    }
    let data: Data
    if payload.hasPrefix(compressedPayloadPrefix) {
      let encoded = String(payload.dropFirst(compressedPayloadPrefix.count))
      guard let compressed = Data(base64Encoded: encoded),
            let decompressed = try? (compressed as NSData).decompressed(using: .zlib) else {
        return nil
      }
      data = decompressed as Data
    } else {
      guard let raw = payload.data(using: .utf8) else {
        return nil
      }
      data = raw
    }
    guard let decoded = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      return nil
    }
    return SnapshotMerge.normalized(decoded)
  }

  static func cloudPayload(for snapshot: [String: Any], optimizeGrouping: Bool = false) throws -> String {
    // Group the same keys together across tracks before DEFLATE. The JSON
    // values and existing versioned wire format are unchanged, but a stable
    // order significantly improves compression for large track collections.
    let normalized = SnapshotMerge.normalized(snapshot)
    let data = try JSONSerialization.data(
      withJSONObject: normalized, options: [.sortedKeys]
    )
    // Keep the legacy representation when compression cannot save space.
    // Existing cloud records are only rewritten by the ordinary merge flow.
    var compressed = try? ((data as NSData).compressed(using: .zlib) as Data)
    // Readers of zlib:v1 normalize unique IDs back into ID order. Grouping
    // related recordings only changes the wire order and improves DEFLATE's
    // match window, while retaining every value and both independent IDs.
    // Leave duplicate/missing IDs untouched: their relative order may matter.
    let ordinaryPayloadBytes = compressed.map {
      compressedPayloadPrefix.utf8.count + (($0.count + 2) / 3) * 4
    } ?? Int.max
    // A retry normally skips optional grouping. If neither the raw data nor
    // the ordinary compressed payload can fit, grouping is needed to avoid
    // turning a recoverable conflict into a permanent size-limit failure.
    let needsGroupingToFit = data.count > maximumInlinePayloadBytes
      && ordinaryPayloadBytes > maximumInlinePayloadBytes
    if (optimizeGrouping || needsGroupingToFit), data.count <= 8 * 1024 * 1024,
       let tracks = normalized["tracks"] as? [[String: Any]],
       tracks.count >= 512, tracks.count <= 20_000 {
      let ids = tracks.compactMap { $0["id"] as? String }
      if ids.count == tracks.count, ids.allSatisfy({ !$0.isEmpty }),
         Set(ids).count == ids.count {
        let candidate: Data? = autoreleasepool {
          // Extract sort keys once rather than repeatedly accessing each
          // dictionary inside the O(n log n) comparator.
          let keyed = tracks.map { track in
            (track: track, artist: track["artist"] as? String ?? "",
             album: track["albumTitle"] as? String ?? "",
             title: track["title"] as? String ?? "", id: track["id"] as? String ?? "")
          }
          var grouped = normalized
          grouped["tracks"] = keyed.sorted { left, right in
            if left.artist != right.artist { return left.artist < right.artist }
            if left.album != right.album { return left.album < right.album }
            if left.title != right.title { return left.title < right.title }
            return left.id < right.id
          }.map { $0.track }
          guard let candidateData = try? JSONSerialization.data(withJSONObject: grouped, options: [.sortedKeys]) else {
            return nil
          }
          return try? ((candidateData as NSData).compressed(using: .zlib) as Data)
        }
        if let candidate, candidate.count < (compressed?.count ?? Int.max) {
          compressed = candidate
        }
      }
    }
    if let compressed {
      let payload = compressedPayloadPrefix + compressed.base64EncodedString()
      if payload.utf8.count < data.count && payload.utf8.count <= maximumInlinePayloadBytes {
        diagnostic("snapshot_payload", ["payloadBytes": data.count, "storedBytes": payload.utf8.count])
        return payload
      }
    }
    if data.count <= maximumInlinePayloadBytes {
      diagnostic("snapshot_payload", ["payloadBytes": data.count, "storedBytes": data.count])
      return String(decoding: data, as: UTF8.self)
    }
    diagnostic("snapshot_payload", ["payloadBytes": data.count, "storedBytes": compressed.map { compressedPayloadPrefix.utf8.count + (($0.count + 2) / 3) * 4 } ?? 0])
    // Keep the complete local snapshot and pending upload rather than discarding tracks.
    throw NSError(
      domain: "SongBriefSnapshotCloudSync",
      code: 1,
      userInfo: [NSLocalizedDescriptionKey:
        "The complete snapshot exceeds the iCloud record size limit even after compression. It remains saved on this device."]
    )
  }

  private static func apply(snapshot: [String: Any], to record: CKRecord) -> CKRecord {
    func intValue(_ value: Any?) -> Int64 {
      if let value = value as? NSNumber {
        return value.int64Value
      }
      return 0
    }

    let compactedSnapshot = SnapshotMerge.normalized(snapshot)
    if JSONSerialization.isValidJSONObject(compactedSnapshot),
       let data = try? JSONSerialization.data(withJSONObject: compactedSnapshot),
       let payload = String(data: data, encoding: .utf8) {
      record[payloadField] = payload as CKRecordValue
    }
    record[capturedAtField] = intValue(compactedSnapshot["capturedAtMillis"]) as CKRecordValue
    record[trackCountField] = intValue(compactedSnapshot["trackCount"]) as CKRecordValue
    record[totalPlayField] = intValue(compactedSnapshot["totalPlayCount"]) as CKRecordValue
    record[totalSkipField] = intValue(compactedSnapshot["totalSkipCount"]) as CKRecordValue
    record[totalListeningField] =
      intValue(compactedSnapshot["totalListeningSeconds"]) as CKRecordValue
    if let signature = compactedSnapshot["filterSignature"] as? String,
       !signature.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      record[filterSignatureField] = signature as CKRecordValue
    } else {
      record[filterSignatureField] = nil
    }
    return record
  }

  private static func apply(
    snapshot: [String: Any],
    protectedBy policy: SnapshotDeletionPolicy,
    to record: CKRecord
  ) -> CKRecord {
    guard !policy.isEmpty else {
      return apply(snapshot: snapshot, to: record)
    }
    var tagged = snapshot
    tagged["_replacesDeletionPolicy"] = policy.payload(kind: deletionPolicyKind)
    return apply(snapshot: tagged, to: record)
  }

  private static func replacementPolicy(
    from snapshot: [String: Any]
  ) -> SnapshotDeletionPolicy? {
    guard let payload = snapshot["_replacesDeletionPolicy"] as? [String: Any] else {
      return nil
    }
    return SnapshotDeletionPolicy(payload: payload, expectedKind: deletionPolicyKind)
  }

  private static func removingReplacementPolicy(
    from snapshot: [String: Any]
  ) -> [String: Any] {
    var cleaned = snapshot
    cleaned.removeValue(forKey: "_replacesDeletionPolicy")
    return cleaned
  }

  static func diagnosticRecordNameIsValid(_ name: String) -> Bool { !name.isEmpty }

  /// Tracks the identity of every diagnostic fetch callback. A missing,
  /// duplicated or unexpected callback cannot prove that the scan completed.
  struct DiagnosticFetchCoverage {
    private let expected: Set<CKRecord.ID>
    private var received = Set<CKRecord.ID>()
    private var invalidCallbacks = 0
    private let invalidRequest: Bool

    init(ids: [CKRecord.ID]) {
      let unique = Set(ids)
      expected = unique
      invalidRequest = unique.count != ids.count || ids.contains { !SnapshotCloudSync.diagnosticRecordNameIsValid($0.recordName) }
    }

    mutating func observe(callbackID: CKRecord.ID?, returnedRecordID: CKRecord.ID?) -> Bool {
      guard let callbackID, SnapshotCloudSync.diagnosticRecordNameIsValid(callbackID.recordName),
            expected.contains(callbackID),
            returnedRecordID == nil || returnedRecordID == callbackID,
            received.insert(callbackID).inserted else {
        invalidCallbacks += 1
        return false
      }
      return true
    }

    var isComplete: Bool { !invalidRequest && invalidCallbacks == 0 && received == expected }
  }

  /// Known missing items are expected while probing date-based IDs. Any other
  /// per-record error or malformed callback makes a diagnostic scan partial,
  /// even when CloudKit reports no top-level operation error.
  static func diagnosticRecordFetchError(
    _ error: Error?, hasRecord: Bool, hasRecordID: Bool
  ) -> Error? {
    if let error {
      // A normal unknown item is identified and carries no record. If the
      // identifier is absent or CloudKit also supplies a record, the result is
      // contradictory and cannot safely be treated as a known missing item.
      return (error as? CKError)?.code == .unknownItem && hasRecordID && !hasRecord ? nil : error
    }
    guard hasRecord, hasRecordID else {
      return NSError(domain: "SongBriefCloudInventory", code: 2,
                     userInfo: [NSLocalizedDescriptionKey: "CloudKit returned a record callback without a record or identifier."])
    }
    return nil
  }

  /// A fetch may omit items only when CloudKit individually reports unknownItem.
  /// Fail closed for missing or malformed callbacks before sync can treat them
  /// as absent records and create or replace cloud history.
  struct RecordFetchValidation {
    private var coverage: DiagnosticFetchCoverage
    private var callbackError: Error?

    init(ids: [CKRecord.ID]) { coverage = DiagnosticFetchCoverage(ids: ids) }

    mutating func observe(record: CKRecord?, recordID: CKRecord.ID?, error: Error?) -> Bool {
      guard coverage.observe(callbackID: recordID, returnedRecordID: record?.recordID) else {
        if callbackError == nil {
          callbackError = NSError(domain: "SongBriefCloudInventory", code: 3,
            userInfo: [NSLocalizedDescriptionKey: "CloudKit returned a duplicate, unexpected or mismatched record callback."])
        }
        return false
      }
      if let issue = SnapshotCloudSync.diagnosticRecordFetchError(error, hasRecord: record != nil, hasRecordID: recordID != nil) {
        if callbackError == nil { callbackError = issue }
        return false
      }
      return true
    }

    func resultError(operationError: Error?) -> Error? {
      if let operationError, !SnapshotCloudSync.isMissingItemError(operationError) { return operationError }
      if let callbackError { return callbackError }
      guard coverage.isComplete else {
        return NSError(domain: "SongBriefCloudInventory", code: 4,
          userInfo: [NSLocalizedDescriptionKey: "CloudKit did not return one valid callback for every requested record."])
      }
      return nil
    }
  }

  static func singleRecordFetchError(record: CKRecord?, expectedID: CKRecord.ID, error: Error?) -> Error? {
    var validation = RecordFetchValidation(ids: [expectedID])
    _ = validation.observe(record: record, recordID: expectedID, error: error)
    return validation.resultError(operationError: nil)
  }

  private static func fetchRecords(
    ids: [CKRecord.ID],
    desiredKeys: [String]?,
    diagnosticDeadline: Date? = nil,
    completion: @escaping ([CKRecord.ID: CKRecord], Error?) -> Void
  ) {
    if let diagnosticDeadline, diagnosticDeadline.timeIntervalSinceNow <= 0 {
      completion([:], NSError(domain: "SongBriefCloudInventory", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "Interactive diagnostic deadline exceeded"]))
      return
    }
    guard !ids.isEmpty else {
      completion([:], nil)
      return
    }

    var results: [CKRecord.ID: CKRecord] = [:]
    var lastError: Error?
    let group = DispatchGroup()
    for chunk in stride(from: 0, to: ids.count, by: modifyBatchSize).map({
      Array(ids[$0..<min($0 + modifyBatchSize, ids.count)])
    }) {
      group.enter()
      let operation = CKFetchRecordsOperation(recordIDs: chunk)
      operation.desiredKeys = desiredKeys
      if let diagnosticDeadline { configureDiagnosticTimeout(operation, deadline: diagnosticDeadline) }
      var validation = RecordFetchValidation(ids: chunk)
      operation.perRecordCompletionBlock = { record, recordID, recordError in
        cloudWorkQueue.async {
          if validation.observe(record: record, recordID: recordID, error: recordError),
             let record, let recordID {
            results[recordID] = record
          }
        }
      }
      operation.fetchRecordsCompletionBlock = { _, error in
        cloudWorkQueue.async {
          if let issue = validation.resultError(operationError: error) {
            diagnostic("snapshot_fetch_error", errorDetails(issue))
            if lastError == nil { lastError = issue }
          }
          group.leave()
        }
      }
      database.add(operation)
    }
    group.notify(queue: cloudWorkQueue) {
      completion(results, lastError)
    }
  }

  /// Legacy names violate CloudKit's record-name rules. Read them separately
  /// so their rejection cannot hide errors or records for valid IDs.
  private static func fetchControlRecords(
    ids: [CKRecord.ID], legacyID: CKRecord.ID,
    completion: @escaping ([CKRecord.ID: CKRecord], Error?) -> Void
  ) {
    fetchRecords(ids: ids, desiredKeys: nil) { records, error in
      guard error == nil else { completion(records, error); return }
      fetchRecords(ids: [legacyID], desiredKeys: nil) { legacy, legacyError in
        if let legacyError {
          if isRejectedLegacyName(legacyError, recordID: legacyID) {
            diagnostic("legacy_name_rejected")
            completion(records, nil)
          } else {
            completion(records, legacyError)
          }
          return
        }
        completion(records.merging(legacy) { current, _ in current }, nil)
      }
    }
  }

  static func isRejectedLegacyName(_ error: Error, recordID: CKRecord.ID) -> Bool {
    let specific = itemError(for: recordID, in: error) ?? error
    return (specific as? CKError)?.code == .invalidArguments
  }

  private static func saveRecords(
    _ records: [CKRecord],
    optimizeGrouping: Bool = false,
    shouldContinue: @escaping () -> Bool = { true },
    completion: @escaping (Int, Error?) -> Void
  ) {
    guard !records.isEmpty else {
      completion(0, nil)
      return
    }

    var savedCount = 0
    var lastError: Error?
    let resultLock = NSLock()
    let group = DispatchGroup()
    for chunk in stride(from: 0, to: records.count, by: modifyBatchSize).map({
      Array(records[$0..<min($0 + modifyBatchSize, records.count)])
    }) {
      group.enter()
      saveRecordChunk(chunk, retryCount: 0, optimizeGrouping: optimizeGrouping,
                      shouldContinue: shouldContinue) { chunkSaved, error in
        resultLock.lock()
        savedCount += chunkSaved
        if let error {
          lastError = error
        }
        resultLock.unlock()
        group.leave()
      }
    }
    group.notify(queue: cloudWorkQueue) {
      resultLock.lock()
      let completedCount = savedCount
      let completedError = lastError
      resultLock.unlock()
      completion(completedCount, completedError)
    }
  }

  private static func saveRecordChunk(
    _ records: [CKRecord],
    retryCount: Int,
    optimizeGrouping: Bool,
    shouldContinue: @escaping () -> Bool,
    completion: @escaping (Int, Error?) -> Void
  ) {
    // Encode at the operation boundary so every save path, including conflict
    // retries, respects CloudKit's record limit without changing the schema.
    do {
      try prepareRecordsForSave(records, optimizeGrouping: optimizeGrouping, shouldContinue: shouldContinue)
    } catch {
      diagnostic("snapshot_encode_error", errorDetails(error))
      completion(0, error)
      return
    }
    let operation = CKModifyRecordsOperation(recordsToSave: records)
    operation.isAtomic = false
    operation.savePolicy = .ifServerRecordUnchanged
    operation.modifyRecordsCompletionBlock = { saved, _, error in
      cloudWorkQueue.async {
        let savedIDs = Set((saved ?? []).map(\.recordID))
        let savedCount = savedIDs.count
        if let terminal = terminalCloudSaveResult(
          savedCount: savedCount, error: error, shouldContinue: shouldContinue
        ) {
          completion(terminal.savedCount, terminal.error)
          return
        }
        guard let error else { completion(savedCount, nil); return }

        let pending = records.filter { !savedIDs.contains($0.recordID) }
        var retryRecords: [CKRecord] = []
        var finalError: Error?
        for record in pending {
          let recordError = itemError(for: record.recordID, in: error) ?? error
          diagnostic("snapshot_save_error", errorDetails(recordError))
          if retryCount < maxConflictRetryCount,
             let serverRecord = serverRecordChanged(in: recordError),
             let merged = mergeConflict(client: record, server: serverRecord) {
            retryRecords.append(merged)
          } else {
            finalError = recordError
          }
        }

        guard !retryRecords.isEmpty else {
          completion(savedCount, finalError ?? error)
          return
        }
        guard shouldContinue() else {
          completion(savedCount, finalError ?? error)
          return
        }
        // A conflict already incurred a failed upload. Avoid repeating the
        // optional CPU-intensive grouping while retrying it.
        saveRecordChunk(retryRecords, retryCount: retryCount + 1, optimizeGrouping: false,
                        shouldContinue: shouldContinue) {
          retriedSaved, retryError in
          completion(savedCount + retriedSaved, finalError ?? retryError)
        }
      }
    }
    guard enqueueIfActive(shouldContinue, enqueue: { database.add(operation) }) else {
      completion(0, cancelledSaveError())
      return
    }
  }

  private static func cancelledSaveError() -> NSError {
    NSError(domain: "SongBriefSnapshotCloudSync", code: 3,
            userInfo: [NSLocalizedDescriptionKey: "The background upload expired before it could be submitted."])
  }

  /// Success and real CloudKit errors remain observable after task expiry.
  /// Only an active, failed operation is eligible for conflict processing.
  static func terminalCloudSaveResult(savedCount: Int, error: Error?,
                                      shouldContinue: () -> Bool) -> (savedCount: Int, error: Error?)? {
    if error == nil || !shouldContinue() {
      return (savedCount, error)
    }
    return nil
  }

  /// Checks cancellation on both sides of potentially expensive compression.
  /// Exposed to tests so no CloudKit network access is needed.
  static func prepareRecordsForSave(_ records: [CKRecord], optimizeGrouping: Bool,
                                    shouldContinue: () -> Bool) throws {
    guard shouldContinue() else { throw cancelledSaveError() }
    for record in records where record.recordID.recordName != deletionPolicyRecordName {
      guard shouldContinue() else { throw cancelledSaveError() }
      guard let decoded = snapshot(from: record) else {
        throw NSError(domain: "SongBriefSnapshotCloudSync", code: 2,
                      userInfo: [NSLocalizedDescriptionKey: "The snapshot payload could not be decoded."])
      }
      let payload = try cloudPayload(for: decoded, optimizeGrouping: optimizeGrouping)
      guard shouldContinue() else { throw cancelledSaveError() }
      record[payloadField] = payload as CKRecordValue
    }
  }

  /// The final check sits directly beside CloudKit's enqueue call. A task can
  /// still expire after enqueue; the existing completion path retains pending
  /// uploads for retry in that case.
  static func enqueueIfActive(_ shouldContinue: () -> Bool, enqueue: () -> Void) -> Bool {
    guard shouldContinue() else { return false }
    enqueue()
    return true
  }

  private static func itemError(for recordID: CKRecord.ID, in error: Error) -> Error? {
    guard let ckError = error as? CKError,
          ckError.code == .partialFailure,
          let partialErrors = ckError.partialErrorsByItemID else {
      return nil
    }
    return partialErrors[recordID]
  }

  private static func isServerRecordChangedError(_ error: Error) -> Bool {
    (error as? CKError)?.code == .serverRecordChanged
  }

  private static func serverRecordChanged(in error: Error) -> CKRecord? {
    guard let ckError = error as? CKError, ckError.code == .serverRecordChanged else {
      return nil
    }
    return ckError.userInfo[CKRecordChangedErrorServerRecordKey] as? CKRecord
  }

  static func mergeConflict(client: CKRecord, server: CKRecord) -> CKRecord? {
    if client.recordID.recordName == deletionPolicyRecordName {
      guard let clientPolicy = deletionPolicy(from: client),
            let serverPolicy = deletionPolicy(from: server) else {
        return nil
      }
      return apply(deletionPolicy: serverPolicy.merged(with: clientPolicy), to: server)
    }
    guard let clientSnapshot = snapshot(from: client),
          let serverSnapshot = snapshot(from: server) else {
      return nil
    }
    let embeddedPolicies = [
      replacementPolicy(from: clientSnapshot),
      redactionPolicy(from: clientSnapshot),
      replacementPolicy(from: serverSnapshot),
      redactionPolicy(from: serverSnapshot),
    ].compactMap { $0 }
    let policy = embeddedPolicies.reduce(SnapshotDeletionPolicy.empty) {
      $0.merged(with: $1)
    }
    let cleanClient = removingReplacementPolicy(from: clientSnapshot)
    let cleanServer = removingReplacementPolicy(from: serverSnapshot)
    if !policy.isEmpty {
      switch (policy.deletes(clientSnapshot), policy.deletes(serverSnapshot)) {
      case (true, true):
        return apply(
          redactionFor: server.recordID.recordName,
          policy: policy,
          to: server
        )
      case (true, false):
        return apply(snapshot: cleanServer, protectedBy: policy, to: server)
      case (false, true):
        return apply(snapshot: cleanClient, protectedBy: policy, to: server)
      case (false, false):
        let merged = SnapshotMerge.merge(
          cleanClient,
          cleanServer,
          preferredFilterSignature: SongBriefSnapshotRefresh.activeFilterSignature
        )
        return apply(snapshot: merged, protectedBy: policy, to: server)
      }
    }
    let merged = SnapshotMerge.merge(
      cleanClient,
      cleanServer,
      preferredFilterSignature: SongBriefSnapshotRefresh.activeFilterSignature
    )
    return apply(snapshot: merged, to: server)
  }

  static func isMissingItemError(_ error: Error) -> Bool {
    guard let ckError = error as? CKError else {
      return false
    }
    if ckError.code == .unknownItem {
      return true
    }
    if ckError.code == .partialFailure,
       let partialErrors = ckError.partialErrorsByItemID, !partialErrors.isEmpty {
      return partialErrors.values.allSatisfy { partialError in
        (partialError as? CKError)?.code == .unknownItem
      }
    }
    return false
  }

  private static func finish(
    _ completion: @escaping ([String: Any]) -> Void,
    status: String,
    downloaded: Int = 0,
    uploaded: Int = 0,
    deleted: Int = 0,
    localDeletionCompleted: Bool? = nil,
    message: String? = nil
  ) {
    var payload: [String: Any] = [
      "status": status,
      "downloaded": downloaded,
      "uploaded": uploaded,
      "deleted": deleted,
    ]
    if let localDeletionCompleted {
      payload["localDeletionCompleted"] = localDeletionCompleted
    }
    if let message {
      payload["message"] = message
    }
    // Flutter results must be delivered on the main thread.
    DispatchQueue.main.async {
      completion(payload)
    }
  }
}

struct SnapshotDeletionPolicy: Equatable {
  static let empty = SnapshotDeletionPolicy(
    deletedBeforeDateKey: nil,
    deleteAllThroughMillis: nil
  )

  let deletedBeforeDateKey: String?
  let deleteAllThroughMillis: Int64?

  var isEmpty: Bool {
    deletedBeforeDateKey == nil && deleteAllThroughMillis == nil
  }

  init(deletedBeforeDateKey: String?, deleteAllThroughMillis: Int64?) {
    self.deletedBeforeDateKey = Self.nonEmpty(deletedBeforeDateKey)
    if let deleteAllThroughMillis, deleteAllThroughMillis > 0 {
      self.deleteAllThroughMillis = deleteAllThroughMillis
    } else {
      self.deleteAllThroughMillis = nil
    }
  }

  init?(payload: [String: Any], expectedKind: String) {
    guard payload["kind"] as? String == expectedKind,
          (payload["version"] as? NSNumber)?.intValue == 1 else {
      return nil
    }
    let rawDateKey = payload["deletedBeforeDateKey"] as? String
    if payload["deletedBeforeDateKey"] != nil,
       (rawDateKey == nil || Self.validDateKey(rawDateKey) == nil) {
      return nil
    }
    let rawDeleteAllThrough = payload["deleteAllThroughMillis"] as? NSNumber
    if payload["deleteAllThroughMillis"] != nil,
       (rawDeleteAllThrough?.int64Value ?? 0) <= 0 {
      return nil
    }
    self.init(
      deletedBeforeDateKey: rawDateKey,
      deleteAllThroughMillis: rawDeleteAllThrough?.int64Value
    )
  }

  func merged(with other: SnapshotDeletionPolicy) -> SnapshotDeletionPolicy {
    SnapshotDeletionPolicy(
      deletedBeforeDateKey: Self.maximum(deletedBeforeDateKey, other.deletedBeforeDateKey),
      deleteAllThroughMillis: Self.maximum(
        deleteAllThroughMillis,
        other.deleteAllThroughMillis
      )
    )
  }

  /// True when this policy already deletes everything `other` would.
  func subsumes(_ other: SnapshotDeletionPolicy) -> Bool {
    merged(with: other) == self
  }

  func deletes(_ snapshot: [String: Any]) -> Bool {
    guard let dateKey = snapshot["dateKey"] as? String else {
      return false
    }
    let capturedAtMillis = (snapshot["capturedAtMillis"] as? NSNumber)?.int64Value ?? 0
    return deletes(dateKey: dateKey, capturedAtMillis: capturedAtMillis)
  }

  func deletes(dateKey: String, capturedAtMillis: Int64) -> Bool {
    if let deletedBeforeDateKey, dateKey < deletedBeforeDateKey {
      return true
    }
    if let deleteAllThroughMillis, capturedAtMillis <= deleteAllThroughMillis {
      return true
    }
    return false
  }

  func payload(kind: String) -> [String: Any] {
    var result: [String: Any] = ["kind": kind, "version": 1]
    if let deletedBeforeDateKey {
      result["deletedBeforeDateKey"] = deletedBeforeDateKey
    }
    if let deleteAllThroughMillis {
      result["deleteAllThroughMillis"] = deleteAllThroughMillis
    }
    return result
  }

  private static func nonEmpty(_ value: String?) -> String? {
    guard let value else {
      return nil
    }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return validDateKey(trimmed)
  }

  private static func validDateKey(_ value: String?) -> String? {
    guard let value,
          value.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else {
      return nil
    }
    return value
  }

  private static func maximum<T: Comparable>(_ lhs: T?, _ rhs: T?) -> T? {
    switch (lhs, rhs) {
    case (.some(let lhs), .some(let rhs)):
      return max(lhs, rhs)
    case (.some(let lhs), nil):
      return lhs
    case (nil, .some(let rhs)):
      return rhs
    case (nil, nil):
      return nil
    }
  }
}

final class SnapshotOperationCoordinator {
  typealias Operation = (@escaping () -> Void) -> Void

  private struct PendingOperation {
    let identifier: UInt64
    let operation: Operation
  }

  private let queue: DispatchQueue
  private var pending: [PendingOperation] = []
  private var activeIdentifier: UInt64?
  private var nextIdentifier: UInt64 = 0

  init(label: String) {
    queue = DispatchQueue(label: label)
  }

  func enqueue(_ operation: @escaping Operation) {
    queue.async {
      let identifier = self.nextIdentifier
      self.nextIdentifier &+= 1
      self.pending.append(
        PendingOperation(identifier: identifier, operation: operation)
      )
      self.startNextIfNeeded()
    }
  }

  private func startNextIfNeeded() {
    guard activeIdentifier == nil, !pending.isEmpty else {
      return
    }
    let next = pending.removeFirst()
    activeIdentifier = next.identifier
    next.operation { [weak self] in
      self?.complete(next.identifier)
    }
  }

  private func complete(_ identifier: UInt64) {
    queue.async {
      guard self.activeIdentifier == identifier else {
        return
      }
      self.activeIdentifier = nil
      self.startNextIfNeeded()
    }
  }
}

/// Profile-aware merge for daily snapshots. Counters are max-merged only when
/// both snapshots used the same library-exclusion profile. A changed profile
/// replaces the prior observation so excluded tracks cannot survive forever.
enum SnapshotMerge {
  private static let counterKeys = [
    "playCount", "skipCount", "lastPlayedAtMillis",
  ]

  static func normalized(_ snapshot: [String: Any]) -> [String: Any] {
    guard let tracks = snapshot["tracks"] as? [[String: Any]] else {
      return snapshot
    }
    var normalized = snapshot
    normalized["tracks"] = compactTracks(tracks)
    return normalized
  }

  static func merge(
    _ a: [String: Any],
    _ b: [String: Any],
    preferredFilterSignature: String? = nil
  ) -> [String: Any] {
    let aCaptured = intValue(a["capturedAtMillis"])
    let bCaptured = intValue(b["capturedAtMillis"])
    let newer = aCaptured >= bCaptured ? a : b
    let older = aCaptured >= bCaptured ? b : a
    let aSignature = stringValue(a["filterSignature"])
    let bSignature = stringValue(b["filterSignature"])
    if aSignature != bSignature, aSignature != nil || bSignature != nil {
      if let preferred = stringValue(preferredFilterSignature) {
        if aSignature == preferred, bSignature != preferred {
          return normalized(a)
        }
        if bSignature == preferred, aSignature != preferred {
          return normalized(b)
        }
      }
      if aSignature != nil, bSignature == nil {
        return normalized(a)
      }
      if bSignature != nil, aSignature == nil {
        return normalized(b)
      }
      return normalized(morePrivacyPreserving(a, b, newer: newer))
    }

    var merged: [String: Any] = [:]
    merged["dateKey"] = newer["dateKey"] ?? older["dateKey"] ?? ""
    merged["capturedAtMillis"] = max(aCaptured, bCaptured)
    merged["source"] = newer["source"] ?? "foreground"
    if let filterSignature = aSignature ?? bSignature {
      merged["filterSignature"] = filterSignature
    }
    merged["trackCount"] = max(intValue(a["trackCount"]), intValue(b["trackCount"]))
    merged["totalPlayCount"] = max(
      intValue(a["totalPlayCount"]), intValue(b["totalPlayCount"])
    )
    merged["totalSkipCount"] = max(
      intValue(a["totalSkipCount"]), intValue(b["totalSkipCount"])
    )
    merged["totalListeningSeconds"] = max(
      intValue(a["totalListeningSeconds"]), intValue(b["totalListeningSeconds"])
    )
    merged["tracks"] = mergeTracks(
      older: older["tracks"] as? [[String: Any]] ?? [],
      newer: newer["tracks"] as? [[String: Any]] ?? []
    )
    return merged
  }

  static func canImportCloudOnlySnapshot(
    _ snapshot: [String: Any],
    activeFilterSignature: String,
    hasActiveExclusions: Bool
  ) -> Bool {
    guard hasActiveExclusions else {
      return true
    }
    return stringValue(snapshot["filterSignature"])
      == stringValue(activeFilterSignature)
  }

  /// When neither snapshot matches this device's active profile, retain the
  /// observation exposing fewer library counters. This is deliberately
  /// conservative: profile intent cannot be reconstructed from a hash alone.
  private static func morePrivacyPreserving(
    _ a: [String: Any],
    _ b: [String: Any],
    newer: [String: Any]
  ) -> [String: Any] {
    let exposureKeys = [
      "trackCount", "totalPlayCount", "totalListeningSeconds", "totalSkipCount",
    ]
    for key in exposureKeys {
      let aValue = intValue(a[key])
      let bValue = intValue(b[key])
      if aValue != bValue {
        return aValue < bValue ? a : b
      }
    }
    return newer
  }

  /// Retains the union of both observations, max-merging matching counters.
  /// Older counters remain useful when a legacy capture contains only a subset.
  private static func mergeTracks(
    older: [[String: Any]],
    newer: [[String: Any]]
  ) -> [[String: Any]] {
    var olderByID: [String: [String: Any]] = [:]
    for track in older {
      if let id = track["id"] as? String {
        olderByID[id] = track
      }
    }
    var retainedByID: [String: [String: Any]] = [:]
    for track in newer {
      guard let id = track["id"] as? String else {
        continue
      }
      guard let existing = olderByID[id] else {
        retainedByID[id] = track
        continue
      }
      var mergedTrack = track
      // Seconds and play count describe one observation. Taking independent
      // maxima invents a duration when a newer scan corrects the track length.
      let playObservation = intValue(existing["playCount"]) > intValue(track["playCount"])
        ? existing : track
      mergedTrack["listeningSeconds"] = playObservation["listeningSeconds"]
      for key in counterKeys {
        let maxValue = max(intValue(existing[key]), intValue(track[key]))
        if maxValue > 0 || existing[key] != nil || track[key] != nil {
          mergedTrack[key] = maxValue
        }
      }
      retainedByID[id] = mergedTrack
    }

    for (id, track) in olderByID where retainedByID[id] == nil {
      retainedByID[id] = track
    }
    return compactTracks(Array(retainedByID.values))
  }

  private static func compactTracks(_ tracks: [[String: Any]]) -> [[String: Any]] {
    tracks.sorted { trackID($0) < trackID($1) }
  }

  private static func intValue(_ value: Any?) -> Int {
    if let value = value as? NSNumber {
      return value.intValue
    }
    return 0
  }

  private static func trackID(_ track: [String: Any]) -> String {
    track["id"] as? String ?? ""
  }

  private static func stringValue(_ value: Any?) -> String? {
    guard let value = value as? String else {
      return nil
    }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }
}
