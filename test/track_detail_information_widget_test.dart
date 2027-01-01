import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songbrief/src/app.dart';
import 'package:songbrief/src/domain/library_overview.dart';
import 'package:songbrief/src/domain/library_track.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/music_library_authorization.dart';
import 'package:songbrief/src/domain/music_stats_state.dart';
import 'package:songbrief/src/domain/supplemental_listening_history.dart';
import 'package:songbrief/src/features/home/home_controller.dart';
import 'package:songbrief/src/features/home/supplemental_history_controller.dart';
import 'package:songbrief/src/settings/app_preferences.dart';
import 'package:songbrief/src/theme/app_theme.dart';

const _song = LibraryTrack(
  id: 'detail-information-fixture',
  title: 'Skyline Echo',
  artist: 'Aoi',
  albumTitle: 'Evening sessions with a long descriptive album title',
  albumArtist: 'Aoi and Friends',
  genre: 'Indie Pop',
  duration: Duration(minutes: 3, seconds: 4),
  playCount: 662,
  skipCount: 3,
  isCloudItem: false,
  appleMusicStoreId: '123456789',
  playlistNames: ['Night drive'],
);

void main() {
  for (final (
        language,
        size,
        scale,
        brightness,
        detailTooltip,
        title,
        plays,
        skips,
        viewAll,
        month,
      )
      in [
        (
          AppLanguage.english,
          const Size(390, 844),
          1.0,
          SongBriefThemeBrightness.light,
          'Show current track details',
          'Song information',
          'Plays',
          'Skips',
          'View all',
          'Month',
        ),
        (
          AppLanguage.german,
          const Size(320, 690),
          2.0,
          SongBriefThemeBrightness.dark,
          'Aktuelle Titeldetails anzeigen',
          'Titelinformationen',
          'Wiedergaben',
          'Übersprungen',
          'Alle anzeigen',
          'Monat',
        ),
      ]) {
    testWidgets(
      'Compact track detail and replay navigation: ${language.name}',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final playback = _Playback();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appLanguageProvider.overrideWith(() => _Language(language)),
              themeBrightnessProvider.overrideWith(
                () => _Brightness(brightness),
              ),
              musicStatsControllerProvider.overrideWith(_Stats.new),
              playbackControllerProvider.overrideWith(() => playback),
              supplementalHistoryProvider.overrideWith(_Ledger.new),
              trackArtworkProvider.overrideWith((ref, id) async => null),
              trackLyricsProvider.overrideWith(
                (ref, id) async => 'Fixture lyrics',
              ),
            ],
            child: const SongBriefApp(),
          ),
        );
        await tester.pumpAndSettle();
        final mini = find.byKey(const ValueKey('mini-player'));
        final showDetails = find.descendant(
          of: mini,
          matching: find.byTooltip(detailTooltip),
        );
        expect(showDetails.hitTestable(), findsOneWidget);
        await tester.tap(showDetails);
        await tester.pumpAndSettle();
        final sheet = find.byType(BottomSheet).last;
        Finder within(Finder target) =>
            find.descendant(of: sheet, matching: target);
        final artwork = within(
          find.byKey(const ValueKey('track-detail-artwork')),
        );
        final transport = within(
          find.byKey(const ValueKey('track-detail-transport')),
        );
        final info = within(find.text(title));
        expect(artwork, findsOneWidget);
        expect(tester.getSize(artwork).width, lessThanOrEqualTo(112));
        expect(transport, findsOneWidget);
        expect(
          tester.getTopLeft(within(find.text(plays))).dy,
          lessThan(tester.getTopLeft(info).dy),
        );
        expect(
          tester.getTopLeft(within(find.text(skips))).dy,
          lessThan(tester.getTopLeft(info).dy),
        );
        expect(within(find.text(_song.albumTitle)), findsOneWidget);
        expect(within(find.text(_song.albumArtist!)), findsOneWidget);
        expect(within(find.text(_song.genre!)), findsOneWidget);
        expect(within(find.text('Night drive')), findsOneWidget);
        expect(within(find.text('Fixture lyrics')), findsOneWidget);
        expect(tester.takeException(), isNull);

        final replay = within(
          find.byKey(const ValueKey('song-replay-preview')),
        );
        expect(
          find.descendant(of: replay, matching: find.byType(Card)),
          findsNothing,
        );
        final action = find.descendant(
          of: replay,
          matching: find.text(viewAll),
        );
        await tester.ensureVisible(action);
        await tester.pumpAndSettle();
        await tester.tap(action);
        await tester.pumpAndSettle();
        final page = find.byKey(const ValueKey('song-replay-page'));
        expect(page, findsOneWidget);
        final period = find.descendant(of: page, matching: find.text(month));
        if (period.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            period,
            180,
            scrollable: find
                .descendant(of: page, matching: find.byType(Scrollable))
                .first,
          );
        }
        await tester.ensureVisible(period);
        await tester.pumpAndSettle();
        await tester.tap(period);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}

class _Language extends AppLanguageController {
  _Language(this.language);
  final AppLanguage language;
  @override
  AppLanguage build() => language;
}

class _Brightness extends ThemeBrightnessController {
  _Brightness(this.brightness);
  final SongBriefThemeBrightness brightness;
  @override
  SongBriefThemeBrightness build() => brightness;
}

class _Stats extends MusicStatsController {
  @override
  Future<MusicStatsState> build() async => MusicStatsState(
    authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
    overview: LibraryOverview.fromTracks([_song], isDemo: false),
    snapshotHistory: SnapshotHistory.empty,
  );
}

class _Playback extends PlaybackController {
  @override
  PlaybackState build() => const PlaybackState(
    nowPlaying: _song,
    activeTrackId: 'detail-information-fixture',
    isPlaying: true,
  );
}

class _Ledger extends SupplementalHistoryController {
  @override
  bool get hasRestored => true;
  @override
  SupplementalListeningHistory build() =>
      const SupplementalListeningHistory.empty();
}
