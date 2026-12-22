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
import 'package:songbrief/src/domain/song_replay_history.dart';
import 'package:songbrief/src/features/home/home_controller.dart';
import 'package:songbrief/src/features/home/supplemental_history_controller.dart';
import 'package:songbrief/src/settings/app_preferences.dart';
import 'package:songbrief/src/settings/music_data_preferences_storage.dart';

void main() {
  test(
    'an interrupted legacy index stops reading and a later request rebuilds it',
    () async {
      final at = DateTime(2026, 4, 5);
      final fixture = _CountingCounters([
        for (var i = 0; i < 600; i++)
          TrackCounterSnapshot(
            id: 'legacy-$i',
            title: 'Song $i',
            artist: 'Fixture',
            albumTitle: 'Album',
            playCount: 0,
            skipCount: 0,
            listeningSeconds: 0,
          ),
      ]);
      final source = SnapshotHistory(
        snapshots: [
          DailyLibrarySnapshot(
            dateKey: snapshotDateKey(at),
            capturedAt: at,
            source: 'fixture',
            trackCount: 600,
            totalPlayCount: 0,
            totalSkipCount: 0,
            totalListeningSeconds: 0,
            tracks: fixture,
          ),
        ],
      );
      // Make the first slice reliably exceed its real CPU budget, independent
      // of runner speed. Terminate exactly at the injected frame-yield point.
      fixture.onRead = (reads) {
        if (reads != 1) return;
        final clock = Stopwatch()..start();
        while (clock.elapsedMicroseconds < 6000) {}
      };
      var current = true;
      var yields = 0;
      await prepareLegacyReplayCounters(
        source,
        isCurrent: () => current,
        yieldWork: () async {
          yields++;
          current = false;
        },
      );
      expect(yields, 1);
      expect(
        fixture.reads,
        128,
        reason: 'stop after the first cancelled slice',
      );
      fixture.onRead = null;
      await prepareLegacyReplayCounters(
        source,
        isCurrent: () => true,
        yieldWork: () async {},
      );
      expect(fixture.reads, 728, reason: 'partial index must not be cached');
      await prepareLegacyReplayCounters(
        source,
        isCurrent: () => true,
        yieldWork: () async {},
      );
      expect(fixture.reads, 728, reason: 'finished index is reused');
    },
  );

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
      tester.view.physicalSize = const Size(428, 926);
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
      DailyLibrarySnapshot snapshot(
        DateTime date,
        _CountingCounters tracked, {
        bool sorted = false,
      }) => DailyLibrarySnapshot(
        dateKey: snapshotDateKey(date),
        capturedAt: date,
        source: 'fixture',
        trackCount: native.length,
        totalPlayCount: 0,
        totalSkipCount: 0,
        totalListeningSeconds: 0,
        tracks: tracked,
        trackCountersSortedById: sorted,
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
          musicDataPreferencesFallbackProvider.overrideWithValue(
            Future.value(null),
          ),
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
        final coldStart = Stopwatch()..start();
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
        // The entry can be rendered before the deferred projection finishes.
        // Measure warm opens only after the initial known result is visible.
        final march = find.byKey(const ValueKey('song-replay-month-2026-3-1'));
        for (var frame = 0; frame < 120 && march.evaluate().isEmpty; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(march, findsOneWidget);
        final coldCounters = counters.reads;
        final coldMilliseconds = coldStart.elapsedMilliseconds;
        final methodsAfterWarm = List<String>.of(readsOnPlatform);
        final detailTimes = <int>[];
        Future<void> openSongSheet() async {
          final timer = Stopwatch()..start();
          await tester.tap(find.byTooltip('Show current track details'));
          await tester.pumpAndSettle();
          final sheet = find.byType(BottomSheet);
          final preview = find.descendant(
            of: sheet,
            matching: find.byKey(const ValueKey('song-replay-preview')),
          );
          expect(preview, findsOneWidget);
          await tester.ensureVisible(preview);
          await tester.pumpAndSettle();
          expect(
            find.descendant(of: preview, matching: find.text('View all')),
            findsOneWidget,
          );
          detailTimes.add(timer.elapsedMicroseconds);
        }

        Future<void> closeSongSheet() async {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        }

        for (var opening = 0; opening < 3; opening++) {
          await openSongSheet();
          expect(counters.reads, coldCounters);
          expect(readsOnPlatform, methodsAfterWarm);
          final sheetViewAll = find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('View all'),
          );
          if (opening == 0) {
            await tester.tap(sheetViewAll);
            await tester.pumpAndSettle();
            expect(
              find.byKey(const ValueKey('song-replay-page')),
              findsOneWidget,
            );
            expect(counters.reads, coldCounters);
            await closeSongSheet();
          }
          await closeSongSheet();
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

        final sortedRows = native.map(TrackCounterSnapshot.fromTrack).toList()
          ..sort((left, right) => left.id.compareTo(right.id));
        final freshSources = [
          for (var day = 1; day <= 12; day++) _CountingCounters(sortedRows),
        ];
        int freshReadCount() =>
            freshSources.fold(0, (total, values) => total + values.reads);
        container.read(musicStatsControllerProvider.notifier).state = AsyncData(
          stats.withSnapshotHistory(
            SnapshotHistory(
              snapshots: [
                for (var i = 0; i < freshSources.length; i++)
                  snapshot(
                    DateTime(2026, 3, i + 21),
                    freshSources[i],
                    sorted: true,
                  ),
              ],
            ),
          ),
        );
        await tester.pump();
        for (var attempt = 0; attempt < 8 && freshReadCount() == 0; attempt++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pumpAndSettle();
        expect(freshReadCount(), greaterThan(0));
        expect(freshReadCount(), lessThan(5500));
        container.read(supplementalHistoryProvider.notifier).ingest([
          outside.copyWith(lastPlayedAt: DateTime(2026, 3, 20, 19, 21)),
        ]);
        await tester.pumpAndSettle();
        for (
          var i = 0;
          i < 30 && inPage(find.text('2 plays')).evaluate().isEmpty;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(inPage(find.text('2 plays')), findsOneWidget);
        expect(inPage(find.textContaining('Mar 20')), findsOneWidget);
        expect(inPage(find.text('7 plays')), findsOneWidget);
        final updatedReads = freshReadCount();
        tester.view.physicalSize = const Size(834, 1194);
        await tester.pumpAndSettle();
        expect(inPage(find.text('7 plays')), findsOneWidget);
        expect(inPage(find.text('2 plays')), findsOneWidget);
        expect(freshReadCount(), updatedReads);

        await closeSongSheet();
        tester.view.physicalSize = const Size(428, 926);
        await tester.pumpAndSettle();
        final playback = container.read(
          playbackControllerProvider.notifier,
        ) as _ExternalPlayback;
        await openSongSheet();
        final details = find.byType(BottomSheet);
        final beforeIndex = freshReadCount();
        int? afterFirstNative;
        // Each immutable snapshot gets one bounded replica-name index, then
        // later selections use binary counter lookups without reindexing.
        final clock = Stopwatch()..start();
        for (final selected in native.take(10)) {
          playback.show(selected);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 16));
          final loading = find.descendant(
            of: details,
            matching: find.byKey(const ValueKey('song-replay-preview-loading')),
          );
          for (var i = 0; i < 120 && loading.evaluate().isNotEmpty; i++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
          expect(
            find.descendant(of: details, matching: find.text(selected.title)),
            findsOneWidget,
          );
          final selectedPreview = find.descendant(
            of: details,
            matching: find.byKey(const ValueKey('song-replay-preview')),
          );
          expect(selectedPreview, findsOneWidget);
          expect(loading, findsNothing, reason: selected.id);
          afterFirstNative ??= freshReadCount();
        }
        final indexReads = afterFirstNative! - beforeIndex;
        expect(indexReads, inInclusiveRange(5500 * 12, 5500 * 12 + 250));
        final switchReads = freshReadCount() - afterFirstNative;
        expect(
          switchReads,
          greaterThan(0),
          reason: 'distinct tracks must read their counters',
        );
        expect(
          switchReads,
          lessThan(2500),
          reason: 'binary lookups, not 5,500 rows × 12 × 10',
        );
        final beforeReturn = freshReadCount();
        playback.show(outside);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('Stable Song'),
          ),
          findsOneWidget,
        );
        expect(freshReadCount(), beforeReturn);
        debugPrint(
          'Replay fixture: cold app + chart ready in $coldMilliseconds ms '
          '($coldCounters legacy counter accesses); warm same-song sheet opens in '
          '${detailTimes.take(3).map((us) => (us / 1000).toStringAsFixed(1)).join(', ')} ms; '
          '10 switches + return in ${clock.elapsedMilliseconds} ms; '
          '$switchReads native counter accesses; '
          '${counters.reads - warmedReads} extra original accesses during reflows.',
        );
        expect(readsOnPlatform, warmedPlatform);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await tester.pump();
      }
    },
  );

  testWidgets(
    'cold legacy replay paints before reading counters and ignores a superseded song',
    (tester) async {
      tester.view.physicalSize = const Size(428, 926);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final a = LibraryTrack(
        id: 'cold-a',
        title: 'First requested song',
        artist: 'Fixture',
        albumTitle: 'One',
        duration: const Duration(minutes: 3),
        playCount: 6,
        skipCount: 0,
        isCloudItem: true,
      );
      final b = LibraryTrack(
        id: 'cold-b',
        title: 'Current requested song',
        artist: 'Fixture',
        albumTitle: 'Two',
        duration: const Duration(minutes: 3),
        playCount: 8,
        skipCount: 0,
        isCloudItem: true,
      );
      final overview = LibraryOverview.fromTracks([a, b], isDemo: false);
      final stats = MusicStatsState(
        authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
        overview: overview,
        snapshotHistory: SnapshotHistory.empty,
        snapshotRecordingEnabled: false,
      );
      final blank = TrackCounterSnapshot.fromTrack(a.copyWith(playCount: 0));
      final now = DateTime.now();
      final pastA = DateTime(now.year, now.month - 2, 2);
      final pastB = DateTime(now.year, now.month - 1, 3);
      final counters = _CountingCounters([
        TrackCounterSnapshot.fromTrack(a.copyWith(lastPlayedAt: pastA)),
        for (var i = 0; i < 5498; i++)
          TrackCounterSnapshot(
            id: 'other-counter-$i',
            title: blank.title,
            artist: blank.artist,
            albumTitle: blank.albumTitle,
            playCount: 0,
            skipCount: 0,
            listeningSeconds: 0,
          ),
        TrackCounterSnapshot.fromTrack(b.copyWith(lastPlayedAt: pastB)),
      ]);
      final snapshot = DailyLibrarySnapshot(
        dateKey: snapshotDateKey(now),
        capturedAt: now,
        source: 'legacy-fixture',
        trackCount: 5500,
        totalPlayCount: 14,
        totalSkipCount: 0,
        totalListeningSeconds: 2520,
        tracks: counters,
      );
      final playback = _ExternalPlayback(a);
      final container = ProviderContainer(
        overrides: [
          musicStatsControllerProvider.overrideWith(
            () => _StatsController(stats),
          ),
          playbackControllerProvider.overrideWith(() => playback),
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
        container.read(musicStatsControllerProvider.notifier).state = AsyncData(
          stats.withSnapshotHistory(SnapshotHistory(snapshots: [snapshot])),
        );
        await tester.tap(find.byTooltip('Show current track details'));
        final paintTimer = Stopwatch()..start();
        await tester.pump();
        final firstFrameMilliseconds = paintTimer.elapsedMilliseconds;
        final sheet = find.byType(BottomSheet);
        Finder inside(Finder target) =>
            find.descendant(of: sheet, matching: target);
        expect(inside(find.text(a.title)), findsOneWidget);
        expect(
          inside(find.byKey(const ValueKey('song-replay-preview-loading'))),
          findsOneWidget,
        );
        expect(inside(find.text('No dated plays recorded')), findsNothing);
        expect(
          counters.reads,
          0,
          reason: 'first shell frame before cold legacy lookup',
        );

        // Change song before the first cold job has read the legacy list.
        playback.show(b);
        await tester.pump();
        await tester.pumpAndSettle();
        final chart = inside(find.byKey(const ValueKey('song-replay-preview')));
        await tester.ensureVisible(chart);
        await tester.pumpAndSettle();
        expect(inside(find.text(a.title)), findsNothing);
        expect(inside(find.text(b.title)), findsOneWidget);
        expect(
          inside(
            find.byKey(
              ValueKey('song-replay-month-${pastA.year}-${pastA.month}-1'),
            ),
          ),
          findsNothing,
        );
        expect(
          inside(
            find.byKey(
              ValueKey('song-replay-month-${pastB.year}-${pastB.month}-1'),
            ),
          ),
          findsOneWidget,
        );
        expect(counters.reads, greaterThanOrEqualTo(5500));
        debugPrint(
          'Cold replay: first sheet frame $firstFrameMilliseconds ms, 0 legacy reads at first paint; '
          'chart ready after ${paintTimer.elapsedMilliseconds} fixture ms, ${counters.reads} counter reads.',
        );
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
  void Function(int)? onRead;
  @override
  int get length => values.length;
  @override
  set length(int value) => throw UnsupportedError('immutable');
  @override
  TrackCounterSnapshot operator [](int index) {
    reads++;
    onRead?.call(reads);
    return values[index];
  }

  @override
  void operator []=(int index, TrackCounterSnapshot value) =>
      throw UnsupportedError('immutable');
}

class _ExternalPlayback extends PlaybackController {
  _ExternalPlayback(this.song);
  final LibraryTrack song;

  void show(LibraryTrack track) {
    state = PlaybackState(
      activeTrackId: track.id,
      nowPlaying: track,
      isPlaying: true,
    );
  }

  @override
  PlaybackState build() =>
      PlaybackState(activeTrackId: song.id, nowPlaying: song, isPlaying: true);
}
