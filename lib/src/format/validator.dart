/// Cross-locale key validation for the Sway format.
library;

import 'dart:io';

import 'exceptions.dart';
import 'identifiers.dart';
import 'locale_file.dart';
import 'locale_id.dart';
import 'plural_rules.dart';

/// Validates a set of parsed locale files against the Sway format rules.
class SwayValidator {
  SwayValidator._();

  /// Validates locale files and returns a [ValidationResult].
  ///
  /// [baseLocale] is the schema of truth. Extra keys in non-base locales
  /// are errors. Missing keys in non-base locales are warnings.
  static ValidationResult validate(
    List<ParsedLocaleFile> localeFiles, {
    String? baseLocale,
  }) {
    if (localeFiles.isEmpty) {
      return const ValidationResult(
        isValid: false,
        errors: ['No locale files provided'],
        warnings: [],
      );
    }

    final requested = baseLocale ?? localeFiles.first.languageCode;
    final base = SwayLocaleId.tryParse(requested)?.code ?? requested;
    final baseFile = localeFiles.firstWhere(
      (f) => f.languageCode == base,
      orElse: () => throw SwayValidationException(
        'Base locale "$base" not found among provided locale files',
        errors: ['Base locale file missing'],
      ),
    );

    final errors = <String>[];
    final warnings = <String>[];
    final baseKeys = _flattenKeys(baseFile.data);
    final codes = {for (final f in localeFiles) f.languageCode};

    final seen = <String, String>{};
    for (final file in localeFiles) {
      final other = seen[file.languageCode];
      if (other != null) {
        errors.add(
          '${file.languageCode}: defined by two files: $other and '
          '${file.filePath}',
        );
      }
      seen[file.languageCode] = file.filePath;

      _validateEntries(file, file.data, '', codes, errors);
      _validateNoDuplicateKeys(file, errors);
      _validatePluralCategories(file, file.data, '', errors, warnings);

      if (file.languageCode == base) continue;

      final localeKeys = _flattenKeys(file.data);

      // Check for extra keys (error — base is schema of truth)
      for (final key in localeKeys) {
        if (!baseKeys.contains(key)) {
          errors.add(
            '${file.languageCode}: has extra key "$key" not in base locale',
          );
        }
      }

      // Check for missing keys (warning)
      final missingKeys = [
        for (final key in baseKeys)
          if (!localeKeys.contains(key)) key,
      ];
      if (missingKeys.isNotEmpty) {
        warnings.add(
          '${file.languageCode}: missing keys: ${missingKeys.join(', ')}',
        );
      }

      _validateAgainstBase(file, baseFile, baseKeys, errors);
    }

    return ValidationResult(
      isValid: errors.isEmpty,
      errors: errors,
      warnings: warnings,
    );
  }

  /// Checks key names, value types and placeholder names.
  static void _validateEntries(
    ParsedLocaleFile file,
    Map<String, dynamic> data,
    String prefix,
    Set<String> localeCodes,
    List<String> errors,
  ) {
    for (final entry in data.entries) {
      final key = entry.key;
      final value = entry.value;
      final path = prefix.isEmpty ? key : '$prefix.$key';

      var reason = invalidKeyReason(key, isRoot: prefix.isEmpty);
      if (reason == null && prefix.isEmpty && localeCodes.contains(key)) {
        reason =
            'is also a locale code, so it clashes with '
            'SwayTranslations.$key';
      }
      if (reason != null) {
        errors.add('${file.languageCode}: invalid key "$path" — $reason');
      }

      if (value is String) {
        _validatePlaceholderNames(file, path, value, errors);
      } else if (value is Map<String, dynamic>) {
        if (isPluralMap(value)) {
          for (final form in value.values) {
            _validatePlaceholderNames(file, path, form as String, errors);
          }
        } else {
          _validateEntries(file, value, path, localeCodes, errors);
        }
      } else {
        errors.add(
          '${file.languageCode}: key "$path" must be a string or an object, '
          'got ${value is List ? 'a list' : value}',
        );
      }
    }
  }

  static void _validatePlaceholderNames(
    ParsedLocaleFile file,
    String path,
    String value,
    List<String> errors,
  ) {
    for (final name in placeholdersIn(value)) {
      final reason = invalidPlaceholderReason(name);
      if (reason != null) {
        errors.add(
          '${file.languageCode}: key "$path" has invalid placeholder '
          '{$name} — $reason',
        );
      }
    }
  }

