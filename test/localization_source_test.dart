import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:songbrief/src/app.dart';
import 'package:songbrief/src/localization/additional_copy_data.dart';
import 'package:songbrief/src/localization/generated/app_localizations.dart';
import 'package:songbrief/src/settings/app_preferences.dart';

void main() {
  test('Simplified Chinese is modeled as zh-Hans', () {
    const zhHans = Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans');
    expect(AppLanguage.chineseSimplified.locale, zhHans);
    expect(AppLocalizations.supportedLocales, contains(zhHans));
    expect(songBriefSupportedLocales, contains(zhHans));
    expect(songBriefSupportedLocales, isNot(contains(const Locale('zh'))));
    expect(resolveSongBriefLocale([zhHans], songBriefSupportedLocales), zhHans);
    expect(
      resolveSongBriefLocale(const [
        Locale('zh', 'CN'),
      ], songBriefSupportedLocales),
      zhHans,
    );
    expect(
      resolveSongBriefLocale(const [Locale('zh')], songBriefSupportedLocales),
      const Locale('en'),
    );
    expect(
      resolveSongBriefLocale(const [
        Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
      ], songBriefSupportedLocales),
      const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
    );
  });

  test(
    'locale resolution distinguishes scripts and preserves preference order',
    () {
      const hans = Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans');
      const hant = Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant');
      for (final region in ['TW', 'HK', 'MO']) {
        expect(
          resolveSongBriefLocale([
            Locale('zh', region),
          ], songBriefSupportedLocales),
          hant,
        );
        expect(
          resolveSongBriefLocale([
            Locale.fromSubtags(
              languageCode: 'zh',
              scriptCode: 'Hans',
              countryCode: region,
            ),
          ], songBriefSupportedLocales),
          hans,
        );
      }
      for (final region in ['CN', 'SG', 'MY']) {
        expect(
          resolveSongBriefLocale([
            Locale('zh', region),
          ], songBriefSupportedLocales),
          hans,
        );
        expect(
          resolveSongBriefLocale([
            Locale.fromSubtags(
              languageCode: 'zh',
              scriptCode: 'Hant',
              countryCode: region,
            ),
          ], songBriefSupportedLocales),
          hant,
        );
      }
      expect(
        resolveSongBriefLocale([
          const Locale('it'),
          const Locale('de', 'AT'),
        ], songBriefSupportedLocales),
        const Locale('de'),
      );
      expect(
        resolveSongBriefLocale([
          const Locale('pt', 'BR'),
        ], songBriefSupportedLocales),
        const Locale('pt', 'BR'),
      );
      expect(
        resolveSongBriefLocale([
          const Locale('pt', 'PT'),
        ], songBriefSupportedLocales),
        const Locale('pt', 'BR'),
      );
      expect(
        resolveSongBriefLocale([const Locale('it')], songBriefSupportedLocales),
        const Locale('en'),
      );
      expect(
        AppLanguage.values
            .where((v) => v.locale != null)
            .map((v) => v.locale)
            .toSet(),
        songBriefSupportedLocales.toSet(),
      );
      expect(songBriefSupportedLocales.length, 9);
      for (final locale in songBriefSupportedLocales) {
        expect(AppLocalizations.supportedLocales, contains(locale));
      }
    },
  );

  test('iOS localizations publish zh-Hans instead of generic zh', () {
    expect(Directory('ios/Runner/zh-Hans.lproj').existsSync(), isTrue);
    expect(Directory('ios/Runner/zh.lproj').existsSync(), isFalse);

    final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();
    expect(infoPlist, contains('<string>zh-Hans</string>'));
    expect(infoPlist, isNot(contains('<string>zh</string>')));

    final project = File('ios/Runner.xcodeproj/project.pbxproj')
        .readAsStringSync();
    expect(project, contains('zh-Hans.lproj/InfoPlist.strings'));
    expect(project, isNot(contains('zh.lproj/InfoPlist.strings')));
  });

  test('home copy does not rely on English fallback for zh-Hans or ko', () {
    final copyKeys = _localizedCopyKeys();
    final missing = <String>[];
    for (final file in _homeDartFiles()) {
      final text = file.readAsStringSync();
      for (final match in _translationCallPattern.allMatches(text)) {
        final english = match.group(1)!;
        final block = _callBlock(text, match.start);
        final hasExplicitChinese = block.contains('zh:');
        final hasExplicitKorean = block.contains('ko:');
        if ((!hasExplicitChinese || !hasExplicitKorean) &&
            !copyKeys.contains(english)) {
          final line =
              '\n'.allMatches(text.substring(0, match.start)).length + 1;
          missing.add('${file.path}:$line: $english');
        }
      }
    }
    expect(missing, isEmpty, reason: missing.join('\n'));
  });

  test(
    'new language catalogs cover literal UI copy and explicit templates',
    () {
      final keys = additionalCopyData.values.first.keys.toSet();
      final missing = <String>[];
      final staticCall = RegExp(
        r"_t\(\s*context,\s*'((?:\\.|[^'\\])*)'",
        multiLine: true,
        dotAll: true,
      );
      final adjacent = RegExp(r"^\s*'((?:\\.|[^'\\])*)'", dotAll: true);
      for (final file in _homeDartFiles()) {
        final source = file.readAsStringSync();
        for (final match in staticCall.allMatches(source)) {
          var literal = match.group(1)!;
          var end = match.end;
          while (true) {
            final next = adjacent.firstMatch(source.substring(end));
            if (next == null) break;
            literal += next.group(1)!;
            end += next.end;
          }
          final block = _callBlock(source, match.start);
          // Interpolated messages must specify a stable template and arguments
          // rather than trying to translate a rendered English sentence.
          if (literal.contains(r'$')) {
            if (!block.contains('template:') || !block.contains('values:')) {
              missing.add('${file.path}: $literal');
            }
            continue;
          }
          final decoded = literal
              .replaceAll(r"\'", "'")
              .replaceAll(r'\n', '\n')
              .replaceAll(r'\\', '\\');
          if (!keys.contains(decoded)) {
            missing.add('${file.path}: $decoded');
          }
        }
      }
      expect(missing, isEmpty, reason: missing.join('\n'));
    },
  );

  test('appText does not use regex-based dynamic translation fallback', () {
    final source = File('lib/src/localization/app_text.dart')
        .readAsStringSync();
    expect(source, isNot(contains('_dynamicText')));
    expect(source, isNot(contains('RegExp(')));
  });
}

