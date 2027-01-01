import 'package:flutter_test/flutter_test.dart';
import 'package:songbrief/src/domain/calendar_ranking.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/library_track.dart';
import 'package:songbrief/src/domain/supplemental_listening_history.dart';

DailyLibrarySnapshot snap(
  DateTime time,
  int plays, {
  String? filter,
  String id = 'a',
  String title = 'Song',
  String artist = 'Artist',
  String album = 'Album',
  DateTime? lastPlayedAt,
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
      title: title,
      artist: artist,
      albumTitle: album,
      playCount: plays,
      skipCount: 0,
      listeningSeconds: plays * 60,
      lastPlayedAt: lastPlayedAt,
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
      now: DateTime(2027, 2, 2),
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
        now: DateTime(2027, 2, 2),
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
            now: DateTime(2027, 2, 2),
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
      now: DateTime(2027, 2, 2),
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
          now: DateTime(2027, 2, 2),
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
      now: DateTime(2027, 2, 2),
    );
    expect(result.totalPlayDelta, 6);
    expect(result.validIntervals, 2);
  });

  test('Jan 1 dated evidence appears in both current month and calendar year without crossing delta', () {
    final played = DateTime(2027, 1, 1, 9);
    final history = SnapshotHistory(
      snapshots: [
        snap(DateTime(2026, 12, 30, 12), 120),
        snap(DateTime(2027, 1, 1, 12), 128, lastPlayedAt: played),
      ],
    );
    for (final period in [january, CalendarPeriod.year(played)]) {
      final result = CalendarRankingResult.fromHistory(
        period,
        history,
        now: DateTime(2027, 1, 1, 15),
      );
      expect(result.validIntervals, 0);
      expect(result.excludedIntervals, 1);
      expect(result.datedEvidenceCount, 1);
      expect(
        result.totalPlayDelta,
        1,
      ); // Not all eight crossing-boundary plays.
      expect(result.trackDeltas.single.playDelta, 1);
    }
  });

  test('dated evidence is deduplicated with repeated snapshots, native metadata, ledger, and contained counter gains', () {
    final a = DateTime(2027, 1, 1, 9);
    final b = DateTime(2027, 1, 2, 9);
    final observation = DateTime(2027, 1, 3, 9);
    final track = LibraryTrack(
      id: 'a',
      title: 'Song',
      artist: 'Artist',
      albumTitle: 'Album',
      duration: Duration.zero,
      isCloudItem: false,
      playCount: 13,
      skipCount: 0,
    );
    final history = SnapshotHistory(
      snapshots: [
        snap(DateTime(2027, 1, 1, 12), 10, lastPlayedAt: a),
        snap(DateTime(2027, 1, 2, 12), 13, lastPlayedAt: b),
        snap(DateTime(2027, 1, 3, 12), 13, lastPlayedAt: b),
      ],
    );
    final result = CalendarRankingResult.fromHistory(
      january,
      history,
      nativeTracks: [track.copyWith(lastPlayedAt: b)],
      datedEvents: [
        SupplementalListeningEvent(track: track, playedAt: a),
        SupplementalListeningEvent(
          track: track,
          playedAt: b.add(const Duration(milliseconds: 100)),
        ),
        SupplementalListeningEvent(
          track: track,
          playedAt: observation,
          isObservation: true,
        ),
      ],
      now: DateTime(2027, 1, 4),
    );
    expect(result.datedEvidenceCount, 2);
    expect(result.totalPlayDelta, 3);
    expect(result.trackDeltas.single.playDelta, 3);
  });

  test('does not invent historical plays from observation timestamps, future dates, or incompatible snapshots', () {
    final track = LibraryTrack(
      id: 'a',
      title: 'Song',
      artist: 'Artist',
      albumTitle: 'Album',
      duration: Duration.zero,
      isCloudItem: false,
      playCount: 100,
      skipCount: 0,
    );
    final result = CalendarRankingResult.fromHistory(
      january,
      SnapshotHistory(
        snapshots: [
          snap(
            DateTime(2027, 1, 1, 12),
            100,
            filter: 'wrong',
            lastPlayedAt: DateTime(2027, 1, 1, 9),
          ),
          snap(
            DateTime(2027, 1, 2, 12),
            100,
            filter: 'right',
            lastPlayedAt: DateTime(2027, 1, 3),
          ),
        ],
      ),
      activeFilterSignature: 'right',
      now: DateTime(2027, 1, 2, 15),
      nativeTracks: [
        track.copyWith(
          lastPlayedAt: DateTime(2027, 1, 1),
          lastPlayedAtIsObservation: true,
        ),
        track.copyWith(lastPlayedAt: DateTime(2027, 2, 1)),
      ],
      datedEvents: [
        SupplementalListeningEvent(
          track: track,
          playedAt: DateTime(2027, 1, 1),
          isObservation: true,
        ),
      ],
    );
    expect(result.totalPlayDelta, isNull);
    expect(result.trackDeltas, isEmpty);
    expect(result.datedEvidenceCount, 0);
  });

  test('future observations never contribute counters or dated evidence', () {
    final current = snap(
      DateTime(2027, 1, 1, 8),
      8,
      lastPlayedAt: DateTime(2027, 1, 1, 7),
    );
    final future = snap(
      DateTime(2027, 1, 2, 8),
      100,
      lastPlayedAt: DateTime(2027, 1, 1, 10),
    );
    final sameDayFuture = snap(
      DateTime(2027, 1, 1, 20),
      50,
      lastPlayedAt: DateTime(2027, 1, 1, 9),
    );
    final result = CalendarRankingResult.fromHistory(
      january,
      SnapshotHistory(snapshots: [current, sameDayFuture, future]),
      now: DateTime(2027, 1, 1, 12),
    );
    expect(result.totalPlayDelta, 1);
    expect(result.validIntervals, 0);
    expect(result.observationCount, 1);
    expect(result.datedEvidenceCount, 1);
  });

  test('persistent track rename retains single counter and exact evidence identity', () {
    final first = DateTime(2027, 1, 1, 12);
    final second = DateTime(2027, 1, 2, 12);
    final third = DateTime(2027, 1, 3, 12);
    final result = CalendarRankingResult.fromHistory(
      january,
      SnapshotHistory(
        snapshots: [
          snap(
            first,
            10,
            title: 'Old title',
            lastPlayedAt: DateTime(2026, 12, 31),
          ),
          snap(second, 11, title: 'Old title', lastPlayedAt: second),
          snap(third, 12, title: 'New title', lastPlayedAt: third),
        ],
      ),
      now: DateTime(2027, 1, 4),
    );
    expect(result.totalPlayDelta, 2);
    expect(result.datedEvidenceCount, 2);
    expect(result.trackDeltas.single.playDelta, 2);
    expect(result.trackDeltas.single.title, 'New title');
  });

  test('replica dates deduplicate while same-title songs by different artists remain distinct', () {
    final at = DateTime(2027, 1, 1, 9);
    LibraryTrack track(String id, String artist) => LibraryTrack(
      id: id,
      title: 'Same title',
      artist: artist,
      albumTitle: 'Album',
      duration: Duration.zero,
      playCount: 10,
      skipCount: 0,
      isCloudItem: false,
      lastPlayedAt: at,
    );
    final result = CalendarRankingResult.fromHistory(
      january,
      SnapshotHistory.empty,
      nativeTracks: [
        track('device-a', 'Artist A'),
        track('device-b', 'Artist A'),
        track('distinct', 'Artist B'),
      ],
      now: DateTime(2027, 1, 1, 12),
    );
    expect(result.totalPlayDelta, 2);
    expect(result.trackDeltas.length, 2);
    expect(result.trackDeltas.map((t) => t.artist).toSet(), {
      'Artist A',
      'Artist B',
    });
  });

  test(
    'renamed mirrored track with representative ID shift counts two not four',
    () {
      final day1 = DateTime(2027, 1, 1, 12),
          day2 = DateTime(2027, 1, 2, 12),
          day3 = DateTime(2027, 1, 3, 12);
      DailyLibrarySnapshot combined(
        DateTime date,
        String title,
        int a,
        int b,
        DateTime played,
      ) {
        final main = snap(
          date,
          a,
          title: title,
          id: 'device-a',
          lastPlayedAt: played,
        );
        final mirror = snap(
          date,
          b,
          title: title,
          id: 'device-b',
          lastPlayedAt: played,
        );
        return DailyLibrarySnapshot(
          dateKey: main.dateKey,
          capturedAt: date,
          source: 'foreground',
          trackCount: 2,
          totalPlayCount: a + b,
          totalSkipCount: 0,
          totalListeningSeconds: 0,
          tracks: [...main.tracks, ...mirror.tracks],
        );
      }

      final result = CalendarRankingResult.fromHistory(
        january,
        SnapshotHistory(
          snapshots: [
            combined(day1, 'Old title', 10, 10, DateTime(2026, 12, 31)),
            combined(day2, 'Old title', 11, 10, day2),
            combined(day3, 'New title', 11, 12, day3),
          ],
        ),
        now: DateTime(2027, 1, 4),
      );
      expect(result.totalPlayDelta, 2);
      expect(result.datedEvidenceCount, 2);
      expect(result.trackDeltas.single.playDelta, 2);
      expect(result.trackDeltas.single.title, 'New title');
    },
  );

  test('weak now-playing ID does not bind different album releases', () {
    final at = DateTime(2027, 1, 1, 9);
    LibraryTrack track(String album) => LibraryTrack(
      id: 'now-playing:Song|Artist',
      title: 'Song',
      artist: 'Artist',
      albumTitle: album,
      duration: Duration.zero,
      playCount: 1,
      skipCount: 0,
      isCloudItem: false,
    );
    final result = CalendarRankingResult.fromHistory(
      january,
      SnapshotHistory.empty,
      datedEvents: [
        SupplementalListeningEvent(track: track('Studio'), playedAt: at),
        SupplementalListeningEvent(
          track: track('Live'),
          playedAt: at.add(const Duration(hours: 1)),
        ),
      ],
      now: DateTime(2027, 1, 1, 12),
    );
    expect(result.totalPlayDelta, 2);
    expect(result.trackDeltas.length, 2);
    expect(result.trackDeltas.map((t) => t.albumTitle).toSet(), {
      'Studio',
      'Live',
    });
  });
}
