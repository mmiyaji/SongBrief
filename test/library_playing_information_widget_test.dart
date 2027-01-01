import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songbrief/src/app.dart';
import 'package:songbrief/src/domain/music_stats_state.dart';
import 'package:songbrief/src/features/home/home_controller.dart';
import 'package:songbrief/src/features/home/widgets/glass_surface.dart';
import 'package:songbrief/src/settings/app_preferences.dart';
import 'package:songbrief/src/settings/snapshot_preferences.dart';

import '../tool/fixtures/store_demo.dart';

void main() {
  testWidgets('Now Playing shows one transport when the hero is in view', (
    tester,
  ) async {
    final playback = _Playback();
    final container = await _pumpAt(
      tester,
      const Size(430, 932),
      AppLanguage.english,
      playback: playback,
    );
    final mini = find.byKey(const ValueKey('mini-player'));
    final hero = find.byKey(const ValueKey('hero-transport-controls'));
    final miniNext = find.descendant(
      of: mini,
      matching: find.byTooltip('Next'),
    );
    final heroNext = find.descendant(
      of: hero,
      matching: find.byTooltip('Next'),
    );
    final details = find.descendant(
      of: mini,
      matching: find.byTooltip('Show current track details'),
    );
    final chrome = find.byKey(const ValueKey('mobile-playback-chrome'));
    final miniTitle = find.descendant(
      of: mini,
      matching: find.byWidgetPredicate(
        (widget) => widget is Text && widget.maxLines == 1,
      ),
    );
    expect(miniTitle, findsOneWidget);
    final originalMini = tester.getRect(mini);
    final originalChrome = tester.getRect(chrome);
    final originalTitle = tester.getRect(miniTitle);
    expect(heroNext.hitTestable(), findsOneWidget);
    expect(miniNext, findsNothing);
    expect(details.hitTestable(), findsOneWidget);
    await tester.tap(heroNext);
    expect(playback.nextCalls, 1);

    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -700),
    );
    await tester.pumpAndSettle();
    expect(miniNext.hitTestable(), findsOneWidget);
    expect(tester.getRect(mini), originalMini);
    expect(tester.getRect(chrome), originalChrome);
    expect(tester.getRect(miniTitle), originalTitle);
    await tester.tap(miniNext);
    expect(playback.nextCalls, 2);
    expect(details.hitTestable(), findsOneWidget);

    tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(0);
    await tester.pumpAndSettle();
    expect(heroNext.hitTestable(), findsOneWidget);
    expect(miniNext, findsNothing);

    container
        .read(homeSectionProvider.notifier)
        .setSection(HomeSection.library);
    await tester.pumpAndSettle();
    expect(miniNext.hitTestable(), findsOneWidget);
    expect(details.hitTestable(), findsOneWidget);
    container
        .read(homeSectionProvider.notifier)
        .setSection(HomeSection.playing);
    await tester.pumpAndSettle();
    expect(heroNext.hitTestable(), findsOneWidget);
    expect(miniNext, findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final variant in [
    (const Size(390, 844), AppLanguage.english, 1.0),
    (const Size(430, 932), AppLanguage.english, 1.4),
    (const Size(320, 690), AppLanguage.japanese, 2.0),
    (const Size(390, 844), AppLanguage.german, 2.0),
  ]) {
    testWidgets(
      'playback chrome scroll geometry is stable with safe area and scale ${variant.$3} ${variant.$2.name} ${variant.$1.width}',
      (tester) async {
        tester.view.padding = const FakeViewPadding(bottom: 34);
        tester.view.viewPadding = const FakeViewPadding(bottom: 34);
        tester.platformDispatcher.textScaleFactorTestValue = variant.$3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final playback = _Playback();
        await _pumpAt(tester, variant.$1, variant.$2, playback: playback);
        final mini = find.byKey(const ValueKey('mini-player'));
        final chrome = find.byKey(const ValueKey('mobile-playback-chrome'));
        final title = find.descendant(
          of: mini,
          matching: find.byWidgetPredicate((w) => w is Text && w.maxLines == 1),
        );
        final artwork = find.descendant(
          of: mini,
          matching: find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_MiniArtwork',
          ),
        );
        final nav = find.byType(NavigationBar);
        final initialMini = tester.getRect(mini);
        final initialChrome = tester.getRect(chrome);
        final initialTitle = tester.getRect(title);
        final initialArtwork = tester.getRect(artwork);
        final initialNav = tester.getRect(nav);
        final scroll = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position;
        void unchanged() {
          expect(tester.getRect(mini), initialMini);
          expect(tester.getRect(chrome), initialChrome);
          expect(tester.getRect(title), initialTitle);
          expect(tester.getRect(artwork), initialArtwork);
          expect(tester.getRect(nav), initialNav);
          expect(tester.takeException(), isNull);
        }

        // Real scroll offset changes in both directions, including frames
        // before and after the post-frame visibility update.
        for (final fraction in [0.1, 0.3, 0.6, 1.0, 0.5, 0.0]) {
          scroll.jumpTo(scroll.maxScrollExtent * fraction);
          await tester.pump();
          unchanged();
          await tester.pumpAndSettle();
          unchanged();
        }
        expect(initialChrome.bottom, variant.$1.height);
        expect(initialNav.bottom, lessThanOrEqualTo(variant.$1.height - 34));
        // Simulate the OS keyboard's changed safe-area padding. The keyboard
        // is not rendered by the widget harness, but its viewport inset is real.
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        tester.view.padding = FakeViewPadding.zero;
        await tester.pumpAndSettle();
        final keyboardMini = tester.getSize(mini);
        expect(keyboardMini, initialMini.size);
        expect(tester.takeException(), isNull);
        tester.view.viewInsets = FakeViewPadding.zero;
        tester.view.padding = const FakeViewPadding(bottom: 34);
        await tester.pumpAndSettle();
        unchanged();
      },
    );
  }

  testWidgets(
    'Library puts search directly below compact inventory and preserves browsing',
    (tester) async {
      final container = await _pumpAt(
        tester,
        const Size(430, 932),
        AppLanguage.english,
      );
      container
          .read(homeSectionProvider.notifier)
          .setSection(HomeSection.library);
      await tester.pumpAndSettle();
      final summary = find.byKey(const ValueKey('library-inventory-summary'));
      final search = find.byType(TextField).first;
      final summaryBounds = tester.getRect(summary);
      expect(summaryBounds.height, lessThan(62));
      expect(tester.getTopLeft(search).dy, greaterThan(summaryBounds.bottom));
      expect(tester.getTopLeft(search).dy, lessThan(280));
      expect(search.hitTestable(), findsOneWidget);
      await tester.enterText(search, 'Velvet Morning');
      await tester.pumpAndSettle();
      expect(
        find.textContaining(RegExp('1 songs matched', caseSensitive: false)),
        findsOneWidget,
      );
      final rows = find.byWidgetPredicate(
        (widget) => widget.runtimeType.toString() == '_LibraryTrackPanel',
      );
      expect(
        find.descendant(of: rows, matching: find.text('Velvet Morning')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: rows, matching: find.text('Subway Light')),
        findsNothing,
      );
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(RegExp('40 songs matched', caseSensitive: false)),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final language in [AppLanguage.german, AppLanguage.japanese]) {
    testWidgets(
      'keeps library and playing usable with large text: ${language.name}',
      (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final container = await _pumpAt(tester, const Size(320, 690), language);
        expect(find.byKey(const ValueKey('mini-player')), findsOneWidget);
        expect(tester.takeException(), isNull);
        container
            .read(homeSectionProvider.notifier)
            .setSection(HomeSection.library);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('library-inventory-summary')),
          findsOneWidget,
        );
        expect(find.byType(TextField), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
  final languages = AppLanguage.values
      .where((language) => language != AppLanguage.system)
      .toList();
  for (final entry in languages.asMap().entries) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'phone content has one gutter across tabs: ${entry.value.name} $scale',
        (tester) async {
          final width = [320.0, 375.0, 390.0, 430.0][entry.key % 4];
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          tester.view.viewPadding = const FakeViewPadding(bottom: 34);
          tester.view.padding = const FakeViewPadding(bottom: 34);
          final container = await _pumpAt(
            tester,
            Size(width, 932),
            entry.value,
          );
          for (final section in HomeSection.values) {
            container.read(homeSectionProvider.notifier).setSection(section);
            await tester.pumpAndSettle();
            final sliverPadding = tester
                .widget<SliverPadding>(find.byType(SliverPadding).first)
                .padding
                .resolve(TextDirection.ltr);
            expect(sliverPadding.left, 14, reason: section.name);
            expect(sliverPadding.right, 14, reason: section.name);
            final surfaces = find.byWidgetPredicate(
              (w) => w is GlassSurface && w.section,
            );
            for (final surface in surfaces.evaluate()) {
              final finder = find.byWidget(surface.widget);
              final childPadding = find
                  .descendant(of: finder, matching: find.byType(Padding))
                  .first;
              final inset = tester
                  .widget<Padding>(childPadding)
                  .padding
                  .resolve(TextDirection.ltr);
              expect(inset.horizontal, 0, reason: section.name);
            }
            final mini = tester.getRect(
              find.byKey(const ValueKey('mini-player')),
            );
            expect(mini.left, 20);
            expect(mini.right, width - 20);
            expect(
              tester.takeException(),
              isNull,
              reason: '${entry.value.name} ${section.name} $scale',
            );
          }
        },
      );
    }
  }
  testWidgets('tablet section spacing remains unchanged', (tester) async {
    final container = await _pumpAt(
      tester,
      const Size(1024, 768),
      AppLanguage.english,
    );
    container
        .read(homeSectionProvider.notifier)
        .setSection(HomeSection.rankings);
    await tester.pumpAndSettle();
    final sliver = tester
        .widget<SliverPadding>(find.byType(SliverPadding).first)
        .padding
        .resolve(TextDirection.ltr);
    expect(sliver.left, 24);
    expect(sliver.right, 28);
    final surface = find
        .byWidgetPredicate((w) => w is GlassSurface && w.section)
        .first;
    final pad = tester.widget<Padding>(
      find.descendant(of: surface, matching: find.byType(Padding)).first,
    );
    expect(pad.padding.resolve(TextDirection.ltr).horizontal, 36);
    expect(tester.takeException(), isNull);
  });
}

Future<ProviderContainer> _pumpAt(
  WidgetTester tester,
  Size size,
  AppLanguage language, {
  _Playback? playback,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final stats = websiteDemoState();
  final container = ProviderContainer(
    overrides: [
      appLanguageProvider.overrideWith(() => _Language(language)),
      snapshotRecordingProvider.overrideWith(_Snapshot.new),
      musicStatsControllerProvider.overrideWith(() => _Stats(stats)),
      if (playback != null)
        playbackControllerProvider.overrideWith(() => playback),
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

class _Language extends AppLanguageController {
  _Language(this.language);
  final AppLanguage language;
  @override
  AppLanguage build() => language;
}

class _Snapshot extends SnapshotRecordingController {
  @override
  bool build() => true;
}

class _Stats extends MusicStatsController {
  _Stats(this.stats);
  final MusicStatsState stats;
  @override
  Future<MusicStatsState> build() async => stats;
}

class _Playback extends PlaybackController {
  int nextCalls = 0;
  @override
  PlaybackState build() => const PlaybackState();
  @override
  Future<void> skipToNext() async {
    nextCalls++;
  }
}
