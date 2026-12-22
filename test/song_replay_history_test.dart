import 'package:flutter_test/flutter_test.dart';
import 'package:songbrief/src/domain/library_overview.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/library_track.dart';
import 'package:songbrief/src/domain/song_replay_history.dart';
import 'package:songbrief/src/domain/supplemental_listening_history.dart';

LibraryTrack song(
  String id,
  String storeId,
  int count, {
  DateTime? lastPlayed,
}) => LibraryTrack(
  id: id,
  title: 'Song',
  artist: 'Artist',
  albumTitle: 'Album',
  appleMusicStoreId: storeId,
  duration: const Duration(minutes: 3),
  playCount: count,
  skipCount: 0,
  isCloudItem: false,
  lastPlayedAt: lastPlayed,
);

DailyLibrarySnapshot snapshot(DateTime at, LibraryTrack track) =>
    DailyLibrarySnapshot.fromOverview(
      LibraryOverview.fromTracks([track], isDemo: false),
      capturedAt: at,
    );

void main() {
  test('same song dates consume native overlap without allocating a cross-month interval', () {
    final track = song('native', '123', 6);
    final played = DateTime(2026, 2, 1, 13, 15);
    final observed = DateTime(2026, 2, 1, 18);
    final start = DateTime(2026, 1, 30, 9);
    final end = DateTime(2026, 2, 2, 9);
    final data = projectSongReplayHistory(
      track: track,
      history: SnapshotHistory(
        snapshots: [
          snapshot(start, song('native', '123', 3)),
          snapshot(end, song('native', '123', 6, lastPlayed: played)),
        ],
      ),
      events: [
        SupplementalListeningEvent(
          track: song('alias', '123', 1),
          playedAt: played,
        ),
        SupplementalListeningEvent(
          track: song('alias', '123', 1),
          playedAt: observed,
          isObservation: true,
        ),
        SupplementalListeningEvent(
          track: song('other', '999', 1),
          playedAt: DateTime(2026, 1, 31),
        ),
      ],
    );
    expect(data.exact.map((e) => e.playedAt), [played]);
    expect(data.observed.map((e) => e.playedAt), [observed]);
    expect(data.intervals.single.start, start);
    expect(data.intervals.single.end, end);
    expect(data.intervals.single.undatedPlays, 2);
    expect(data.countFor(DateTime(2026, 1), DateTime(2026, 2)), isNull);
    expect(data.countFor(DateTime(2026, 2), DateTime(2026, 3)), 1);
    expect(track.playCount, 6);
  });

  test(
    'an unflagged track timestamp matching an observation remains unverified',
    () {
      final observed = DateTime(2026, 2, 1, 18);
      final track = song('native', '123', 6, lastPlayed: observed);
      final data = projectSongReplayHistory(
        track: track,
        history: SnapshotHistory.empty,
        events: [
          SupplementalListeningEvent(
            track: track,
            playedAt: observed,
            isObservation: true,
          ),
        ],
      );
      expect(data.exact, isEmpty);
      expect(data.observed.single.playedAt, observed);
    },
  );

  test('shared catalog IDs cannot transfer events between independently known copies', () {
    final track = song('library-a', '123', 6);
    final projected = projectSongReplayHistory(
      track: track,
      history: SnapshotHistory.empty,
      inLibraryCopies: {'library-a', 'library-b'},
      events: [
        SupplementalListeningEvent(
          track: track,
          playedAt: DateTime(2026, 1, 2),
        ),
        SupplementalListeningEvent(
          track: song('library-b', '123', 6),
          playedAt: DateTime(2026, 1, 3),
        ),
        SupplementalListeningEvent(
          track: song('catalog-alias', '123', 1),
          playedAt: DateTime(2026, 1, 4),
        ),
      ],
    );
    expect(projected.exact.map((event) => event.playedAt), [
      DateTime(2026, 1, 2),
    ]);
  });

  test(
    'only full unchanged native coverage proves zero, not any empty bucket',
    () {
      final track = song('native', '123', 6);
      final history = projectSongReplayHistory(
        track: track,
        events: [],
        history: SnapshotHistory(
          snapshots: [
            snapshot(DateTime(2025, 12, 31, 11), track),
            snapshot(DateTime(2026, 1, 8, 11), track),
            snapshot(DateTime(2026, 2, 1, 11), track),
            snapshot(DateTime(2026, 3, 1, 11), song('native', '123', 3)),
          ],
        ),
      );
      expect(history.countFor(DateTime(2026, 1), DateTime(2026, 2)), 0);
      expect(history.countFor(DateTime(2026, 2), DateTime(2026, 3)), isNull);
      expect(history.countFor(DateTime(2026, 3), DateTime(2026, 4)), isNull);
    },
  );
}
