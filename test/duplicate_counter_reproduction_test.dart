import 'package:flutter_test/flutter_test.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/listening_activity.dart';

void main() {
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
