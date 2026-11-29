// ignore_for_file: avoid_print
// Times comparing consecutive daily snapshots of a two-device library, the
// work the overview does when it is first opened.
// Run: dart run tool/perf/snapshot_delta_benchmark.dart
import 'package:songbrief/src/domain/library_snapshot.dart';

void main() {
  const songs = 5425;
  const days = 130;
  final snapshots = <DailyLibrarySnapshot>[];
  for (var d = 0; d < days; d++) {
    final tracks = <TrackCounterSnapshot>[];
    for (var s = 0; s < songs; s++) {
      for (final device in ['5828', '6900']) {
        final plays = 100 + s % 50 + (d * (s % 270 == 0 ? 1 : 0));
        tracks.add(
          TrackCounterSnapshot(
            id: '$device${s.toString().padLeft(15, '0')}',
            title: 'Song title number $s',
            artist: 'Artist ${s % 553}',
            albumTitle: 'Album ${s % 952}',
            playCount: plays,
            skipCount: s % 7,
            listeningSeconds: plays * 200,
            lastPlayedAt: DateTime(2026, 7, 1).add(Duration(days: d)),
          ),
        );
      }
    }
    snapshots.add(
      DailyLibrarySnapshot(
        dateKey: 'd$d',
        capturedAt: DateTime(2026, 7, 1, 23).add(Duration(days: d)),
        source: 'bench',
        trackCount: tracks.length,
        totalPlayCount: 0,
        totalSkipCount: 0,
        totalListeningSeconds: 0,
        tracks: tracks,
      ),
    );
  }
  for (var round = 0; round < 3; round++) {
    final sw = Stopwatch()..start();
    var total = 0;
    for (var i = 1; i < snapshots.length; i++) {
      total += SnapshotDelta.compare(
        previous: snapshots[i - 1],
        current: snapshots[i],
      )!.totalPlayDelta;
    }
    print(
      'round $round: ${sw.elapsedMilliseconds} ms for ${snapshots.length - 1} pairs (total $total)',
    );
  }
}
