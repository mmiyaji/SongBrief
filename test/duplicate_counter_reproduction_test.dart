import 'package:flutter_test/flutter_test.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/listening_activity.dart';

// Patterns below are anonymized from two-device diagnostics exports. Each
// device has its own persistent ID per song; iCloud Music Library syncs the
// song's counter and last-played time to the other device's ID later. The
// playing device records milliseconds, the mirrored copy whole seconds.
TrackCounterSnapshot counter(
  String id,
  int plays, {
  DateTime? last,
  String title = 'Synthetic song',
  String album = 'Synthetic album',
}) => TrackCounterSnapshot(
  id: id,
  title: title,
  artist: 'Synthetic artist',
  albumTitle: album,
  playCount: plays,
  skipCount: 0,
  listeningSeconds: plays * 180,
  lastPlayedAt: last,
);

DailyLibrarySnapshot day(int date, List<TrackCounterSnapshot> tracks) =>
    DailyLibrarySnapshot(
      dateKey: '2026-11-$date',
      capturedAt: DateTime(2026, 11, date, 23),
      source: 'test',
      trackCount: tracks.length,
      totalPlayCount: 0,
      totalSkipCount: 0,
      totalListeningSeconds: 0,
      tracks: tracks,
    );

// Distinct songs with one ID per device, so a snapshot reads as a library
// merged from [devices] devices rather than as a single song.
List<TrackCounterSnapshot> library(int devices) => [
  for (var song = 0; song < 40; song++)
    for (var device = 0; device < devices; device++)
      counter('library-$device-$song', 3, title: 'Library song $song'),
];

int plays(DailyLibrarySnapshot previous, DailyLibrarySnapshot current) =>
    listeningActivityDelta(
      previous: previous,
      current: current,
    )!.totalPlayDelta;

