import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import 'additional_copy_data.dart';

Map<String, String>? additionalCopyForLocale(Locale locale) {
  return additionalCopyForTag(locale.toLanguageTag());
}

Map<String, String>? additionalCopyForTag(String tag) =>
    additionalCopyData[tag];

final _placeholder = RegExp(r'\{(\d+)\}');

// intl's generic zh fallback uses simplified weekday/month names. Use the
// established Taiwanese locale data for Traditional Chinese formatting while
// keeping the app's UI locale as zh-Hant.
String intlFormattingLocale(Locale locale) =>
    locale.languageCode == 'zh' && locale.scriptCode == 'Hant'
    ? 'zh_TW'
    : locale.toLanguageTag();

// Format a translated template, not a rendered sentence. Substitution only
// touches the original template; arbitrary user/library data is never parsed.
String? additionalLocalizedText(
  BuildContext context,
  String key, [
  List<Object?> values = const [],
]) {
  final text = additionalCopyForLocale(Localizations.localeOf(context))?[key];
  if (text == null) return null;
  return formatAdditionalCopy(text, key, values);
}

String formatAdditionalCopy(String text, String key, List<Object?> values) {
  return text.replaceAllMapped(_placeholder, (match) {
    final index = int.parse(match.group(1)!);
    if (index >= values.length) {
      throw StateError('Missing translation argument $index for $key');
    }
    return values[index]?.toString() ?? '';
  });
}

String additionalPluralKey(
  BuildContext context,
  int count,
  String one,
  String other,
) {
  return Intl.plural(
    count,
    one: one,
    other: other,
    locale: intlFormattingLocale(Localizations.localeOf(context))
        .replaceAll('-', '_'),
  );
}

String? additionalCountLabel(
  BuildContext context,
  int count,
  String singular,
  String plural,
) {
  if (additionalCopyForLocale(Localizations.localeOf(context)) == null) {
    return null;
  }
  final key = additionalPluralKey(
    context,
    count,
    '{0} $singular',
    '{0} $plural',
  );
  final formatted = NumberFormat.decimalPattern(
    intlFormattingLocale(Localizations.localeOf(context)),
  ).format(count);
  return additionalLocalizedText(context, key, [formatted]);
}