  /// Validates no duplicate keys exist in the same file.
  static void _validateNoDuplicateKeys(
    ParsedLocaleFile file,
    List<String> errors,
  ) {
    final source = File(file.filePath);
    // Files built in memory have nothing to scan.
    if (!source.existsSync()) return;
    for (final key in ParsedLocaleFile.detectDuplicateKeys(
      source.readAsStringSync(),
    )) {
      errors.add(
        '${file.languageCode}: duplicate key "$key" defined multiple times',
      );
    }
  }

  /// The base locale fixes each member's signature, so translations must fit it.
  static void _validateAgainstBase(
    ParsedLocaleFile file,
    ParsedLocaleFile baseFile,
    Set<String> baseKeys,
    List<String> errors,
  ) {
    for (final key in baseKeys) {
      final baseValue = _resolveValue(baseFile.data, key);
      final value = _resolveValue(file.data, key);
      if (value == null) continue;

      final basePlural = baseValue is Map<String, dynamic>;
      final plural = value is Map<String, dynamic>;
      if (basePlural != plural) {
        errors.add(
          '${file.languageCode}: key "$key" is '
          '${plural ? 'a plural or object' : 'a string'} but the base locale '
          'has ${basePlural ? 'a plural' : 'a string'}',
        );
        continue;
      }

      final expected = _allPlaceholders(baseValue);
      final actual = _allPlaceholders(value);
      if (basePlural) expected.add('count');

      for (final name in actual.difference(expected)) {
        errors.add(
          '${file.languageCode}: key "$key" has placeholder {$name} that the '
          'base locale does not have',
        );
      }
      // Plural forms may leave a placeholder out ("one item").
      if (!basePlural) {
        for (final name in expected.difference(actual)) {
          errors.add(
            '${file.languageCode}: key "$key" is missing placeholder '
            '{$name} (present in base locale)',
          );
        }
      }
    }
  }

  static Set<String> _allPlaceholders(Object? value) {
    if (value is String) return placeholdersIn(value);
    if (value is Map<String, dynamic>) {
      return {
        for (final form in value.values)
          if (form is String) ...placeholdersIn(form),
      };
    }
    return {};
  }

  /// Validates plural categories are valid for each locale.
  static void _validatePluralCategories(
    ParsedLocaleFile file,
    Map<String, dynamic> data,
    String prefix,
    List<String> errors,
    List<String> warnings,
  ) {
    for (final entry in data.entries) {
      final value = entry.value;
      if (value is! Map<String, dynamic>) continue;
      final path = prefix.isEmpty ? entry.key : '$prefix.${entry.key}';
      if (!isPluralMap(value)) {
        _validatePluralCategories(file, value, path, errors, warnings);
        continue;
      }

      if (!value.containsKey('other')) {
        errors.add(
          '${file.languageCode}: plural key "$path" is missing mandatory '
          '"other" category',
        );
        continue;
      }

      // Unsupported categories are warnings — they are never selected.
      // `zero` and `=N` match their number in every locale.
      final supported = supportedCategories(file.languageCode);
      for (final category in const ['one', 'two', 'few', 'many']) {
        if (!value.containsKey(category)) continue;
        if (!supported.contains(PluralCategory.values.byName(category))) {
          warnings.add(
            '${file.languageCode}: plural key "$path" has category '
            '"$category" which is not selected by this locale\'s CLDR rules',
          );
        }
      }
    }
  }

  /// Flattens nested map keys into dot-separated paths.
  /// Plural category objects are treated as a single leaf key.
  static Set<String> _flattenKeys(
    Map<String, dynamic> data, [
    String prefix = '',
  ]) {
    final keys = <String>{};
    for (final entry in data.entries) {
      final fullPath = prefix.isEmpty ? entry.key : '$prefix.${entry.key}';
      final value = entry.value;
      if (value is Map<String, dynamic> && !isPluralMap(value)) {
        keys.addAll(_flattenKeys(value, fullPath));
      } else {
        keys.add(fullPath);
      }
    }
    return keys;
  }

  /// Resolves a dot-separated key path to its value.
  static Object? _resolveValue(Map<String, dynamic> data, String keyPath) {
    Object? current = data;
    for (final part in keyPath.split('.')) {
      if (current is! Map<String, dynamic>) return null;
      current = current[part];
    }
    return current;
  }
}

/// Result of validation.
class ValidationResult {
  /// Whether validation passed (no errors).
  final bool isValid;

  /// Hard errors that must be fixed.
  final List<String> errors;

  /// Soft warnings about coverage or style.
  final List<String> warnings;

  /// Creates a [ValidationResult].
  const ValidationResult({
    required this.isValid,
    required this.errors,
    required this.warnings,
  });
}
