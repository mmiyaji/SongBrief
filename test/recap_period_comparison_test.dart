import 'package:flutter_test/flutter_test.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/recap_period_comparison.dart';

DailyLibrarySnapshot record(
  DateTime date,
  int plays, {
  String? filter,
  bool details = true,
}) => DailyLibrarySnapshot(
  dateKey: snapshotDateKey(date),
  capturedAt: date,
  source: 'test',
  trackCount: 1,
  totalPlayCount: plays,
  totalSkipCount: 0,
  totalListeningSeconds: plays * 100,
  tracks: details
      ? [
          TrackCounterSnapshot(
            id: 'track',
            title: 'Track',
            artist: 'Artist',
            albumTitle: 'Album',
            playCount: plays,
            skipCount: 0,
            listeningSeconds: plays * 100,
          ),
        ]
      : [],
  filterSignature: filter,
);

RecapCompletedComparison? compare(
  DateTime now,
  List<DailyLibrarySnapshot> snapshots, {
  RecapCalendarPeriod period = RecapCalendarPeriod.month,
}) => completedRecapComparison(
  history: SnapshotHistory(snapshots: snapshots),
  period: period,
  now: now,
);

void main() {
  test('Jan 1 is provisional and cannot compare a previous full month', () {
    final now = DateTime(2027, 1, 1, 15);
    expect(recapCompletedWindows(RecapCalendarPeriod.month, now), isNull);
    expect(
      compare(now, [
        record(DateTime(2026, 12, 30), 120),
        record(DateTime(2027, 1, 1), 128),
      ]),
      isNull,
    );
  });

  test('clamps both month prefixes to the shorter month; excludes today', () {
    final windows = recapCompletedWindows(
      RecapCalendarPeriod.month,
      DateTime(2027, 3, 31, 14),
    )!;
    expect(windows.current.start, DateTime.utc(2027, 3));
    expect(windows.current.endExclusive, DateTime.utc(2027, 3, 29));
    expect(windows.previous.start, DateTime.utc(2027, 2));
    expect(windows.previous.endExclusive, DateTime.utc(2027, 3));
    expect(windows.current.dayCount, 28);
    expect(windows.previous.dayCount, 28);
    final result = compare(DateTime(2027, 3, 31), [
      record(DateTime(2027, 2, 1), 15),
      record(DateTime(2027, 2, 28), 25),
      record(DateTime(2027, 3, 1), 30),
      record(DateTime(2027, 3, 28), 37),
      record(DateTime(2027, 3, 31), 100),
    ])!;
    expect(result.currentPlays, 7);
    expect(result.previousPlays, 10);
    expect(result.difference, -3);
  });

  test(
    'does not credit a boundary-straddling counter to the current month',
    () {
      expect(
        compare(DateTime(2027, 1, 3), [
          record(DateTime(2026, 12, 1), 110),
          record(DateTime(2026, 12, 2), 115),
          record(DateTime(2026, 12, 30), 120),
          record(DateTime(2027, 1, 2), 128),
        ]),
        isNull,
      );
    },
  );

  test('known prior zero is a valid absolute comparison, missing is not', () {
    final now = DateTime(2027, 1, 4);
    final prior = [
      record(DateTime(2026, 12, 1), 120),
      record(DateTime(2026, 12, 3), 120),
    ];
    final current = [
      record(DateTime(2027, 1, 1), 124),
      record(DateTime(2027, 1, 3), 132),
    ];
    final result = compare(now, [...prior, ...current])!;
    expect(result.previousPlays, 0);
    expect(result.currentPlays, 8);
    expect(result.difference, 8);
    expect(compare(now, current), isNull);
    expect(
      compare(now, [record(DateTime(2026, 12, 1), 120), ...current]),
      isNull,
    );
  });

  test('reset or filter change between matching endpoint dates is unknown', () {
    final now = DateTime(2027, 1, 4);
    final prior = [
      record(DateTime(2026, 12, 1), 120),
      record(DateTime(2026, 12, 3), 125),
    ];
    expect(
      compare(now, [
        ...prior,
        record(DateTime(2027, 1, 1), 130),
        record(DateTime(2027, 1, 2), 1),
        record(DateTime(2027, 1, 3), 135),
      ]),
      isNull,
    );
    expect(
      compare(now, [
        ...prior,
        record(DateTime(2027, 1, 1), 130, filter: 'a'),
        record(DateTime(2027, 1, 3), 135, filter: 'a'),
      ]),
      isNull,
    );
    expect(
      compare(now, [
        ...prior,
        record(DateTime(2027, 1, 1), 130),
        record(DateTime(2027, 1, 2), 132, details: false),
        record(DateTime(2027, 1, 3), 135),
      ]),
      isNull,
    );
  });

  test('local date arithmetic uses civil days across DST and leap years', () {
    final spring = recapCompletedWindows(
      RecapCalendarPeriod.week,
      DateTime(2027, 3, 14, 23),
    )!;
    expect(spring.current.start, DateTime.utc(2027, 3, 8));
    expect(spring.current.endExclusive, DateTime.utc(2027, 3, 14));
    expect(spring.current.dayCount, 6);
    final leap = recapCompletedWindows(
      RecapCalendarPeriod.year,
      DateTime(2028, 12, 31, 10),
    )!;
    expect(leap.current.dayCount, 365);
    expect(leap.previous.dayCount, 365);
    expect(leap.previous.endExclusive, DateTime.utc(2028));
  });
}
