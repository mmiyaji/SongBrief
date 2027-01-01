import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songbrief/src/app.dart';
import 'package:songbrief/src/domain/library_overview.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/library_track.dart';
import 'package:songbrief/src/domain/music_library_authorization.dart';
import 'package:songbrief/src/domain/music_stats_state.dart';
import 'package:songbrief/src/features/home/counted_listening_provider.dart';
import 'package:songbrief/src/features/home/home_controller.dart';
import 'package:songbrief/src/settings/app_preferences.dart';

void main() {
  testWidgets(
    'supplemental lifetime plays do not hide snapshot rankings or alter their deltas',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 1400);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final nativeBefore = _track('native', 'Library song', 10);
      final nativeAfter = _track('native', 'Library song', 12);
      final outside = _track(
        'outside',
        'Supplemental song',
        100,
        artist: 'Outside artist',
      );
      final otherTracks = [
        for (var i = 1; i <= 6; i++) _track('mover-$i', 'Mover $i', 4),
      ];
      final before = LibraryOverview.fromTracks([
        nativeBefore,
        ...otherTracks,
      ], isDemo: false);
      final after = LibraryOverview.fromTracks([
        nativeAfter,
        for (final track in otherTracks) track.copyWith(playCount: 5),
      ], isDemo: false);
      final now = DateTime.now();
      final past = DateTime(now.year, now.month - 1);
      final history = SnapshotHistory.empty
          .withSnapshot(
            DailyLibrarySnapshot.fromOverview(
              before,
              capturedAt: DateTime(past.year, past.month, 5, 12),
            ),
          )
          .withSnapshot(
            DailyLibrarySnapshot.fromOverview(
              after,
              capturedAt: DateTime(past.year, past.month, 7, 12),
            ),
          );
      final state = MusicStatsState(
        authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
        overview: after,
        snapshotHistory: history,
      );
      _FixedStats.fixture = state;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appLanguageProvider.overrideWith(
              () => _FixedLanguageController(AppLanguage.english),
            ),
            homeSectionProvider.overrideWith(
              () => _FixedHomeSectionController(HomeSection.rankings),
            ),
            musicStatsControllerProvider.overrideWith(_FixedStats.new),
            trackArtworkProvider.overrideWith((ref, id) async => null),
            trackLyricsProvider.overrideWith((ref, id) async => null),
            countedOutsideTracksProvider.overrideWith((ref) => [outside]),
            countedListeningOverviewProvider.overrideWith(
              (ref) => LibraryOverview.fromTracks([
                ...after.tracks,
                outside,
              ], isDemo: false),
            ),
            supplementalUndatedTrackCountProvider.overrideWith((ref) => 0),
          ],
          child: const SongBriefApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Period rankings'), findsOneWidget);
      final previous = find.byKey(const ValueKey('calendar-ranking-previous'));
      await tester.ensureVisible(previous);
      await tester.tap(previous);
      await tester.pumpAndSettle();
      final heading = find.byKey(const ValueKey('calendar-ranking-heading'));
      final selectedLabel = tester
          .widget<Text>(
            find.descendant(of: heading, matching: find.byType(Text)).first,
          )
          .data;
      final container = ProviderScope.containerOf(tester.element(heading));
      container.read(startupOverviewProvider.notifier).publish(state);
      final controller =
          container.read(musicStatsControllerProvider.notifier) as _FixedStats;
      controller.beginPending();
      await tester.pump();
      expect(
        tester
            .widget<Text>(
              find.descendant(of: heading, matching: find.byType(Text)).first,
            )
            .data,
        selectedLabel,
      );
      expect(tester.widget<TextButton>(heading).onPressed, isNull);
      expect(tester.widget<IconButton>(previous).onPressed, isNull);
      controller.finishPending();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(
              find.descendant(of: heading, matching: find.byType(Text)).first,
            )
            .data,
        selectedLabel,
      );
      expect(find.text('Rising now'), findsOneWidget);
      expect(find.text('Rank changes'), findsOneWidget);
      expect(find.text('Library song'), findsWidgets);
      expect(
        find.descendant(
          of: find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_PeriodRankingSection',
          ),
          matching: find.text('2 plays'),
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'Includes at least 100 plays confirmed from history',
        ),
        findsNothing,
      );

      final explanation = find.textContaining(
        'Includes playback history outside your library.',
        findRichText: true,
      );
      expect(explanation, findsNothing);
      final rankingInfo = find.byKey(const ValueKey('ranking-info-button'));
      await tester.ensureVisible(rankingInfo);
      await tester.pumpAndSettle();
      await tester.tap(rankingInfo);
      await tester.pumpAndSettle();
      expect(explanation, findsOneWidget);

      final seeAll = find.text('See all 7 songs').first;
      await tester.ensureVisible(seeAll);
      await tester.pumpAndSettle();
      await tester.tap(seeAll);
      await tester.pumpAndSettle();
      final sheet = find.byType(BottomSheet);
      expect(
        find.descendant(of: sheet, matching: find.text('Period rankings')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Mover 6')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Supplemental song')),
        findsNothing,
      );
      await tester.tap(
        find.descendant(of: sheet, matching: find.text('Mover 6')),
      );
      await tester.pumpAndSettle();
      final plays = find.descendant(
        of: sheet.last,
        matching: find.text('Plays'),
      );
      await tester.ensureVisible(plays);
      await tester.pumpAndSettle();
      await tester.tap(plays);
      await tester.pumpAndSettle();
      final replayPage = find.byKey(const ValueKey('song-replay-page'));
      expect(replayPage, findsOneWidget);
      expect(
        find.descendant(of: replayPage, matching: find.text('Mover 6')),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      // Skip count keeps its ranking shortcut; Play count now opens replay history.
      final skips = find.descendant(
        of: sheet.last,
        matching: find.text('Skips'),
      );
      await tester.ensureVisible(skips);
      await tester.pumpAndSettle();
      await tester.tap(skips);
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(find.text('Top Songs'), findsOneWidget);

      final outsideSong = find.text('Supplemental song').first;
      await tester.ensureVisible(outsideSong);
      await tester.pumpAndSettle();
      await tester.tap(outsideSong);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: sheet, matching: find.text('At least 100')),
        findsOneWidget,
      );
      final supplementalReplay = find.descendant(
        of: sheet,
        matching: find.byKey(const ValueKey('song-replay-preview')),
      );
      expect(supplementalReplay, findsOneWidget);
      expect(
        find.descendant(
          of: supplementalReplay,
          matching: find.text('View all'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: supplementalReplay,
          matching: find.text('Supplemental song'),
        ),
        findsNothing,
      );
      Navigator.of(tester.element(sheet)).pop();
      await tester.pumpAndSettle();

      final artists = find.text('Artists').last;
      await tester.ensureVisible(artists);
      await tester.pumpAndSettle();
      await tester.tap(artists);
      await tester.pumpAndSettle();
      final artist = find.text('Outside artist').first;
      await tester.ensureVisible(artist);
      await tester.pumpAndSettle();
      await tester.tap(artist);
      await tester.pumpAndSettle();
      final rows = find.byWidgetPredicate(
        (widget) => widget.runtimeType.toString() == '_GroupTrackRow',
      );
      expect(
        find.descendant(of: rows, matching: find.text('Supplemental song')),
        findsOneWidget,
      );
    },
  );

  for (final section in [
    HomeSection.playing,
    HomeSection.library,
    HomeSection.settings,
  ]) {
    testWidgets('$section does not subscribe to counted overview', (
      tester,
    ) async {
      _FixedStats.fixture = _nativeStats;
      var reads = 0;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 1400);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appLanguageProvider.overrideWith(
              () => _FixedLanguageController(AppLanguage.english),
            ),
            homeSectionProvider.overrideWith(
              () => _FixedHomeSectionController(section),
            ),
            musicStatsControllerProvider.overrideWith(_FixedStats.new),
            countedListeningOverviewProvider.overrideWith((ref) {
              reads++;
              return LibraryOverview.empty(isDemo: false);
            }),
          ],
          child: const SongBriefApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(reads, 0);
    });
  }

  testWidgets(
    'leaving rankings stops counted overview updates after supplemental changes',
    (tester) async {
      _FixedStats.fixture = _nativeStats;
      final reads = _ReadCounter();
      final container = ProviderContainer(
        overrides: [
          appLanguageProvider.overrideWith(
            () => _FixedLanguageController(AppLanguage.english),
          ),
          trackLyricsProvider.overrideWith((ref, trackId) async => null),
          trackArtworkProvider.overrideWith((ref, trackId) async => null),
          musicStatsControllerProvider.overrideWith(_FixedStats.new),
          homeSectionProvider.overrideWith(
            () => _FixedHomeSectionController(HomeSection.playing),
          ),
          _supplementalRevisionProvider.overrideWith(
            _SupplementalRevisionController.new,
          ),
          countedListeningOverviewProvider.overrideWith((ref) {
            ref.watch(_supplementalRevisionProvider);
            reads.value++;
            return _nativeOverview;
          }),
        ],
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 1400);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SongBriefApp(),
        ),
      );
      await container.read(musicStatsControllerProvider.future);
      await tester.pumpAndSettle();

      container
          .read(homeSectionProvider.notifier)
          .setSection(HomeSection.rankings);
      await tester.pumpAndSettle();
      expect(reads.value, greaterThan(0));

      container
          .read(homeSectionProvider.notifier)
          .setSection(HomeSection.playing);
      await tester.pumpAndSettle();
      final readsAfterLeavingRankings = reads.value;
      container.read(_supplementalRevisionProvider.notifier).advance();
      await tester.pumpAndSettle();

      expect(reads.value, readsAfterLeavingRankings);
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(seconds: 3));
    },
  );
}

