import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songbrief/src/app.dart';
import 'package:songbrief/src/domain/library_overview.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/library_track.dart';
import 'package:songbrief/src/domain/music_library_authorization.dart';
import 'package:songbrief/src/domain/music_stats_state.dart';
import 'package:songbrief/src/data/music_library_channel.dart';
import 'package:songbrief/src/features/home/home_controller.dart';
import 'package:songbrief/src/features/home/recent_listening_provider.dart';
import 'package:songbrief/src/features/home/supplemental_history_controller.dart';
import 'package:songbrief/src/settings/app_preferences.dart';
import 'package:songbrief/src/settings/library_filter_preferences.dart';
import 'package:songbrief/src/settings/music_data_preferences_storage.dart';
import 'package:songbrief/src/settings/snapshot_preferences.dart';

void main() {
  testWidgets('recent history projection waits until the panel is visible', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final stats = _trendStats(lastPlayedAt: DateTime.now());
    var projections = 0;
    await _pumpApp(
      tester,
      AppLanguage.english,
      statsState: stats,
      recentTracksBuilder: () {
        projections++;
        return stats.overview.recentTrackDetails;
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('Trend Range Song'), findsWidgets);
    expect(projections, 0);
    await tester.scrollUntilVisible(
      find.text('Recently played songs'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(projections, 1);
    expect(find.text('Recently played songs'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('playing panels build on demand and retain expanded lyrics', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpApp(tester, AppLanguage.english);
    await tester.pumpAndSettle();
    expect(find.text('Recently played songs'), findsNothing);
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Show all lyrics'),
      250,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Show all lyrics'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show all lyrics'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Recently played songs'),
      300,
      scrollable: scrollable,
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -1500));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 3000));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Show less'),
      250,
      scrollable: scrollable,
    );
    expect(find.text('Show less'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('shows the SongBrief dashboard shell in English', (tester) async {
    await _pumpApp(tester, AppLanguage.english);
    await tester.pumpAndSettle();

    expect(find.text('SongBrief'), findsOneWidget);
    expect(_tooltipStartingWith('Demo mode'), findsOneWidget);
    expect(find.text('Skyline Echo'), findsWidgets);
    expect(find.text('Plays'), findsWidgets);
    expect(find.text('Listening trend'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Lyrics'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Lyrics'), findsOneWidget);
    expect(find.textContaining('City lights are waking slow'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Show all lyrics'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Show all lyrics'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Recently played songs'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Recently played songs'), findsOneWidget);
  });

  testWidgets('expands and collapses long lyrics', (tester) async {
    await _pumpApp(tester, AppLanguage.english);
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Show all lyrics'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Show all lyrics'), findsOneWidget);

    await tester.ensureVisible(find.text('Show all lyrics'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show all lyrics'));
    await tester.pumpAndSettle();

    expect(find.text('Show less'), findsOneWidget);

    await tester.ensureVisible(find.text('Show less'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show less'));
    await tester.pumpAndSettle();

    expect(find.text('Show all lyrics'), findsOneWidget);
  });

  testWidgets('shows the SongBrief dashboard shell in Japanese', (
    tester,
  ) async {
    await _pumpApp(tester, AppLanguage.japanese);
    await tester.pumpAndSettle();

    expect(find.text('SongBrief'), findsOneWidget);
    expect(find.text('Skyline Echo'), findsWidgets);
    expect(find.text('再生回数'), findsWidgets);
    expect(find.text('再生傾向'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('最近再生した曲'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('最近再生した曲'), findsOneWidget);
  });

  testWidgets('shows playback feedback and allows pausing from the player', (
    tester,
  ) async {
    await _pumpApp(tester, AppLanguage.english);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Play this track').first);
    await tester.pumpAndSettle();

    expect(find.text('Playing now'), findsNothing);
    expect(find.byTooltip('Pause'), findsWidgets);

    await tester.tap(find.byTooltip('Pause').first);
    await tester.pumpAndSettle();

    expect(find.text('Paused'), findsNothing);
    expect(find.byTooltip('Pause'), findsNothing);
  });

  testWidgets('offers subtle previous and next controls on the hero', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = _HeroTransportPlaybackController();

    await _pumpApp(
      tester,
      AppLanguage.english,
      playbackControllerBuilder: () => controller,
    );
    await tester.pumpAndSettle();

    final controls = find.byKey(const ValueKey('hero-transport-controls'));
    final previous = find.descendant(
      of: controls,
      matching: find.byTooltip('Previous'),
    );
    final next = find.descendant(
      of: controls,
      matching: find.byTooltip('Next'),
    );
    expect(previous, findsOneWidget);
    expect(next, findsOneWidget);

    await tester.tap(previous);
    await tester.tap(next);
    expect(controller.previousCalls, 1);
    expect(controller.nextCalls, 1);
  });

  testWidgets('opens track details from the mini player', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(tester, AppLanguage.english);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Rankings'));
    await tester.pumpAndSettle();

    expect(find.text('Top Songs'), findsOneWidget);

    await tester.tap(find.byTooltip('Show current track details'));
    await tester.pumpAndSettle();

    expect(find.text('Top Songs'), findsOneWidget);
    expect(find.text('Lyrics'), findsOneWidget);
    expect(find.byTooltip('Play from beginning'), findsOneWidget);
  });

  testWidgets('keeps mobile overview content clear of playback chrome', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);

    await _pumpApp(tester, AppLanguage.english);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Overview'));
    await tester.pumpAndSettle();

    final listeningMaps = find.byKey(const ValueKey('overview-listening-maps'));
    expect(listeningMaps, findsNothing);
    await _scrollOverviewUntilVisible(tester, listeningMaps);
    expect(listeningMaps, findsOneWidget);

    final smartListsPanel = find.byKey(const ValueKey('overview-smart-lists'));
    await _scrollOverviewUntilVisible(tester, smartListsPanel);
    expect(find.byKey(const ValueKey('overview-smart-list-3')), findsOneWidget);

    final insightsDisclosure = find.byKey(
      const PageStorageKey<String>('overview-insights-disclosure'),
    );
    await _scrollOverviewUntilVisible(tester, insightsDisclosure);
    final insightsPanel = find.byKey(const ValueKey('overview-insights'));
    expect(insightsPanel, findsNothing);
    await tester.tap(find.text('Listening insights'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('overview-insight-5')), findsOneWidget);

    final adSlot = find.byKey(const ValueKey('overview-ad-slot'));
    await _scrollOverviewUntilVisible(tester, adSlot);
    final playbackChrome = find.byKey(const ValueKey('mobile-playback-chrome'));
    final floatingBar = find.ancestor(
      of: find.byType(NavigationBar),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is ClipRRect &&
            widget.borderRadius == BorderRadius.circular(30),
      ),
    );
    final barBounds = tester.getRect(floatingBar);
    expect(barBounds.left, 16);
    expect(barBounds.right, 393 - 16);
    expect(barBounds.bottom, 852 - 34 - 10);
    expect(
      tester.getBottomRight(adSlot).dy,
      lessThanOrEqualTo(tester.getTopLeft(playbackChrome).dy - 12),
    );
  });

  testWidgets('bounds pull refresh feedback when data loading is delayed', (
    tester,
  ) async {
    final controller = _NeverCompletingRefreshController(_settingsDemoStats());
    await _pumpApp(
      tester,
      AppLanguage.english,
      musicStatsControllerBuilder: () => controller,
    );
    await tester.pumpAndSettle();

    final indicator = tester.widget<RefreshIndicator>(
      find.byType(RefreshIndicator),
    );
    var completed = false;
    final refresh = indicator.onRefresh().whenComplete(() => completed = true);

    await tester.pump(const Duration(seconds: 11));
    expect(completed, isFalse);
    await tester.pump(const Duration(seconds: 1));
    await refresh;
    expect(completed, isTrue);

    controller.completeRefresh();
  });

  testWidgets('shows last data refresh and clips access button feedback', (
    tester,
  ) async {
    final base = _settingsDemoStats();
    final stats = MusicStatsState(
      authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
      overview: LibraryOverview.fromTracks(base.overview.tracks, isDemo: false),
      snapshotHistory: base.snapshotHistory,
      lastDataRefreshAt: DateTime(2026, 7, 12, 10, 51),
    );
    await _pumpApp(tester, AppLanguage.english, statsState: stats);
    await tester.pumpAndSettle();

    final button = find.byKey(const ValueKey('music-access-status-button'));
    final material = tester.widget<Material>(button);
    expect(material.borderRadius, BorderRadius.circular(18));
    expect(material.clipBehavior, Clip.antiAlias);

    await tester.tap(button);
    await tester.pump();
    expect(find.textContaining('Apple Music authorized'), findsOneWidget);
    expect(find.textContaining('Last data update'), findsOneWidget);
  });

  testWidgets('fits overview and navigation on a compact phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(tester, AppLanguage.japanese);
    await tester.pumpAndSettle();

    final navigationBar = tester.widget<NavigationBar>(
      find.byType(NavigationBar),
    );
    expect(
      navigationBar.destinations.cast<NavigationDestination>().map(
        (destination) => destination.label,
      ),
      ['再生', '概要', '順位', '曲', '設定'],
    );

    await tester.tap(find.text('概要'));
    await tester.pumpAndSettle();
    final insightsTitle = find.text('リスニング洞察');
    await _scrollOverviewUntilVisible(tester, insightsTitle);
    await tester.tap(insightsTitle);
    await tester.pumpAndSettle();
    final lastInsight = find.byKey(const ValueKey('overview-insight-5'));
    await _scrollOverviewUntilVisible(tester, lastInsight, step: 420);
    expect(tester.getSize(lastInsight).height, 92);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('順位'));
    await tester.pumpAndSettle();
    final scopeSelector = find.byType(SegmentedButton<RankingScope>);
    expect(scopeSelector, findsOneWidget);
    expect(tester.getTopLeft(scopeSelector).dx, greaterThanOrEqualTo(0));
    expect(tester.getBottomRight(scopeSelector).dx, lessThanOrEqualTo(320));
    expect(tester.takeException(), isNull);
  });

  testWidgets('adapts large overview values and exposes their full text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const track = LibraryTrack(
      id: 'large-values-track',
      title: 'A deliberately long track title for overflow verification',
      artist: 'Large Library Artist',
      albumTitle: 'Large Library Album',
      duration: Duration(hours: 24),
      playCount: 200000,
      skipCount: 123456,
      isCloudItem: false,
    );
    final stats = MusicStatsState(
      authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
      overview: LibraryOverview.fromTracks(const [track], isDemo: false),
      snapshotHistory: SnapshotHistory.empty,
    );

    await _pumpApp(tester, AppLanguage.english, statsState: stats);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Overview'));
    await tester.pumpAndSettle();

    final hoursTile = find.byKey(const ValueKey('overview-signal-Hours'));
    expect(hoursTile, findsOneWidget);
    expect(
      find.descendant(of: hoursTile, matching: find.byType(FittedBox)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: hoursTile,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Tooltip &&
              widget.message?.startsWith('Hours: ') == true &&
              !widget.message!.contains('…'),
        ),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows a playing song that is not in the library', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final stats = MusicStatsState(
      authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
      overview: LibraryOverview.fromTracks([
        LibraryTrack(
          id: 'library-track',
          title: 'Library Track',
          artist: 'Test Artist',
          albumTitle: 'Test Album',
          duration: const Duration(minutes: 3),
          playCount: 2,
          skipCount: 0,
          isCloudItem: false,
          lastPlayedAt: DateTime(2026, 10, 1),
        ),
      ], isDemo: false),
      snapshotHistory: SnapshotHistory.empty,
      snapshotRecordingEnabled: true,
    );

    await _pumpApp(
      tester,
      AppLanguage.english,
      statsState: stats,
      playbackControllerBuilder: _StreamedTrackPlaybackController.new,
    );
    await tester.pumpAndSettle();

    expect(find.text('Streamed Track'), findsWidgets);
    expect(
      find.byKey(const ValueKey('outside-library-notice')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps the recent-play merge responsive on iPad', (tester) async {
    tester.view.physicalSize = const Size(1180, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.now();
    final tracks = List<LibraryTrack>.generate(
      5500,
      (index) => LibraryTrack(
        id: 'ipad-library-$index',
        title: 'iPad Library Track $index',
        artist: 'iPad Artist ${index % 50}',
        albumTitle: 'iPad Album ${index % 100}',
        duration: const Duration(minutes: 3),
        playCount: index % 100,
        skipCount: index % 7,
        lastPlayedAt: now.subtract(Duration(minutes: index)),
        isCloudItem: true,
      ),
    );
    final stats = MusicStatsState(
      authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
      overview: LibraryOverview.fromTracks(tracks, isDemo: false),
      snapshotHistory: SnapshotHistory.empty,
    );
    final container = ProviderContainer(
      overrides: [
        musicDataPreferencesFallbackProvider.overrideWithValue(
          Future.value(null),
        ),
        appLanguageProvider.overrideWith(
          () => _FixedLanguageController(AppLanguage.english),
        ),
        musicStatsControllerProvider.overrideWith(
          () => _FixedMusicStatsController(stats),
        ),
      ],
    );
    container
        .read(outsideLibraryPlaysProvider.notifier)
        .record(
          LibraryTrack(
            id: 'ipad-outside-library',
            title: 'Supplemental Stream',
            artist: 'Guest Artist',
            albumTitle: 'Playlist Album',
            duration: const Duration(minutes: 3),
            playCount: 0,
            skipCount: 0,
            lastPlayedAt: now.add(const Duration(minutes: 1)),
            isCloudItem: true,
          ),
        );

    try {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SongBriefApp(),
        ),
      );
      await tester.pumpAndSettle();

      container
          .read(homeSectionProvider.notifier)
          .setSection(HomeSection.library);
      await tester.runAsync(
        () => container.read(libraryTabOverviewProvider.future),
      );
      await tester.pumpAndSettle();
      expect(find.text('iPad Library Track 0'), findsAtLeastNWidgets(1));

      container
          .read(homeSectionProvider.notifier)
          .setSection(HomeSection.playing);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Supplemental Stream'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Supplemental Stream'), findsOneWidget);
      expect(tester.takeException(), isNull);

      container
          .read(homeSectionProvider.notifier)
          .setSection(HomeSection.library);
      await tester.pumpAndSettle();
      expect(find.text('iPad Library Track 0'), findsAtLeastNWidgets(1));
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(seconds: 3));
    }
  });

  testWidgets(
    'aliased native item shows Pause and filters old outside history',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final stats = MusicStatsState(
        authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
        overview: LibraryOverview.fromTracks([
          LibraryTrack(
            id: 'library-track',
            title: 'Streamed Track',
            artist: 'Guest Artist',
            albumTitle: 'Library Album',
            duration: const Duration(minutes: 3),
            playCount: 8,
            skipCount: 0,
            isCloudItem: false,
            lastPlayedAt: DateTime(2026, 10, 1),
          ),
        ], isDemo: false),
        snapshotHistory: SnapshotHistory.empty,
      );
      final container = ProviderContainer(
        overrides: [
          appLanguageProvider.overrideWith(
            () => _FixedLanguageController(AppLanguage.english),
          ),
          musicStatsControllerProvider.overrideWith(
            () => _FixedMusicStatsController(stats),
          ),
          playbackControllerProvider.overrideWith(
            _StreamedTrackPlaybackController.new,
          ),
        ],
      );
      final excluded = LibraryTrack(
        id: 'excluded-stream',
        title: 'Hidden Song',
        artist: 'Guest Artist',
        albumTitle: 'Other Album',
        duration: const Duration(minutes: 3),
        playCount: 0,
        skipCount: 0,
        isCloudItem: true,
      );
      container.read(outsideLibraryPlaysProvider.notifier).record(excluded);
      container
          .read(libraryFilterPreferencesProvider.notifier)
          .addExcludedKeyword('Hidden Song');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SongBriefApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Hidden Song'), findsNothing);
      expect(find.byTooltip('Pause'), findsWidgets);
      expect(find.byTooltip('Play this track'), findsNothing);
      await tester.tap(find.byTooltip('Pause').first);
      await tester.pumpAndSettle();
      expect(container.read(playbackControllerProvider).isPlaying, isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets('updates open track details when playback skips to next', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tracks = [
      LibraryTrack(
        id: 'first-track',
        title: 'First Track',
        artist: 'Test Artist',
        albumTitle: 'Test Album',
        duration: const Duration(minutes: 3),
        playCount: 2,
        skipCount: 0,
        isCloudItem: false,
      ),
      LibraryTrack(
        id: 'next-track',
        title: 'Next Track',
        artist: 'Test Artist',
        albumTitle: 'Test Album',
        duration: const Duration(minutes: 4),
        playCount: 1,
        skipCount: 0,
        isCloudItem: false,
      ),
    ];
    final stats = MusicStatsState(
      authorizationStatus: MusicLibraryAuthorizationStatus.unsupported,
      overview: LibraryOverview.fromTracks(tracks, isDemo: false),
      snapshotHistory: SnapshotHistory.empty,
      snapshotRecordingEnabled: true,
    );

    await _pumpApp(
      tester,
      AppLanguage.english,
      statsState: stats,
      playbackControllerBuilder: _NextTrackPlaybackController.new,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Show current track details'));
    await tester.pumpAndSettle();

    final sheet = find.byType(BottomSheet);
    expect(
      find.descendant(of: sheet, matching: find.text('First Track')),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(of: sheet, matching: find.byTooltip('Next')),
    );
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: sheet, matching: find.text('Next Track')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('First Track')),
      findsNothing,
    );
  });

  testWidgets(
    'track details follow native metadata and outside-library songs',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final first = _detailTrack('first-track', 'First Track');
      final next = _detailTrack('next-track', 'Next Track');
      final playback = _ChangingTrackPlaybackController();
      await _pumpApp(
        tester,
        AppLanguage.english,
        statsState: MusicStatsState(
          authorizationStatus: MusicLibraryAuthorizationStatus.unsupported,
          overview: LibraryOverview.fromTracks([first, next], isDemo: false),
          snapshotHistory: SnapshotHistory.empty,
        ),
        playbackControllerBuilder: () => playback,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Show current track details'));
      await tester.pumpAndSettle();
      final sheet = find.byType(BottomSheet);
      Finder title(String text) =>
          find.descendant(of: sheet, matching: find.text(text));
      expect(title('First Track'), findsOneWidget);

      // Native catalog IDs need not exist in the library. Also deliver new
      // metadata under the same ID, as can happen before the native ID settles.
      for (final track in [
        _detailTrack('catalog-track', 'Streamed Track'),
        _detailTrack('catalog-track', 'Another Streamed Track'),
        _detailTrack('catalog-next', 'Next Track'),
      ]) {
        playback.emit(track);
        await tester.pumpAndSettle();
        expect(title(track.title), findsOneWidget);
        expect(title('First Track'), findsNothing);
        expect(tester.takeException(), isNull);
      }

      // A temporary empty player snapshot must not reset to the opening song.
      playback.emit(null);
      await tester.pumpAndSettle();
      expect(title('Next Track'), findsOneWidget);
      playback.emit(first);
      await tester.pumpAndSettle();
      expect(title('First Track'), findsOneWidget);
      expect(title('Next Track'), findsNothing);
    },
  );

  testWidgets(
    'Now Playing and the mini-player sheet agree on current playback counts',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});

      LibraryTrack song(
        String id,
        String storeId,
        int plays, {
        int skips = 0,
        DateTime? lastPlayed,
      }) => LibraryTrack(
        id: id,
        title: "Driver's High",
        artist: "L'Arc-en-Ciel",
        albumTitle: "Driver's High - Single",
        appleMusicStoreId: storeId,
        duration: const Duration(minutes: 4),
        playCount: plays,
        skipCount: skips,
        lastPlayedAt: lastPlayed,
        isCloudItem: true,
      );

      var knownHistoryCount = 6;
      final playback = _ChangingTrackPlaybackController();
      final libraryTrack = song('library-copy', '99', 10, skips: 4);
      await _pumpApp(
        tester,
        AppLanguage.english,
        statsState: MusicStatsState(
          authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
          overview: LibraryOverview.fromTracks([libraryTrack], isDemo: false),
          snapshotHistory: SnapshotHistory.empty,
        ),
        playbackControllerBuilder: () => playback,
        outsideLibraryPlaysBuilder: () => [
          song('other-catalog-id', '456', 27),
          song(
            'history-id',
            '123',
            knownHistoryCount,
            lastPlayed: DateTime(2026, 12, 20),
          ),
          song('native-zero-history', '789', 0),
        ],
      );
      await tester.pumpAndSettle();

      final sheet = find.byType(BottomSheet);
      Finder inSheet(String text) =>
          find.descendant(of: sheet, matching: find.text(text));
      Future<void> assertCounts(
        LibraryTrack track,
        int plays,
        int skips,
      ) async {
        playback.emit(track);
        await tester.pumpAndSettle();
        final playText = '$plays plays';
        final skipText = '$skips skips';
        expect(find.text(playText), findsOneWidget);
        expect(find.text(skipText), findsOneWidget);
        await tester.tap(find.byTooltip('Show current track details'));
        await tester.pumpAndSettle();
        expect(inSheet(playText), findsOneWidget);
        expect(inSheet(skipText), findsOneWidget);
        if (track.lastPlayedAt == null) {
          expect(inSheet('Date not recorded'), findsOneWidget);
        } else {
          expect(inSheet('Date not recorded'), findsNothing);
          expect(
            find.descendant(of: sheet, matching: find.textContaining('2026')),
            findsOneWidget,
          );
        }
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }

      await assertCounts(song('player-id', '123', 0), 6, 0);
      await assertCounts(song('player-id', '123', 3, skips: 2), 6, 2);
      await assertCounts(
        song(
          'player-id',
          '789',
          8,
          skips: 2,
          lastPlayed: DateTime(2026, 12, 21),
        ),
        8,
        2,
      );
      await assertCounts(song('player-id', '999', 0), 0, 0);
      await assertCounts(song('player-id', '99', 0), 10, 4);

      playback.emit(song('player-id', '123', 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Show current track details'));
      await tester.pumpAndSettle();
      expect(inSheet('6 plays'), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byTooltip('Show current track details')),
        listen: false,
      );
      knownHistoryCount = 7;
      container.invalidate(visibleOutsideLibraryPlaysProvider);
      await tester.pumpAndSettle();
      expect(inSheet('7 plays'), findsOneWidget);
      expect(inSheet('6 plays'), findsNothing);
      expect(inSheet('Date not recorded'), findsOneWidget);
      expect(find.text('7 plays'), findsNWidgets(2));
      playback.emit(song('player-id', '999', 0));
      await tester.pumpAndSettle();
      expect(inSheet('7 plays'), findsNothing);
      expect(inSheet('0 plays'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final language in [AppLanguage.english, AppLanguage.japanese]) {
    testWidgets(
      'song replay preview shows dated, zero, and unknown months in $language',
      (tester) async {
        tester.view.physicalSize = const Size(320, 600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        SharedPreferences.setMockInitialValues({});
        final track = _detailTrack('first-track', 'Date Fixture Song');
        final now = DateTime.now();
        final zero = DateTime(now.year, now.month - 3);
        final unknown = DateTime(now.year, now.month - 6);
        final recent = DateTime(now.year, now.month, 1, 8);
        DailyLibrarySnapshot snapshot(DateTime at, LibraryTrack row) =>
            DailyLibrarySnapshot.fromOverview(
              LibraryOverview.fromTracks([row], isDemo: false),
              capturedAt: at,
            );

        await _pumpApp(
          tester,
          language,
          statsState: MusicStatsState(
            authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
            overview: LibraryOverview.fromTracks([track], isDemo: false),
            snapshotHistory: SnapshotHistory(
              snapshots: [
                snapshot(
                  DateTime(now.year, now.month - 4, 20),
                  track.copyWith(playCount: 1),
                ),
                snapshot(
                  DateTime(now.year, now.month - 2, 2),
                  track.copyWith(playCount: 1),
                ),
                snapshot(
                  recent.add(const Duration(hours: 1)),
                  track.copyWith(lastPlayedAt: recent),
                ),
              ],
            ),
            snapshotRecordingEnabled: false,
          ),
          playbackControllerBuilder: _ChangingTrackPlaybackController.new,
        );
        await tester.pumpAndSettle();
        final preview = find.byKey(const ValueKey('song-replay-preview'));
        await tester.scrollUntilVisible(
          preview,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        Finder bin(DateTime month, String value) => find.byKey(
          ValueKey('song-replay-month-${month.year}-${month.month}-$value'),
        );
        expect(bin(zero, '0'), findsOneWidget);
        expect(bin(unknown, 'missing'), findsOneWidget);
        expect(bin(recent, '1'), findsOneWidget);
        expect(
          tester.getSize(bin(recent, '1')).height,
          greaterThan(tester.getSize(bin(zero, '0')).height),
        );
        expect(
          find.descendant(
            of: preview,
            matching: find.text(
              language == AppLanguage.japanese ? '再生履歴' : 'Play history',
            ),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'song replay details drill down and remain tied to the selected song',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      SharedPreferences.setMockInitialValues({});
      final date = DateTime.now().subtract(const Duration(days: 1));
      final leap = DateTime(2024, 2, 29, 17, 32);
      final track = _detailTrack(
        'first-track',
        'Replay Fixture Song',
      ).copyWith(playCount: 6, lastPlayedAt: date);
      final next = _detailTrack('next-track', 'Unrelated Song');
      final playback = _ChangingTrackPlaybackController();
      await _pumpApp(
        tester,
        AppLanguage.english,
        statsState: MusicStatsState(
          authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
          overview: LibraryOverview.fromTracks([track, next], isDemo: false),
          snapshotHistory: SnapshotHistory(
            snapshots: [
              DailyLibrarySnapshot.fromOverview(
                LibraryOverview.fromTracks([
                  track.copyWith(playCount: 1, lastPlayedAt: leap),
                ], isDemo: false),
                capturedAt: leap.add(const Duration(hours: 1)),
              ),
              DailyLibrarySnapshot.fromOverview(
                LibraryOverview.fromTracks([track], isDemo: false),
                capturedAt: date.add(const Duration(hours: 1)),
              ),
            ],
          ),
          snapshotRecordingEnabled: false,
        ),
        playbackControllerBuilder: () => playback,
      );
      await tester.pumpAndSettle();
      final page = find.byKey(const ValueKey('song-replay-page'));
      Finder onPage(Finder target) =>
          find.descendant(of: page, matching: target);
      final chartPane = onPage(
        find.byKey(const ValueKey('song-replay-chart-pane')),
      );
      final recordPane = onPage(
        find.byKey(const ValueKey('song-replay-record-pane')),
      );
      void expectStacked() {
        expect(
          tester.getTopLeft(recordPane).dy,
          greaterThan(tester.getBottomLeft(chartPane).dy),
        );
      }

      void expectSideBySide() {
        expect(
          tester.getTopLeft(recordPane).dx,
          greaterThan(tester.getTopRight(chartPane).dx),
        );
        expect(
          tester.getTopLeft(recordPane).dy,
          closeTo(tester.getTopLeft(chartPane).dy, 1),
        );
      }

      final preview = find.byKey(const ValueKey('song-replay-preview'));
      await tester.scrollUntilVisible(
        preview,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: preview, matching: find.text('View all')),
      );
      await tester.pumpAndSettle();
      expect(onPage(find.text('Replay Fixture Song')), findsOneWidget);
      expect(onPage(find.text('6 plays')), findsOneWidget);
      expectStacked();

      playback.emit(next);
      await tester.pumpAndSettle();
      expect(onPage(find.text('Replay Fixture Song')), findsOneWidget);
      expect(onPage(find.text('Unrelated Song')), findsNothing);
      await tester.tap(onPage(find.text('All time')));
      await tester.pumpAndSettle();
      final annual = onPage(
        find.byKey(const ValueKey('song-replay-year-2024')),
      );
      await tester.ensureVisible(annual);
      await tester.tap(annual);
      await tester.pumpAndSettle();
      expect(onPage(find.text('2024')), findsWidgets);
      final february = onPage(
        find.byKey(const ValueKey('song-replay-month-2024-2')),
      );
      await tester.ensureVisible(february);
      await tester.tap(february);
      await tester.pumpAndSettle();
      final leapDay = onPage(
        find.byKey(const ValueKey('song-replay-day-2024-2-29')),
      );
      expect(leapDay, findsOneWidget);
      await tester.ensureVisible(leapDay);
      await tester.tap(leapDay);
      await tester.pumpAndSettle();
      expect(onPage(find.textContaining('Feb 29')), findsWidgets);
      final nextPeriod = onPage(find.byTooltip('Next period'));
      await tester.ensureVisible(nextPeriod);
      await tester.tap(nextPeriod);
      await tester.pumpAndSettle();
      expect(
        onPage(find.byKey(const ValueKey('song-replay-day-2024-3-31'))),
        findsOneWidget,
      );
      expect(leapDay, findsNothing);
      tester.platformDispatcher.textScaleFactorTestValue = 1.7;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      final march20 = onPage(
        find.byKey(const ValueKey('song-replay-day-2024-3-20')),
      );
      await tester.ensureVisible(march20);
      await tester.tap(march20);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: recordPane,
          matching: find.textContaining('Mar 20'),
        ),
        findsOneWidget,
      );
      tester.view.physicalSize = const Size(1024, 768);
      await tester.pumpAndSettle();
      expectSideBySide();
      expect(
        find.descendant(
          of: recordPane,
          matching: find.textContaining('Mar 20'),
        ),
        findsOneWidget,
      );

      expect(onPage(find.text('Replay Fixture Song')), findsOneWidget);
      expect(
        onPage(find.byKey(const ValueKey('song-replay-day-2024-3-31'))),
        findsOneWidget,
      );
      tester.view.physicalSize = const Size(1194, 834);
      await tester.pumpAndSettle();
      expectSideBySide();
      await tester.tap(onPage(find.text('All time')));
      await tester.pumpAndSettle();
      expectSideBySide();
      await tester.tap(onPage(find.text('Year')));
      await tester.pumpAndSettle();
      expectSideBySide();
      tester.platformDispatcher.textScaleFactorTestValue = 1.7;
      await tester.pumpAndSettle();
      expectStacked();
      tester.view.physicalSize = const Size(500, 834);
      await tester.pumpAndSettle();
      expectStacked();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      tester.view.physicalSize = const Size(834, 1194);
      await tester.pumpAndSettle();
      expectStacked();
      tester.view.physicalSize = const Size(1024, 1366);
      await tester.pumpAndSettle();
      expectStacked();
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(320, 700);
      await tester.pumpAndSettle();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      playback.emit(track);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Show current track details'));
      await tester.pumpAndSettle();
      final detail = find.byType(BottomSheet);
      final playCount = find.descendant(
        of: detail,
        matching: find.text('6 plays'),
      );
      await tester.ensureVisible(playCount);
      await tester.pumpAndSettle();
      await tester.tap(playCount);
      await tester.pumpAndSettle();
      expect(page, findsOneWidget);
      expect(onPage(find.text('Replay Fixture Song')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Japanese month calendar shows observations without inventing play times',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      SharedPreferences.setMockInitialValues({});
      final now = DateTime.now();
      final month = DateTime(now.year, now.month - 1);
      final dateOnly = DateTime(month.year, month.month, 15, 19);
      final track = _detailTrack(
        'first-track',
        '日本語の検証曲',
      ).copyWith(playCount: 6);
      await _pumpApp(
        tester,
        AppLanguage.japanese,
        statsState: MusicStatsState(
          authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
          overview: LibraryOverview.fromTracks([track], isDemo: false),
          snapshotHistory: SnapshotHistory.empty,
          snapshotRecordingEnabled: false,
        ),
        playbackControllerBuilder: _ChangingTrackPlaybackController.new,
      );
      await tester.pumpAndSettle();
      final preview = find.byKey(const ValueKey('song-replay-preview'));
      final container = ProviderScope.containerOf(
        tester.element(preview),
        listen: false,
      );
      final ledger = container.read(supplementalHistoryProvider.notifier);
      // The observation stores a confirmation day, not an exact playback time.
      ledger.observe(track, at: dateOnly);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        preview,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: preview, matching: find.text('すべて見る')),
      );
      await tester.pumpAndSettle();
      final page = find.byKey(const ValueKey('song-replay-page'));
      Finder inPage(Finder target) =>
          find.descendant(of: page, matching: target);
      expect(Theme.of(tester.element(page)).brightness, Brightness.light);
      await tester.tap(inPage(find.text('月')).first);
      await tester.pumpAndSettle();
      await tester.tap(inPage(find.byTooltip('前の期間')));
      await tester.pumpAndSettle();
      final observed = inPage(
        find.byKey(
          ValueKey(
            [
              'song-replay',
              'day',
              dateOnly.year,
              dateOnly.month,
              dateOnly.day,
            ].join('-'),
          ),
        ),
      );
      await tester.ensureVisible(observed);
      await tester.tap(observed);
      await tester.pumpAndSettle();
      expect(inPage(find.text('確認した日です。実際の再生日時は不明です。')), findsOneWidget);
      expect(inPage(find.textContaining('19:00')), findsNothing);
      expect(inPage(find.text('記録なし')), findsOneWidget);
      expect(inPage(find.text('6回')), findsOneWidget);
      expect(
        inPage(find.byKey(const ValueKey('song-replay-undated'))),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'track details puts replay before links and distinguishes loading from empty',
    (tester) async {
      tester.view.physicalSize = const Size(428, 926);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final restore = Completer<SharedPreferences?>();
      final date = DateTime.now().subtract(const Duration(days: 1));
      final track = _detailTrack('first-track', 'History Placement Song');
      final stats = MusicStatsState(
        authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
        overview: LibraryOverview.fromTracks([track], isDemo: false),
        snapshotHistory: SnapshotHistory.empty,
        snapshotRecordingEnabled: false,
      );
      await _pumpApp(
        tester,
        AppLanguage.english,
        statsState: stats,
        musicDataPreferences: restore.future,
        playbackControllerBuilder: _ChangingTrackPlaybackController.new,
      );
      await tester.pumpAndSettle();
      final opener = find.byTooltip('Show current track details');
      final container = ProviderScope.containerOf(
        tester.element(opener),
        listen: false,
      );
      await tester.tap(opener);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 340));

      final sheet = find.byType(BottomSheet);
      Finder inSheet(Finder target) =>
          find.descendant(of: sheet, matching: target);
      final preview = inSheet(
        find.byKey(const ValueKey('song-replay-preview')),
      );
      Finder inPreview(String text) =>
          find.descendant(of: preview, matching: find.text(text));
      final controls = inSheet(find.byTooltip('Play from beginning'));
      final links = inSheet(find.textContaining('Apple Music')).first;
      expect(
        tester.getBottomLeft(controls).dy,
        lessThan(tester.getTopLeft(preview).dy),
      );
      expect(
        tester.getBottomLeft(preview).dy,
        lessThanOrEqualTo(tester.getTopLeft(links).dy),
      );
      expect(inPreview('History Placement Song'), findsNothing);
      final previewLoading = find.descendant(
        of: preview,
        matching: find.byKey(const ValueKey('song-replay-preview-loading')),
      );
      expect(previewLoading, findsOneWidget);
      final previewHeight = tester.getSize(preview).height;
      expect(inPreview('No dated plays recorded'), findsNothing);
      final controller = container.read(musicStatsControllerProvider.notifier);
      final viewAll = inPreview('View all');
      await tester.ensureVisible(viewAll);
      await tester.tap(viewAll);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 340));
      final page = find.byKey(const ValueKey('song-replay-page'));
      Finder inPage(String text) =>
          find.descendant(of: page, matching: find.text(text));
      final pageLoading = find.descendant(
        of: page,
        matching: find.byKey(const ValueKey('song-replay-page-loading')),
      );
      expect(pageLoading, findsOneWidget);
      final pageChart = find.byKey(const ValueKey('song-replay-chart-pane'));
      final pendingChartHeight = tester.getSize(pageChart).height;
      final motion = find.descendant(
        of: pageChart,
        matching: find.byType(ShaderMask),
      );
      expect(motion, findsNothing);
      await tester.pump(const Duration(milliseconds: 425));
      await tester.pump(const Duration(milliseconds: 16));
      expect(motion, findsOneWidget);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pump();
      expect(motion, findsNothing);
      expect(inPage('No dated plays recorded here.'), findsNothing);
      expect(inPage('0 plays'), findsNothing);
      restore.complete(null);
      await tester.pumpAndSettle();
      expect(pageLoading, findsNothing);
      expect(tester.getSize(pageChart).height, closeTo(pendingChartHeight, .1));
      expect(inPage('No dated plays recorded here.'), findsOneWidget);

      controller.state = AsyncData(
        stats.withSnapshotHistory(
          SnapshotHistory(
            snapshots: [
              DailyLibrarySnapshot.fromOverview(
                LibraryOverview.fromTracks([
                  track.copyWith(lastPlayedAt: date),
                ], isDemo: false),
                capturedAt: date.add(const Duration(minutes: 1)),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (var i = 0; i < 30 && inPage('1 play').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(pageLoading, findsNothing);
      expect(inPage('1 play'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(previewLoading, findsNothing);
      expect(tester.getSize(preview).height, closeTo(previewHeight, .1));
      expect(
        find.descendant(
          of: preview,
          matching: find.byKey(
            ValueKey(['song-replay-month', date.year, date.month, 1].join('-')),
          ),
        ),
        findsOneWidget,
      );

      final retainedBar = find.descendant(
        of: preview,
        matching: find.byKey(
          ValueKey(['song-replay-month', date.year, date.month, 1].join('-')),
        ),
      );
      final prior = controller.state.requireValue;
      final next = DateTime(date.year, date.month, date.day, 23, 55);
      controller.state = AsyncData(
        prior.withSnapshotHistory(
          SnapshotHistory(
            snapshots: [
              ...prior.snapshotHistory.snapshots,
              DailyLibrarySnapshot.fromOverview(
                LibraryOverview.fromTracks([
                  track.copyWith(
                    lastPlayedAt: next,
                    playCount: track.playCount + 1,
                  ),
                ], isDemo: false),
                capturedAt: next.add(const Duration(minutes: 1)),
              ),
            ],
          ),
        ),
      );
      await tester.pump();
      expect(
        retainedBar,
        findsOneWidget,
        reason: 'safe append retains previous dates',
      );
      expect(previewLoading, findsNothing);
      final replaced = DailyLibrarySnapshot.fromOverview(
        LibraryOverview.fromTracks([
          track.copyWith(lastPlayedAt: date, playCount: track.playCount + 1),
        ], isDemo: false),
        capturedAt: date.add(const Duration(minutes: 2)),
      );
      controller.state = AsyncData(
        MusicStatsState(
          authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
          overview: LibraryOverview.fromTracks([track], isDemo: false),
          snapshotHistory: SnapshotHistory(snapshots: [replaced]),
          snapshotRecordingEnabled: false,
        ),
      );
      await tester.pump();
      expect(
        retainedBar,
        findsOneWidget,
        reason: 'a normal same-day replacement re-proves the native date',
      );
      expect(previewLoading, findsNothing);
      controller.state = AsyncData(
        prior.withSnapshotHistory(SnapshotHistory.empty),
      );
      await tester.pump();
      expect(
        retainedBar,
        findsNothing,
        reason: 'a history reset must discard previous dates',
      );
      expect(previewLoading, findsOneWidget);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('opens trend calculation details from the info button', (
    tester,
  ) async {
    await _pumpApp(tester, AppLanguage.english);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byTooltip('About this trend'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('About this trend'));
    await tester.pumpAndSettle();

    expect(find.text('How this trend is calculated'), findsOneWidget);
    expect(
      find.textContaining('compares daily listening records'),
      findsOneWidget,
    );
  });

  testWidgets('uses current library state as a provisional trend record', (
    tester,
  ) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 16);
    final yesterday = today.subtract(const Duration(days: 1));
    final currentTrack = LibraryTrack(
      id: 'provisional-track',
      title: 'Provisional Song',
      artist: 'SongBrief Artist',
      albumTitle: 'SongBrief Album',
      duration: const Duration(minutes: 3),
      playCount: 10,
      skipCount: 0,
      lastPlayedAt: today,
      isCloudItem: false,
    );
    final currentOverview = LibraryOverview.fromTracks([
      currentTrack,
    ], isDemo: false);
    final yesterdayOverview = LibraryOverview.fromTracks([
      currentTrack.copyWith(lastPlayedAt: yesterday),
    ], isDemo: false);
    final stats = MusicStatsState(
      authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
      overview: currentOverview,
      snapshotHistory: SnapshotHistory.empty.withSnapshot(
        DailyLibrarySnapshot.fromOverview(
          yesterdayOverview,
          capturedAt: yesterday,
        ),
      ),
      snapshotRecordingEnabled: true,
    );

    await _pumpApp(tester, AppLanguage.english, statsState: stats);
    await tester.pumpAndSettle();

    expect(find.text('Provisional Song'), findsWidgets);
    expect(find.text('Listening trend'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('uses last played date when provisional trend delta is zero', (
    tester,
  ) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 16);
    final yesterday = today.subtract(const Duration(days: 1));
    final previousDay = today.subtract(const Duration(days: 2));
    final currentTrack = LibraryTrack(
      id: 'recent-fallback-track',
      title: 'Recent Fallback Song',
      artist: 'SongBrief Artist',
      albumTitle: 'SongBrief Album',
      duration: const Duration(minutes: 3),
      playCount: 10,
      skipCount: 0,
      lastPlayedAt: yesterday,
      isCloudItem: false,
    );
    final previousTrack = currentTrack.copyWith(lastPlayedAt: previousDay);
    final stats = MusicStatsState(
      authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
      overview: LibraryOverview.fromTracks([currentTrack], isDemo: false),
      snapshotHistory: SnapshotHistory.empty.withSnapshot(
        DailyLibrarySnapshot.fromOverview(
          LibraryOverview.fromTracks([previousTrack], isDemo: false),
          capturedAt: previousDay,
        ),
      ),
      snapshotRecordingEnabled: true,
    );

    await _pumpApp(tester, AppLanguage.english, statsState: stats);
    await tester.pumpAndSettle();

    expect(find.text('Recent Fallback Song'), findsWidgets);
    expect(find.text('Listening trend'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('selects the first trend range with recent playback', (
    tester,
  ) async {
    final now = DateTime.now();
    final stats = _trendStats(
      lastPlayedAt: now.subtract(const Duration(days: 14)),
    );

    await _pumpApp(tester, AppLanguage.english, statsState: stats);
    await tester.pumpAndSettle();

    final tab = tester.widget<Semantics>(
      find.byKey(const ValueKey(TrendRange.month)),
    );
    expect(tab.properties.selected, isTrue);
  });

  testWidgets('shows a useful empty trend beyond the last year', (
    tester,
  ) async {
    final now = DateTime.now();
    final stats = _trendStats(
      lastPlayedAt: now.subtract(const Duration(days: 400)),
    );

    await _pumpApp(tester, AppLanguage.english, statsState: stats);
    await tester.pumpAndSettle();

    final tab = tester.widget<Semantics>(
      find.byKey(const ValueKey(TrendRange.year)),
    );
    expect(tab.properties.selected, isTrue);
    expect(
      find.text('This song has not been played in the last year.'),
      findsOneWidget,
    );
  });

  testWidgets('shows the actual play-count rank in the track header', (
    tester,
  ) async {
    final now = DateTime.now();
    final stats = MusicStatsState(
      authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
      overview: LibraryOverview.fromTracks([
        LibraryTrack(
          id: 'rank-one',
          title: 'Older Favorite',
          artist: 'Test Artist',
          albumTitle: 'Test Album',
          duration: const Duration(minutes: 3),
          playCount: 100,
          skipCount: 0,
          lastPlayedAt: now.subtract(const Duration(days: 3)),
          isCloudItem: false,
        ),
        LibraryTrack(
          id: 'rank-two',
          title: 'Current Song',
          artist: 'Test Artist',
          albumTitle: 'Test Album',
          duration: const Duration(minutes: 3),
          playCount: 5,
          skipCount: 0,
          lastPlayedAt: now,
          isCloudItem: false,
        ),
      ], isDemo: false),
      snapshotHistory: SnapshotHistory.empty,
    );

    await _pumpApp(tester, AppLanguage.english, statsState: stats);
    await tester.pumpAndSettle();

    expect(find.text('#2 by plays'), findsOneWidget);
    expect(find.text('#1 Song'), findsNothing);
  });

  testWidgets('opens playing from the tablet rail track shortcut', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(tester, AppLanguage.english);
    await tester.pumpAndSettle();

    final shortcut = find.byKey(const ValueKey('rail-now-playing-shortcut'));
    expect(shortcut, findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      HomeSection.settings.index,
    );

    await tester.tap(shortcut);
    await tester.pumpAndSettle();
    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      HomeSection.playing.index,
    );
  });

  testWidgets('switches and restores the phone Now Playing layout', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final overlay = find.byKey(const ValueKey('phone-playing-overlay'));
    final sideBySide = find.byKey(const ValueKey('playing-side-by-side'));
    await _pumpApp(tester, AppLanguage.english);
    await tester.pumpAndSettle();
    expect(overlay, findsOneWidget);
    expect(sideBySide, findsNothing);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await _openSettingsCategory(tester, 'appearance');
    final setting = find.text('Now Playing layout');
    await tester.ensureVisible(setting);
    await tester.pumpAndSettle();
    await tester.tap(setting);
    await tester.pumpAndSettle();
    expect(find.text('Overlay').last, findsOneWidget);
    final sheet = find.byType(BottomSheet);
    final sideBySideOption = find.descendant(
      of: sheet,
      matching: find.text('Side by side'),
    );
    expect(tester.getSize(sheet).height, lessThan(422));
    expect(sideBySideOption.hitTestable(), findsOneWidget);

    await tester.dragFrom(
      Offset(2, tester.getCenter(sideBySideOption).dy),
      const Offset(150, 0),
    );
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(
      find.byKey(const ValueKey('settings-category-back')),
      findsOneWidget,
    );

    await tester.tap(setting);
    await tester.pumpAndSettle();
    await tester.tap(sideBySideOption);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Playing'));
    await tester.pumpAndSettle();
    expect(sideBySide, findsOneWidget);
    expect(overlay, findsNothing);

    final preferences = await SharedPreferences.getInstance();
    expect(
      preferences.getString('songbrief_phone_playing_layout_v1'),
      'sideBySide',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpApp(tester, AppLanguage.english);
    await tester.pumpAndSettle();
    expect(sideBySide, findsOneWidget);
    expect(overlay, findsNothing);
  });

  testWidgets('uses side-by-side Now Playing on tablet with overlay saved', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'songbrief_phone_playing_layout_v1': 'overlay',
    });
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(tester, AppLanguage.english);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('playing-side-by-side')), findsOneWidget);
    expect(find.byKey(const ValueKey('phone-playing-overlay')), findsNothing);
  });

  testWidgets('keeps overlay transport reachable on a compact phone', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await _pumpApp(tester, AppLanguage.english);
    await tester.pumpAndSettle();
    final overlay = find.byKey(const ValueKey('phone-playing-overlay'));
    final transport = find.descendant(
      of: overlay,
      matching: find.byTooltip('Play this track'),
    );
    await tester.scrollUntilVisible(
      transport,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(overlay, findsOneWidget);
    await tester.pumpAndSettle();
    expect(transport.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('switches to the light appearance from settings', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(tester, AppLanguage.english);
    await tester.pumpAndSettle();

    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.system,
    );

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    expect(find.text('Theme'), findsNothing);
    await _openSettingsCategory(tester, 'appearance');
    await tester.ensureVisible(find.text('Appearance'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Light').last);
    await tester.pumpAndSettle();

    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.light,
    );
    await tester.tap(find.byKey(const ValueKey('settings-category-back')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('settings-category-appearance')),
      findsOneWidget,
    );
    expect(find.text('Theme'), findsNothing);
  });

  testWidgets('a right swipe from the phone edge goes back to settings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(tester, AppLanguage.english);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    final appearance = find.byKey(
      const ValueKey('settings-category-appearance'),
    );
    final back = find.byKey(const ValueKey('settings-category-back'));
    await _openSettingsCategory(tester, 'appearance');
    final backY = tester.getCenter(back).dy;
    await tester.dragFrom(Offset(100, backY), const Offset(150, 0));
    await tester.pumpAndSettle();
    expect(back, findsOneWidget);

    await tester.dragFrom(Offset(2, backY), const Offset(40, 0));
    await tester.pumpAndSettle();
    expect(back, findsOneWidget);

    // The header is outside the settings detail sliver.
    await tester.dragFrom(
      Offset(2, tester.getCenter(find.text('Settings').last).dy),
      const Offset(150, 0),
    );
    await tester.pumpAndSettle();
    expect(back, findsNothing);
    await _openSettingsCategory(tester, 'appearance');

    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    await tester.dragFrom(Offset(2, backY + 200), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(scroll.position.pixels, greaterThan(0));
    expect(back, findsOneWidget);

    await tester.dragFrom(Offset(2, backY + 200), const Offset(150, 0));
    await tester.pumpAndSettle();
    expect(back, findsNothing);
    expect(appearance.hitTestable(), findsOneWidget);
    expect(scroll.position.pixels, 0);
  });

  testWidgets('opens the App Store review page from App Info', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    final launches = <MethodCall>[];
    messenger.setMockMethodCallHandler(launcher, (call) async {
      launches.add(call);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));

    await _pumpApp(tester, AppLanguage.english);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await _openSettingsCategory(tester, 'about');

    final rate = find.widgetWithText(OutlinedButton, 'Rate on the App Store');
    await tester.ensureVisible(rate);
    await tester.tap(rate);
    await tester.pumpAndSettle();

    expect(launches, hasLength(1));
    expect(launches.single.method, 'launch');
    expect(
      launches.single.arguments['url'],
      'https://apps.apple.com/app/id6785969770?action=write-review',
    );
  });

  testWidgets('switches to the flux theme from settings', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(tester, AppLanguage.english);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    await _openSettingsCategory(tester, 'appearance');
    await tester.ensureVisible(find.text('Theme'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Theme'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Flux'));
    await tester.pumpAndSettle();

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.theme?.colorScheme.primary, const Color(0xFF007486));
    expect(find.textContaining('Blue and mint'), findsOneWidget);
  });

  testWidgets('shows expanded theme and language choices in settings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 650);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await _pumpApp(tester, AppLanguage.english);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    await _openSettingsCategory(tester, 'appearance');
    await tester.ensureVisible(find.text('Theme'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Theme'));
    await tester.pumpAndSettle();

    expect(find.text('Aurora'), findsOneWidget);
    expect(find.text('Grove'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Pulse'),
      160,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(find.text('Pulse'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Muse'),
      160,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(find.text('Muse').hitTestable(), findsOneWidget);

    await tester.tap(find.text('Muse'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Language'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Language'));
    await tester.pumpAndSettle();

    expect(find.text('简体中文 (Simplified Chinese)'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('한국어 (Korean)'),
      160,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(find.text('한국어 (Korean)').hitTestable(), findsOneWidget);
  });

  testWidgets('preference sheets announce the selected option', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();

    await _pumpApp(
      tester,
      AppLanguage.english,
      statsState: _settingsDemoStats(),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await _openSettingsCategory(tester, 'appearance');
    await tester.ensureVisible(find.text('Theme'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Theme'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ember'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Theme'));
    await tester.pumpAndSettle();

    final selectedEmber = find.bySemanticsLabel('Ember');
    expect(selectedEmber, findsOneWidget);
    expect(
      tester.getSemantics(selectedEmber),
      isSemantics(
        label: 'Ember',
        hint: 'Pink and amber music-focused theme.',
        isSelected: true,
        hasSelectedState: true,
        isButton: true,
        hasTapAction: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('demo history is labeled as sample data and cannot be managed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(
      tester,
      AppLanguage.english,
      statsState: _settingsDemoStats(),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    await _openSettingsCategory(tester, 'history');
    final sampleRecords = find.text('Sample records');
    await tester.scrollUntilVisible(
      sampleRecords,
      420,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(sampleRecords, findsOneWidget);
    final manageRecords = find.widgetWithText(OutlinedButton, 'Manage records');
    expect(manageRecords, findsOneWidget);
    expect(tester.widget<OutlinedButton>(manageRecords).onPressed, isNull);
  });

  testWidgets('shows library exclusion controls in settings', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(tester, AppLanguage.english);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    await _openSettingsCategory(tester, 'library');
    expect(find.text('Music Access'), findsOneWidget);
    expect(find.text('Active exclusions'), findsOneWidget);
    final manageExclusions = find.text('Manage exclusions');
    expect(manageExclusions, findsOneWidget);
    expect(find.text('Hidden playlists'), findsNothing);

    await tester.ensureVisible(manageExclusions);
    await tester.pumpAndSettle();
    await tester.tap(manageExclusions);
    await tester.pumpAndSettle();

    expect(find.text('Manage hidden items'), findsOneWidget);
    expect(find.text('Hidden playlists'), findsOneWidget);
    expect(find.text('Playlists (0)'), findsOneWidget);
    expect(find.text('Genres (0)'), findsOneWidget);
    expect(find.text('Keywords (0)'), findsOneWidget);
  });

  testWidgets('keeps scroll positions independent between tabs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(tester, AppLanguage.english);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    await _openSettingsCategory(tester, 'history');
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -520));
    await tester.pumpAndSettle();
    final settingsScrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    expect(settingsScrollable.position.pixels, greaterThan(0));

    await tester.tap(find.text('Playing'));
    await tester.pumpAndSettle();

    final playingScrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    expect(playingScrollable.position.pixels, 0);
    expect(find.text('Skyline Echo'), findsWidgets);
  });

  testWidgets('double-tapping a phone tab returns that tab to the top', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(tester, AppLanguage.english);
    await tester.pumpAndSettle();

    final bar = find.byType(NavigationBar);
    Offset iconCenter(IconData icon) =>
        tester.getCenter(find.descendant(of: bar, matching: find.byIcon(icon)));
    ScrollPosition position() =>
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;

    final settings = iconCenter(Icons.tune_outlined);
    final overview = iconCenter(Icons.space_dashboard_outlined);
    await tester.tapAt(settings);
    await tester.pumpAndSettle();
    await _openSettingsCategory(tester, 'history');
    position().jumpTo(300);
    await tester.pumpAndSettle();
    expect(position().pixels, closeTo(300, 1));

    await tester.pump(const Duration(milliseconds: 350));
    await tester.tapAt(settings);
    await tester.pumpAndSettle();
    expect(position().pixels, closeTo(300, 1));

    await tester.tapAt(overview);
    await tester.pumpAndSettle();
    position().jumpTo(240);
    await tester.pumpAndSettle();
    expect(position().pixels, closeTo(240, 1));

    await tester.tapAt(settings);
    await tester.pumpAndSettle();
    expect(position().pixels, closeTo(300, 1));
    await tester.tapAt(settings);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tapAt(settings);
    await tester.pumpAndSettle();
    expect(position().pixels, closeTo(300, 1));

    await tester.pump(const Duration(milliseconds: 350));
    await tester.tapAt(settings);
    await tester.tapAt(settings);
    await tester.pumpAndSettle();
    expect(position().pixels, 0);

    await tester.tapAt(overview);
    await tester.pumpAndSettle();
    expect(position().pixels, closeTo(240, 1));
    await tester.tapAt(settings);
    await tester.pumpAndSettle();
    await tester.tapAt(overview);
    await tester.tapAt(overview);
    await tester.pumpAndSettle();
    expect(position().pixels, 0);
  });

  testWidgets('hides record-based panels when daily records are off', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        appLanguageProvider.overrideWith(
          () => _FixedLanguageController(AppLanguage.english),
        ),
        snapshotRecordingProvider.overrideWith(
          () => _FixedSnapshotRecordingController(false),
        ),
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

      expect(find.text('Listening trend'), findsNothing);

      container
          .read(homeSectionProvider.notifier)
          .setSection(HomeSection.overview);
      await tester.pumpAndSettle();

      final listeningMaps = find.text('Listening maps');
      await _scrollOverviewUntilVisible(tester, listeningMaps);

      expect(find.text('Daily listening records'), findsNothing);
      expect(find.text('Recap highlights'), findsNothing);
      expect(find.text('Activity heatmap'), findsNothing);
      expect(find.text('Listening maps'), findsOneWidget);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump();
    }
  });

  testWidgets(
    'removes a private cloud archive returned after the settings page is disposed',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const channel = MethodChannel('app.songbrief/music_library');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final pending = Completer<Map<String, Object?>>();
      final removed = <String>[];
      var inspections = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'inspectCloudStorage') {
          inspections++;
          return pending.future;
        }
        if (call.method == 'removePrivateSnapshotArchive') {
          removed.add((call.arguments as Map)['path'] as String);
          return null;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await _pumpApp(
        tester,
        AppLanguage.english,
        statsState: _trendStats(lastPlayedAt: DateTime.now()),
        snapshotRefreshDiagnostics: const SnapshotRefreshDiagnostics(
          availability: SnapshotBackgroundRefreshAvailability.available,
          intervalHours: 6,
          detailedLoggingEnabled: true,
          retentionDays: 14,
          logFileCount: 0,
          logBytes: 0,
        ),
        detailedLoggingEnabled: true,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await _openSettingsCategory(tester, 'about');
      await tester.ensureVisible(find.text('Support logs'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Support logs'));
      await tester.pumpAndSettle();
      final inspect = find.text('Inspect iCloud storage');
      await tester.ensureVisible(inspect);
      await tester.pumpAndSettle();
      await tester.tap(inspect);
      await tester.pump();
      expect(inspections, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      const path = '/private/var/tmp/songbrief-private-cloud-test.jsonl';
      pending.complete({'status': 'success', 'archivePath': path});
      await tester.pump();
      await tester.pump();
      expect(removed, [path]);
      expect(tester.takeException(), isNull);
    },
    skip: !const bool.fromEnvironment('SONGBRIEF_PRIVATE_DIAGNOSTICS'),
  );

  testWidgets('keeps background diagnostics collapsed until requested', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(
      tester,
      AppLanguage.english,
      snapshotRefreshDiagnostics: SnapshotRefreshDiagnostics(
        availability: SnapshotBackgroundRefreshAvailability.available,
        intervalHours: 6,
        detailedLoggingEnabled: true,
        retentionDays: 14,
        logFileCount: 2,
        logBytes: 2048,
        nextEarliestBeginAt: DateTime(2026, 7, 18, 18),
        lastEvent: 'task_completed',
        lastEventAt: DateTime(2026, 7, 18, 12),
        lastTaskStartedAt: DateTime(2026, 7, 18, 11, 58),
        lastSuccessfulCaptureAt: DateTime(2026, 7, 18, 11, 59),
        recentEvents: [
          SnapshotRefreshEvent(
            event: 'record_updated',
            at: DateTime(2026, 7, 18, 11, 59),
          ),
          SnapshotRefreshEvent(
            event: 'icloud_sync_completed',
            at: DateTime(2026, 7, 18, 12),
          ),
          SnapshotRefreshEvent(
            event: 'ios_execution_waiting',
            at: DateTime(2026, 7, 18, 13),
          ),
        ],
      ),
      detailedLoggingEnabled: true,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    await _openSettingsCategory(tester, 'history');
    final backgroundSetting = find.byKey(
      const ValueKey('snapshot-background-refresh-setting'),
    );
    final settingsScrollable = find.descendant(
      of: find.byType(CustomScrollView),
      matching: find.byType(Scrollable),
    );
    expect(settingsScrollable, findsOneWidget);
    await tester.scrollUntilVisible(
      backgroundSetting,
      420,
      scrollable: settingsScrollable,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Overview'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Background recording'), findsOneWidget);
    expect(find.text('Recent activity'), findsNothing);
    expect(find.text('Save logs'), findsNothing);

    await tester.tap(find.text('Background recording'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.textContaining('6 hours'), findsNothing);
    expect(find.text('Next earliest opportunity'), findsNothing);
    expect(find.text('Recent activity'), findsOneWidget);
    // Support logs moved to App Info; background recording keeps only status.
    expect(find.text('Support logs'), findsNothing);

    if (find.text('Daily record updated').evaluate().isEmpty) {
      final recentActivity = find.text('Recent activity');
      await Scrollable.ensureVisible(
        tester.element(recentActivity),
        alignment: 0.35,
      );
      await tester.pumpAndSettle();
      await tester.tap(recentActivity);
      await tester.pumpAndSettle();
    }

    expect(find.text('Daily record updated'), findsOneWidget);
    expect(find.text('iCloud sync completed'), findsAtLeastNWidgets(1));
    expect(find.text('Waiting for iOS to run'), findsAtLeastNWidgets(1));

    expect(find.textContaining('12 hours'), findsNothing);
    expect(find.textContaining('24 hours'), findsNothing);

    await tester.ensureVisible(find.text('Background recording'));
    await tester.pumpAndSettle();
    final backgroundCenter = tester.getCenter(
      find.text('Background recording'),
    );
    final settingsScroll = tester.state<ScrollableState>(settingsScrollable);
    final backgroundOffset =
        (settingsScroll.position.pixels + backgroundCenter.dy - 300).clamp(
          settingsScroll.position.minScrollExtent,
          settingsScroll.position.maxScrollExtent,
        );
    settingsScroll.position.jumpTo(backgroundOffset.toDouble());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Background recording'));
    await tester.pumpAndSettle();

    expect(tester.getSize(backgroundSetting).height, lessThan(120));
    expect(find.text('Recent activity'), findsNothing);
    expect(tester.takeException(), isNull);

    // Support logs live in App Info behind a single collapsed panel.
    final back = find.byKey(const ValueKey('settings-category-back'));
    await tester.ensureVisible(back);
    await tester.pumpAndSettle();
    await tester.tap(back);
    await tester.pumpAndSettle();
    await _openSettingsCategory(tester, 'about');
    expect(find.text('Support logs'), findsOneWidget);
    expect(find.text('Save logs'), findsNothing);
    await tester.ensureVisible(find.text('Support logs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Support logs'));
    await tester.pumpAndSettle();

    expect(find.text('Detailed logging'), findsOneWidget);
    expect(
      find.text('2 daily files / 2.00 KB / delete after 14 days'),
      findsOneWidget,
    );
    expect(find.text('Save logs'), findsOneWidget);
    // Every action in the panel shares one right edge. A wide layout keeps
    // each Wrap on one line, where a centered or left-aligned row shows.
    tester.view.physicalSize = const Size(1000, 844);
    await tester.pumpAndSettle();
    final buttonRightEdges = {
      for (final button in [
        find.byKey(const ValueKey('snapshot-refresh-log-download-button')),
        find.byKey(const ValueKey('startup-diagnostics-export')),
        find.byKey(const ValueKey('listening-diagnostics-export')),
        // Present only in private investigation builds.
        for (final label in ['Save all records', 'Inspect iCloud storage'])
          if (find.text(label).evaluate().isNotEmpty)
            find.widgetWithText(OutlinedButton, label),
      ])
        tester.getRect(button).right.roundToDouble(),
    };
    expect(buttonRightEdges, hasLength(1));
    expect(tester.takeException(), isNull);
  });
}

Future<void> _openSettingsCategory(WidgetTester tester, String category) async {
  final entry = find.byKey(ValueKey('settings-category-$category'));
  await tester.ensureVisible(entry);
  await tester.tap(entry);
  await tester.pumpAndSettle();
}

Future<void> _scrollOverviewUntilVisible(
  WidgetTester tester,
  Finder target, {
  double step = 520,
}) async {
  final scrollView = find.byType(CustomScrollView);
  for (var attempt = 0; attempt < 30; attempt += 1) {
    if (target.evaluate().isNotEmpty) {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      return;
    }
    await tester.drag(scrollView, Offset(0, -step));
    await tester.pumpAndSettle();
  }
  expect(target, findsOneWidget);
}

Future<void> _pumpApp(
  WidgetTester tester,
  AppLanguage language, {
  bool snapshotRecordingEnabled = true,
  MusicStatsState? statsState,
  MusicStatsController Function()? musicStatsControllerBuilder,
  PlaybackController Function()? playbackControllerBuilder,
  SnapshotRefreshDiagnostics? snapshotRefreshDiagnostics,
  bool? detailedLoggingEnabled,
  List<LibraryTrack> Function()? recentTracksBuilder,
  List<LibraryTrack> Function()? outsideLibraryPlaysBuilder,
  Future<SharedPreferences?>? musicDataPreferences,
}) {
  return tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (musicDataPreferences != null)
          musicDataPreferencesFallbackProvider.overrideWithValue(
            musicDataPreferences,
          ),
        if (outsideLibraryPlaysBuilder != null)
          visibleOutsideLibraryPlaysProvider.overrideWith(
            (ref) => outsideLibraryPlaysBuilder(),
          ),
        if (recentTracksBuilder != null)
          recentListeningTracksProvider.overrideWith(
            (ref) => recentTracksBuilder(),
          ),
        appLanguageProvider.overrideWith(
          () => _FixedLanguageController(language),
        ),
        snapshotRecordingProvider.overrideWith(
          () => _FixedSnapshotRecordingController(snapshotRecordingEnabled),
        ),
        if (detailedLoggingEnabled != null)
          snapshotDetailedLoggingProvider.overrideWith(
            () =>
                _FixedSnapshotDetailedLoggingController(detailedLoggingEnabled),
          ),
        if (snapshotRefreshDiagnostics != null)
          snapshotRefreshDiagnosticsProvider.overrideWith(
            (ref) => Future.value(snapshotRefreshDiagnostics),
          ),
        if (musicStatsControllerBuilder != null)
          musicStatsControllerProvider.overrideWith(musicStatsControllerBuilder)
        else if (statsState != null)
          musicStatsControllerProvider.overrideWith(
            () => _FixedMusicStatsController(statsState),
          ),
        if (playbackControllerBuilder != null)
          playbackControllerProvider.overrideWith(playbackControllerBuilder),
      ],
      child: const SongBriefApp(),
    ),
  );
}

Finder _tooltipStartingWith(String prefix) {
  return find.byWidgetPredicate(
    (widget) => widget is Tooltip && widget.message?.startsWith(prefix) == true,
  );
}

class _StreamedTrackPlaybackController extends PlaybackController {
  @override
  PlaybackState build() {
    return const PlaybackState(
      activeTrackId: 'streamed-track',
      isPlaying: true,
      nowPlaying: LibraryTrack(
        id: 'streamed-track',
        title: 'Streamed Track',
        artist: 'Guest Artist',
        albumTitle: 'Playlist Album',
        duration: Duration(minutes: 3),
        playCount: 0,
        skipCount: 0,
        isCloudItem: true,
      ),
    );
  }
}

LibraryTrack _detailTrack(String id, String title) => LibraryTrack(
  id: id,
  title: title,
  artist: 'Test Artist',
  albumTitle: 'Test Album',
  duration: const Duration(minutes: 3),
  playCount: 2,
  skipCount: 0,
  isCloudItem: false,
);

class _ChangingTrackPlaybackController extends PlaybackController {
  @override
  PlaybackState build() =>
      const PlaybackState(activeTrackId: 'first-track', isPlaying: true);

  void emit(LibraryTrack? track) {
    state = PlaybackState(
      activeTrackId: track?.id,
      nowPlaying: track,
      isPlaying: track != null,
    );
  }
}

class _NextTrackPlaybackController extends PlaybackController {
  @override
  PlaybackState build() {
    return const PlaybackState(activeTrackId: 'first-track', isPlaying: true);
  }

  @override
  Future<void> skipToNext() async {
    state = const PlaybackState(activeTrackId: 'next-track', isPlaying: true);
  }
}

class _HeroTransportPlaybackController extends PlaybackController {
  var previousCalls = 0;
  var nextCalls = 0;

  @override
  PlaybackState build() => const PlaybackState();

  @override
  Future<void> skipToPrevious() async {
    previousCalls += 1;
  }

  @override
  Future<void> skipToNext() async {
    nextCalls += 1;
  }
}

class _FixedMusicStatsController extends MusicStatsController {
  _FixedMusicStatsController(this.stats);

  final MusicStatsState stats;

  @override
  Future<MusicStatsState> build() async {
    return stats;
  }
}

class _NeverCompletingRefreshController extends MusicStatsController {
  _NeverCompletingRefreshController(this.stats);

  final MusicStatsState stats;
  final Completer<void> _refresh = Completer<void>();

  @override
  Future<MusicStatsState> build() async => stats;

  @override
  Future<void> refreshStats() => _refresh.future;

  void completeRefresh() {
    if (!_refresh.isCompleted) {
      _refresh.complete();
    }
  }
}

class _FixedLanguageController extends AppLanguageController {
  _FixedLanguageController(this.language);

  final AppLanguage language;

  @override
  AppLanguage build() {
    return language;
  }
}

class _FixedSnapshotRecordingController extends SnapshotRecordingController {
  _FixedSnapshotRecordingController(this.enabled);

  final bool enabled;

  @override
  bool build() {
    return enabled;
  }
}

class _FixedSnapshotDetailedLoggingController
    extends SnapshotDetailedLoggingController {
  _FixedSnapshotDetailedLoggingController(this.enabled);

  final bool enabled;

  @override
  bool build() => enabled;
}

MusicStatsState _settingsDemoStats() {
  return MusicStatsState(
    authorizationStatus: MusicLibraryAuthorizationStatus.unsupported,
    overview: LibraryOverview.fromTracks([
      LibraryTrack(
        id: 'settings-demo-track',
        title: 'Settings Demo Track',
        artist: 'Demo Artist',
        albumTitle: 'Demo Album',
        playCount: 8,
        skipCount: 1,
        duration: const Duration(minutes: 3),
        isCloudItem: false,
      ),
    ], isDemo: true),
    snapshotHistory: SnapshotHistory.empty,
    snapshotRecordingEnabled: true,
  );
}

MusicStatsState _trendStats({required DateTime lastPlayedAt}) {
  final now = DateTime.now();
  final track = LibraryTrack(
    id: 'trend-range-track',
    title: 'Trend Range Song',
    artist: 'Test Artist',
    albumTitle: 'Test Album',
    duration: const Duration(minutes: 3),
    playCount: 10,
    skipCount: 0,
    lastPlayedAt: lastPlayedAt,
    isCloudItem: false,
  );
  final previousCapturedAt = now.subtract(const Duration(days: 1));
  return MusicStatsState(
    authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
    overview: LibraryOverview.fromTracks([track], isDemo: false),
    snapshotHistory: SnapshotHistory.empty.withSnapshot(
      DailyLibrarySnapshot.fromOverview(
        LibraryOverview.fromTracks([track], isDemo: false),
        capturedAt: previousCapturedAt,
      ),
    ),
  );
}
