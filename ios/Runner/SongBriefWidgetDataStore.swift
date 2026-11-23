import Foundation
import WidgetKit

enum SongBriefWidgetDataStore {
  static let suiteName = "group.app.songbrief.songbrief"
  static let summaryKey = "songbrief.widget.summary.v1"
  /// Mirrors the in-app lock for the widget extension, which cannot read the
  /// app's standard defaults. Refreshed on both lock changes and summary writes.
  static let privacyLockedKey = "songbrief.widget.privacyLocked.v1"
  /// Flutter's shared_preferences stores `songbrief_app_lock_enabled_v1` with
  /// the `flutter.` prefix in the standard defaults.
  private static let appLockEnabledKey = "flutter.songbrief_app_lock_enabled_v1"
  private static let summaryWriteLock = NSLock()
  private static let trendDayCount = 7
  private static let comparisonDayCount = trendDayCount * 2
  private static let widgetKinds = [
    "SongBriefWidget",
    "SongBriefWeeklyWidget",
    "SongBriefTodayWidget",
  ]

  static func update(summary: [String: Any]?) {
    guard let defaults = UserDefaults(suiteName: suiteName) else {
      return
    }
    persist(summary, in: defaults)
    reloadWidgetTimelines()
  }

  static func refreshPrivacy() {
    guard let defaults = UserDefaults(suiteName: suiteName) else {
      return
    }
    if !UserDefaults.standard.bool(forKey: appLockEnabledKey),
       let summary = buildSummary(
         from: SnapshotFileStore.readRecentSnapshots(limit: comparisonDayCount + 1),
         snapshotCount: SnapshotFileStore.snapshotCount()
       ) {
      persist(summary, in: defaults)
    } else {
      summaryWriteLock.lock()
      let locked = UserDefaults.standard.bool(forKey: appLockEnabledKey)
      defaults.set(locked, forKey: privacyLockedKey)
      if locked, let summary = defaults.dictionary(forKey: summaryKey) {
        defaults.set(redactedSummary(summary, locked: true), forKey: summaryKey)
      }
      summaryWriteLock.unlock()
    }
    reloadWidgetTimelines()
  }

  static func updateAfterBackgroundCapture(snapshot: [String: Any]) {
    guard let defaults = UserDefaults(suiteName: suiteName) else {
      return
    }
    let persistedSnapshots = SnapshotFileStore.readRecentSnapshots(
      limit: comparisonDayCount + 1
    )
    let persistedSnapshotCount = SnapshotFileStore.snapshotCount()
    guard let summary = buildSummary(
      from: persistedSnapshots,
      including: snapshot,
      snapshotCount: persistedSnapshotCount
    ) else {
      persist(nil, in: defaults)
      reloadWidgetTimelines()
      return
    }
    persist(summary, in: defaults)
    reloadWidgetTimelines()
  }

  /// Every summary write goes through here so the app lock redaction cannot be
  /// bypassed by an individual caller.
  private static func persist(
    _ summary: [String: Any]?,
    in defaults: UserDefaults
  ) {
    summaryWriteLock.lock()
    defer { summaryWriteLock.unlock() }
    let locked = UserDefaults.standard.bool(forKey: appLockEnabledKey)
    defaults.set(locked, forKey: privacyLockedKey)
    if let summary {
      defaults.set(redactedSummary(summary, locked: locked), forKey: summaryKey)
    } else {
      defaults.removeObject(forKey: summaryKey)
    }
  }

  /// Drops track-identifying fields while the app lock is enabled and keeps
  /// the numeric totals.
  static func redactedSummary(
    _ summary: [String: Any],
    locked: Bool
  ) -> [String: Any] {
    guard locked else {
      return summary
    }
    var redacted = summary
    redacted.removeValue(forKey: "topTrackTitle")
    redacted.removeValue(forKey: "topTrackArtist")
    redacted["topTrackHidden"] = true
    return redacted
  }