LibraryTrack _track(
  String id,
  String title,
  int plays, {
  String artist = 'Artist',
}) => LibraryTrack(
  id: id,
  title: title,
  artist: artist,
  albumTitle: 'Album',
  duration: const Duration(minutes: 3),
  playCount: plays,
  skipCount: 0,
  isCloudItem: false,
);

class _FixedStats extends MusicStatsController {
  @override
  Future<MusicStatsState> build() async => fixture;

  static MusicStatsState fixture = _nativeStats;

  void beginPending() => state = const AsyncLoading<MusicStatsState>();
  void finishPending() => state = AsyncData(fixture);
}

final _supplementalRevisionProvider =
    NotifierProvider<_SupplementalRevisionController, int>(
      _SupplementalRevisionController.new,
    );
final _nativeOverview = LibraryOverview.fromTracks([
  _track('native', 'Library song', 12),
], isDemo: false);
final _nativeStats = MusicStatsState(
  authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
  overview: _nativeOverview,
  snapshotHistory: SnapshotHistory.empty,
);

class _ReadCounter {
  int value = 0;
}

class _SupplementalRevisionController extends Notifier<int> {
  @override
  int build() => 0;

  void advance() => state++;
}

class _FixedLanguageController extends AppLanguageController {
  _FixedLanguageController(this.language);
  final AppLanguage language;

  @override
  AppLanguage build() => language;
}

class _FixedHomeSectionController extends HomeSectionController {
  _FixedHomeSectionController(this.section);
  final HomeSection section;

  @override
  HomeSection build() => section;
}
