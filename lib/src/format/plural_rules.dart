/// CLDR plural category resolution per locale, backed by `package:intl`.
///
/// Reference: https://www.unicode.org/cldr/charts/latest/supplemental/language_plural_rules.html
library;

import 'package:intl/intl.dart';

import 'locale_id.dart';

/// CLDR plural categories.
enum PluralCategory {
  /// Zero items.
  zero,

  /// One item.
  one,

  /// Two items.
  two,

  /// Few items (3-10 in some languages).
  few,

  /// Many items (11-99 in some languages).
  many,

  /// Default/other category (mandatory for all plural keys).
  other,
}

/// Returns the plural categories [languageCode] can select.
///
/// For example, English (`en`) supports `one` and `other`.
/// Arabic (`ar`) supports all six categories.
Set<PluralCategory> supportedCategories(String languageCode) {
  return {
    for (var n = 0; n <= 200; n++) resolvePlural(languageCode, n),
    for (final n in const [1000, 1000000, 0.5, 1.5, 2.5])
      resolvePlural(languageCode, n),
  };
}

/// Resolves which plural category applies for a given [count] in [languageCode].
///
/// [languageCode] may carry a region or script (`pt_PT`, `ar-EG`).
PluralCategory resolvePlural(String languageCode, num count) {
  // Codes that name no language behave like English.
  final language = languageCode.split(RegExp('[_-]')).first.toLowerCase();
  return Intl.pluralLogic<PluralCategory>(
    count.abs(),
    zero: PluralCategory.zero,
    one: PluralCategory.one,
    two: PluralCategory.two,
    few: PluralCategory.few,
    many: PluralCategory.many,
    other: PluralCategory.other,
    locale: kLanguageCodes.contains(language) ? languageCode : 'en',
    useExplicitNumberCases: false,
  );
}
