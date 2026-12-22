import 'package:material_ui/material_ui.dart';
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
import 'package:songbrief/src/features/home/counted_listening_provider.dart';
import 'package:songbrief/src/features/home/recent_listening_provider.dart';
import 'package:songbrief/src/settings/app_preferences.dart';
import 'package:songbrief/src/settings/music_data_preferences_storage.dart';

void main() {
  testWidgets(
    'Library same-id outside releases retain date/count identity through details and purge',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      const rawId = 'now-playing:Twin|Artist';
      LibraryTrack release(String album, String store, int count) =>
          LibraryTrack(
            id: rawId,
            title: 'Twin',
            artist: 'Artist',
            albumTitle: album,
            appleMusicStoreId: store,
            duration: const Duration(minutes: 3),
            playCount: count,
            skipCount: 0,
            isCloudItem: true,
            lastPlayedAt: DateTime(2026, 10, 30, count),
          );
      final releases = [
        release('Album A', '123', 1),
        release('Album B', '456', 3),
      ];
      final native = _track(
        'stable-native',
        'Library song',
        plays: 7,
        skips: 1,
      );
      final stats = MusicStatsState(
        authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
        overview: LibraryOverview.fromTracks([native], isDemo: false),
        snapshotHistory: SnapshotHistory.empty,
      );
      final container = ProviderContainer(
        overrides: [
          musicDataSharedPreferencesProvider.overrideWithValue(preferences),
          musicStatsControllerProvider.overrideWith(() => _FixedStats(stats)),
          countedOutsideTracksProvider.overrideWith(
            (ref) => ref.watch(_fixtureReleaseRows),
          ),
          trackArtworkProvider.overrideWith((ref, id) async => null),
          trackLyricsProvider.overrideWith((ref, id) async => null),
          appLanguageProvider.overrideWith(_English.new),
        ],
      );
      addTearDown(container.dispose);
      container.read(_fixtureReleaseRows.notifier).replace(releases);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SongBriefApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Library'));
      await tester.pumpAndSettle();
      expect(
        container.read(librarySupplementalTracksProvider).map((row) => row.id),
        [rawId, rawId],
      );
      final browsing = container.read(libraryBrowsingOverviewProvider);
      expect(
        browsing.tracks
            .where((row) => row.title == 'Twin')
            .map((row) => row.id)
            .toSet(),
        hasLength(2),
      );
      expect(browsing.trackById(native.id), same(native));
      final albums = <String>{};
      for (var i = 0; i < 2; i++) {
        final matches = find.text('Twin');
        expect(matches, findsNWidgets(2));
        await tester.tap(matches.at(i));
        await tester.pumpAndSettle();
        final detail = find.byType(BottomSheet);
        Finder inDetail(String name) =>
            find.descendant(of: detail, matching: find.text(name));
        if (inDetail('Album A').evaluate().isNotEmpty) {
          albums.add('Album A');
          expect(inDetail('At least 1'), findsOneWidget);
        } else {
          albums.add('Album B');
          expect(inDetail('Album B'), findsOneWidget);
          expect(inDetail('At least 3'), findsOneWidget);
        }
        expect(
          find.descendant(of: detail, matching: find.byTooltip('Play')),
          findsNothing,
        );
        if (i == 1) {
          container.read(_fixtureReleaseRows.notifier).replace([]);
          await tester.pumpAndSettle();
          expect(inDetail('At least 1'), findsNothing);
          expect(inDetail('At least 3'), findsNothing);
          expect(inDetail('Time unavailable'), findsOneWidget);
        }
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      expect(albums, {'Album A', 'Album B'});
    },
  );

  testWidgets(
    'library songs include supplemental history without native stats',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final native = _track('native', 'Gyakko', plays: 8, skips: 3);
      final outside = _track(
        'outside:stay-away',
        'STAY AWAY',
        plays: 3,
        skips: 0,
        at: DateTime(2026, 10, 30),
      ).copyWith(lastPlayedAtIsObservation: true);
      final nativeOverview = LibraryOverview.fromTracks([
        native,
      ], isDemo: false);
      final stats = MusicStatsState(
        authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
        overview: nativeOverview,
        snapshotHistory: SnapshotHistory.empty,
      );
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          musicDataSharedPreferencesProvider.overrideWithValue(preferences),
          musicStatsControllerProvider.overrideWith(() => _FixedStats(stats)),
          librarySupplementalTracksProvider.overrideWithValue([outside]),
          trackArtworkProvider.overrideWith((ref, id) async => null),
          trackLyricsProvider.overrideWith((ref, id) async => null),
          appLanguageProvider.overrideWith(_English.new),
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
      await tester.tap(find.text('Library'));
      await tester.pumpAndSettle();

      final rows = find.byWidgetPredicate(
        (widget) => widget.runtimeType.toString() == '_LibraryTrackRow',
      );
      expect(rows, findsNWidgets(2));
      expect(find.text('Gyakko'), findsAtLeastNWidgets(1));
      expect(find.text('STAY AWAY'), findsAtLeastNWidgets(1));
      expect(
        find.textContaining('Confirmed from history: at least 3'),
        findsOneWidget,
      );
      expect(
        find.textContaining('outside-library history tracks'),
        findsNothing,
      );
      final supplementalRow = find.ancestor(
        of: find.text('STAY AWAY').first,
        matching: rows,
      );
      expect(
        find.descendant(
          of: supplementalRow,
          matching: find.byTooltip('Open or search in Apple Music'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: supplementalRow, matching: find.byTooltip('Play')),
        findsNothing,
      );
      expect(container.read(libraryRecentOverviewProvider).totalPlayCount, 8);
      expect(container.read(libraryRecentOverviewProvider).totalSkipCount, 3);

      await tester.enterText(find.byType(TextField).first, 'STAY');
      await tester.pumpAndSettle();
      expect(rows, findsOneWidget);
      expect(find.text('STAY AWAY'), findsAtLeastNWidgets(1));
      expect(
        find.descendant(of: rows, matching: find.text('Gyakko')),
        findsNothing,
      );

      await tester.tap(
        find.descendant(of: rows, matching: find.text('STAY AWAY')),
      );
      await tester.pumpAndSettle();
      final sheet = find.byType(BottomSheet);
      Finder inDetails(Finder content) =>
          find.descendant(of: sheet, matching: content);
      expect(inDetails(find.text('STAY AWAY')), findsOneWidget);
      expect(
        inDetails(find.text('Plays confirmed from history')),
        findsOneWidget,
      );
      expect(inDetails(find.text('At least 3')), findsOneWidget);
      expect(inDetails(find.text('Not tracked')), findsOneWidget);
      expect(inDetails(find.text('Last confirmed')), findsOneWidget);
      expect(inDetails(find.text('Search in Apple Music')), findsOneWidget);
      expect(inDetails(find.byTooltip('Play')), findsNothing);
    },
  );
}

LibraryTrack _track(
  String id,
  String title, {
  required int plays,
  required int skips,
  DateTime? at,
}) => LibraryTrack(
  id: id,
  title: title,
  artist: 'Artist',
  albumTitle: 'Album',
  duration: const Duration(minutes: 3),
  playCount: plays,
  skipCount: skips,
  isCloudItem: false,
  lastPlayedAt: at,
);

class _FixedStats extends MusicStatsController {
  _FixedStats(this.stats);
  final MusicStatsState stats;
  @override
  Future<MusicStatsState> build() async => stats;
}

class _English extends AppLanguageController {
  @override
  AppLanguage build() => AppLanguage.english;
}

final _fixtureReleaseRows =
    NotifierProvider<_FixtureReleaseRows, List<LibraryTrack>>(
      _FixtureReleaseRows.new,
    );

class _FixtureReleaseRows extends Notifier<List<LibraryTrack>> {
  @override
  List<LibraryTrack> build() => const [];
  void replace(List<LibraryTrack> rows) => state = rows;
}
