import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songbrief/src/app.dart';
import 'package:songbrief/src/features/home/home_controller.dart';
import 'package:songbrief/src/settings/app_preferences.dart';
import 'package:songbrief/src/localization/additional_copy.dart';

void main() {
  for (final section in HomeSection.values) {
    testWidgets('localizes ${section.name} in English', (tester) async {
      await _pumpSection(
        tester,
        language: AppLanguage.english,
        section: section,
      );
      await tester.pumpAndSettle();

      for (final text in _expectedEnglish[section]!) {
        if (section == HomeSection.overview) {
          await _scrollOverviewUntilVisible(tester, find.text(text));
        }
        expect(find.text(text), findsWidgets, reason: text);
      }
      if (section == HomeSection.rankings) {
        expect(find.text('Rankings from the demo library'), findsNothing);
        await _expectRankingInfo(tester, 'Ranked by play count');
      }
      if (section == HomeSection.settings) {
        final library = find.byKey(const ValueKey('settings-category-library'));
        expect(
          tester.getCenter(library).dx,
          lessThan(tester.getCenter(find.text('Theme')).dx),
        );
        await _expectSettingsDetail(tester, 'library', 'Music Access');
        expect(library, findsOneWidget);
        expect(find.text('Theme'), findsNothing);
        await _expectSettingsDetail(tester, 'privacy', 'App Lock');
        await _expectSettingsDetail(tester, 'about', 'Licenses');
      }
    });

    testWidgets('localizes ${section.name} in Japanese', (tester) async {
      await _pumpSection(
        tester,
        language: AppLanguage.japanese,
        section: section,
      );
      await tester.pumpAndSettle();

      for (final text in _expectedJapanese[section]!) {
        if (section == HomeSection.overview) {
          await _scrollOverviewUntilVisible(tester, find.text(text));
        }
        expect(find.text(text), findsWidgets, reason: text);
      }
      if (section == HomeSection.rankings) {
        await _expectRankingInfo(tester, '再生回数順');
      }
      if (section == HomeSection.settings) {
        await _expectSettingsDetail(tester, 'library', 'ミュージックアクセス');
        await _expectSettingsDetail(tester, 'privacy', 'アプリロック');
        await _expectSettingsDetail(tester, 'about', 'ライセンス');
      }
    });
  }

  // Exercise actual navigation sections in each newly supported locale on
  // narrow phone and tablet layouts. Test labels rendered without English fallback.
  for (final language in [
    AppLanguage.chineseTraditional,
    AppLanguage.spanish,
    AppLanguage.french,
    AppLanguage.german,
    AppLanguage.portugueseBrazil,
  ]) {
    final copy = additionalCopyForLocale(language.locale!)!;
    for (final section in HomeSection.values) {
      for (final phone in [true, false]) {
        testWidgets(
          'localizes ${section.name} in ${language.name}, phone=$phone',
          (tester) async {
            await _pumpSection(
              tester,
              language: language,
              section: section,
              size: phone ? const Size(390, 844) : const Size(1194, 1200),
            );
            await tester.pumpAndSettle();
            final keys = phone && section == HomeSection.playing
                ? [
                    'Playing',
                    'Sample listening trend',
                    'Plays',
                    'Recently played songs',
                  ]
                : _expectedEnglish[section]!;
            for (final key in keys) {
              if (phone &&
                  section == HomeSection.settings &&
                  ['Theme', 'Language'].contains(key)) {
                continue;
              }
              // The phone selector intentionally uses shorter singular labels.
              final displayKey = phone && section == HomeSection.rankings
                  ? switch (key) {
                      'Artists' => 'Artist',
                      'Albums' => 'Album',
                      _ => key,
                    }
                  : key;
              final label = copy[displayKey]!;
              // Mobile navigation may use a short, localized label to avoid
              // ellipsis, while retaining the full accessible name.
              final navKey = switch (displayKey) {
                'Playing' => 'Nav compact playing',
                'Overview' => 'Nav compact overview',
                'Rankings' => 'Nav compact rankings',
                'Library' => 'Nav compact library',
                'Settings' => 'Nav compact settings',
                _ => null,
              };
              if (phone && navKey != null) {
                final bar = tester.widget<NavigationBar>(
                  find.byType(NavigationBar),
                );
                final destination = bar.destinations
                    .cast<NavigationDestination>()
                    .singleWhere((d) => d.tooltip == label);
                expect(destination.label, anyOf(label, copy[navKey]));
                expect(find.text(destination.label), findsWidgets);
                continue;
              }
              if (section == HomeSection.overview ||
                  (phone && section == HomeSection.playing)) {
                await _scrollOverviewUntilVisible(tester, find.text(label));
              }
              expect(find.text(label), findsWidgets, reason: key);
            }
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }

  testWidgets(
    'nine-language picker is scrollable and switches on a narrow phone with large text',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pumpSection(
        tester,
        language: AppLanguage.english,
        section: HomeSection.settings,
        size: const Size(390, 844),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('settings-category-appearance')),
      );
      await tester.pumpAndSettle();
      final label = find.text('Language');
      await Scrollable.ensureVisible(tester.element(label), alignment: 0.15);
      await tester.pumpAndSettle();
      expect(label.hitTestable(), findsOneWidget);
      await tester.tap(label.hitTestable());
      await tester.pumpAndSettle();
      final option = find.text('Português (Brasil)').last;
      await tester.ensureVisible(option);
      await tester.pumpAndSettle();
      expect(option.hitTestable(), findsOneWidget);
      await tester.tap(option.hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Idioma'), findsWidgets);
      expect(find.text('Português (Brasil)'), findsWidgets);
      expect(
        Localizations.localeOf(tester.element(find.text('Idioma').first)),
        const Locale('pt', 'BR'),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('browses playlist groups in the library', (tester) async {
    await _pumpSection(
      tester,
      language: AppLanguage.english,
      section: HomeSection.library,
    );
    await tester.pumpAndSettle();

    final playlistMode = find.text('Playlists').last;
    await tester.ensureVisible(playlistMode);
    await tester.tap(playlistMode);
    await tester.pumpAndSettle();

    expect(find.text('Late Night Focus'), findsOneWidget);
    expect(find.text('Recently Played'), findsOneWidget);
    expect(find.text('Playlist'), findsWidgets);
  });

  testWidgets('stacks library sort below mode selector on tablet width', (
    tester,
  ) async {
    await _pumpSection(
      tester,
      language: AppLanguage.english,
      section: HomeSection.library,
    );
    await tester.pumpAndSettle();

    final playlistMode = find.text('Playlists').last;
    final sortLabel = find.text('Sort').last;

    expect(playlistMode, findsOneWidget);
    expect(sortLabel, findsOneWidget);
    expect(
      tester.getTopLeft(sortLabel).dy,
      greaterThan(tester.getTopLeft(playlistMode).dy + 28),
    );
  });

  testWidgets('localizes settings in Simplified Chinese', (tester) async {
    await _pumpSection(
      tester,
      language: AppLanguage.chineseSimplified,
      section: HomeSection.settings,
    );
    await tester.pumpAndSettle();

    expect(find.text('设置'), findsWidgets);
    expect(find.text('主题'), findsOneWidget);
    expect(find.text('语言'), findsOneWidget);
    for (final label in ['外观与语言', '聆听记录', '音乐资料库', '导出与缓存', '隐私与安全', '应用信息']) {
      expect(find.text(label), findsWidgets);
    }
    await _expectSettingsDetail(tester, 'library', '访问与更新');
  });

  testWidgets('localizes settings in Korean', (tester) async {
    await _pumpSection(
      tester,
      language: AppLanguage.korean,
      section: HomeSection.settings,
    );
    await tester.pumpAndSettle();

    for (final label in [
      '설정',
      '외관 및 언어',
      '청취 기록',
      '음악 보관함',
      '내보내기 및 캐시',
      '개인정보 보호 및 보안',
      '앱 정보',
    ]) {
      expect(find.text(label), findsWidgets);
    }
  });

  testWidgets('localizes playing in Korean', (tester) async {
    await _pumpSection(
      tester,
      language: AppLanguage.korean,
      section: HomeSection.playing,
    );
    await tester.pumpAndSettle();

    expect(find.text('재생 중'), findsWidgets);
    expect(find.text('샘플 재생 추세'), findsOneWidget);
    expect(find.text('가사'), findsOneWidget);
    expect(find.text('재생 횟수'), findsWidgets);
  });
}

Future<void> _expectSettingsDetail(
  WidgetTester tester,
  String category,
  String label,
) async {
  final entry = find.byKey(ValueKey('settings-category-$category'));
  await tester.ensureVisible(entry);
  await tester.tap(entry);
  await tester.pumpAndSettle();
  expect(find.text(label), findsWidgets);
}

Future<void> _scrollOverviewUntilVisible(
  WidgetTester tester,
  Finder target,
) async {
  for (var attempt = 0; attempt < 60; attempt += 1) {
    if (target.evaluate().isNotEmpty) {
      return;
    }
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -220));
    await tester.pumpAndSettle();
  }
  expect(target, findsWidgets);
}

Future<void> _expectRankingInfo(WidgetTester tester, String caption) async {
  final info = find.byKey(const ValueKey('ranking-info-button'));
  final tooltip = find.text(caption, findRichText: true);
  expect(tooltip, findsNothing);
  await tester.tap(info);
  await tester.pumpAndSettle();
  expect(tooltip, findsOneWidget);
}

const _expectedEnglish = <HomeSection, List<String>>{
  HomeSection.playing: [
    'Playing',
    'Sample listening trend',
    'Recently played songs',
    'Plays',
  ],
  HomeSection.overview: [
    'Overview',
    'Total Plays',
    'Daily listening records',
    'Library distribution',
    'Listening insights',
  ],
  HomeSection.rankings: [
    'Rankings',
    'Top Songs',
    'Songs',
    'Artists',
    'Albums',
    'Recent',
  ],
  HomeSection.library: [
    'Library',
    'Library browser',
    'Songs',
    'Playlists',
    'Sort',
  ],
  HomeSection.settings: [
    'Settings',
    'Appearance & Language',
    'Listening Records',
    'Music Library',
    'Export & Cache',
    'Privacy & Security',
    'App Info',
    'Theme',
    'Language',
  ],
};

const _expectedJapanese = <HomeSection, List<String>>{
  HomeSection.playing: ['再生中', 'サンプル再生傾向', '最近再生した曲', '再生回数'],
  HomeSection.overview: ['概要', '総再生回数', '日々の聴取記録', 'ライブラリ分布', 'リスニング洞察'],
  HomeSection.rankings: ['ランキング', 'トップ曲', '曲', 'アーティスト', 'アルバム', '最近'],
  HomeSection.library: ['ライブラリ', '曲', 'プレイリスト', '並び替え'],
  HomeSection.settings: [
    '設定',
    '外観と言語',
    '聴取記録',
    'ミュージックライブラリ',
    '書き出しとキャッシュ',
    'プライバシーとセキュリティ',
    'アプリ情報',
    'テーマ',
    '言語',
  ],
};

Future<void> _pumpSection(
  WidgetTester tester, {
  required AppLanguage language,
  required HomeSection section,
  Size? size,
}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize =
      size ??
      (section == HomeSection.settings
          ? const Size(1194, 1200)
          : const Size(900, 1200));
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);

  return tester.pumpWidget(
    ProviderScope(
      overrides: [
        appLanguageProvider.overrideWith(
          () => _FixedLanguageController(language),
        ),
        homeSectionProvider.overrideWith(
          () => _FixedHomeSectionController(section),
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
