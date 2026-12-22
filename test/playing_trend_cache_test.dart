import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songbrief/src/app.dart';
import 'package:songbrief/src/domain/library_overview.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/library_track.dart';
import 'package:songbrief/src/domain/music_library_authorization.dart';
import 'package:songbrief/src/domain/music_stats_state.dart';
import 'package:songbrief/src/features/home/home_controller.dart';
import 'package:songbrief/src/features/home/supplemental_history_controller.dart';
import 'package:songbrief/src/settings/app_preferences.dart';

void main() {
  testWidgets(
    'trend reuses historical counters across ranges and player events',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 1366);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.now();
      final track = LibraryTrack(
        id: 'trend-track',
        title: 'Cached Trend Song',
        artist: 'Artist',
        albumTitle: 'Album',
        duration: const Duration(minutes: 3),
        playCount: 10,
        skipCount: 0,
        lastPlayedAt: now,
        isCloudItem: false,
      );
      final counters = _CountingCounters([
        TrackCounterSnapshot.fromTrack(track.copyWith(playCount: 7)),
      ]);
      final previousDate = now.subtract(const Duration(days: 1));
      final stats = MusicStatsState(
        authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
        overview: LibraryOverview.fromTracks([track], isDemo: false),
        snapshotHistory: SnapshotHistory(
          snapshots: [
            DailyLibrarySnapshot(
              dateKey: snapshotDateKey(previousDate),
              capturedAt: previousDate,
              source: 'foreground',
              trackCount: 1,
              totalPlayCount: 7,
              totalSkipCount: 0,
              totalListeningSeconds: 1260,
              tracks: counters,
            ),
          ],
        ),
        snapshotRecordingEnabled: true,
      );
      final container = ProviderContainer(
        overrides: [
          musicStatsControllerProvider.overrideWith(
            () => _StatsController(stats),
          ),
          appLanguageProvider.overrideWith(_EnglishController.new),
        ],
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SongBriefApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Listening trend'), findsOneWidget);
      expect(find.text('3'), findsWidgets);
      final initialReads = counters.reads;
      expect(initialReads, greaterThan(0));

      final yearTab = find.byKey(const ValueKey(TrendRange.year));
      await tester.ensureVisible(yearTab);
      await tester.tap(yearTab);
      await tester.pumpAndSettle();
      expect(counters.reads, initialReads);

      container.read(playbackControllerProvider.notifier).state = PlaybackState(
        activeTrackId: track.id,
        nowPlaying: track,
        isPlaying: true,
      );
      await tester.pumpAndSettle();
      expect(counters.reads, initialReads);
      expect(find.text('3'), findsWidgets);
      final updatedCounters = _CountingCounters([
        TrackCounterSnapshot.fromTrack(track.copyWith(playCount: 9)),
      ]);
      final previousSnapshot = stats.snapshotHistory.snapshots.single;
      final updatedHistory = SnapshotHistory(
        snapshots: [
          DailyLibrarySnapshot(
            dateKey: previousSnapshot.dateKey,
            capturedAt: previousSnapshot.capturedAt,
            source: previousSnapshot.source,
            trackCount: 1,
            totalPlayCount: 9,
            totalSkipCount: 0,
            totalListeningSeconds: 1620,
            tracks: updatedCounters,
          ),
        ],
      );
      container.read(musicStatsControllerProvider.notifier).state = AsyncData(
        stats.withSnapshotHistory(updatedHistory),
      );
      await tester.pumpAndSettle();
      expect(updatedCounters.reads, greaterThan(0));
      expect(find.text('1'), findsWidgets);
      expect(find.text('3'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump();
    },
  );

  testWidgets(
    'iPad replay reflow does not rescan a 5500-song history or reread the library',
    (tester) async {
      tester.view.physicalSize = const Size(1194, 834);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      const channel = MethodChannel('app.songbrief/music_library');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final readsOnPlatform = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (const {
          'authorizationStatus',
          'fetchTracks',
          'fetchRecentlyPlayedTracks',
        }.contains(call.method)) {
          readsOnPlatform.add(call.method);
        }
        return switch (call.method) {
          'authorizationStatus' => 'authorized',
          'fetchTracks' || 'fetchRecentlyPlayedTracks' => <Object?>[],
          _ => null,
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final replayDate = DateTime(2026, 3, 20, 14, 10);
      final native = List.generate(
        5500,
        (i) => LibraryTrack(
          id: 'cloud-library-$i',
          appleMusicStoreId: (10000 + i).toString(),
          title: 'Cloud song $i',
          artist: 'Cloud artist',
          albumTitle: 'Cloud album',
          duration: const Duration(minutes: 3),
          playCount: i % 7,
          skipCount: 0,
          isCloudItem: i < 5400,
        ),
      );
      final outside = LibraryTrack(
        id: 'active-external',
        appleMusicStoreId: '99999',
        title: 'Stable Song',
        artist: 'Fixture Artist',
        albumTitle: 'Fixture Album',
        duration: const Duration(minutes: 3),
        playCount: 0,
        skipCount: 0,
        isCloudItem: true,
        lastPlayedAt: replayDate,
      );
      final counters = _CountingCounters(
        native.map(TrackCounterSnapshot.fromTrack).toList(),
      );
      DailyLibrarySnapshot snapshot(DateTime date, _CountingCounters tracked) =>
          DailyLibrarySnapshot(
            dateKey: snapshotDateKey(date),
            capturedAt: date,
            source: 'fixture',
            trackCount: native.length,
            totalPlayCount: 0,
            totalSkipCount: 0,
            totalListeningSeconds: 0,
            tracks: tracked,
          );
      final stats = MusicStatsState(
        authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
        overview: LibraryOverview.fromTracks(native, isDemo: false),
        snapshotHistory: SnapshotHistory(
          snapshots: [
            for (var day = 1; day <= 12; day++)
              snapshot(DateTime(2026, 3, day), counters),
          ],
        ),
        snapshotRecordingEnabled: false,
      );
      final container = ProviderContainer(
        overrides: [
          musicStatsControllerProvider.overrideWith(
            () => _StatsController(stats),
          ),
          playbackControllerProvider.overrideWith(
            () => _ExternalPlayback(outside),
          ),
          visibleOutsideLibraryPlaysProvider.overrideWith(
            (ref) => [
              outside.copyWith(
                playCount:
                    ref.watch(
                      supplementalHistoryProvider.select(
                        (state) => state.totalPlayCount > 0,
                      ),
                    )
                    ? 7
                    : 6,
              ),
            ],
          ),
          appLanguageProvider.overrideWith(_EnglishController.new),
        ],
      );

      try {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const SongBriefApp(),
          ),
        );
        await tester.pumpAndSettle();
        final open = find.descendant(
          of: find.byKey(const ValueKey('song-replay-preview')),
          matching: find.text('View all'),
        );
        if (open.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            open,
            180,
            scrollable: find.byType(Scrollable).first,
          );
        }
        await tester.ensureVisible(open);
        await tester.tap(open);
        await tester.pumpAndSettle();
        final page = find.byKey(const ValueKey('song-replay-page'));
        Finder inPage(Finder match) =>
            find.descendant(of: page, matching: match);
        await tester.tap(inPage(find.text('Month')));
        await tester.pumpAndSettle();
        final day = inPage(
          find.byKey(const ValueKey('song-replay-day-2026-3-20')),
        );
        expect(day, findsOneWidget);
        await tester.ensureVisible(day);
        await tester.tap(day);
        await tester.pumpAndSettle();
        expect(inPage(find.textContaining('Mar 20')), findsOneWidget);
        expect(inPage(find.text('6 plays')), findsOneWidget);
        final warmedReads = counters.reads;
        expect(warmedReads, greaterThanOrEqualTo(5500 * 12));
        final warmedPlatform = List<String>.of(readsOnPlatform);

        final chart = inPage(
          find.byKey(const ValueKey('song-replay-chart-pane')),
        );
        final records = inPage(
          find.byKey(const ValueKey('song-replay-record-pane')),
        );
        for (final (width, height, scale) in [
          (834.0, 1194.0, 1.0),
          (500.0, 834.0, 1.0),
          (500.0, 834.0, 1.7),
          (1194.0, 834.0, 1.7),
          (1194.0, 834.0, 1.0),
        ]) {
          tester.view.physicalSize = Size(width, height);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await tester.pumpAndSettle();
          expect(inPage(find.text('Stable Song')), findsOneWidget);
          expect(inPage(find.text('March 2026')), findsOneWidget);
          expect(inPage(find.textContaining('Mar 20')), findsOneWidget);
          final chartBounds = tester.getRect(chart);
          final recordsBounds = tester.getRect(records);
          if (width >= 1000 && scale == 1) {
            expect(recordsBounds.left, greaterThan(chartBounds.right));
          } else {
            expect(recordsBounds.top, greaterThan(chartBounds.bottom));
          }
          expect(
            counters.reads,
            warmedReads,
            reason: 'no historical rescan at $width x $height, text $scale',
          );
          expect(
            readsOnPlatform,
            warmedPlatform,
            reason: 'no new platform library reads',
          );
        }

        final newCounters = _CountingCounters(
          native.map(TrackCounterSnapshot.fromTrack).toList(),
        );
        container.read(musicStatsControllerProvider.notifier).state = AsyncData(
          stats.withSnapshotHistory(
            SnapshotHistory(
              snapshots: [snapshot(DateTime(2026, 3, 21), newCounters)],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(newCounters.reads, greaterThanOrEqualTo(5500));
        debugPrint(
          'iPad replay cache: historical counter reads $warmedReads → '
          '$warmedReads across all 5 reflows; new source read '
          '${newCounters.reads} counters; platform library reads '
          '${warmedPlatform.length} → ${readsOnPlatform.length}.',
        );
        container.read(supplementalHistoryProvider.notifier).ingest([
          outside.copyWith(lastPlayedAt: DateTime(2026, 3, 20, 19, 21)),
        ]);
        await tester.pumpAndSettle();
        expect(inPage(find.text('2 plays')), findsOneWidget);
        expect(inPage(find.textContaining('Mar 20')), findsOneWidget);
        expect(inPage(find.text('7 plays')), findsOneWidget);
        final updatedReads = newCounters.reads;
        tester.view.physicalSize = const Size(834, 1194);
        await tester.pumpAndSettle();
        expect(inPage(find.text('7 plays')), findsOneWidget);
        expect(inPage(find.text('2 plays')), findsOneWidget);
        expect(newCounters.reads, updatedReads);
        expect(readsOnPlatform, warmedPlatform);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await tester.pump();
      }
    },
  );
}

class _StatsController extends MusicStatsController {
  _StatsController(this.stats);
  final MusicStatsState stats;
  @override
  Future<MusicStatsState> build() async => stats;
}

class _EnglishController extends AppLanguageController {
  @override
  AppLanguage build() => AppLanguage.english;
}

class _CountingCounters extends ListBase<TrackCounterSnapshot> {
  _CountingCounters(this.values);
  final List<TrackCounterSnapshot> values;
  int reads = 0;
  @override
  int get length => values.length;
  @override
  set length(int value) => throw UnsupportedError('immutable');
  @override
  TrackCounterSnapshot operator [](int index) {
    reads++;
    return values[index];
  }

  @override
  void operator []=(int index, TrackCounterSnapshot value) =>
      throw UnsupportedError('immutable');
}

class _ExternalPlayback extends PlaybackController {
  _ExternalPlayback(this.song);
  final LibraryTrack song;

  @override
  PlaybackState build() =>
      PlaybackState(activeTrackId: song.id, nowPlaying: song, isPlaying: true);
}
