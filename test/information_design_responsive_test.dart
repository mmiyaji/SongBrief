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
  for (final language in [
    AppLanguage.german,
    AppLanguage.spanish,
    AppLanguage.french,
    AppLanguage.portugueseBrazil,
  ]) {
    testWidgets(
      'long locale navigation and library choices stay reachable: ${language.name}',
      (tester) async {
        final container = await _pump(
          tester,
          language,
          HomeSection.overview,
          const Size(390, 844),
        );
        final nav = tester.widget<NavigationBar>(find.byType(NavigationBar));
        final destinations = nav.destinations.cast<NavigationDestination>();
        expect(destinations.length, 5);
        expect(destinations.any((d) => d.label != d.tooltip), isTrue);
        for (final d in destinations) {
          expect(d.tooltip, isNotEmpty);
          expect(d.label, isNotEmpty);
          if (d.label != d.tooltip) {
            expect(d.icon, isA<Semantics>());
            expect((d.icon as Semantics).properties.label, d.tooltip);
          }
        }
        container
            .read(homeSectionProvider.notifier)
            .setSection(HomeSection.library);
        await tester.pumpAndSettle();
        final chips = find.byType(ChoiceChip);
        expect(chips, findsNWidgets(5));
        final last = chips.last;
        await Scrollable.ensureVisible(tester.element(last), alignment: .2);
        await tester.pumpAndSettle();
        expect(last.hitTestable(), findsOneWidget);
        await tester.tap(last);
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(last).selected, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'smart lists use natural rows and preserve zero/nonzero affordance',
    (tester) async {
      await _pump(
        tester,
        AppLanguage.japanese,
        HomeSection.overview,
        const Size(390, 844),
      );
      final first = find.byKey(const ValueKey('overview-smart-list-0'));
      await tester.scrollUntilVisible(
        first,
        340,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 40,
      );
      await Scrollable.ensureVisible(tester.element(first), alignment: .15);
      await tester.pumpAndSettle();
      expect(tester.getSize(first).height, lessThan(124));
      expect(
        find.descendant(of: first, matching: find.text('該当する曲はありません')),
        findsOneWidget,
      );
      final last = find.byKey(const ValueKey('overview-smart-list-3'));
      await tester.scrollUntilVisible(
        last,
        200,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 30,
      );
      await Scrollable.ensureVisible(tester.element(last), alignment: .15);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: last, matching: find.byType(InkWell)),
        findsOneWidget,
      );
      expect(last.hitTestable(), findsOneWidget);
      await tester.tap(last);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  for (final language in [
    AppLanguage.french,
    AppLanguage.german,
    AppLanguage.portugueseBrazil,
  ]) {
    testWidgets(
      'long settings support expansion reachable above playback bar: ${language.name}',
      (tester) async {
        await _pump(
          tester,
          language,
          HomeSection.settings,
          const Size(390, 844),
          safeBottom: true,
        );
        final about = find.byKey(const ValueKey('settings-category-about'));
        await Scrollable.ensureVisible(tester.element(about), alignment: .1);
        await tester.pumpAndSettle();
        await tester.tap(about);
        await tester.pumpAndSettle();
        final support = find.byKey(
          const PageStorageKey<String>('snapshot-support-logs-expansion'),
        );
        expect(support, findsOneWidget);
        await Scrollable.ensureVisible(tester.element(support), alignment: .15);
        await tester.pumpAndSettle();
        final chrome = find.byKey(const ValueKey('mobile-playback-chrome'));
        expect(
          tester.getRect(support).center.dy,
          lessThan(tester.getTopLeft(chrome).dy),
        );
        expect(support.hitTestable(), findsOneWidget);
        await tester.tap(support);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  AppLanguage language,
  HomeSection section,
  Size size, {
  bool safeBottom = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  if (safeBottom) {
    tester.view.padding = const FakeViewPadding(bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(bottom: 34);
  }
  addTearDown(tester.view.reset);
  final stats = websiteDemoState();
  final container = ProviderContainer(
    overrides: [
      homeSectionProvider.overrideWith(() => _Section(section)),
      appLanguageProvider.overrideWith(() => _Language(language)),
      themeBrightnessProvider.overrideWith(_Dark.new),
      snapshotCloudSyncProvider.overrideWith(_Local.new),
      musicStatsControllerProvider.overrideWith(() => _Stats(stats)),
      playbackControllerProvider.overrideWith(() => _Playback(stats)),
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
  return container;
}

class _Section extends HomeSectionController {
  _Section(this.value);
  final HomeSection value;
  @override
  HomeSection build() => value;
}

class _Language extends AppLanguageController {
  _Language(this.value);
  final AppLanguage value;
  @override
  AppLanguage build() => value;
}

class _Dark extends ThemeBrightnessController {
  @override
  SongBriefThemeBrightness build() => SongBriefThemeBrightness.dark;
}

class _Local extends SnapshotCloudSyncController {
  @override
  bool build() => false;
}

class _Stats extends MusicStatsController {
  _Stats(this.stats);
  final MusicStatsState stats;
  @override
  Future<MusicStatsState> build() async => stats;
}

class _Playback extends PlaybackController {
  _Playback(this.stats);
  final MusicStatsState stats;
  @override
  PlaybackState build() => PlaybackState(
    activeTrackId: stats.overview.tracks.first.id,
    nowPlaying: stats.overview.tracks.first,
    isPlaying: true,
  );
}
