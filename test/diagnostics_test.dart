import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songbrief/src/data/listening_diagnostics.dart';
import 'package:songbrief/src/data/startup_diagnostics.dart';
import 'package:songbrief/src/domain/library_load_progress.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/library_track.dart';
import 'package:songbrief/src/domain/supplemental_listening_history.dart';

void main() {
  test('startup diagnostics record stages and retain five runs', () async {
    SharedPreferences.setMockInitialValues({});
    for (var i = 0; i < 6; i++) {
      final timer = StartupDiagnostics();
      timer.progress(
        const LibraryLoadProgress(
          stage: LibraryLoadStage.fetchingTracks,
          step: 2,
          totalSteps: 5,
          trackCount: 4,
        ),
      );
      await saveStartupDiagnostic(timer.finish(success: true));
    }
    final lines = (await exportStartupDiagnostics()).trim().split('\n');
    expect(lines, hasLength(5));
    final report = jsonDecode(lines.last) as Map<String, dynamic>;
    expect(report['scope'], 'flutter_startup');
    expect((report['events'] as List).first['stage'], 'fetchingTracks');
    expect(lines.last, isNot(contains('title')));
  });

  test(
    'listening diagnostics preserve counter changes, timestamps and raw events',
    () {
      TrackCounterSnapshot counter(int plays, DateTime played) =>
          TrackCounterSnapshot(
            id: 'native',
            title: 'Song',
            artist: 'Artist',
            albumTitle: 'Album',
            playCount: plays,
            skipCount: 0,
            listeningSeconds: 0,
            lastPlayedAt: played,
          );
      DailyLibrarySnapshot snapshot(int day, int plays, DateTime played) =>
          DailyLibrarySnapshot(
            dateKey: '2026-11-$day',
            capturedAt: DateTime(2026, 11, day, 12),
            source: 'test',
            trackCount: 1,
            totalPlayCount: plays,
            totalSkipCount: 0,
            totalListeningSeconds: 0,
            tracks: [counter(plays, played)],
          );
      final played = DateTime(2026, 11, 26, 10);
      final track = LibraryTrack(
        id: 'native',
        title: 'Song',
        artist: 'Artist',
        albumTitle: 'Album',
        duration: Duration.zero,
        playCount: 1,
        skipCount: 0,
        isCloudItem: false,
      );
      final event = SupplementalListeningEvent(track: track, playedAt: played);
      final report = jsonDecode(
        buildListeningDiagnostics(
          history: SnapshotHistory(
            snapshots: [snapshot(26, 10, played), snapshot(27, 11, played)],
          ),
          rawEvents: [event],
          countedEvents: [event],
        ),
      ) as Map<String, dynamic>;
      final interval =
          (report['intervals'] as List).single as Map<String, dynamic>;
      expect(interval['nativePlayDelta'], 1);
      expect(
        (interval['trackChanges'] as List).single['previousPlayCount'],
        10,
      );
      expect((interval['trackChanges'] as List).single['currentPlayCount'], 11);
      expect((report['rawEvents'] as List).single['title'], 'Song');
    },
  );
}
