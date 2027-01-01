import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songbrief/src/app.dart';
import 'package:songbrief/src/data/library_snapshot_repository.dart';
import 'package:songbrief/src/data/music_library_channel.dart';
import 'package:songbrief/src/data/music_stats_repository.dart';
import 'package:songbrief/src/domain/calendar_ranking.dart';
import 'package:songbrief/src/domain/library_overview.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/library_track.dart';
import 'package:songbrief/src/domain/music_library_authorization.dart';
import 'package:songbrief/src/domain/music_stats_state.dart';
import 'package:songbrief/src/features/home/home_controller.dart';
import 'package:songbrief/src/features/home/counted_listening_provider.dart';
import 'package:songbrief/src/settings/app_preferences.dart';
import 'package:songbrief/src/settings/library_filter_preferences.dart';

void main() {
  testWidgets(
    'calendar list uses dated evidence and revisits cached month without reload; refresh and races invalidate safely',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 1400);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final now = DateTime.now();
      final first = DateTime(now.year, now.month);
      final prior = DateTime(now.year, now.month - 1);
      final current = CalendarPeriod.month(first);
      final previous = CalendarPeriod.month(prior);
      final year = CalendarPeriod.year(first);
      LibraryOverview overview(int count, {DateTime? played}) =>
          LibraryOverview.fromTracks([
            LibraryTrack(
              id: 'a',
              title: 'Fixture song',
              artist: 'Artist',
              albumTitle: 'Album',
              duration: const Duration(minutes: 3),
              playCount: count,
              skipCount: 0,
              isCloudItem: false,
              lastPlayedAt: played,
            ),
          ], isDemo: false);
      final native = overview(20, played: first);
      final history = SnapshotHistory(
        snapshots: [
          DailyLibrarySnapshot.fromOverview(overview(10), capturedAt: prior),
          DailyLibrarySnapshot.fromOverview(
            overview(12),
            capturedAt: DateTime(prior.year, prior.month, 2),
          ),
          DailyLibrarySnapshot.fromOverview(native, capturedAt: now),
        ],
      );
      final fixture = MusicStatsState(
        authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
        overview: native,
        snapshotHistory: history,
      );
      final repo = _CountingRepository();
      _FixedStats.fixture = fixture;
      final container = ProviderContainer(
        overrides: [
          appLanguageProvider.overrideWith(_English.new),
          homeSectionProvider.overrideWith(_Rankings.new),
          musicStatsControllerProvider.overrideWith(_FixedStats.new),
          musicStatsRepositoryProvider.overrideWithValue(repo),
          trackArtworkProvider.overrideWith((ref, id) async => null),
          trackLyricsProvider.overrideWith((ref, id) async => null),
          countedSupplementalEventsProvider.overrideWith((ref) => const []),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SongBriefApp(),
        ),
      );
      await tester.pumpAndSettle();
      final region = find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_PeriodRankingSection',
      );
      Finder value(String label) =>
          find.descendant(of: region, matching: find.text(label));
      final prev = find.byKey(const ValueKey('calendar-ranking-previous'));
      final next = find.byKey(const ValueKey('calendar-ranking-next'));
      final heading = find.byKey(const ValueKey('calendar-ranking-heading'));
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      expect(repo.calls[current], 1);
      expect(value('1 play'), findsOneWidget);
      await tap(prev);
      expect(repo.calls[previous], 1);
      expect(value('2 plays'), findsOneWidget);
      await tap(next);
      expect(repo.calls[current], 1);
      expect(value('1 play'), findsOneWidget);
      await tester.tap(prev);
      await tester.pump(); // cache hit renders within the first frame.
      expect(value('2 plays'), findsOneWidget);
      expect(repo.calls[previous], 1);
      await tester.pumpAndSettle();
      await tap(next);

      // Current year is a selectable calendar year even when only one current
      // date has exact evidence.
      await tap(find.text('Year').first);
      expect(repo.calls[year], 1);
      expect(value('1 play'), findsOneWidget);
      await tap(heading);
      expect(
        find.widgetWithText(ListTile, first.year.toString()),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(ListTile, first.year.toString()));
      await tester.pumpAndSettle();
      await tap(find.text('Month').first);
      // Switching back to month preserves calendar semantics (January of year).
      if (first.month != 1) {
        await tap(heading);
        await tester.tap(find.byType(ListTile).first);
        await tester.pumpAndSettle();
      }

      // Explicit refresh invalidates the cache even if the provider publishes
      // the same history object. A queued old answer cannot repopulate it.
      final pending = Completer<SnapshotHistory>();
      repo.nextResponse = pending.future;
      container.read(statsRefreshInFlightProvider.notifier).set(true);
      await tester.pump();
      expect(value('1 play'), findsOneWidget);
      expect(
        find.descendant(
          of: region,
          matching: find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_LoadingSkeleton',
          ),
        ),
        findsNothing,
      );
      expect(tester.widget<IconButton>(prev).onPressed, isNull);
      container.read(statsRefreshInFlightProvider.notifier).set(false);
      await tester.pump();
      expect(repo.calls[current], 2);
      await tester.tap(prev);
      await tester.pumpAndSettle();
      expect(repo.calls[previous], 2);
      expect(value('2 plays'), findsOneWidget);
      // Revisiting the still-pending current period must reuse its request.
      await tester.tap(next);
      await tester.pump();
      expect(repo.calls[current], 2);
      expect(value('2 plays'), findsNothing);
      pending.complete(history);
      await tester.pumpAndSettle();
      expect(value('1 play'), findsOneWidget);

      // Another refresh retires any already-started request, including a
      // same-period request. Its late completion cannot restore stale data.
      final retired = Completer<SnapshotHistory>();
      repo.nextResponse = retired.future;
      container.read(statsRefreshInFlightProvider.notifier).set(true);
      await tester.pump();
      container.read(statsRefreshInFlightProvider.notifier).set(false);
      await tester.pump();
      expect(repo.calls[current], 3);
      final filtered = container.read(
        libraryFilterPreferencesProvider.notifier,
      );
      filtered.addExcludedKeyword('Fixture song');
      await tester.pumpAndSettle();
      expect(repo.calls[current], 4);
      expect(value('1 play'), findsNothing);
      expect(value('No records'), findsOneWidget);
      retired.complete(history);
      await tester.pumpAndSettle();
      expect(value('1 play'), findsNothing);

      // A failed read is not cached: explicit retry will load again.
      filtered.removeExcludedKeyword('Fixture song');
      final failure = Completer<SnapshotHistory>();
      repo.nextResponse = failure.future;
      await tester.pump();
      failure.completeError(StateError('fixture load failure'));
      await tester.pumpAndSettle();
      expect(value('Could not load'), findsOneWidget);
      final beforeRetry = repo.calls[current];
      await tap(value('Retry'));
      expect(repo.calls[current], beforeRetry! + 1);
      expect(value('1 play'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
  testWidgets(
    'rapid iOS period taps discard queued delays and read only the final month',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 1400);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final now = DateTime.now();
      final current = CalendarPeriod.month(now);
      final native = LibraryOverview.fromTracks([
        const LibraryTrack(
          id: 'a',
          title: 'Fixture',
          artist: 'Artist',
          albumTitle: 'Album',
          duration: Duration.zero,
          playCount: 10,
          skipCount: 0,
          isCloudItem: false,
        ),
      ], isDemo: false);
      final history = SnapshotHistory(
        snapshots: [
          DailyLibrarySnapshot.fromOverview(
            native,
            capturedAt: DateTime(now.year - 2),
          ),
          DailyLibrarySnapshot.fromOverview(native, capturedAt: now),
        ],
      );
      _FixedStats.fixture = MusicStatsState(
        authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
        overview: native,
        snapshotHistory: history,
      );
      final repo = _CountingRepository();
      final pending = Completer<SnapshotHistory>();
      repo.nextResponse = pending.future;
      final container = ProviderContainer(
        overrides: [
          appLanguageProvider.overrideWith(_English.new),
          homeSectionProvider.overrideWith(_Rankings.new),
          musicStatsControllerProvider.overrideWith(_FixedStats.new),
          musicStatsRepositoryProvider.overrideWithValue(repo),
          trackArtworkProvider.overrideWith((ref, id) async => null),
          trackLyricsProvider.overrideWith((ref, id) async => null),
          countedSupplementalEventsProvider.overrideWith((ref) => const []),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SongBriefApp(),
        ),
      );
      final previous = find.byKey(const ValueKey('calendar-ranking-previous'));
      for (var i = 0; i < 10 && previous.evaluate().isEmpty; i++) {
        await tester.pump();
      }
      expect(previous, findsOneWidget);
      for (var i = 0; i < 8; i++) {
        await tester.tap(previous);
        await tester.pump();
      }
      expect(repo.calls, isEmpty);
      // Initial delay expires, six obsolete queued reads should not each
      // incur another 120ms; only the final selected period waits once.
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump();
      expect(repo.calls, {current.shift(-8): 1});
      await tester.pumpWidget(const SizedBox.shrink());
      pending.complete(history);
      await tester.pump();
    },
  );
}

class _CountingRepository extends MusicStatsRepository {
  _CountingRepository()
    : super(const PlatformMusicLibraryClient(), LibrarySnapshotRepository());
  final calls = <CalendarPeriod, int>{};
  Future<SnapshotHistory>? nextResponse;
  @override
  Future<SnapshotHistory> loadCalendarPeriodHistory(
    CalendarPeriod period, {
    required SnapshotHistory displayedHistory,
    required bool isDemo,
  }) {
    calls.update(period, (n) => n + 1, ifAbsent: () => 1);
    final pending = nextResponse;
    nextResponse = null;
    return pending ??
        Future.value(calendarPeriodHistory(displayedHistory, period));
  }
}

class _FixedStats extends MusicStatsController {
  static late MusicStatsState fixture;
  @override
  Future<MusicStatsState> build() async => fixture;
}

class _English extends AppLanguageController {
  @override
  AppLanguage build() => AppLanguage.english;
}

class _Rankings extends HomeSectionController {
  @override
  HomeSection build() => HomeSection.rankings;
}