final _translationCallPattern = RegExp(
  r"_t\(\s*context,\s*'((?:\\.|[^'\\])*)'",
  multiLine: true,
  dotAll: true,
);

Set<String> _localizedCopyKeys() {
  final source = File('lib/src/localization/app_text.dart').readAsStringSync();
  return RegExp(
    r"^\s*'((?:\\.|[^'\\])*)':\s*_LocalizedCopy",
    multiLine: true,
  ).allMatches(source).map((match) => match.group(1)!).toSet();
}

Iterable<File> _homeDartFiles() {
  return Directory('lib/src/features/home')
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) => file.path.endsWith('.dart'));
}

String _callBlock(String source, int start) {
  var depth = 0;
  String? quote;
  var escaped = false;
  for (var index = start; index < source.length; index++) {
    final char = source[index];
    if (quote != null) {
      if (escaped) {
        escaped = false;
      } else if (char == '\\') {
        escaped = true;
      } else if (char == quote) {
        quote = null;
      }
      continue;
    }
    if (char == "'" || char == '"') {
      quote = char;
      continue;
    }
    if (char == '(') {
      depth++;
    } else if (char == ')') {
      depth--;
      if (depth == 0) {
        return source.substring(start, index + 1);
      }
    }
  }
  return source.substring(start);
}
