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
  test(
    'synthetic id alone cannot establish a release or hide verified albums',
    () {
      LibraryTrack row(String album, {String? store}) => LibraryTrack(
        id: 'now-playing:Shared title|Artist',
        title: 'Shared title',
        artist: 'Artist',
        albumTitle: album,
        appleMusicStoreId: store,
        duration: const Duration(minutes: 3),
        playCount: 1,
        skipCount: 0,
        isCloudItem: true,
      );
      final weak = row('Unknown Album');
      final first = row('Album A', store: '123');
      final second = row('Album B', store: '456');
      expect(matchesSongReplayIdentity(weak, first), isFalse);
      expect(matchesSongReplayIdentity(weak, second), isFalse);
      expect(matchesSongReplayIdentity(row('Album A'), first), isTrue);
      expect(matchesSongReplayIdentity(first, second), isFalse);
      expect(
        uniqueHistoryTracks([
          weak,
          first,
          second,
        ], preserveVerifiedReleases: true),
        [weak, first, second],
      );
    },
  );

  for (final (label, middle) in [
    (
      'selected row absent then returns',
      [
        [song('b', '123', 10)],
        [song('a', '123', 8)],
      ],
    ),
    (
      'selected row resets',
      [
        [song('a', '123', 7)],
      ],
    ),
    (
      'both selected and peer are absent',
      [
        [song('other', '123', 4)],
        [song('a', '123', 8)],
      ],
    ),
  ]) {
    test('replica risk survives when $label', () async {
      final start = DateTime(2026, 2, 1);
      final later = DateTime(2026, 2, 5, 12);
      final next = song('a', '123', 10, lastPlayed: later);
      final rows = [
        [song('a', '123', 8), song('b', '123', 10)],
        ...middle,
        [next],
      ];
      final history = SnapshotHistory(
        snapshots: [
          for (final (index, source) in rows.indexed)
            DailyLibrarySnapshot.fromOverview(
              LibraryOverview.fromTracks(source, isDemo: false),
              capturedAt: index == rows.length - 1
                  ? later.add(const Duration(hours: 1))
                  : start.add(Duration(days: index)),
            ),
        ],
      );
      final prepared = await prepareAmbiguousReplayWindows(
        history,
        next.id,
        isCurrent: () => true,
        yieldWork: () async {},
      );
      final data = projectSongReplayHistory(
        track: next,
        history: history,
        events: const [],
        preparedNative: prepared,
      );
      expect(data.ambiguousIntervals, isNotEmpty);
      expect(
        data.intervals,
        isEmpty,
        reason: 'raw increases cannot establish additional undated plays',
      );
      expect(data.exact.map((event) => event.playedAt), [later]);
    });
  }

  test(
    'counter catch-up after a replica disappears still stays ambiguous',
    () async {
      final start = DateTime(2026, 1, 31);
      final mid = DateTime(2026, 2, 2);
      final end = DateTime(2026, 2, 3);
      final selected = song('a', '123', 8);
      final head = DailyLibrarySnapshot.fromOverview(
        LibraryOverview.fromTracks([
          selected,
          song('b', '123', 10),
        ], isDemo: false),
        capturedAt: start,
      );
      final next = song('a', '123', 10);
      final history = SnapshotHistory(
        snapshots: [head, snapshot(mid, selected), snapshot(end, next)],
      );
      final prepared = await prepareAmbiguousReplayWindows(
        history,
        selected.id,
        isCurrent: () => true,
        yieldWork: () async {},
      );
      final replay = projectSongReplayHistory(
        track: next,
        history: history,
        events: const [],
        preparedNative: prepared,
      );
      expect(replay.ambiguousIntervals, [(start, mid), (mid, end)]);
      expect(replay.intervals, isEmpty);
    },
  );

  test('known alias catalog rejects colliding later ledger IDs', () {
    final player = song('player', '', 0);
    final alias = song('old', '123', 1);
    final collision = song('old', '456', 1);
    expect(matchesResolvedSongReplayIdentity(player, alias, alias), isTrue);
    expect(
      matchesResolvedSongReplayIdentity(player, collision, alias),
      isFalse,
    );
  });

  test(
    'an unchanged replica cannot prove zero while another peer rises',
    () async {
      final start = DateTime(2026, 1, 30);
      final end = DateTime(2026, 3, 2);
      final selected = song('a', '123', 8);
      final history = SnapshotHistory(
        snapshots: [
          for (final (at, count) in [(start, 10), (end, 12)])
            DailyLibrarySnapshot.fromOverview(
              LibraryOverview.fromTracks([
                selected,
                song('b', '123', count),
              ], isDemo: false),
              capturedAt: at,
            ),
        ],
      );
      final prepared = await prepareAmbiguousReplayWindows(
        history,
        selected.id,
        isCurrent: () => true,
        yieldWork: () async {},
      );
      final replay = projectSongReplayHistory(
        track: selected,
        history: history,
        events: const [],
        preparedNative: prepared,
      );
      expect(replay.ambiguousIntervals, [(start, end)]);
      expect(replay.intervals, isEmpty);
      expect(replay.countFor(DateTime(2026, 2), DateTime(2026, 3)), isNull);
    },
  );

  test('an explicitly resolved historical alias adds dates without crossing catalog IDs', () {
    final active = song('player-new', '123', 0);
    final alias = song('history-old', '', 2);
    final date = DateTime(2026, 2, 4, 14, 30);
    final row = SupplementalListeningEvent(track: alias, playedAt: date);
    final collision = SupplementalListeningEvent(
      track: song(alias.id, '456', 1),
      playedAt: date.add(const Duration(days: 1)),
    );
    SongReplayHistory project(LibraryTrack? knownMatch) =>
        projectSongReplayHistory(
          track: active,
          history: SnapshotHistory.empty,
          events: [row, collision],
          resolvedAlias: knownMatch,
        );
    expect(project(null).exact, isEmpty);
    expect(project(alias).exact.map((entry) => entry.playedAt), [date]);
  });

  test(
    'mirrored count catch-up stays ambiguous, not extra plays or proven zero',
    () async {
      final first = DateTime(2026, 1, 31);
      final second = DateTime(2026, 2, 2);
      final original = DateTime(2026, 1, 30, 16);
      final third = DateTime(2026, 2, 4);
      final genuine = DateTime(2026, 2, 3, 13);
      final anchor = song('a', '123', 12, lastPlayed: genuine);
      DailyLibrarySnapshot captures(DateTime at, List<LibraryTrack> tracks) =>
          DailyLibrarySnapshot.fromOverview(
            LibraryOverview.fromTracks(tracks, isDemo: false),
            capturedAt: at,
          );
      final history = SnapshotHistory(
        snapshots: [
          captures(first, [
            song('a', '123', 8, lastPlayed: original),
            song('b', '123', 10, lastPlayed: original),
          ]),
          captures(second, [
            song('a', '123', 10, lastPlayed: original),
            song('b', '123', 10, lastPlayed: original),
          ]),
          captures(third, [anchor, song('b', '123', 12, lastPlayed: genuine)]),
        ],
      );
      final scoped = await prepareAmbiguousReplayWindows(
        history,
        anchor.id,
        isCurrent: () => true,
        yieldWork: () async {},
      );
      final folded = projectSongReplayHistory(
        track: anchor,
        history: history,
        events: const [],
        preparedNative: scoped,
      );
      expect(folded.ambiguousIntervals, [(first, second), (second, third)]);
      expect(folded.intervals, isEmpty);
      expect(folded.countFor(first, second), isNull);
      expect(folded.exact.map((event) => event.playedAt), [original, genuine]);
      expect(folded.countFor(second, third), 1);
    },
  );

  test(
    'late synced peer is not extra history; different metadata is not a peer',
    () {
      final start = DateTime(2026, 1, 31);
      final end = DateTime(2026, 2, 2);
      final previous = song('a', '123', 8);
      final next = song('a', '123', 10);
      final onlyA = snapshot(start, previous);
      SongReplayHistory projectWith(LibraryTrack peer) =>
          projectSongReplayHistory(
            track: next,
            history: SnapshotHistory(
              snapshots: [
                onlyA,
                DailyLibrarySnapshot.fromOverview(
                  LibraryOverview.fromTracks([next, peer], isDemo: false),
                  capturedAt: end,
                ),
              ],
            ),
            events: const [],
          );
      final latePeer = projectWith(song('late', '123', 10));
      expect(latePeer.ambiguousIntervals, [(start, end)]);
      expect(latePeer.intervals, isEmpty);
      final distinct = LibraryTrack(
        id: 'other',
        appleMusicStoreId: '999',
        title: next.title,
        artist: next.artist,
        albumTitle: 'Different Recording',
        duration: next.duration,
        playCount: 10,
        skipCount: 0,
        isCloudItem: false,
      );
      final separated = projectWith(distinct);
      expect(separated.ambiguousIntervals, isEmpty);
      expect(separated.intervals.single.undatedPlays, 2);
    },
  );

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
