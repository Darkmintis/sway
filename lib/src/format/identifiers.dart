/// Rules that decide whether JSON keys and placeholders can become Dart code.
library;

/// Dart reserved words; none can be used as an identifier.
const Set<String> kDartReservedWords = {
  'assert', 'break', 'case', 'catch', 'class', 'const', 'continue', //
  'default', 'do', 'else', 'enum', 'extends', 'false', 'final', 'finally',
  'for', 'if', 'in', 'is', 'new', 'null', 'rethrow', 'return', 'super',
  'switch', 'this', 'throw', 'true', 'try', 'var', 'void', 'while', 'with',
};

/// Names that would break or shadow something inside the generated classes.
const Set<String> _takenMembers = {
  'hashCode', 'runtimeType', 'toString', 'noSuchMethod', 'override', //
  'String', 'num', 'bool', 'Locale', 'BuildContext', 'PluralCategory',
  'resolvePlural', 'SwayScope',
};

/// Members the generated `SwayTranslations` root class already declares.
const Set<String> kRootMembers = {
  'locale',
  'isRtl',
  'supportedLocales',
  'forLocale',
  'of',
};

final RegExp _identifier = RegExp(r'^[a-zA-Z][a-zA-Z0-9_]*$');

/// Why [key] cannot be used as a generated member name, or `null` if it can.
///
/// [isRoot] adds the names taken by the root translations class.
String? invalidKeyReason(String key, {bool isRoot = false}) {
  if (!_identifier.hasMatch(key)) {
    return 'must match ^[a-zA-Z][a-zA-Z0-9_]*\$';
  }
  if (kDartReservedWords.contains(key)) return 'is a Dart reserved word';
  if (_takenMembers.contains(key)) return 'clashes with generated Dart code';
  if (isRoot && kRootMembers.contains(key)) {
    return 'is already a member of SwayTranslations';
  }
  return null;
}

/// Why [name] cannot be used as a `{placeholder}`, or `null` if it can.
String? invalidPlaceholderReason(String name) {
  if (!_identifier.hasMatch(name)) {
    return 'must start with a letter';
  }
  if (kDartReservedWords.contains(name)) return 'is a Dart reserved word';
  if (name == 'String' || name == 'num') return 'clashes with a Dart type';
  return null;
}

final RegExp _placeholder = RegExp(r'\{(\w+)\}');

/// Extracts `{placeholder}` names from [value].
Set<String> placeholdersIn(String value) =>
    _placeholder.allMatches(value).map((m) => m.group(1)!).toSet();

/// CLDR plural category keys.
const Set<String> kPluralCategoryKeys = {
  'zero',
  'one',
  'two',
  'few',
  'many',
  'other',
};

final RegExp _exactPluralKey = RegExp(r'^=[0-9]+$');

/// Whether [key] can appear in a plural object: a category or `=N`.
bool isPluralKey(String key) =>
    kPluralCategoryKeys.contains(key) || _exactPluralKey.hasMatch(key);

/// Whether [value] is a plural object rather than a namespace.
bool isPluralMap(Map<String, dynamic> value) =>
    value.isNotEmpty &&
    value.keys.every(isPluralKey) &&
    value.values.every((v) => v is String);
