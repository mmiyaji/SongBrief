import XCTest
@testable import Runner

final class WidgetBackgroundTests: XCTestCase {
  func testBuildSummaryReconstructsLatestDeltaAndMergesSuppliedSnapshot() throws {
    let persisted = [
      snapshot(
        dateKey: "2026-07-20",
        capturedAt: 100,
        plays: 10,
        skips: 2,
        seconds: 600
      ),
      snapshot(
        dateKey: "2026-07-21",
        capturedAt: 200,
        plays: 12,
        skips: 3,
        seconds: 720
      ),
    ]
    let supplied = snapshot(
      dateKey: "2026-07-21",
      capturedAt: 300,
      plays: 15,
      skips: 4,
      seconds: 900
    )

    let summary = try XCTUnwrap(
      SongBriefWidgetDataStore.buildSummary(
        from: persisted,
        including: supplied
      )
    )

    XCTAssertEqual(number(summary["latestCapturedAtMillis"]), 300)
    XCTAssertEqual(number(summary["snapshotCount"]), 2)
    XCTAssertEqual(summary["hasComparableDelta"] as? Bool, true)
    XCTAssertEqual(number(summary["playDelta"]), 5)
    XCTAssertEqual(number(summary["skipDelta"]), 2)
    XCTAssertEqual(number(summary["listeningSecondsDelta"]), 300)
    XCTAssertEqual(number(summary["observedDays"]), 1)
    XCTAssertEqual(summary["topTrackTitle"] as? String, "Track 2026-07-21")
    XCTAssertEqual(summary["topTrackArtist"] as? String, "Artist")
    XCTAssertEqual(number(summary["topTrackPlayDelta"]), 5)
  }

  func testBuildSummaryMarksProfileChangeUnavailableAndClearsTopTrackFields() throws {
    let previous = snapshot(
      dateKey: "2026-07-20",
      capturedAt: 100,
      plays: 10,
      signature: "before"
    )
    let current = snapshot(
      dateKey: "2026-07-21",
      capturedAt: 200,
      plays: 15,
      signature: "after"
    )

    let summary = try XCTUnwrap(
      SongBriefWidgetDataStore.buildSummary(from: [previous, current])
    )

    XCTAssertEqual(number(summary["playDelta"]), 0)
    XCTAssertEqual(summary["hasComparableDelta"] as? Bool, false)
    XCTAssertEqual(number(summary["skipDelta"]), 0)
    XCTAssertEqual(number(summary["listeningSecondsDelta"]), 0)
    XCTAssertEqual(number(summary["observedDays"]), 0)
    XCTAssertNil(summary["topTrackTitle"])
    XCTAssertNil(summary["topTrackArtist"])
    XCTAssertNil(summary["topTrackPlayDelta"])
    let daily = summary["dailyPlayDeltas"] as? [[String: Any]]
    XCTAssertEqual(daily?.last?["hasData"] as? Bool, false)
  }

  func testBuildSummaryKeepsPersistedProfileWhenSuppliedCaptureIsStale() throws {
    let persisted = [
      snapshot(
        dateKey: "2026-07-20",
        capturedAt: 100,
        plays: 10,
        signature: "active"
      ),
      snapshot(
        dateKey: "2026-07-21",
        capturedAt: 200,
        plays: 20,
        signature: "active"
      ),
    ]
    let staleCapture = snapshot(
      dateKey: "2026-07-21",
      capturedAt: 300,
      plays: 99,
      signature: "stale"
    )

    let summary = try XCTUnwrap(
      SongBriefWidgetDataStore.buildSummary(
        from: persisted,
        including: staleCapture
      )
    )

    XCTAssertEqual(number(summary["latestCapturedAtMillis"]), 200)
    XCTAssertEqual(number(summary["playDelta"]), 10)
    XCTAssertEqual(summary["hasComparableDelta"] as? Bool, true)
  }

  func testBuildSummaryDoesNotCarryTopTrackFromAnOlderSummary() throws {
    let snapshots = [
      snapshot(dateKey: "2026-07-20", capturedAt: 100, plays: 10),
      snapshot(dateKey: "2026-07-21", capturedAt: 200, plays: 10),
    ]

    let summary = try XCTUnwrap(
      SongBriefWidgetDataStore.buildSummary(from: snapshots)
    )

    XCTAssertEqual(number(summary["playDelta"]), 0)
    XCTAssertNil(summary["topTrackTitle"])
    XCTAssertNil(summary["topTrackArtist"])
    XCTAssertNil(summary["topTrackPlayDelta"])
  }

  func testTodayAndWeeklyTotalsUseOnlySharedTrackGains() throws {
    var previous = snapshot(dateKey: "2026-07-20", capturedAt: 100, plays: 10)
    var current = snapshot(dateKey: "2026-07-21", capturedAt: 200, plays: 100)
    previous["tracks"] = [
      ["id": "steady", "playCount": 5, "skipCount": 2, "listeningSeconds": 300],
      ["id": "removed", "playCount": 5, "listeningSeconds": 300],
      ["id": "duration", "playCount": 1, "listeningSeconds": 20],
    ] as [[String: Any]]
    current["tracks"] = [
      ["id": "steady", "playCount": 4, "skipCount": 10, "listeningSeconds": 500],
      ["id": "steady", "playCount": 8, "skipCount": 4, "listeningSeconds": 480],
      ["id": "added", "playCount": 92, "listeningSeconds": 5_520],
      ["id": "duration", "playCount": 1, "listeningSeconds": 40],
    ] as [[String: Any]]

    let summary = try XCTUnwrap(SongBriefWidgetDataStore.buildSummary(from: [previous, current]))
    let daily = try XCTUnwrap(summary["dailyPlayDeltas"] as? [[String: Any]])

    XCTAssertEqual(number(summary["playDelta"]), 3)
    XCTAssertEqual(number(summary["skipDelta"]), 2)
    XCTAssertEqual(number(summary["listeningSecondsDelta"]), 180)
    XCTAssertEqual(number(summary["recent7PlayDelta"]), 3)
    XCTAssertEqual(number(summary["recent7ListeningSecondsDelta"]), 180)
    XCTAssertEqual(number(daily.last?["playDelta"]), 3)
    XCTAssertEqual(number(daily.last?["listeningSecondsDelta"]), 180)
  }

