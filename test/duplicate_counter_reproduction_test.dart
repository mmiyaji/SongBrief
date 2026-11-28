import 'package:flutter_test/flutter_test.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/listening_activity.dart';

void main() {
  test('same summary with different IDs yields different device deltas', () {
    TrackCounterSnapshot counter(String id, int plays) => TrackCounterSnapshot(
      id: id,
      title: 'Synthetic $id',
      artist: 'Synthetic artist',
      albumTitle: 'Synthetic album',
      playCount: plays,
      skipCount: 0,
      listeningSeconds: plays * 180,
    );
    DailyLibrarySnapshot day(int date, List<TrackCounterSnapshot> tracks) =>
        DailyLibrarySnapshot(
          dateKey: '2026-11-$date',
          capturedAt: DateTime(2026, 11, date, 23),
          source: 'test',
          trackCount: 23,
          totalPlayCount: date == 25 ? 230 : 248,
          totalSkipCount: 0,
          totalListeningSeconds: 0,
          tracks: tracks,
        );
    final subsetBefore = [for (var i = 0; i < 5; i++) counter('a$i', 10)];
    final fullBefore = [
      ...subsetBefore,
      for (var i = 0; i < 18; i++) counter('b$i', 10),
    ];
    final after = [
      for (var i = 0; i < 5; i++) counter('a$i', 11),
      for (var i = 0; i < 18; i++) counter('b$i', 11),
    ];
    final subsetDelta = listeningActivityDelta(
      previous: day(25, subsetBefore),
      current: day(26, after),
    )!;
    final fullDelta = listeningActivityDelta(
      previous: day(25, fullBefore),
      current: day(26, after),
    )!;

    // The same summaries do not establish that either detailed observation
    // contains the complete set of plays, or that their ID groups overlap.
    expect(subsetDelta.totalPlayDelta, 5);
    expect(fullDelta.totalPlayDelta, 23);
    expect(
      fullDelta.current.totalPlayCount - fullDelta.previous.totalPlayCount,
      18,
    );
  });

  test('reproduces delayed duplicate counter increases for one recording', () {
    TrackCounterSnapshot counter(String id, int plays, DateTime last) =>
        TrackCounterSnapshot(
          id: id,
          title: 'Synthetic song',
          artist: 'Synthetic artist',
          albumTitle: 'Synthetic album',
          playCount: plays,
          skipCount: 0,
          listeningSeconds: plays * 180,
          lastPlayedAt: last,
        );
    DailyLibrarySnapshot day(int n, List<TrackCounterSnapshot> tracks) =>
        DailyLibrarySnapshot(
          dateKey: '2026-11-$n',
          capturedAt: DateTime(2026, 11, n, 23),
          source: 'test',
          trackCount: 1,
          totalPlayCount: 11,
          totalSkipCount: 0,
          totalListeningSeconds: 1980,
          tracks: tracks,
        );
    final old = DateTime(2026, 10, 1, 10);
    final played = DateTime(2026, 11, 26, 11, 38, 23);
    final first = day(25, [
      counter('device-a', 10, old),
      counter('device-b', 10, old),
    ]);
    final second = day(26, [
      counter('device-a', 11, played.add(const Duration(milliseconds: 426))),
      counter('device-b', 10, old),
    ]);
    final third = day(27, [
      counter('device-a', 11, played),
      counter('device-b', 11, played),
    ]);
    final delta1 = listeningActivityDelta(previous: first, current: second)!;
    final delta2 = listeningActivityDelta(previous: second, current: third)!;
    expect(delta1.totalPlayDelta, 1);
    // This explicitly documents the existing bug. There was one synthetic play,
    // but the mirrored counter appears as another play on the following day.
    expect(delta2.totalPlayDelta, 1);
    expect(delta2.possibleDelayedDuplicatePlayCount, 1);
    // The exact same counters could also describe independent plays. Keep the
    // upper count and mark the ambiguity; never discard source observations.
    expect(delta1.totalPlayDelta + delta2.totalPlayDelta, 2);
  });
}
