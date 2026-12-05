import 'package:flutter_test/flutter_test.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/widgets/home_widget_bridge.dart';

void main() {
  test('home widget summary uses the latest observed delta', () {
    final history = SnapshotHistory(
      snapshots: [
        _snapshot(day: 1, plays: 10, skips: 2, seconds: 1800, trackPlays: 4),
        _snapshot(day: 3, plays: 18, skips: 5, seconds: 3600, trackPlays: 9),
      ],
    );

    final summary = HomeWidgetSummary.fromHistory(history)!;
    expect(summary.snapshotCount, 2);
    expect(summary.hasComparableDelta, isTrue);
    expect(summary.observedDays, 2);
    expect(summary.playDelta, 5);
    expect(summary.skipDelta, 3);
    expect(summary.listeningSecondsDelta, 2000);
    expect(summary.topTrackTitle, 'Signal');
    expect(summary.topTrackPlayDelta, 5);
    expect(summary.dailyPlayDeltas, hasLength(7));
    expect(summary.dailyPlayDeltas.where((delta) => delta.hasData), isEmpty);
    expect(summary.recent7PlayDelta, 0);
    expect(summary.previous7PlayDelta, 0);
  });

  test('home widget summary hides the top track while the app is locked', () {
    final history = SnapshotHistory(
      snapshots: [
        _snapshot(day: 1, plays: 10, skips: 2, seconds: 1800, trackPlays: 4),
        _snapshot(day: 3, plays: 18, skips: 5, seconds: 3600, trackPlays: 9),
      ],
    );

    final open = HomeWidgetSummary.fromHistory(history)!.toMap();
    expect(open['topTrackTitle'], 'Signal');
    expect(open['topTrackArtist'], 'Northbound');
    expect(open.containsKey('topTrackHidden'), isFalse);

    final summary = HomeWidgetSummary.fromHistory(history, hideTopTrack: true)!;
    final map = summary.toMap();
    expect(summary.topTrackHidden, isTrue);
    expect(map.containsKey('topTrackTitle'), isFalse);
    expect(map.containsKey('topTrackArtist'), isFalse);
    expect(map['topTrackHidden'], isTrue);
    expect(map['playDelta'], 5);
    expect(map['skipDelta'], 3);
    expect(map['topTrackPlayDelta'], 5);
    expect(map['snapshotCount'], 2);
  });

  test('hiding the top track keeps the summary absent without a record', () {
    expect(
      HomeWidgetSummary.fromHistory(SnapshotHistory.empty, hideTopTrack: true),
      isNull,
    );
  });

  test('home widget summary is absent without a listening record', () {
    expect(HomeWidgetSummary.fromHistory(SnapshotHistory.empty), isNull);
  });

  test('home widget summary exposes seven consecutive daily deltas', () {
    final history = SnapshotHistory(
      snapshots: [
        _snapshot(day: 1, plays: 10, skips: 0, seconds: 100, trackPlays: 1),
        _snapshot(day: 2, plays: 14, skips: 0, seconds: 200, trackPlays: 2),
        _snapshot(day: 3, plays: 14, skips: 0, seconds: 200, trackPlays: 2),
        _snapshot(day: 5, plays: 20, skips: 0, seconds: 300, trackPlays: 3),
      ],
    );

    final deltas = HomeWidgetSummary.fromHistory(history)!.dailyPlayDeltas;

    expect(deltas.map((delta) => delta.dateKey), [
      '2026-06-29',
      '2026-06-30',
      '2026-07-01',
      '2026-07-02',
      '2026-07-03',
      '2026-07-04',
      '2026-07-05',
    ]);
    expect(deltas.map((delta) => delta.playDelta), [0, 0, 0, 1, 0, 0, 0]);
    expect(deltas.map((delta) => delta.hasData), [
      false,
      false,
      false,
      true,
      true,
      false,
      false,
    ]);
  });

  test('home widget summary is unavailable across different filters', () {
    final history = SnapshotHistory(
      snapshots: [
        _snapshot(
          day: 1,
          plays: 10,
          skips: 0,
          seconds: 100,
          trackPlays: 1,
          filterSignature: 'before',
        ),
        _snapshot(
          day: 2,
          plays: 14,
          skips: 0,
          seconds: 200,
          trackPlays: 2,
          filterSignature: 'after',
        ),
      ],
    );

    final summary = HomeWidgetSummary.fromHistory(history)!;

    expect(summary.hasComparableDelta, isFalse);
    expect(summary.dailyPlayDeltas.last.hasData, isFalse);
    expect(summary.toMap()['hasComparableDelta'], isFalse);
  });

  test(
    'a replacement library has no comparison until the next shared observation',
    () {
      final history = [
        _snapshot(day: 1, plays: 5, skips: 0, seconds: 300, trackPlays: 5),
        _snapshot(
          day: 2,
          plays: 5,
          skips: 0,
          seconds: 300,
          trackPlays: 5,
          trackId: 'new',
        ),
      ];
      final replaced = HomeWidgetSummary.fromHistory(
        SnapshotHistory(snapshots: history),
      )!;
      expect(replaced.hasComparableDelta, isFalse);
      expect(replaced.dailyPlayDeltas.last.hasData, isFalse);
      expect(replaced.recent7ObservedDays, 0);
      final unchanged = HomeWidgetSummary.fromHistory(
        SnapshotHistory(
          snapshots: [
            ...history,
            _snapshot(
              day: 3,
              plays: 5,
              skips: 0,
              seconds: 300,
              trackPlays: 5,
              trackId: 'new',
            ),
          ],
        ),
      )!;
      expect(unchanged.hasComparableDelta, isTrue);
      expect(unchanged.playDelta, 0);
      expect(unchanged.recent7ObservedDays, 1);
    },
  );

  test('home widget summary compares recent and previous seven days', () {
    var plays = 0;
    final snapshots = <DailyLibrarySnapshot>[];
    for (var day = 1; day <= 15; day += 1) {
      plays += day <= 8 ? 2 : 3;
      snapshots.add(
        _snapshot(
          day: day,
          plays: plays,
          skips: 0,
          seconds: plays * 60,
          trackPlays: plays,
        ),
      );
    }

    final summary = HomeWidgetSummary.fromHistory(
      SnapshotHistory(snapshots: snapshots),
    )!;

    expect(summary.recent7PlayDelta, 21);
    expect(summary.previous7PlayDelta, 14);
    expect(summary.recent7ListeningSecondsDelta, 21 * 60);
    expect(summary.recent7ObservedDays, 7);
    expect(summary.previous7ObservedDays, 7);
    expect(summary.dailyPlayDeltas.map((value) => value.playDelta), [
      3,
      3,
      3,
      3,
      3,
      3,
      3,
    ]);
    expect(summary.toMap()['recent7PlayDelta'], summary.recent7PlayDelta);
  });
}

DailyLibrarySnapshot _snapshot({
  required int day,
  required int plays,
  required int skips,
  required int seconds,
  required int trackPlays,
  String trackId = 'track-1',
  String? filterSignature,
}) {
  return DailyLibrarySnapshot(
    dateKey: '2026-07-${day.toString().padLeft(2, '0')}',
    capturedAt: DateTime(2026, 7, day, 12),
    source: 'foreground',
    trackCount: 1,
    totalPlayCount: plays,
    totalSkipCount: skips,
    totalListeningSeconds: seconds,
    filterSignature: filterSignature,
    tracks: [
      TrackCounterSnapshot(
        id: trackId,
        title: 'Signal',
        artist: 'Northbound',
        albumTitle: 'Transit',
        playCount: trackPlays,
        skipCount: skips,
        listeningSeconds: seconds,
      ),
    ],
  );
}
