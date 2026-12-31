import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:songbrief/src/localization/additional_copy.dart';
import 'package:songbrief/src/localization/additional_copy_data.dart';
import 'package:songbrief/src/localization/app_text.dart';
import 'package:songbrief/src/localization/generated/app_localizations.dart';

void main() {
  test(
    'translation catalogs have identical coverage and placeholder multiplicity',
    () {
      final expected = additionalCopyData.values.first.keys.toSet();
      expect(expected.length, greaterThan(750));
      final placeholder = RegExp(r'\{\d+\}');
      for (final entry in additionalCopyData.entries) {
        expect(entry.value.keys.toSet(), expected, reason: entry.key);
        for (final copy in entry.value.entries) {
          expect(copy.value.trim(), isNotEmpty, reason: copy.key);
          final original =
              placeholder.allMatches(copy.key).map((m) => m[0]).toList()
                ..sort();
          final translated =
              placeholder.allMatches(copy.value).map((m) => m[0]).toList()
                ..sort();
          expect(translated, original, reason: '${entry.key}: ${copy.key}');
        }
      }
    },
  );

  for (final locale in [
    const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
    const Locale('es'),
    const Locale('fr'),
    const Locale('de'),
    const Locale('pt', 'BR'),
  ]) {
    testWidgets(
      'formats counts and opaque user text in ${locale.toLanguageTag()}',
      (tester) async {
        late BuildContext inner;
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            supportedLocales: [locale],
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Builder(
              builder: (context) {
                inner = context;
                return const SizedBox();
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        final copy = additionalCopyForLocale(locale)!;
        if (locale.scriptCode == 'Hant') {
          expect(intlFormattingLocale(locale), 'zh_TW');
          expect(
            DateFormat.E(intlFormattingLocale(locale))
                .format(DateTime(2026, 1, 5)),
            '週一',
          );
        }

        for (final count in [0, 1, 2, 12345]) {
          for (final unit in [
            ('play', 'plays'),
            ('skip', 'skips'),
            ('track', 'tracks'),
            ('artist', 'artists'),
            ('album', 'albums'),
            ('day', 'days'),
            ('image', 'images'),
          ]) {
            final actual = additionalCountLabel(inner, count, unit.$1, unit.$2);
            expect(actual, isNotNull, reason: unit.$2);
            expect(actual, isNot(contains('{0}')));
          }
        }
        expect(
          additionalCountLabel(inner, 1, 'play', 'plays'),
          copy['{0} play']!.replaceAll('{0}', '1'),
        );
        if (locale.languageCode == 'fr') {
          expect(additionalCountLabel(inner, 0, 'play', 'plays'), '0 écoute');
        }
        if (locale.languageCode == 'de') {
          expect(
            additionalCountLabel(inner, 12345, 'play', 'plays'),
            '12.345 Wiedergaben',
          );
        }
        const title = 'Test {0} {1}';
        final translated = appText(
          inner,
          'Open now playing: $title',
          'unused',
          template: 'Open now playing: {0}',
          values: () => [title],
        );
        expect(
          translated,
          copy['Open now playing: {0}']!.replaceAll('{0}', title),
        );
        expect(
          localizeRuntimeMessage(inner, 'Purchase failed.'),
          copy['Purchase failed.'],
        );
        expect(
          AppLocalizations.of(inner).premiumPurchaseFailed,
          copy['Purchase failed.'],
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
