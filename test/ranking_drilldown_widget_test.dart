import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songbrief/src/app.dart';
import 'package:songbrief/src/features/home/home_controller.dart';
import 'package:songbrief/src/settings/app_preferences.dart';

void main() {
  testWidgets(
    'shows calendar ranking before the existing all-time and extension views',
    (tester) async {
      await _pumpRankings(tester);
      await tester.pumpAndSettle();

      expect(find.text('Top Songs'), findsOneWidget);
      expect(find.text('More rankings'), findsOneWidget);
      expect(find.text('Period rankings'), findsOneWidget);
      expect(find.text('Rising now'), findsOneWidget);
      expect(find.text('Rediscovery'), findsOneWidget);
      expect(find.text('Rank changes'), findsOneWidget);

      final heading = find.byKey(const ValueKey('calendar-ranking-heading'));
      expect(heading, findsOneWidget);
      final unit = find.byKey(const ValueKey('calendar-ranking-unit'));
      await tester.tap(find.descendant(of: unit, matching: find.text('Year')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: unit, matching: find.text('Month')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<IconButton>(
              find.byKey(const ValueKey('calendar-ranking-next')),
            )
            .onPressed,
        isNull,
      );
    },
  );

  testWidgets('one tap reaches the all-time ranking from the calendar header', (
    tester,
  ) async {
    await _pumpRankings(tester);
    tester.view.physicalSize = const Size(320, 640);
    await tester.pumpAndSettle();
    final jump = find.byKey(const ValueKey('all-time-ranking-jump'));
    final heading = find.byKey(const ValueKey('all-time-ranking-heading'));
    expect(jump.hitTestable(), findsOneWidget);
    await tester.tap(jump);
    await tester.pumpAndSettle();
    expect(heading.hitTestable(), findsOneWidget);
    expect(find.text('Top Songs').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opens artist ranking entries as artist song groups', (
    tester,
  ) async {
    await _pumpRankings(tester);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Artists').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Artists').last);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Nami Arata').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nami Arata').last);
    await tester.pumpAndSettle();

    expect(find.textContaining('Artist songs'), findsOneWidget);
    expect(find.text('Show position in ranking'), findsOneWidget);
    expect(find.text('Skyline Echo'), findsWidgets);
    expect(find.text('Glass Harbor'), findsWidgets);
  });

  testWidgets('opens album ranking entries as album song groups', (
    tester,
  ) async {
    await _pumpRankings(tester);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Albums').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Albums').last);
    await tester.pumpAndSettle();

    final album = find.descendant(
      of: find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_RankingList',
      ),
      matching: find.text('Nami Arata - Night Transit'),
    );
    expect(album, findsOneWidget);
    await tester.ensureVisible(album);
    await tester.pumpAndSettle();
    await tester.tap(album);
    await tester.pumpAndSettle();

    expect(find.textContaining('Album songs'), findsOneWidget);
    expect(find.text('Show position in ranking'), findsOneWidget);
    expect(find.text('Night Transit'), findsWidgets);
    expect(find.text('Skyline Echo'), findsWidgets);
    expect(find.text('Glass Harbor'), findsWidgets);
  });
}

Future<void> _pumpRankings(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(900, 1200);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);

  return tester.pumpWidget(
    ProviderScope(
      overrides: [
        appLanguageProvider.overrideWith(
          () => _FixedLanguageController(AppLanguage.english),
        ),
        homeSectionProvider.overrideWith(
          () => _FixedHomeSectionController(HomeSection.rankings),
        ),
      ],
      child: const SongBriefApp(),
    ),
  );
}

class _FixedLanguageController extends AppLanguageController {
  _FixedLanguageController(this.language);

  final AppLanguage language;

  @override
  AppLanguage build() {
    return language;
  }
}

class _FixedHomeSectionController extends HomeSectionController {
  _FixedHomeSectionController(this.section);

  final HomeSection section;

  @override
  HomeSection build() {
    return section;
  }
}