  func testDurationCorrectionAppliesOnlyToNewPlays() throws {
    let previous = snapshot(dateKey: "2026-07-20", capturedAt: 100, plays: 100, seconds: 18_000)
    for duration in [179, 181] {
      let current = snapshot(dateKey: "2026-07-21", capturedAt: 200, plays: 101, seconds: 101 * duration)
      let summary = try XCTUnwrap(SongBriefWidgetDataStore.buildSummary(from: [previous, current]))
      XCTAssertEqual(number(summary["listeningSecondsDelta"]), duration)
      XCTAssertEqual(number(summary["recent7ListeningSecondsDelta"]), duration)
    }
  }

  func testDisjointLibrariesAreUnobservedAndSharedUnchangedTracksAreObserved() throws {
    var previous = snapshot(dateKey: "2026-07-20", capturedAt: 100, plays: 5)
    previous["tracks"] = [["id": "old", "playCount": 5]] as [[String: Any]]
    let current = snapshot(dateKey: "2026-07-21", capturedAt: 200, plays: 5)
    let next = snapshot(dateKey: "2026-07-22", capturedAt: 300, plays: 5)
    let replaced = try XCTUnwrap(SongBriefWidgetDataStore.buildSummary(from: [previous, current]))
    XCTAssertEqual(replaced["hasComparableDelta"] as? Bool, false)
    XCTAssertEqual(number(replaced["recent7ObservedDays"]), 0)
    let unchanged = try XCTUnwrap(SongBriefWidgetDataStore.buildSummary(from: [previous, current, next]))
    XCTAssertEqual(unchanged["hasComparableDelta"] as? Bool, true)
    XCTAssertEqual(number(unchanged["playDelta"]), 0)
    XCTAssertEqual(number(unchanged["recent7ObservedDays"]), 1)
  }

  func testAggregateOnlySnapshotsAreUnavailable() throws {
    var previous = snapshot(dateKey: "2026-07-20", capturedAt: 100, plays: 10)
    previous.removeValue(forKey: "tracks")
    let current = snapshot(dateKey: "2026-07-21", capturedAt: 200, plays: 100)

    let summary = try XCTUnwrap(SongBriefWidgetDataStore.buildSummary(from: [previous, current]))
    let daily = try XCTUnwrap(summary["dailyPlayDeltas"] as? [[String: Any]])

    XCTAssertEqual(summary["hasComparableDelta"] as? Bool, false)
    XCTAssertEqual(daily.last?["hasData"] as? Bool, false)
    XCTAssertEqual(number(summary["recent7ObservedDays"]), 0)
  }

  func testRedactedSummaryStripsTrackFieldsOnlyWhileLocked() throws {
    let snapshots = [
      snapshot(dateKey: "2026-07-20", capturedAt: 100, plays: 10),
      snapshot(dateKey: "2026-07-21", capturedAt: 200, plays: 14),
    ]
    let summary = try XCTUnwrap(
      SongBriefWidgetDataStore.buildSummary(from: snapshots)
    )

    let unlocked = SongBriefWidgetDataStore.redactedSummary(
      summary,
      locked: false
    )
    XCTAssertNotNil(unlocked["topTrackTitle"])
    XCTAssertNil(unlocked["topTrackHidden"])

    let locked = SongBriefWidgetDataStore.redactedSummary(summary, locked: true)
    XCTAssertNil(locked["topTrackTitle"])
    XCTAssertNil(locked["topTrackArtist"])
    XCTAssertEqual(locked["topTrackHidden"] as? Bool, true)
    XCTAssertEqual(number(locked["playDelta"]), 4)
  }

  private func snapshot(
    dateKey: String,
    capturedAt: Int,
    plays: Int,
    skips: Int = 0,
    seconds: Int? = nil,
    signature: String = "same"
  ) -> [String: Any] {
    [
      "dateKey": dateKey,
      "capturedAtMillis": capturedAt,
      "source": "background",
      "filterSignature": signature,
      "trackCount": 1,
      "totalPlayCount": plays,
      "totalSkipCount": skips,
      "totalListeningSeconds": seconds ?? plays * 60,
      "tracks": [[
        "id": "track-1",
        "title": "Track \(dateKey)",
        "artist": "Artist",
        "albumTitle": "Album",
        "playCount": plays,
        "skipCount": skips,
        "listeningSeconds": seconds ?? plays * 60,
      ]],
    ]
  }

  private func number(_ value: Any?) -> Int {
    if let value = value as? Int {
      return value
    }
    return (value as? NSNumber)?.intValue ?? 0
  }
}
