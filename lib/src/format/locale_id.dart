/// Parsing and canonical form of locale codes (`en`, `pt_BR`, `zh_Hant_TW`).
library;

/// A locale code split into its subtags.
class SwayLocaleId {
  /// Lowercase ISO 639 language code.
  final String language;

  /// ISO 15924 script code such as `Hant`, if any.
  final String? script;

  /// ISO 3166 region code such as `BR` or `419`, if any.
  final String? country;

  /// Creates a [SwayLocaleId] from already canonical subtags.
  const SwayLocaleId(this.language, {this.script, this.country});

  static final _pattern = RegExp(
    r'^([A-Za-z]{2,3})(?:[_-]([A-Za-z]{4}))?(?:[_-]([A-Za-z]{2}|[0-9]{3}))?$',
  );

  /// Parses [code] with `_` or `-` separators. Returns `null` when [code] is
  /// not a locale code.
  static SwayLocaleId? tryParse(String code) {
    final match = _pattern.firstMatch(code);
    if (match == null) return null;
    final script = match.group(2);
    return SwayLocaleId(
      match.group(1)!.toLowerCase(),
      script: script == null
          ? null
          : '${script[0].toUpperCase()}${script.substring(1).toLowerCase()}',
      country: match.group(3)?.toUpperCase(),
    );
  }

  /// Finds the locale at the end of a file name stem such as `app_en_US` or
  /// `strings_de`. Returns `null` when the stem carries no locale.
  static SwayLocaleId? fromFileStem(String stem) {
    final parts = stem.split(RegExp(r'[_.\-]'));
    for (var i = 0; i < parts.length; i++) {
      final language = parts[i].toLowerCase();
      if (!kLanguageCodes.contains(language)) continue;
      final parsed = tryParse(parts.sublist(i).join('_'));
      if (parsed != null) return parsed;
    }
    return null;
  }

  /// Canonical underscore form, e.g. `pt_BR`.
  String get code => [
    language,
    if (script != null) script,
    if (country != null) country,
  ].join('_');
}

/// ISO 639-1 codes plus the three-letter codes Flutter apps commonly use.
const Set<String> kLanguageCodes = {
  'aa', 'ab', 'ae', 'af', 'ak', 'am', 'an', 'ar', 'as', 'av', 'ay', 'az', //
  'ba', 'be', 'bg', 'bh', 'bi', 'bm', 'bn', 'bo', 'br', 'bs', 'ca', 'ce',
  'ch', 'co', 'cr', 'cs', 'cu', 'cv', 'cy', 'da', 'de', 'dv', 'dz', 'ee',
  'el', 'en', 'eo', 'es', 'et', 'eu', 'fa', 'ff', 'fi', 'fj', 'fo', 'fr',
  'fy', 'ga', 'gd', 'gl', 'gn', 'gu', 'gv', 'ha', 'he', 'hi', 'ho', 'hr',
  'ht', 'hu', 'hy', 'hz', 'ia', 'id', 'ie', 'ig', 'ii', 'ik', 'io', 'is',
  'it', 'iu', 'ja', 'jv', 'ka', 'kg', 'ki', 'kj', 'kk', 'kl', 'km', 'kn',
  'ko', 'kr', 'ks', 'ku', 'kv', 'kw', 'ky', 'la', 'lb', 'lg', 'li', 'ln',
  'lo', 'lt', 'lu', 'lv', 'mg', 'mh', 'mi', 'mk', 'ml', 'mn', 'mr', 'ms',
  'mt', 'my', 'na', 'nb', 'nd', 'ne', 'ng', 'nl', 'nn', 'no', 'nr', 'nv',
  'ny', 'oc', 'oj', 'om', 'or', 'os', 'pa', 'pi', 'pl', 'ps', 'pt', 'qu',
  'rm', 'rn', 'ro', 'ru', 'rw', 'sa', 'sc', 'sd', 'se', 'sg', 'si', 'sk',
  'sl', 'sm', 'sn', 'so', 'sq', 'sr', 'ss', 'st', 'su', 'sv', 'sw', 'ta',
  'te', 'tg', 'th', 'ti', 'tk', 'tl', 'tn', 'to', 'tr', 'ts', 'tt', 'tw',
  'ty', 'ug', 'uk', 'ur', 'uz', 've', 'vi', 'vo', 'wa', 'wo', 'xh', 'yi',
  'yo', 'za', 'zh', 'zu', 'ckb', 'fil', 'yue', 'haw', 'ast', 'gsw', 'kab',
};