void main() {
  test('separate same-metadata entries still count independently in a merged library', () {
    final previous = day(25, [
      ...library(3),
      counter('device-a-music', 10, last: DateTime(2026, 11, 24, 12)),
      counter('device-a-local', 2, last: DateTime(2026, 11, 24, 13)),
      counter('device-b-music', 10, last: DateTime(2026, 11, 24, 12)),
    ]);
    final current = day(26, [
      ...library(3),
      counter('device-a-music', 11, last: DateTime(2026, 11, 26, 12)),
      counter('device-a-local', 3, last: DateTime(2026, 11, 26, 13)),
      counter('device-b-music', 11, last: DateTime(2026, 11, 26, 12)),
    ]);
    expect(plays(previous, current), 2);
  });

  final old = DateTime(2026, 10, 1, 10);

  test('a lagging replica catching up is not another play', () {
    final previous = day(25, [
      counter('device-a', 10),
      counter('device-b', 11),
    ]);
    final current = day(26, [counter('device-a', 11), counter('device-b', 11)]);
    expect(plays(previous, current), 0);
  });

  test('a play mirrored on the next day is counted once', () {
    final played = DateTime(2026, 11, 26, 11, 41, 44);
    final first = day(25, [
      counter('device-a', 268, last: old),
      counter('device-b', 268, last: old),
    ]);
    final second = day(26, [
      counter(
        'device-a',
        269,
        last: played.add(const Duration(milliseconds: 571)),
      ),
      counter('device-b', 268, last: old),
    ]);
    final third = day(27, [
      counter(
        'device-a',
        269,
        last: played.add(const Duration(milliseconds: 571)),
      ),
      counter('device-b', 269, last: played),
    ]);
    expect(plays(first, second), 1);
    expect(plays(second, third), 0);
    expect(
      listeningActivityDelta(
        previous: second,
        current: third,
      )!.possibleDelayedDuplicatePlayCount,
      0,
    );
  });

  test('a play mirrored within the same interval is counted once', () {
    final played = DateTime(2026, 11, 26, 9, 27, 50);
    final previous = day(25, [
      counter('device-a', 17, last: old),
      counter('device-b', 17, last: old),
    ]);
    final current = day(26, [
      counter(
        'device-a',
        18,
        last: played.add(const Duration(milliseconds: 218)),
      ),
      counter('device-b', 18, last: played),
    ]);
    expect(plays(previous, current), 1);
  });

  test('plays on both devices converge to their true total', () {
    // Device B plays at 02:05, device A at 11:15 (receiving B's play), then
    // device A plays again on the next day.
    final snapshots = [
      day(25, [counter('device-a', 5), counter('device-b', 5)]),
      day(26, [counter('device-a', 7), counter('device-b', 6)]),
      day(27, [counter('device-a', 7), counter('device-b', 8)]),
      day(28, [counter('device-a', 8), counter('device-b', 8)]),
    ];
    final deltas = [
      for (var i = 1; i < snapshots.length; i++)
        plays(snapshots[i - 1], snapshots[i]),
    ];
    expect(deltas, [2, 1, 0]);
  });

  test('a replica missing from the previous snapshot adds only new plays', () {
    // Some stored days hold only this device's IDs. The other device's ID
    // reappears with plays made both before and during the interval.
    final previous = day(25, [
      counter('device-a', 268, last: old),
      counter('other-a', 30, last: old, title: 'Other song'),
    ]);
    final current = day(26, [
      counter('device-a', 268, last: old),
      counter('device-b', 269, last: DateTime(2026, 11, 26, 11, 41, 44, 571)),
      counter('other-a', 30, last: old, title: 'Other song'),
      // Its last play predates the previous snapshot, so the higher count
      // was observed on an earlier day rather than played in this interval.
      counter('other-b', 31, last: old, title: 'Other song'),
    ]);
    expect(plays(previous, current), 1);
  });

  test('three device IDs count a mirrored play once across days', () {
    final played = DateTime(2026, 11, 26, 9, 27, 50);
    final local = played.add(const Duration(milliseconds: 218));
    final previous = day(25, [
      counter('a', 10, last: old),
      counter('b', 10, last: old),
      counter('c', 10, last: old),
    ]);
    final first = day(26, [
      counter('a', 11, last: local),
      counter('b', 10, last: old),
      counter('c', 10, last: old),
    ]);
    final partiallySynced = day(27, [
      counter('a', 11, last: local),
      counter('b', 11, last: played),
      counter('c', 10, last: old),
    ]);
    final synced = day(28, [
      counter('a', 11, last: local),
      counter('b', 11, last: played),
      counter('c', 11, last: played),
    ]);
    expect(plays(previous, synced), 1);
    expect(plays(previous, first), 1);
    expect(plays(first, partiallySynced), 0);
    expect(plays(partiallySynced, synced), 0);
  });

  test(
    'IDs beyond the device count without a shared playback count per ID',
    () {
      final previous = day(25, [
        ...library(1),
        counter('a', 10),
        counter('b', 10),
        counter('c', 4),
      ]);
      final current = day(26, [
        ...library(1),
        counter('a', 11),
        counter('b', 11),
        counter('c', 5),
      ]);
      expect(plays(previous, current), 3);
    },
  );

  test('a song held twice on one device counts plays of either copy', () {
    // For example a local file and an Apple Music copy with equal metadata.
    final previous = day(25, [
      ...library(1),
      counter('local', 10, last: old),
      counter('catalog', 5, last: old),
    ]);
    final current = day(26, [
      ...library(1),
      counter('local', 10, last: old),
      counter('catalog', 6, last: DateTime(2026, 11, 26, 12, 0, 0, 321)),
    ]);
    expect(plays(previous, current), 1);
  });

  test('three devices count a play from a device without SongBrief once', () {
    // Every SongBrief device only receives synced copies in whole seconds.
    final played = DateTime(2026, 11, 26, 12);
    final snapshots = [
      day(25, [
        ...library(3),
        counter('a', 10, last: old),
        counter('b', 10, last: old),
        counter('c', 10, last: old),
      ]),
      day(26, [
        ...library(3),
        counter('a', 11, last: played),
        counter('b', 10, last: old),
        counter('c', 10, last: old),
      ]),
      day(27, [
        ...library(3),
        counter('a', 11, last: played),
        counter('b', 11, last: played),
        counter('c', 11, last: played),
      ]),
    ];
    expect(plays(snapshots[0], snapshots[1]), 1);
    expect(plays(snapshots[1], snapshots[2]), 0);
  });

  test('two devices with a song held twice pair each copy by playback', () {
    final played = DateTime(2026, 11, 26, 12);
    final local = played.add(const Duration(milliseconds: 500));
    final snapshots = [
      day(25, [
        ...library(2),
        counter('x1', 10, last: old),
        counter('y1', 5, last: old),
        counter('x2', 10, last: old),
        counter('y2', 5, last: old),
      ]),
      day(26, [
        ...library(2),
        counter('x1', 10, last: old),
        counter('y1', 6, last: local),
        counter('x2', 10, last: old),
        counter('y2', 5, last: old),
      ]),
      day(27, [
        ...library(2),
        counter('x1', 10, last: old),
        counter('y1', 6, last: local),
        counter('x2', 10, last: old),
        counter('y2', 6, last: played),
      ]),
    ];
    expect(plays(snapshots[0], snapshots[1]), 1);
    expect(plays(snapshots[1], snapshots[2]), 0);
  });

  test('same title on different albums stays independent', () {
    final previous = day(25, [
      counter('a', 10),
      counter('b', 10, album: 'Live album'),
    ]);
    final current = day(26, [
      counter('a', 11),
      counter('b', 11, album: 'Live album'),
    ]);
    expect(plays(previous, current), 2);
  });

  test('same summary with different IDs yields different device deltas', () {
    TrackCounterSnapshot track(String id, int n) =>
        counter(id, n, title: 'Synthetic $id');
    final subsetBefore = [for (var i = 0; i < 5; i++) track('a$i', 10)];
    final fullBefore = [
      ...subsetBefore,
      for (var i = 0; i < 18; i++) track('b$i', 10),
    ];
    final after = [
      for (var i = 0; i < 5; i++) track('a$i', 11),
      for (var i = 0; i < 18; i++) track('b$i', 11),
    ];
    // Distinct songs are never collapsed, whichever IDs the baseline holds.
    expect(plays(day(25, subsetBefore), day(26, after)), 5);
    expect(plays(day(25, fullBefore), day(26, after)), 23);
  });
}
