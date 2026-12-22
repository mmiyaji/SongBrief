import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:songbrief/src/app.dart';
import 'package:songbrief/src/data/library_snapshot_repository.dart';
import 'package:songbrief/src/data/music_library_channel.dart';
import 'package:songbrief/src/data/music_stats_repository.dart';
import 'package:songbrief/src/domain/library_load_progress.dart';
import 'package:songbrief/src/domain/library_overview.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/library_track.dart';
import 'package:songbrief/src/domain/music_library_authorization.dart';
import 'package:songbrief/src/domain/music_stats_state.dart';
import 'package:songbrief/src/features/home/home_controller.dart';
import 'package:songbrief/src/settings/demo_library_preferences.dart';

void main() {
  testWidgets(
    'denied Music access opens iOS Settings instead of requesting again',
    (tester) async {
      final controller = _FixedStatsController(
        _emptyState(MusicLibraryAuthorizationStatus.denied),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            musicStatsControllerProvider.overrideWith(() => controller),
          ],
          child: const SongBriefApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Open Settings'), findsOneWidget);
      expect(find.text('Continue'), findsNothing);

      await tester.tap(find.text('Open Settings'));
      await tester.pump();

      expect(controller.openSettingsCalls, 1);
    },
  );

  testWidgets('restricted Music access does not show an unusable action', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          musicStatsControllerProvider.overrideWith(
            () => _FixedStatsController(
              _emptyState(MusicLibraryAuthorizationStatus.restricted),
            ),
          ),
        ],
        child: const SongBriefApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Music access is restricted on this device.'), findsOne);
    expect(find.text('Open Settings'), findsNothing);
    expect(find.text('Continue'), findsNothing);
  });

  testWidgets('load failure provides a working retry action', (tester) async {
    final controller = _FailingStatsController();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          musicStatsControllerProvider.overrideWith(() => controller),
        ],
        child: const SongBriefApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Could not load the music library.'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pump();

    expect(controller.refreshCalls, 1);
  });

  testWidgets('preference reload keeps rankings and scroll position', (
    tester,
  ) async {
    final loads = _RefreshLoads();
    final container = await _pumpRankings(tester, loads);
    final scroll = _rankingsScroll(tester);
    scroll.position.jumpTo(460);
    await tester.pumpAndSettle();
    final offset = scroll.position.pixels;
    expect(offset, greaterThan(0));
    final visibleTrack = find.text('Initial track 5');
    expect(visibleTrack, findsOneWidget);

    container.read(temporaryDemoLibraryProvider.notifier).setEnabled(true);
    await tester.pumpAndSettle();
    expect(container.read(musicStatsControllerProvider).isReloading, isTrue);
    expect(loads.count, 2);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(visibleTrack, findsOneWidget);
    expect(_rankingsScroll(tester), same(scroll));
    expect(scroll.position.pixels, offset);

    final refresh = container
        .read(musicStatsControllerProvider.notifier)
        .refreshStats();
    await tester.pumpAndSettle();
    expect(loads.count, 2);

    loads.pending.complete(_rankedState('Updated'));
    await tester.pumpAndSettle();
    await refresh;
    expect(find.text('Updated track 5'), findsOneWidget);
    expect(scroll.position.pixels, offset);
  });

  testWidgets('manual refresh failure leaves rankings visible', (tester) async {
    final loads = _RefreshLoads();
    final container = await _pumpRankings(tester, loads);
    final scroll = _rankingsScroll(tester);
    final track = find.text('Initial track 2');
    expect(track, findsOneWidget);

    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(container.read(statsRefreshInFlightProvider), isTrue);
    expect(track, findsOneWidget);

    loads.pending.completeError(StateError('refresh failed'));
    await tester.pumpAndSettle();
    expect(container.read(statsRefreshInFlightProvider), isFalse);
    expect(track, findsOneWidget);
    expect(_rankingsScroll(tester), same(scroll));
    expect(find.text('Could not refresh the music library.'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

Future<ProviderContainer> _pumpRankings(
  WidgetTester tester,
  _RefreshLoads loads,
) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        musicStatsRepositoryProvider.overrideWith((ref) {
          ref.watch(temporaryDemoLibraryProvider);
          return _RefreshRepository(loads);
        }),
      ],
      child: const SongBriefApp(),
    ),
  );
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(
    tester.element(find.byType(NavigationBar)),
  );
  container.read(homeSectionProvider.notifier).setSection(HomeSection.rankings);
  await tester.pumpAndSettle();
  return container;
}

ScrollableState _rankingsScroll(WidgetTester tester) => tester.state(
  find
      .descendant(
        of: find.byKey(const PageStorageKey(HomeSection.rankings)),
        matching: find.byType(Scrollable),
      )
      .first,
);

MusicStatsState _rankedState(String label) => MusicStatsState(
  authorizationStatus: MusicLibraryAuthorizationStatus.unsupported,
  overview: LibraryOverview.fromTracks([
    for (var i = 1; i <= 12; i++)
      LibraryTrack(
        id: '$i',
        title: '$label track $i',
        artist: 'Sample artist',
        albumTitle: 'Sample album',
        duration: const Duration(minutes: 3),
        playCount: 20 - i,
        skipCount: 0,
        isCloudItem: false,
      ),
  ], isDemo: true),
  snapshotHistory: SnapshotHistory.empty,
);

class _RefreshLoads {
  var count = 0;
  final pending = Completer<MusicStatsState>();
}

class _RefreshRepository extends MusicStatsRepository {
  _RefreshRepository(this.loads)
    : super(const PlatformMusicLibraryClient(), LibrarySnapshotRepository());

  final _RefreshLoads loads;

  @override
  Future<MusicStatsState> load({
    bool requestAccess = false,
    LibraryLoadProgressCallback? onProgress,
    void Function(MusicStatsState state)? onOverviewReady,
  }) async =>
      ++loads.count == 1 ? _rankedState('Initial') : loads.pending.future;
}

MusicStatsState _emptyState(MusicLibraryAuthorizationStatus status) {
  return MusicStatsState(
    authorizationStatus: status,
    overview: LibraryOverview.empty(isDemo: false),
    snapshotHistory: SnapshotHistory.empty,
  );
}

class _FixedStatsController extends MusicStatsController {
  _FixedStatsController(this.value);

  final MusicStatsState value;
  int openSettingsCalls = 0;

  @override
  Future<MusicStatsState> build() async => value;

  @override
  Future<bool> openMusicSettings() async {
    openSettingsCalls += 1;
    return true;
  }
}

class _FailingStatsController extends MusicStatsController {
  int refreshCalls = 0;

  @override
  Future<MusicStatsState> build() => Future.error(StateError('load failed'));

  @override
  Future<void> refreshStats() async {
    refreshCalls += 1;
  }
}
