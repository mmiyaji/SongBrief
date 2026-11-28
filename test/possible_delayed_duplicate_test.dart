import 'package:flutter_test/flutter_test.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';

TrackCounterSnapshot item(
  String id,
  int plays,
  DateTime? time, {
  String title = 'Song',
  String album = 'Album',
  int duration = 180,
}) => TrackCounterSnapshot(
  id: id,
  title: title,
  artist: 'Artist',
  albumTitle: album,
  playCount: plays,
  skipCount: 0,
  listeningSeconds: plays * duration,
  lastPlayedAt: time,
);

DailyLibrarySnapshot snap(int day, List<TrackCounterSnapshot> tracks) =>
    DailyLibrarySnapshot(
      dateKey: '2026-11-$day',
      capturedAt: DateTime(2026, 11, day, 23),
      source: 'test',
      trackCount: tracks.length,
      totalPlayCount: 0,
      totalSkipCount: 0,
      totalListeningSeconds: 0,
      tracks: tracks,
    );

void main() {
  final prior = DateTime(2026, 11, 20, 12);
  final samePlay = DateTime(2026, 11, 26, 12, 0, 0, 100);
  final secondPrecisionMatch = samePlay.add(const Duration(milliseconds: 300));
  test('late matching counter is marked uncertain without changing totals', () {
    final before = snap(26, [item('a', 11, samePlay), item('b', 10, prior)]);
    final after = snap(27, [
      item('a', 11, samePlay),
      item('b', 11, secondPrecisionMatch),
    ]);
    final delta = SnapshotDelta.compare(previous: before, current: after)!;
    expect(delta.totalPlayDelta, 1);
    expect(delta.possibleDelayedDuplicatePlayCount, 1);
    expect(after.tracks, hasLength(2));
  });
  test('same-second independent plays are not discarded', () {
    final before = snap(26, [item('a', 11, samePlay), item('b', 10, prior)]);
    final after = snap(27, [
      item('a', 11, samePlay),
      item('b', 11, secondPrecisionMatch),
    ]);
    final delta = SnapshotDelta.compare(previous: before, current: after)!;
    // The available data are identical to a mirrored update. Both remain.
    expect(delta.totalPlayDelta, 1);
    expect(delta.possibleDelayedDuplicatePlayCount, 1);
  });
  test(
    'different albums, uncertain timestamps, or multiple plays are retained',
    () {
      final scenarios = <List<TrackCounterSnapshot>>[
        [
          item('a', 11, samePlay),
          item('b', 11, secondPrecisionMatch, album: 'Other'),
        ],
        [
          item('a', 11, samePlay),
          item('b', 11, samePlay.add(const Duration(seconds: 2))),
        ],
        [item('a', 11, samePlay), item('b', 12, secondPrecisionMatch)],
        [item('a', 11, samePlay), item('b', 11, null)],
        [
          item('a', 11, samePlay),
          item('b', 11, secondPrecisionMatch, duration: 181),
        ],
        [item('a', 11, samePlay), item('b', 9, secondPrecisionMatch)],
      ];
      for (final tracks in scenarios) {
        final before = snap(26, [
          item('a', 11, samePlay),
          item('b', 10, prior),
        ]);
        final after = snap(27, tracks);
        final delta = SnapshotDelta.compare(previous: before, current: after)!;
        expect(delta.possibleDelayedDuplicatePlayCount, 0);
        expect(after.tracks, hasLength(2));
      }
    },
  );
  test('empty or changed metadata is not considered a reliable match', () {
    final before = snap(26, [item('a', 11, samePlay), item('b', 10, prior)]);
    for (final late in [
      item('b', 11, secondPrecisionMatch, title: ''),
      item('b', 11, secondPrecisionMatch, title: 'New title'),
    ]) {
      final after = snap(27, [item('a', 11, samePlay), late]);
      final delta = SnapshotDelta.compare(previous: before, current: after)!;
      expect(delta.totalPlayDelta, 1);
      expect(delta.possibleDelayedDuplicatePlayCount, 0);
    }
  });
  test('ambiguous three-way metadata is not treated as a unique pair', () {
    final before = snap(26, [
      item('a', 11, samePlay),
      item('b', 10, prior),
      item('c', 10, prior),
    ]);
    final after = snap(27, [
      item('a', 11, samePlay),
      item('b', 11, secondPrecisionMatch),
      item('c', 10, prior),
    ]);
    final delta = SnapshotDelta.compare(previous: before, current: after)!;
    expect(delta.totalPlayDelta, 1);
    expect(delta.possibleDelayedDuplicatePlayCount, 0);
  });
}