  /// Rebuilds every widget field from snapshot history. The supplied snapshot
  /// is merged into persisted history because the file may have been read
  /// before the final max-merge completed.
  static func buildSummary(
    from persistedSnapshots: [[String: Any]],
    including suppliedSnapshot: [String: Any]? = nil,
    snapshotCount totalSnapshotCount: Int? = nil
  ) -> [String: Any]? {
    var snapshotsByDate: [String: [String: Any]] = [:]
    for snapshot in persistedSnapshots {
      guard let dateKey = snapshot["dateKey"] as? String else {
        continue
      }
      snapshotsByDate[dateKey] = mergeSnapshots(
        snapshotsByDate[dateKey],
        with: snapshot
      )
    }
    if let suppliedSnapshot,
       let dateKey = suppliedSnapshot["dateKey"] as? String {
      if let persisted = snapshotsByDate[dateKey] {
        // The file write already applied the active profile's merge policy.
        // A raw capture from the caller can be stale (especially after a
        // profile change), so it may extend an equivalent persisted profile
        // but never replace a persisted profile for the same day.
        if filterSignature(in: persisted) == filterSignature(in: suppliedSnapshot) {
          snapshotsByDate[dateKey] = mergeSnapshots(
            persisted,
            with: suppliedSnapshot
          )
        }
      } else {
        snapshotsByDate[dateKey] = suppliedSnapshot
      }
    }

    let snapshots = snapshotsByDate.values.sorted {
      string($0["dateKey"]) < string($1["dateKey"])
    }
    guard let latest = snapshots.last,
          latest["dateKey"] as? String != nil else {
      return nil
    }

    let comparison = snapshots.dropLast().last.flatMap {
      comparableDelta(previous: $0, current: latest)
    }
    let comparisonDeltas = dailyPlayDeltas(
      from: snapshots,
      dayCount: comparisonDayCount
    )
    let previousDeltas = Array(comparisonDeltas.prefix(trendDayCount))
    let recentDeltas = Array(comparisonDeltas.suffix(trendDayCount))

    var summary: [String: Any] = [
      "latestCapturedAtMillis": integer(latest["capturedAtMillis"]),
      "snapshotCount": totalSnapshotCount ?? snapshots.count,
      "hasComparableDelta": comparison != nil,
      "playDelta": comparison?["playDelta"] ?? 0,
      "skipDelta": comparison?["skipDelta"] ?? 0,
      "listeningSecondsDelta": comparison?["listeningSecondsDelta"] ?? 0,
      "observedDays": comparison?["observedDays"] ?? 0,
      "dailyPlayDeltas": recentDeltas,
      "recent7PlayDelta": sum(recentDeltas, key: "playDelta"),
      "previous7PlayDelta": sum(previousDeltas, key: "playDelta"),
      "recent7ListeningSecondsDelta": sum(
        recentDeltas,
        key: "listeningSecondsDelta"
      ),
      "recent7ObservedDays": observedDays(in: recentDeltas),
      "previous7ObservedDays": observedDays(in: previousDeltas),
    ]
    if let topTrack = comparison?["topTrack"] as? [String: Any] {
      summary["topTrackTitle"] = topTrack["title"] as? String ?? ""
      summary["topTrackArtist"] = topTrack["artist"] as? String ?? ""
      summary["topTrackPlayDelta"] = integer(topTrack["playDelta"])
    }
    return summary
  }

  static func dailyPlayDeltas(
    from snapshots: [[String: Any]],
    dayCount: Int = 7
  ) -> [[String: Any]] {
    guard
      let latest = snapshots.max(by: {
        string($0["dateKey"]) < string($1["dateKey"])
      }),
      let latestDateKey = latest["dateKey"] as? String,
      let latestDate = date(from: latestDateKey)
    else {
      return []
    }

    var snapshotsByDate: [String: [String: Any]] = [:]
    for snapshot in snapshots {
      guard let dateKey = snapshot["dateKey"] as? String else {
        continue
      }
      snapshotsByDate[dateKey] = mergeSnapshots(
        snapshotsByDate[dateKey],
        with: snapshot
      )
    }
    let calendar = gregorianCalendar

    return (0..<max(0, dayCount)).reversed().compactMap {
      dayOffset -> [String: Any]? in
      guard
        let date = calendar.date(byAdding: .day, value: -dayOffset, to: latestDate),
        let previousDate = calendar.date(byAdding: .day, value: -1, to: date)
      else {
        return nil
      }
      let currentDateKey = dateKey(for: date)
      let previousDateKey = dateKey(for: previousDate)
      let delta = snapshotsByDate[currentDateKey].flatMap { current in
        snapshotsByDate[previousDateKey].flatMap { previous in
          comparableDelta(previous: previous, current: current, includeTopTrack: false)
        }
      }
      return [
        "dateKey": currentDateKey,
        "playDelta": delta?["playDelta"] ?? 0,
        "listeningSecondsDelta": delta?["listeningSecondsDelta"] ?? 0,
        "hasData": delta != nil,
      ]
    }
  }

  private static func sum(
    _ values: [[String: Any]],
    key: String
  ) -> Int {
    values.reduce(0) { total, value in
      guard value["hasData"] as? Bool == true else {
        return total
      }
      return total + integer(value[key])
    }
  }

  private static func observedDays(in values: [[String: Any]]) -> Int {
    values.filter { $0["hasData"] as? Bool == true }.count
  }

  private static func mergeSnapshots(
    _ existing: [String: Any]?,
    with incoming: [String: Any]
  ) -> [String: Any] {
    guard let existing else {
      return incoming
    }
    return SnapshotMerge.merge(existing, incoming)
  }

