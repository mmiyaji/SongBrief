// Guards the first switch to the overview with a realistic two-device
// history (5,425 songs on two devices, 130 daily records). Comparing every
// snapshot pair synchronously made this frame take over a second; idle-time
// warm-up and changed-song grouping keep it near the cost of a later switch.
// The limit is loose because widget tests run in debug mode on varied hosts.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songbrief/src/app.dart';
import 'package:songbrief/src/domain/library_overview.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/library_track.dart';
import 'package:songbrief/src/domain/music_library_authorization.dart';
import 'package:songbrief/src/domain/music_stats_state.dart';
import 'package:songbrief/src/features/home/home_controller.dart';
import 'package:songbrief/src/settings/app_preferences.dart';
import 'package:songbrief/src/settings/music_data_preferences_storage.dart';

void main() {
  testWidgets('first overview switch stays fast with a two-device history', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1366, 1024);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    const songs = 5425;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final library = [
      for (var s = 0; s < songs; s++)
        LibraryTrack(
          id: 'own$s',
          title: 'Song title number $s',
          artist: 'Artist ${s % 553}',
          albumTitle: 'Album ${s % 952}',
          duration: const Duration(minutes: 4),
          playCount: 300 + s % 50,
          skipCount: s % 7,
          isCloudItem: false,
          lastPlayedAt: today,
        ),
    ];
    final snapshots = <DailyLibrarySnapshot>[];
    for (var d = 129; d >= 0; d--) {
      final at = today
          .subtract(Duration(days: d))
          .add(const Duration(hours: 23));
      final day = 129 - d;
      final tracks = <TrackCounterSnapshot>[];
      for (var s = 0; s < songs; s++) {
        final plays = 100 + s % 50 + day * (s % 270 == 0 ? 1 : 0);
        for (final device in ['own', 'other']) {
          tracks.add(
            TrackCounterSnapshot(
              id: '$device$s',
              title: 'Song title number $s',
              artist: 'Artist ${s % 553}',
              albumTitle: 'Album ${s % 952}',
              playCount: plays,
              skipCount: s % 7,
              listeningSeconds: plays * 240,
              lastPlayedAt: at.subtract(const Duration(hours: 2)),
            ),
          );
        }
      }
      snapshots.add(
        DailyLibrarySnapshot(
          dateKey: snapshotDateKey(at),
          capturedAt: at,
          source: 'test',
          trackCount: tracks.length,
          totalPlayCount: 0,
          totalSkipCount: 0,
          totalListeningSeconds: 0,
          tracks: tracks,
        ),
      );
    }
    final stats = MusicStatsState(
      authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
      overview: LibraryOverview.fromTracks(library, isDemo: false),
      snapshotHistory: SnapshotHistory(snapshots: snapshots),
      snapshotRecordingEnabled: true,
    );
    final container = ProviderContainer(
      overrides: [
        musicDataSharedPreferencesProvider.overrideWithValue(preferences),
        trackArtworkProvider.overrideWith((ref, id) async => null),
        homeSectionProvider.overrideWith(() => _SettingsFirst()),
        appLanguageProvider.overrideWith(() => _English()),
        musicStatsControllerProvider.overrideWith(() => _Fixed(stats)),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const SongBriefApp(),
      ),
    );
    // Idle time on another tab, as when a user browses before the overview.
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final stopwatch = Stopwatch()..start();
    container
        .read(homeSectionProvider.notifier)
        .setSection(HomeSection.overview);
    await tester.pump();
    stopwatch.stop();
    expect(find.text('Daily listening records'), findsOneWidget);
    expect(stopwatch.elapsedMilliseconds, lessThan(600));
    expect(tester.takeException(), isNull);
  });
}

class _Fixed extends MusicStatsController {
  _Fixed(this._value);
  final MusicStatsState _value;
  @override
  Future<MusicStatsState> build() async => _value;
}

class _SettingsFirst extends HomeSectionController {
  @override
  HomeSection build() => HomeSection.settings;
}

class _English extends AppLanguageController {
  @override
  AppLanguage build() => AppLanguage.english;
}
