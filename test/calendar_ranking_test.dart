import 'package:flutter_test/flutter_test.dart';
import 'package:songbrief/src/domain/calendar_ranking.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';

DailyLibrarySnapshot snap(
  DateTime time,
  int plays, {
  String? filter,
  String id = 'a',
}) => DailyLibrarySnapshot(
  dateKey: snapshotDateKey(time),
  capturedAt: time,
  source: 'foreground',
  trackCount: 1,
  totalPlayCount: plays,
  totalSkipCount: 0,
  totalListeningSeconds: plays * 60,
  tracks: [
    TrackCounterSnapshot(
      id: id,
      title: 'Song',
      artist: 'Artist',
      albumTitle: 'Album',
      playCount: plays,
      skipCount: 0,
      listeningSeconds: plays * 60,
    ),
  ],
  filterSignature: filter,
);

void main() {
  final january = CalendarPeriod.month(DateTime(2027, 1, 12));
  test('calendar periods navigate by local dates and half-open boundaries', () {
    expect(january.start, DateTime(2027, 1, 1));
    expect(january.endExclusive, DateTime(2027, 2, 1));
    expect(january.shift(-1).start, DateTime(2026, 12, 1));
    expect(
      CalendarPeriod.month(DateTime(2028, 2, 29)).endExclusive,
      DateTime(2028, 3, 1),
    );
    expect(
      CalendarPeriod.year(DateTime(2027, 1, 1)).shift(-1).start,
      DateTime(2026),
    );
    expect(january.contains(DateTime(2027, 1, 1)), isTrue);
    expect(january.contains(DateTime(2027, 2, 1)), isFalse);
  });
  test('cross-boundary delta is not invented January listens', () {
    final result = CalendarRankingResult.fromHistory(
      january,
      SnapshotHistory(
        snapshots: [
          snap(DateTime(2026, 12, 30), 120),
          snap(DateTime(2027, 1, 2), 128),
        ],
      ),
    );
    expect(result.validIntervals, 0);
    expect(result.excludedIntervals, 1);
    expect(result.totalPlayDelta, isNull);
  });
  test(
    'counts wholly contained interval, excludes both crossing intervals',
    () {
      final result = CalendarRankingResult.fromHistory(
        january,
        SnapshotHistory(
          snapshots: [
            snap(DateTime(2026, 12, 30), 120),
            snap(DateTime(2027, 1, 2), 128),
            snap(DateTime(2027, 1, 5), 132),
            snap(DateTime(2027, 2, 1), 145),
          ],
        ),
      );
      expect(result.totalPlayDelta, 4);
      expect(result.trackDeltas.single.playDelta, 4);
      expect(result.validIntervals, 1);
      expect(result.excludedIntervals, 2);
      expect(result.coverageStart, DateTime(2027, 1, 2));
      expect(result.coverageEnd, DateTime(2027, 1, 5));
    },
  );
  test(
    'zero means a validated interval, missing means unknown, reset is unknown',
    () {
      final start = snap(DateTime(2027, 1, 1), 15);
      CalendarRankingResult result(List<DailyLibrarySnapshot> snapshots) =>
          CalendarRankingResult.fromHistory(
            january,
            SnapshotHistory(snapshots: snapshots),
          );
      expect(result([start]).totalPlayDelta, isNull);
      expect(result([start, snap(DateTime(2027, 1, 2), 15)]).totalPlayDelta, 0);
      expect(
        result([start, snap(DateTime(2027, 1, 2), 4)]).totalPlayDelta,
        isNull,
      );
      expect(
        result([start, snap(DateTime(2027, 1, 2), 16, filter: 'different')])
            .totalPlayDelta,
        isNull,
      );
      expect(
        result([start, snap(DateTime(2027, 1, 2), 16, id: 'b')]).totalPlayDelta,
        isNull,
      );
    },
  );
  test('respects active filter profile and never rejoins across changes', () {
    final result = CalendarRankingResult.fromHistory(
      january,
      SnapshotHistory(
        snapshots: [
          snap(DateTime(2027, 1, 1), 10),
          snap(DateTime(2027, 1, 2), 12, filter: 'different'),
          snap(DateTime(2027, 1, 3), 15),
          snap(DateTime(2027, 1, 4), 18),
        ],
      ),
      activeFilterSignature: '',
    );
    expect(result.totalPlayDelta, 3);
    expect(result.excludedIntervals, 2);
  });
  test('unknown membership does not establish zero; valid overlapping growth is partial', () {
    final previous = snap(DateTime(2027, 1, 1), 10);
    DailyLibrarySnapshot current(
      int count, {
      int newCount = 3,
      String newId = 'b',
    }) {
      final main = snap(DateTime(2027, 1, 2), count);
      final added = snap(
        DateTime(2027, 1, 2),
        newCount,
        id: newId,
      ).tracks.single;
      return DailyLibrarySnapshot(
        dateKey: main.dateKey,
        capturedAt: main.capturedAt,
        source: main.source,
        trackCount: 2,
        totalPlayCount: count + newCount,
        totalSkipCount: 0,
        totalListeningSeconds: 0,
        tracks: [...main.tracks, added],
      );
    }

    CalendarRankingResult result(DailyLibrarySnapshot next) =>
        CalendarRankingResult.fromHistory(
          january,
          SnapshotHistory(snapshots: [previous, next]),
        );
    expect(result(current(10)).totalPlayDelta, isNull);
    expect(result(current(12)).totalPlayDelta, 2);
    expect(result(current(12)).partialIntervals, 1);
    expect(result(current(12, newCount: -5)).totalPlayDelta, isNull);
    expect(result(current(12, newId: '')).totalPlayDelta, isNull);
  });

  test('deduplicates duplicate day records instead of double counting', () {
    final result = CalendarRankingResult.fromHistory(
      january,
      SnapshotHistory(
        snapshots: [
          snap(DateTime(2027, 1, 2, 14), 12),
          snap(DateTime(2027, 1, 1), 10),
          snap(DateTime(2027, 1, 2, 9), 11),
          snap(DateTime(2027, 1, 4), 16),
        ],
      ),
    );
    expect(result.totalPlayDelta, 6);
    expect(result.validIntervals, 2);
  });
}