  private static func comparableDelta(
    previous: [String: Any],
    current: [String: Any],
    includeTopTrack: Bool = true
  ) -> [String: Any]? {
    guard
      filterSignature(in: previous) == filterSignature(in: current),
      let previousTracks = previous["tracks"] as? [[String: Any]],
      let currentTracks = current["tracks"] as? [[String: Any]],
      !previousTracks.isEmpty,
      !currentTracks.isEmpty
    else {
      return nil
    }
    let previousDateKey = previous["dateKey"] as? String
    let currentDateKey = current["dateKey"] as? String
    let observedDays: Int
    if let previousDateKey,
       let currentDateKey,
       let previousDate = date(from: previousDateKey),
       let currentDate = date(from: currentDateKey) {
      observedDays = abs(
        gregorianCalendar.dateComponents(
          [.day],
          from: previousDate,
          to: currentDate
        ).day ?? 0
      )
    } else {
      observedDays = 0
    }

    let previousByID = trackCountersByID(previousTracks)
    var hasSharedTrack = false
    var totalPlayDelta = 0
    var totalSkipDelta = 0
    var totalListeningSecondsDelta = 0
    var trackDeltas: [[String]: [String: Any]] = [:]
    for (id, track) in trackCountersByID(currentTracks) {
      guard let previousTrack = previousByID[id] else {
        continue
      }
      hasSharedTrack = true
      let currentPlays = integer(track["playCount"])
      let playDelta = positiveDifference(
        currentPlays,
        max(0, integer(previousTrack["playCount"]))
      )
      let skipDelta = positiveDifference(
        integer(track["skipCount"]),
        integer(previousTrack["skipCount"])
      )
      totalPlayDelta += playDelta
      totalSkipDelta += skipDelta
      if playDelta > 0 {
        let duration = max(0, integer(track["listeningSeconds"])) / currentPlays
        totalListeningSecondsDelta += duration * playDelta
      }
      guard includeTopTrack, playDelta > 0 || skipDelta > 0 else {
        continue
      }
      let identity = ["title", "artist", "albumTitle"].map {
        string(track[$0]).lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
      }
      var combined = trackDeltas[identity] ?? [:]
      if combined.isEmpty || id < string(combined["id"]) {
        combined["id"] = id
        combined["title"] = string(track["title"])
        combined["artist"] = string(track["artist"])
      }
      combined["playDelta"] = integer(combined["playDelta"]) + playDelta
      combined["skipDelta"] = integer(combined["skipDelta"]) + skipDelta
      trackDeltas[identity] = combined
    }
    guard hasSharedTrack else { return nil }
    let topTrack = trackDeltas.values.min {
      let plays = integer($0["playDelta"])
      let otherPlays = integer($1["playDelta"])
      if plays != otherPlays {
        return plays > otherPlays
      }
      let skips = integer($0["skipDelta"])
      let otherSkips = integer($1["skipDelta"])
      if skips != otherSkips {
        return skips > otherSkips
      }
      return (string($0["title"]), string($0["id"])) <
        (string($1["title"]), string($1["id"]))
    }

    var result: [String: Any] = [
      "playDelta": totalPlayDelta,
      "skipDelta": totalSkipDelta,
      "listeningSecondsDelta": totalListeningSecondsDelta,
      "observedDays": observedDays,
    ]
    if let topTrack {
      result["topTrack"] = topTrack
    }
    return result
  }

  /// Mirrors the Dart decoder's selection when a legacy payload repeats an ID.
  private static func trackCountersByID(
    _ tracks: [[String: Any]]
  ) -> [String: [String: Any]] {
    var byID: [String: [String: Any]] = [:]
    for track in tracks {
      let id = string(track["id"]).trimmingCharacters(in: .whitespacesAndNewlines)
      guard !id.isEmpty else { continue }
      if let existing = byID[id] {
        let playCount = integer(track["playCount"])
        let existingPlayCount = integer(existing["playCount"])
        guard playCount > existingPlayCount ||
          playCount == existingPlayCount &&
          integer(track["skipCount"]) > integer(existing["skipCount"]) else {
          continue
        }
      }
      byID[id] = track
    }
    return byID
  }

  private static func positiveDifference(_ current: Int, _ previous: Int) -> Int {
    max(0, current - previous)
  }

  private static func reloadWidgetTimelines() {
    for kind in widgetKinds {
      WidgetCenter.shared.reloadTimelines(ofKind: kind)
    }
  }

  private static func date(from dateKey: String) -> Date? {
    let parts = dateKey.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3 else {
      return nil
    }
    return gregorianCalendar.date(
      from: DateComponents(year: parts[0], month: parts[1], day: parts[2])
    )
  }

  private static func dateKey(for date: Date) -> String {
    let components = gregorianCalendar.dateComponents(
      [.year, .month, .day],
      from: date
    )
    return String(
      format: "%04d-%02d-%02d",
      components.year ?? 0,
      components.month ?? 0,
      components.day ?? 0
    )
  }

  private static func integer(_ value: Any?) -> Int {
    if let value = value as? Int {
      return value
    }
    return (value as? NSNumber)?.intValue ?? 0
  }

  private static func string(_ value: Any?) -> String {
    value as? String ?? ""
  }

  private static func filterSignature(in snapshot: [String: Any]) -> String {
    string(snapshot["filterSignature"]).trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private static var gregorianCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    calendar.locale = Locale(identifier: "en_US_POSIX")
    return calendar
  }
}
