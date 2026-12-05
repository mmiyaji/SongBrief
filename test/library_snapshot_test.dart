import 'package:flutter_test/flutter_test.dart';
import 'package:songbrief/src/domain/library_overview.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/library_track.dart';

void main() {
  test('decodes counters in id order and retains strongest duplicates', () {
    Map<String, Object?> counter(String id, int plays, int skips) => {
      'id': id,
      'playCount': plays,
      'skipCount': skips,
    };
    final snapshot = DailyLibrarySnapshot.fromJson({
      'dateKey': '2026-07-01',
      'tracks': [
        counter('b', 2, 9),
        counter('a', 1, 0),
        counter('b', 3, 0),
        counter('b', 3, 2),
      ],
    });

    expect(snapshot.tracks.map((track) => track.id), ['a', 'b']);
    expect(snapshot.tracks.last.playCount, 3);
    expect(snapshot.tracks.last.skipCount, 2);
    final sorted = DailyLibrarySnapshot.fromJson({
      'dateKey': '2026-07-01',
      'tracks': [counter('a', 1, 0), counter('b', 2, 0)],
    });
    expect(sorted.tracks.map((track) => track.id), ['a', 'b']);
  });

  test(
    'compaction preserves winners for sorted and unordered legacy tracks',
    () {
      final inputs = <List<Map<String, Object?>>>[
        [
          {'id': '', 'title': 'first empty', 'playCount': 1},
          {'title': 'stronger empty', 'playCount': 2},
          {'id': ' a ', 'title': 'first tie', 'playCount': 3, 'skipCount': 1},
          {'id': 'a', 'title': 'second tie', 'playCount': 3, 'skipCount': 1},
          {'id': 'b', 'title': 'less skips', 'playCount': 4},
          {'id': 'b', 'title': 'more skips', 'playCount': 4, 'skipCount': 2},
          {'id': 'b', 'title': 'weaker later', 'playCount': 3, 'skipCount': 9},
        ],
        [
          {'id': 'b', 'title': 'first b', 'playCount': 2},
          {'id': ' b ', 'title': 'stronger b', 'playCount': 3},
          {'id': 'a', 'title': 'a', 'playCount': 1},
          {'id': 'b', 'title': 'equal b', 'playCount': 3},
          {'id': '', 'title': 'empty', 'playCount': 0},
        ],
      ];
      for (final input in inputs) {
        final baseline = <String, TrackCounterSnapshot>{};
        for (final raw in input) {
          final track = TrackCounterSnapshot.fromJson(raw);
          final old = baseline[track.id];
          if (old == null ||
              track.playCount > old.playCount ||
              (track.playCount == old.playCount &&
                  track.skipCount > old.skipCount)) {
            baseline[track.id] = track;
          }
        }
        final expected = baseline.values.toList()
          ..sort((a, b) => a.id.compareTo(b.id));
        final actual = DailyLibrarySnapshot.fromJson({
          'dateKey': '2026-07-01',
          'tracks': input,
        });
        expect(
          actual.tracks.map((track) => track.toJson()).toList(),
          expected.map((track) => track.toJson()).toList(),
        );
      }
    },
  );

  test('keeps one snapshot per day and replaces the same day', () {
    final first = DailyLibrarySnapshot.fromOverview(
      _overview(playCount: 3),
      capturedAt: DateTime(2026, 7, 1, 8),
    );
    final second = DailyLibrarySnapshot.fromOverview(
      _overview(playCount: 5),
      capturedAt: DateTime(2026, 7, 1, 22),
    );

    final history = SnapshotHistory.empty
        .withSnapshot(first)
        .withSnapshot(second);

    expect(history.snapshots, hasLength(1));
    expect(history.latest?.totalPlayCount, 5);
    expect(history.latest?.capturedAt.hour, 22);
  });

  test('calculates positive deltas between snapshots', () {
    final previous = DailyLibrarySnapshot.fromOverview(
      _overview(playCount: 3, skipCount: 1),
      capturedAt: DateTime(2026, 7, 1, 8),
    );
    final current = DailyLibrarySnapshot.fromOverview(
      _overview(playCount: 8, skipCount: 2),
      capturedAt: DateTime(2026, 7, 4, 9),
    );

    final delta = SnapshotHistory.empty
        .withSnapshot(previous)
        .withSnapshot(current)
        .latestDelta;

    expect(delta?.observedDays, 3);
    expect(delta?.totalPlayDelta, 5);
    expect(delta?.totalSkipDelta, 1);
    expect(delta?.trackDeltas.single.playDelta, 5);
  });

  test('totals use only positive deltas for shared track IDs', () {
    final previous = _snapshotWithTracks(
      date: DateTime(2026, 7, 1),
      tracks: [
        _counter(id: 'gaining', playCount: 4, skipCount: 7),
        _counter(id: 'reset', playCount: 15, skipCount: 5),
        _counter(id: 'duration', playCount: 1, listeningSeconds: 120),
        _counter(id: 'removed', playCount: 60, skipCount: 30),
      ],
    );
    final current = _snapshotWithTracks(
      date: DateTime(2026, 7, 2),
      tracks: [
        _counter(id: 'gaining', playCount: 6, skipCount: 8),
        _counter(id: 'reset', playCount: 0),
        _counter(id: 'duration', playCount: 1, listeningSeconds: 150),
        _counter(id: 'added', playCount: 120, skipCount: 50),
      ],
    );

    final delta = SnapshotDelta.compare(previous: previous, current: current)!;

    expect(delta.totalPlayDelta, 2);
    expect(delta.totalSkipDelta, 1);
    expect(delta.totalListeningSecondsDelta, 360);
    expect(delta.trackDeltas.single.id, 'gaining');
  });

  test('duration corrections affect only newly observed plays', () {
    for (final duration in [179, 181]) {
      final before = _snapshotWithTracks(
        date: DateTime(2026, 7, 1),
        tracks: [_counter(id: 'same', playCount: 100, listeningSeconds: 18000)],
      );
      final after = _snapshotWithTracks(
        date: DateTime(2026, 7, 2),
        tracks: [
          _counter(
            id: 'same',
            playCount: 101,
            listeningSeconds: 101 * duration,
          ),
        ],
      );
      final delta = SnapshotDelta.compare(previous: before, current: after)!;
      expect(delta.totalListeningSecondsDelta, duration);
      expect(delta.trackDeltas.single.listeningSecondsDelta, duration);
    }
  });

  test('aggregate-only snapshots cannot establish comparable activity', () {
    final detailed = _snapshotWithTracks(
      date: DateTime(2026, 7, 2),
      tracks: [_counter(id: 'track', playCount: 5)],
    );
    final summary = DailyLibrarySnapshot.fromJson({
      'dateKey': '2026-07-01',
      'capturedAtMillis': DateTime(2026, 7, 1).millisecondsSinceEpoch,
      'trackCount': 1,
      'totalPlayCount': 3,
    });

    expect(SnapshotDelta.compare(previous: summary, current: detailed), isNull);
    expect(SnapshotDelta.compare(previous: summary, current: summary), isNull);
  });

  test('period comparison uses the first available detailed baseline', () {
    final summary = DailyLibrarySnapshot.fromJson({
      'dateKey': '2026-07-01',
      'capturedAtMillis': DateTime(2026, 7, 1).millisecondsSinceEpoch,
      'trackCount': 1,
      'totalPlayCount': 3,
    });
    final detailed = _snapshotWithTracks(
      date: DateTime(2026, 7, 3),
      tracks: [_counter(id: 'track', playCount: 5)],
    );
    final latest = _snapshotWithTracks(
      date: DateTime(2026, 7, 4),
      tracks: [_counter(id: 'track', playCount: 6)],
    );
    final history = SnapshotHistory(snapshots: [summary, detailed, latest]);

    final delta = history.latestDeltaSince(DateTime(2026, 7, 2));

    expect(delta?.previous, detailed);
    expect(delta?.totalPlayDelta, 1);
  });

  test('counts replica ids of one synced song once', () {
    final previous = _snapshotWithTracks(
      date: DateTime(2026, 7, 11),
      tracks: [
        _counter(id: 'local-id', playCount: 3),
        _counter(id: 'cloud-id', playCount: 5),
      ],
    );
    final current = _snapshotWithTracks(
      date: DateTime(2026, 7, 12),
      tracks: [
        _counter(id: 'local-id', playCount: 4),
        _counter(id: 'cloud-id', playCount: 6),
      ],
    );

    final delta = SnapshotDelta.compare(previous: previous, current: current);

    expect(delta?.trackDeltas, hasLength(1));
    expect(delta?.trackDeltas.single.title, 'Synced Song');
    // Both IDs mirror one shared counter, whose maximum rose from 5 to 6.
    expect(delta?.trackDeltas.single.playDelta, 1);
  });

  test('preserves album artist in compared and merged deltas', () {
    final previous = _snapshotWithTracks(
      date: DateTime(2026, 7, 11),
      tracks: [
        _counter(id: 'local-id', playCount: 3, albumArtist: 'Various Artists'),
        _counter(id: 'cloud-id', playCount: 5, albumArtist: 'Various Artists'),
      ],
    );
    final current = _snapshotWithTracks(
      date: DateTime(2026, 7, 12),
      tracks: [
        _counter(id: 'local-id', playCount: 4, albumArtist: 'Various Artists'),
        _counter(id: 'cloud-id', playCount: 6, albumArtist: 'Various Artists'),
      ],
    );

    final delta = SnapshotDelta.compare(previous: previous, current: current);

    expect(delta?.trackDeltas.single.albumArtist, 'Various Artists');
    expect(delta?.trackDeltas.single.playDelta, 1);
  });

  test('keeps same-title tracks on different albums separate', () {
    final previous = _snapshotWithTracks(
      date: DateTime(2026, 7, 11),
      tracks: [
        _counter(id: 'album-a', playCount: 3, albumTitle: 'Album A'),
        _counter(id: 'album-b', playCount: 5, albumTitle: 'Album B'),
      ],
    );
    final current = _snapshotWithTracks(
      date: DateTime(2026, 7, 12),
      tracks: [
        _counter(id: 'album-a', playCount: 4, albumTitle: 'Album A'),
        _counter(id: 'album-b', playCount: 6, albumTitle: 'Album B'),
      ],
    );

    final delta = SnapshotDelta.compare(previous: previous, current: current);

    expect(delta?.trackDeltas, hasLength(2));
  });

  test('stores every track counter for large libraries', () {
    final overview = LibraryOverview.fromTracks(
      List.generate(
        1200,
        (index) => LibraryTrack(
          id: 'track-${index.toString().padLeft(4, '0')}',
          title: 'Snapshot Song $index',
          artist: 'Snapshot Artist',
          albumTitle: 'Snapshot Album',
          duration: const Duration(minutes: 4),
          playCount: index,
          skipCount: index % 5,
          lastPlayedAt: DateTime(2026, 7, 1).add(Duration(minutes: index)),
          isCloudItem: false,
        ),
      ),
      isDemo: false,
    );

    final snapshot = DailyLibrarySnapshot.fromOverview(overview);

    expect(snapshot.trackCount, 1200);
    expect(snapshot.tracks, hasLength(1200));
    expect(snapshot.tracks.last.id, 'track-1199');
    expect(
      DailyLibrarySnapshot.fromJson(snapshot.toJson()).tracks,
      hasLength(1200),
    );
  });

  test('compares low-play tracks beyond the former snapshot limit', () {
    List<TrackCounterSnapshot> counters(int tailPlays) => List.generate(
      1200,
      (index) => TrackCounterSnapshot(
        id: 'track-${index.toString().padLeft(4, '0')}',
        title: 'Song $index',
        artist: 'Artist',
        albumTitle: 'Album',
        playCount: index == 1199 ? tailPlays : 0,
        skipCount: 0,
        listeningSeconds: tailPlays * 180,
      ),
    );

    final previous = _snapshotWithTracks(
      date: DateTime(2026, 7, 1),
      tracks: counters(2),
    );
    final current = _snapshotWithTracks(
      date: DateTime(2026, 7, 2),
      tracks: counters(3),
    );

    final delta = SnapshotDelta.compare(previous: previous, current: current);

    expect(delta?.trackDeltas, hasLength(1));
    expect(delta?.trackDeltas.single.id, 'track-1199');
    expect(delta?.trackDeltas.single.playDelta, 1);
  });

  test('round-trips the library filter signature', () {
    final snapshot = DailyLibrarySnapshot.fromOverview(
      _overview(playCount: 3),
      capturedAt: DateTime(2026, 7, 1, 8),
      filterSignature: 'deadbeef',
    );

    final decoded = DailyLibrarySnapshot.fromJson(snapshot.toJson());

    expect(decoded.filterSignature, 'deadbeef');
    expect(decoded.toJson(), snapshot.toJson());
  });

  test('does not compare snapshots from different filter profiles', () {
    final previous = _snapshotWithTracks(
      date: DateTime(2026, 7, 11),
      tracks: [_counter(id: 'track', playCount: 100)],
      filterSignature: 'exclude-100',
    );
    final current = _snapshotWithTracks(
      date: DateTime(2026, 7, 12),
      tracks: [_counter(id: 'track', playCount: 1100)],
      filterSignature: 'exclude-0',
    );

    final history = SnapshotHistory(snapshots: [previous, current]);

    expect(SnapshotDelta.compare(previous: previous, current: current), isNull);
    expect(history.latestDelta, isNull);
  });

  test('period delta stays within the latest uninterrupted filter profile', () {
    final snapshots = [
      _snapshotWithTracks(
        date: DateTime(2026, 7, 1),
        tracks: [_counter(id: 'track', playCount: 100)],
        filterSignature: 'profile-a',
      ),
      _snapshotWithTracks(
        date: DateTime(2026, 7, 2),
        tracks: [_counter(id: 'track', playCount: 1100)],
        filterSignature: 'profile-b',
      ),
      _snapshotWithTracks(
        date: DateTime(2026, 7, 3),
        tracks: [_counter(id: 'track', playCount: 104)],
        filterSignature: 'profile-a',
      ),
      _snapshotWithTracks(
        date: DateTime(2026, 7, 4),
        tracks: [_counter(id: 'track', playCount: 109)],
        filterSignature: 'profile-a',
      ),
    ];

    final delta = SnapshotHistory(snapshots: snapshots)
        .latestDeltaSince(DateTime(2026, 7, 1));

    expect(delta?.previous.dateKey, '2026-07-03');
    expect(delta?.totalPlayDelta, 5);
  });

  test('period delta is unavailable when the latest record is stale', () {
    final history = SnapshotHistory(
      snapshots: [
        _snapshotWithTracks(
          date: DateTime(2026, 7, 1),
          tracks: [_counter(id: 'track', playCount: 100)],
        ),
        _snapshotWithTracks(
          date: DateTime(2026, 7, 2),
          tracks: [_counter(id: 'track', playCount: 105)],
        ),
      ],
    );

    expect(history.latestDeltaSince(DateTime(2026, 7, 6)), isNull);
  });

  test('weekly period includes plays recorded on the first day', () {
    final history = SnapshotHistory(
      snapshots: [
        _snapshotWithTracks(
          date: DateTime(2026, 7, 5, 20),
          tracks: [_counter(id: 'track', playCount: 10)],
        ),
        _snapshotWithTracks(
          date: DateTime(2026, 7, 6, 20),
          tracks: [_counter(id: 'track', playCount: 15)],
        ),
        _snapshotWithTracks(
          date: DateTime(2026, 7, 7, 20),
          tracks: [_counter(id: 'track', playCount: 18)],
        ),
      ],
    );

    final delta = history.latestDeltaSince(DateTime(2026, 7, 6));

    expect(delta?.previous.dateKey, '2026-07-05');
    expect(delta?.totalPlayDelta, 8);
  });

  test('monthly period includes plays recorded on the first day', () {
    final history = SnapshotHistory(
      snapshots: [
        _snapshotWithTracks(
          date: DateTime(2026, 7, 31, 20),
          tracks: [_counter(id: 'track', playCount: 10)],
        ),
        _snapshotWithTracks(
          date: DateTime(2026, 8, 1, 20),
          tracks: [_counter(id: 'track', playCount: 15)],
        ),
        _snapshotWithTracks(
          date: DateTime(2026, 8, 2, 20),
          tracks: [_counter(id: 'track', playCount: 18)],
        ),
      ],
    );

    final delta = history.latestDeltaSince(DateTime(2026, 8));

    expect(delta?.previous.dateKey, '2026-07-31');
    expect(delta?.totalPlayDelta, 8);
  });
}

