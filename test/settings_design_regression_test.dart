import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songbrief/src/app.dart';
import 'package:songbrief/src/data/music_library_channel.dart';
import 'package:songbrief/src/domain/music_stats_state.dart';
import 'package:songbrief/src/features/home/home_controller.dart';
import 'package:songbrief/src/localization/additional_copy.dart';
import 'package:songbrief/src/settings/app_preferences.dart';
import 'package:songbrief/src/settings/library_filter_preferences.dart';
import 'package:songbrief/src/settings/snapshot_preferences.dart';

import '../tool/fixtures/store_demo.dart';

void main() {
  for (final language in AppLanguage.values.where(
    (item) => item.locale != null,
  )) {
    for (final count in [0, 2, 12345]) {
      testWidgets('Support logs: ${language.name} formats $count files once', (
        tester,
      ) async {
        SharedPreferences.setMockInitialValues({});
        PackageInfo.setMockInitialValues(
          appName: 'SongBrief',
          packageName: 'app.songbrief.songbrief',
          version: '27.101.1',
          buildNumber: '2701011200',
          buildSignature: '',
        );
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);
        final container = ProviderContainer(
          overrides: [
            homeSectionProvider.overrideWith(_Settings.new),
            appLanguageProvider.overrideWith(() => _Language(language)),
            snapshotCloudSyncProvider.overrideWith(_Local.new),
            musicStatsControllerProvider.overrideWith(_Stats.new),
            snapshotRefreshDiagnosticsProvider.overrideWith(
              (ref) async => SnapshotRefreshDiagnostics(
                availability: SnapshotBackgroundRefreshAvailability.available,
                intervalHours: 6,
                detailedLoggingEnabled: true,
                retentionDays: 14,
                logFileCount: count,
                logBytes: count == 0 ? 0 : 2048,
              ),
            ),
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
        await tester.tap(find.byKey(const ValueKey('settings-category-about')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final expansion = find.byKey(
          const PageStorageKey<String>('snapshot-support-logs-expansion'),
        );
        await Scrollable.ensureVisible(
          tester.element(expansion),
          alignment: 0.15,
        );
        await tester.pumpAndSettle();
        await tester.tap(expansion);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final number = NumberFormat.decimalPattern(
          intlFormattingLocale(language.locale!),
        ).format(count);
        final summary = tester
            .widgetList<Text>(
              find.descendant(of: expansion, matching: find.byType(Text)),
            )
            .where(
              (text) =>
                  text.data?.contains(' / ') == true &&
                  text.data!.contains(number) &&
                  text.data!.contains('14'),
            )
            .toList();
        expect(summary, hasLength(1));
        expect(summary.single.data, contains(number));
        expect(summary.single.maxLines, isNull);
        final save = tester.widget<FilledButton>(
          find.byKey(const ValueKey('snapshot-refresh-log-download-button')),
        );
        expect(save.onPressed != null, count > 0);
        expect(tester.takeException(), isNull);
      });
    }
  }
  for (final language in [
    AppLanguage.english,
    AppLanguage.german,
    AppLanguage.french,
  ]) {
    testWidgets(
      'Exclusion manager keeps all tabs and add controls reachable at 200% text: ${language.name}',
      (tester) async {
        final nonempty = language != AppLanguage.english;
        final longRule =
            'A deliberately long exclusion keyword for layout and wrapping verification';
        SharedPreferences.setMockInitialValues({
          if (nonempty) excludedKeywordsPreferenceKey: [longRule],
        });
        String translated(String key) =>
            additionalCopyForLocale(language.locale!)?[key] ?? key;
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final container = ProviderContainer(
          overrides: [
            homeSectionProvider.overrideWith(_Settings.new),
            appLanguageProvider.overrideWith(() => _Language(language)),
            snapshotCloudSyncProvider.overrideWith(_Local.new),
            musicStatsControllerProvider.overrideWith(_Stats.new),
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
        final category = find.byKey(
          const ValueKey('settings-category-library'),
        );
        await Scrollable.ensureVisible(
          tester.element(category),
          alignment: .15,
        );
        await tester.pumpAndSettle();
        await tester.tap(category);
        await tester.pumpAndSettle();
        final manage = find.text(translated('Manage exclusions'));
        await Scrollable.ensureVisible(tester.element(manage), alignment: .15);
        await tester.pumpAndSettle();
        await tester.tap(manage);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final tabs = find.byType(TabBar);
        expect(tabs, findsOneWidget);
        expect(tester.widget<TabBar>(tabs).isScrollable, isTrue);
        expect(find.text(translated('Add playlist')), findsOneWidget);
        // Swiping remains available regardless of the tab bar's horizontal scroll.
        final pages = find.byType(TabBarView);
        await tester.drag(pages, const Offset(-260, 0));
        await tester.pumpAndSettle();
        expect(find.text(translated('Add genre')), findsOneWidget);
        await tester.drag(pages, const Offset(-260, 0));
        await tester.pumpAndSettle();
        final add = find.text(translated('Add keyword'));
        expect(add, findsOneWidget);
        await Scrollable.ensureVisible(tester.element(add), alignment: .15);
        await tester.pumpAndSettle();
        if (nonempty) {
          final rule = find.text(longRule);
          expect(rule, findsOneWidget);
          await Scrollable.ensureVisible(tester.element(rule), alignment: .15);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final clear = find.text(translated('Clear all'));
          await Scrollable.ensureVisible(tester.element(clear), alignment: .15);
          await tester.pumpAndSettle();
          await tester.tap(clear);
          await tester.pumpAndSettle();
          expect(
            container.read(libraryFilterPreferencesProvider).isEmpty,
            isTrue,
          );
          expect(rule, findsNothing);
          await Scrollable.ensureVisible(tester.element(add), alignment: .15);
          await tester.pumpAndSettle();
        }
        await tester.tap(add);
        await tester.pumpAndSettle();
        expect(find.text(translated('Add hidden keyword')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

class _Settings extends HomeSectionController {
  @override
  HomeSection build() => HomeSection.settings;
}

class _Language extends AppLanguageController {
  _Language(this.language);
  final AppLanguage language;
  @override
  AppLanguage build() => language;
}

class _Local extends SnapshotCloudSyncController {
  @override
  bool build() => false;
}

class _Stats extends MusicStatsController {
  @override
  Future<MusicStatsState> build() async => websiteDemoState();
}
