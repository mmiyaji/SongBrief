import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songbrief/src/app.dart';
import 'package:songbrief/src/domain/music_stats_state.dart';
import 'package:songbrief/src/features/home/home_controller.dart';
import 'package:songbrief/src/settings/app_preferences.dart';
import 'package:songbrief/src/settings/snapshot_preferences.dart';
import 'package:songbrief/src/theme/app_theme.dart';

import '../tool/fixtures/store_demo.dart';

void main() {
  for (final language in AppLanguage.values.where(
    (l) => l != AppLanguage.system,
  )) {
    for (final variant in [
      (const Size(390, 844), 1.0, SongBriefThemeBrightness.light),
      (const Size(390, 844), 1.0, SongBriefThemeBrightness.dark),
      (const Size(320, 690), 2.0, SongBriefThemeBrightness.dark),
    ]) {
      testWidgets(
        'compact playback chrome ${language.name} ${variant.$1.width} ${variant.$2} ${variant.$3.name}',
        (tester) async {
          SharedPreferences.setMockInitialValues({});
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = variant.$1;
          tester.view.padding = const FakeViewPadding(bottom: 34);
          tester.view.viewPadding = const FakeViewPadding(bottom: 34);
          tester.platformDispatcher.textScaleFactorTestValue = variant.$2;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final stats = websiteDemoState();
          final container = ProviderContainer(
            overrides: [
              homeSectionProvider.overrideWith(_Overview.new),
              appLanguageProvider.overrideWith(() => _Language(language)),
              themeBrightnessProvider.overrideWith(
                () => _Brightness(variant.$3),
              ),
              snapshotCloudSyncProvider.overrideWith(_Local.new),
              musicStatsControllerProvider.overrideWith(() => _Stats(stats)),
              playbackControllerProvider.overrideWith(() => _Playing(stats)),
              trackArtworkProvider.overrideWith((ref, id) async => null),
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
          final nav = find.byType(NavigationBar);
          final chrome = find.ancestor(
            of: nav,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is ClipRRect && w.borderRadius == BorderRadius.circular(16),
            ),
          );
          final mini = find.byKey(const ValueKey('mini-player'));
          expect(nav, findsOneWidget);
          expect(chrome, findsOneWidget);
          expect(mini, findsOneWidget);
          expect(
            tester.widget<NavigationBar>(nav).selectedIndex,
            HomeSection.overview.index,
          );
          expect(
            tester.widget<NavigationBar>(nav).indicatorShape,
            const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(9)),
            ),
          );
          expect(tester.getSize(nav).height, 72);
          final bounds = tester.getRect(chrome);
          expect(bounds.left, 16);
          expect(bounds.right, variant.$1.width - 16);
          expect(bounds.bottom, variant.$1.height - 34 - 10);
          final decoration =
              tester.widget<DecoratedBox>(mini).decoration as BoxDecoration;
          expect(decoration.borderRadius, BorderRadius.circular(10));
          expect(decoration.border, isNull);
          final controls = find.descendant(
            of: mini,
            matching: find.byType(IconButton),
          );
          expect(controls, findsNWidgets(2));
          for (final el in controls.evaluate()) {
            final finder = find.byWidget(el.widget);
            expect(tester.getSize(finder).width, greaterThanOrEqualTo(44));
            expect(tester.getSize(finder).height, greaterThanOrEqualTo(44));
            expect(finder.hitTestable(), findsOneWidget);
          }
          final detail = find.descendant(
            of: mini,
            matching: find.byType(InkWell),
          );
          expect(tester.getSize(detail.first).height, greaterThanOrEqualTo(44));
          expect(detail.first.hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
  testWidgets('tablet still uses the navigation rail, not mobile chrome', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1366, 1024);
    addTearDown(tester.view.reset);
    final stats = websiteDemoState();
    final container = ProviderContainer(
      overrides: [
        homeSectionProvider.overrideWith(_Overview.new),
        musicStatsControllerProvider.overrideWith(() => _Stats(stats)),
        playbackControllerProvider.overrideWith(() => _Playing(stats)),
        snapshotCloudSyncProvider.overrideWith(_Local.new),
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
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byKey(const ValueKey('mobile-playback-chrome')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

class _Overview extends HomeSectionController {
  @override
  HomeSection build() => HomeSection.overview;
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

class _Local extends SnapshotCloudSyncController {
  @override
  bool build() => false;
}

class _Stats extends MusicStatsController {
  _Stats(this.value);
  final MusicStatsState value;
  @override
  Future<MusicStatsState> build() async => value;
}

class _Playing extends PlaybackController {
  _Playing(this.stats);
  final MusicStatsState stats;
  @override
  PlaybackState build() => PlaybackState(
    activeTrackId: stats.overview.tracks.first.id,
    nowPlaying: stats.overview.tracks.first,
    isPlaying: true,
  );
}
