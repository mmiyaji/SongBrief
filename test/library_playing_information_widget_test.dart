import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songbrief/src/app.dart';
import 'package:songbrief/src/domain/music_stats_state.dart';
import 'package:songbrief/src/features/home/home_controller.dart';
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