LibraryOverview _overview({required int playCount, int skipCount = 0}) {
  return LibraryOverview.fromTracks([
    LibraryTrack(
      id: 'track-1',
      title: 'Snapshot Song',
      artist: 'Snapshot Artist',
      albumTitle: 'Snapshot Album',
      duration: const Duration(minutes: 4),
      playCount: playCount,
      skipCount: skipCount,
      lastPlayedAt: DateTime(2026, 7, 1),
      isCloudItem: false,
    ),
  ], isDemo: false);
}

TrackCounterSnapshot _counter({
  required String id,
  required int playCount,
  int skipCount = 0,
  int? listeningSeconds,
  String albumTitle = 'Synced Album',
  String? albumArtist,
}) {
  return TrackCounterSnapshot(
    id: id,
    title: 'Synced Song',
    artist: 'Synced Artist',
    albumTitle: albumTitle,
    albumArtist: albumArtist,
    playCount: playCount,
    skipCount: skipCount,
    listeningSeconds: listeningSeconds ?? playCount * 180,
  );
}

DailyLibrarySnapshot _snapshotWithTracks({
  required DateTime date,
  required List<TrackCounterSnapshot> tracks,
  String? filterSignature,
}) {
  return DailyLibrarySnapshot(
    dateKey: snapshotDateKey(date),
    capturedAt: date,
    source: 'test',
    trackCount: tracks.length,
    totalPlayCount: tracks.fold(0, (sum, track) => sum + track.playCount),
    totalSkipCount: tracks.fold(0, (sum, track) => sum + track.skipCount),
    totalListeningSeconds: tracks.fold(
      0,
      (sum, track) => sum + track.listeningSeconds,
    ),
    tracks: tracks,
    filterSignature: filterSignature,
  );
}
