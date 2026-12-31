/// Converts ARB, easy_localization and slang locale files to `.sway.json`.
///
/// Rule: nothing is dropped or overwritten silently. Anything that cannot be
/// converted is listed in [MigrationReport.errors] or
/// [MigrationReport.manualKeys].
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../format/identifiers.dart';
import '../format/locale_file.dart';
import '../format/locale_id.dart';
import '../format/plural_rules.dart';
import '../format/validator.dart';

/// Source formats [migrateLocales] understands.
const List<String> kMigrationFormats = ['arb', 'easy_localization', 'slang'];

/// Outcome of a migration run.
class MigrationReport {
  /// Locale code → number of migrated keys.
  final Map<String, int> migratedKeys = {};

  /// Changes made on the way that are worth reviewing.
  final List<String> warnings = [];

  /// Files or values that were not migrated.
  final List<String> errors = [];

  /// Keys copied as they were that need hand editing.
  final List<String> manualKeys = [];
}

/// Migrates every locale file directly inside [input] into [output].
///
/// [baseLocale] names the locale of slang files that carry none
/// (`strings.i18n.json`).
MigrationReport migrateLocales({
  required String from,
  required Directory input,
  required Directory output,
  bool dryRun = false,
  bool force = false,
  bool nestOnPrefix = false,
  String baseLocale = 'en',
}) {
  final report = MigrationReport();
  final sources = <File>[];
  for (final entity in input.listSync()) {
    if (entity is File && _isLocaleFile(entity.path, from)) {
      sources.add(entity);
    } else if (entity is Directory &&
        !p.equals(entity.path, output.path) &&
        entity
            .listSync(recursive: true)
            .any((e) => e is File && _isLocaleFile(e.path, from))) {
      report.errors.add(
        '${entity.path}: subfolders are not read — its files were not migrated. '
        'Run the command again with --input on that folder and a separate '
        '--output.',
      );
    }
  }
  sources.sort((a, b) => a.path.compareTo(b.path));

  if (sources.isEmpty) {
    report.errors.add('No locale files found for format: $from');
    return report;
  }

  if (!dryRun &&
      !force &&
      output.existsSync() &&
      output.listSync().whereType<File>().any(
        (f) => f.path.endsWith('.sway.json'),
      )) {
    report.errors.add(
      'Output directory is not empty: ${output.path}. '
      'Pass --force to overwrite.',
    );
    return report;
  }

  // Read everything first: two files must never fight over one output file.
  final byLocale = <String, List<(File, Map<String, dynamic>)>>{};
  for (final file in sources) {
    final data = _read(file, report);
    if (data == null) continue;
    final locale = _localeOf(file, data, from, baseLocale, report);
    if (locale == null) {
      report.errors.add(
        '${file.path}: cannot tell its locale from the file name — not migrated',
      );
      continue;
    }
    byLocale.putIfAbsent(locale, () => []).add((file, data));
  }

  final nesting = from == 'arb' && nestOnPrefix
      ? _planNesting([
          for (final files in byLocale.values)
            for (final (_, data) in files)
              ...data.keys.where((k) => !k.startsWith('@')),
        ], report)
      : const <String, List<String>>{};

  final converted = <ParsedLocaleFile>[];
  for (final entry in byLocale.entries) {
    final locale = entry.key;
    if (entry.value.length > 1) {
      report.errors.add(
        '${entry.value.map((f) => f.$1.path).join(' and ')} are all "$locale" '
        '— none of them was migrated. Merge them into one file and re-run.',
      );
      continue;
    }
    final (file, data) = entry.value.single;
    final converter = _Converter(locale, report);
    final result = switch (from) {
      'arb' => converter.arb(data, nesting),
      'easy_localization' => converter.easy(data, ''),
      'slang' => converter.slang(data, ''),
      _ => throw UnsupportedError('Format not implemented: $from'),
    };
    if (result.isEmpty) {
      report.warnings.add('Skipped empty locale file: ${file.path}');
      continue;
    }
    report.migratedKeys[locale] = _countKeys(result);
    converted.add(
      ParsedLocaleFile(languageCode: locale, data: result, filePath: ''),
    );
  }

  if (!dryRun && converted.isNotEmpty) {
    output.createSync(recursive: true);
    for (final file in converted) {
      File(p.join(output.path, '${file.languageCode}.sway.json'))
          .writeAsStringSync(
            '${const JsonEncoder.withIndent('  ').convert(file.data)}\n',
          );
    }
  }

  _previewCodegen(converted, baseLocale, report);
  return report;
}

/// Reports now what `sway:codegen` would reject later.
void _previewCodegen(
  List<ParsedLocaleFile> files,
  String baseLocale,
  MigrationReport report,
) {
  if (files.isEmpty) return;
  final base = SwayLocaleId.tryParse(baseLocale)?.code ?? baseLocale;
  final result = SwayValidator.validate(
    files,
    baseLocale: files.any((f) => f.languageCode == base)
        ? base
        : files.first.languageCode,
  );
  for (final error in result.errors) {
    report.warnings.add('codegen will reject this until fixed: $error');
  }
}

bool _isLocaleFile(String path, String format) {
  final name = p.basename(path).toLowerCase();
  if (name.endsWith('.sway.json') || name == 'sway.config.json') return false;
  return switch (format) {
    'arb' => name.endsWith('.arb'),
    'easy_localization' =>
      name.endsWith('.json') ||
          name.endsWith('.yaml') ||
          name.endsWith('.yml') ||
          name.endsWith('.csv'),
    'slang' => name.endsWith('.i18n.json') || name.endsWith('.i18n.yaml'),
    _ => false,
  };
}

Map<String, dynamic>? _read(File file, MigrationReport report) {
  final lower = file.path.toLowerCase();
  if (lower.endsWith('.yaml') ||
      lower.endsWith('.yml') ||
      lower.endsWith('.csv')) {
    report.errors.add(
      '${file.path}: YAML/CSV is not supported (not migrated). '
      'Convert to JSON first, then re-run.',
    );
    return null;
  }
  try {
    final content = file.readAsStringSync();
    final data = json.decode(content);
    if (data is! Map<String, dynamic>) {
      report.errors.add('${file.path}: root must be a JSON object');
      return null;
    }
    final duplicates = ParsedLocaleFile.detectDuplicateKeys(content);
    if (duplicates.isNotEmpty) {
      report.errors.add(
        '${file.path}: duplicate keys ${duplicates.join(', ')} — not migrated, '
        'because only one value of each could be kept',
      );
      return null;
    }
    return data;
  } catch (e) {
    report.errors.add('Failed to migrate ${file.path}: $e');
    return null;
  }
}

String? _localeOf(
  File file,
  Map<String, dynamic> data,
  String format,
  String baseLocale,
  MigrationReport report,
) {
  var stem = p.basenameWithoutExtension(file.path);
  if (format == 'slang' && stem.endsWith('.i18n')) {
    stem = stem.substring(0, stem.length - '.i18n'.length);
  }
  final fromName = SwayLocaleId.fromFileStem(stem);

  if (format == 'arb') {
    final declared = data['@@locale'];
    final fromData = declared is String
        ? SwayLocaleId.tryParse(declared)
        : null;
    if (fromData != null) {
      if (fromName != null && fromName.code != fromData.code) {
        report.warnings.add(
          '${file.path}: file name says "${fromName.code}" but @@locale says '
          '"${fromData.code}" — used @@locale',
        );
      }
      return fromData.code;
    }
  }
  if (fromName != null) return fromName.code;
  if (format == 'slang') {
    final base = SwayLocaleId.tryParse(baseLocale)?.code ?? baseLocale;
    report.warnings.add(
      '${file.path}: no locale in the file name — treated as the base locale '
      '"$base" (change with --base-locale)',
    );
    return base;
  }
  return null;
}

/// ARB key → nested path for `--nest-on-prefix`, decided across all locales so
/// that every file ends up with the same shape.
Map<String, List<String>> _planNesting(
  Iterable<String> keys,
  MigrationReport report,
) {
  final paths = <String, List<String>>{};
  for (final key in keys.toSet()) {
    final parts = key.split('_');
    paths[key] = parts.every((part) => invalidKeyReason(part) == null)
        ? parts
        : [key];
  }

  final leaves = {for (final path in paths.values) path.join('.')};
  final children = <String, Set<String>>{};
  for (final path in paths.values) {
    for (var i = 1; i < path.length; i++) {
      children.putIfAbsent(path.sublist(0, i).join('.'), () => {}).add(path[i]);
    }
  }

  for (final entry in paths.entries.toList()) {
    final path = entry.value;
    var clash = false;
    for (var i = 1; i < path.length; i++) {
      final parent = path.sublist(0, i).join('.');
      // `home` next to `home_title`, or `filter_one` + `filter_other`, which
      // nested would turn into a plural object.
      if (leaves.contains(parent) ||
          (i == path.length - 1 && children[parent]!.every(isPluralKey))) {
        clash = true;
      }
    }
    if (clash) {
      paths[entry.key] = [entry.key];
      report.warnings.add(
        'Key "${entry.key}" kept flat: nesting it would change or collide '
        'with another key',
      );
    }
  }
  return paths;
}

int _countKeys(Map<String, dynamic> map) {
  var count = 0;
  for (final value in map.values) {
    count += value is Map<String, dynamic> && !isPluralMap(value)
        ? _countKeys(value)
        : 1;
  }
  return count;
}

/// Converts the contents of one source file.
class _Converter {
  final String locale;
  final MigrationReport report;

  _Converter(this.locale, this.report);

  void _manual(String key, String why) {
    final entry = '$locale: $key';
    if (!report.manualKeys.contains(entry)) report.manualKeys.add(entry);
    report.warnings.add('$locale: key "$key": $why');
  }

  void _note(String key, String what) =>
      report.warnings.add('$locale: key "$key": $what');

  /// Returns the value as text, or `null` after reporting why it was not
  /// migrated.
  String? _text(Object? value, String path) {
    if (value is String) return value;
    if (value is num || value is bool) {
      _note(path, '$value is not text — stored as "$value"');
      return '$value';
    }
    var shown = json.encode(value);
    if (shown.length > 60) shown = '${shown.substring(0, 60)}…';
    report.errors.add(
      '$locale: key "$path" NOT migrated — Sway has no '
      '${value is List ? 'list' : 'null'} values: $shown',
    );
    return null;
  }

  static String _join(String prefix, String key) =>
      prefix.isEmpty ? key : '$prefix.$key';

  // ARB ----------------------------------------------------------------------

  Map<String, dynamic> arb(
    Map<String, dynamic> source,
    Map<String, List<String>> nesting,
  ) {
    final result = <String, dynamic>{};
    for (final entry in source.entries) {
      final key = entry.key;
      if (key.startsWith('@')) {
        _checkArbMetadata(key, entry.value);
        continue;
      }
      final text = _text(entry.value, key);
      if (text == null) continue;

      final path = nesting[key] ?? [key];
      var current = result;
      for (final part in path.take(path.length - 1)) {
        current = current.putIfAbsent(
          part,
          () => <String, dynamic>{},
        ) as Map<String, dynamic>;
      }
      current[path.last] = _icu(text, key);
    }
    return result;
  }

  void _checkArbMetadata(String key, Object? value) {
    if (key.startsWith('@@') || value is! Map) return;
    final placeholders = value['placeholders'];
    if (placeholders is! Map) return;
    for (final entry in placeholders.entries) {
      final spec = entry.value;
      // Plural counts need no format; anything else would be lost.
      if (spec is Map && spec['format'] != null) {
        _manual(
          key.substring(1),
          '{${entry.key}} has format "${spec['format']}" — Sway placeholders '
          'are plain text, so format the value before passing it',
        );
      }
    }
  }

  static final _typedArgument = RegExp(
    r'\{\s*([A-Za-z_]\w*)\s*,\s*'
    r'(plural|selectordinal|select|number|date|time)\b',
  );
  static final _pluralCase = RegExp(r'\s*(=\d+|[a-z]+)\s*\{');

  /// Index of the brace closing the one at [open], or -1.
  static int _closing(String value, int open) {
    var depth = 0;
    for (var i = open; i < value.length; i++) {
      if (value[i] == '{') depth++;
      if (value[i] == '}') {
        depth--;
        if (depth == 0) return i;
      }
    }
    return -1;
  }

  /// Returns [value] unchanged, or a plural map for one ICU plural. Text around
  /// the plural is copied into every form.
  Object _icu(String value, String key) {
    final arguments = _typedArgument.allMatches(value).toList();
    if (arguments.isEmpty) return value;

    Object keep(String why) {
      _manual(key, '$why — left as the original string');
      return value;
    }

    final argument = arguments.first;
    final type = argument.group(2)!;
    if (arguments.length > 1) return keep('nested or multiple ICU arguments');
    if (type != 'plural') return keep('ICU $type is unsupported');

    final variable = argument.group(1)!;
    final end = _closing(value, argument.start);
    var position = value.indexOf(',', argument.end);
    if (end < 0 || position < 0 || position > end) {
      return keep('ICU plural could not be parsed');
    }
    position++;

    final forms = <String, String>{};
    while (value.substring(position, end).trim().isNotEmpty) {
      final match = _pluralCase.matchAsPrefix(value, position);
      if (match == null) return keep('ICU plural could not be parsed');
      final category = match.group(1)!;
      final close = _closing(value, match.end - 1);
      if (close < 0 ||
          close >= end ||
          !isPluralKey(category) ||
          forms.containsKey(category)) {
        return keep('ICU plural could not be parsed');
      }
      forms[category] = value.substring(match.end, close);
      position = close + 1;
    }
    if (!forms.containsKey('other')) return keep('ICU plural has no "other"');

    final prefix = value.substring(0, argument.start);
    final suffix = value.substring(end + 1);
    if (variable != 'count' && value.contains('{count}')) {
      return keep('has both a {count} and a plural on "$variable"');
    }
    String normalise(String text) =>
        variable == 'count' ? text : text.replaceAll('{$variable}', '{count}');

    final result = <String, String>{};
    for (final entry in forms.entries) {
      final text =
          normalise(prefix) +
          normalise(entry.value.replaceAll('#', '{count}')) +
          normalise(suffix);
      final category = _categoryFor(entry.key, forms);
      if (category != entry.key) {
        _note(key, 'ICU plural "${entry.key}" mapped to "$category"');
      }
      result[category] = text;
    }
    if (prefix.isNotEmpty || suffix.isNotEmpty) {
      _note(key, 'text around the plural was copied into every form');
    }
    if (variable != 'count') {
      _note(key, 'ICU plural variable "$variable" mapped to {count}');
    }
    return result;
  }

  /// `=0` is Sway's `zero`. `=1`/`=2` become `one`/`two` only when that
  /// category means exactly that number here; otherwise they stay exact.
  String _categoryFor(String icu, Map<String, String> forms) {
    bool only(PluralCategory category, int number) =>
        [
          for (var n = 0; n <= 200; n++)
            if (resolvePlural(locale, n) == category) n,
        ].join(',') ==
        '$number';

    if (icu == '=0' && !forms.containsKey('zero')) return 'zero';
    if (icu == '=1' &&
        !forms.containsKey('one') &&
        only(PluralCategory.one, 1)) {
      return 'one';
    }
    if (icu == '=2' &&
        !forms.containsKey('two') &&
        only(PluralCategory.two, 2)) {
      return 'two';
    }
    return icu;
  }

  // easy_localization --------------------------------------------------------

  static final _linked = RegExp(r'@(\.\w+)?:');

  Map<String, dynamic> easy(Map<String, dynamic> source, String prefix) {
    final result = <String, dynamic>{};
    for (final entry in source.entries) {
      final path = _join(prefix, entry.key);
      final value = entry.value;
      if (value is Map<String, dynamic>) {
        result[entry.key] = isPluralMap(value)
            ? {
                for (final form in value.entries)
                  form.key: _easyPlural(form.value as String, path),
              }
            : easy(value, path);
        continue;
      }
      var text = _text(value, path);
      if (text == null) continue;

      var index = 0;
      text = text.replaceAllMapped(RegExp(r'\{\}'), (_) {
        index++;
        _note(
          path,
          'positional placeholder {} became {arg$index} — rename for clarity',
        );
        return '{arg$index}';
      });
      text = text.replaceAllMapped(RegExp(r'\{(\d+)\}'), (match) {
        final number = int.parse(match.group(1)!) + 1;
        _note(path, 'placeholder {${match.group(1)}} became {arg$number}');
        return '{arg$number}';
      });
      if (_linked.hasMatch(text)) {
        _manual(path, 'linked message (@:) — copy the target text here');
      }
      result[entry.key] = text;
    }
    return result;
  }

  /// In a plural form, easy_localization's `{}` is the number itself.
  String _easyPlural(String value, String path) {
    if (_linked.hasMatch(value)) {
      _manual(path, 'linked message (@:) — copy the target text here');
    }
    if (!value.contains('{}')) return value;
    _note(path, '{} in a plural form became {count}');
    return value.replaceAll('{}', '{count}');
  }

  // slang --------------------------------------------------------------------

  static final _modifiedKey = RegExp(r'^([^(]+)\((.*)\)$');
  static final _slangSyntax = RegExp(
    r'\\\$' // escaped dollar
    r'|\$\{\s*([A-Za-z_]\w*)\s*\}' // ${name}
    r'|\$\{' // ${expression}
    r'|\$([A-Za-z_]\w*)' // $name
    r'|\{\{\s*([A-Za-z_]\w*)\s*\}\}', // {{name}}
  );

  Map<String, dynamic> slang(Map<String, dynamic> source, String prefix) {
    final result = <String, dynamic>{};
    for (final entry in source.entries) {
      var key = entry.key;
      var countName = 'n';

      final modified = _modifiedKey.firstMatch(key);
      if (modified != null) {
        final modifiers = [
          for (final m in modified.group(2)!.split(',')) m.trim(),
        ];
        final understood = modifiers.every(
          (m) =>
              m == 'plural' ||
              m == 'cardinal' ||
              m == 'map' ||
              m.startsWith('param='),
        );
        if (understood) {
          key = modified.group(1)!.trim();
          for (final m in modifiers) {
            if (m.startsWith('param=')) countName = m.substring(6).trim();
          }
          _note(
            _join(prefix, key),
            'slang modifier "(${modified.group(2)})" '
            'removed',
          );
        } else {
          _manual(
            _join(prefix, key),
            'slang modifier "(${modified.group(2)})" is unsupported',
          );
        }
      }

      final path = _join(prefix, key);
      final value = entry.value;
      if (result.containsKey(key)) {
        report.errors.add(
          '$locale: key "$path" NOT migrated — defined twice '
          'once modifiers are removed',
        );
        continue;
      }
      if (value is Map<String, dynamic>) {
        if (isPluralMap(value)) {
          result[key] = {
            for (final form in value.entries)
              form.key: _slangPlural(form.value as String, path, countName),
          };
        } else {
          if (value.keys.any((k) => k.startsWith('('))) {
            _manual(path, 'slang context/enum variant is unsupported');
          }
          result[key] = slang(value, path);
        }
        continue;
      }
      final text = _text(value, path);
      if (text != null) result[key] = _slangText(text, path);
    }
    return result;
  }

  String _slangPlural(String value, String path, String countName) {
    final text = _slangText(value, path);
    if (!text.contains('{$countName}')) return text;
    _note(path, 'plural parameter {$countName} became {count}');
    return text.replaceAll('{$countName}', '{count}');
  }

  String _slangText(String value, String path) {
    if (value.startsWith('@:') || value.contains(' @:')) {
      _manual(path, 'linked message (@:) — copy the target text here');
    }
    return value.replaceAllMapped(_slangSyntax, (match) {
      final found = match.group(0)!;
      if (found == r'\$') return r'$';
      if (found == r'${') {
        _manual(path, r'uses a ${expression} — compute it in app code');
        return found;
      }
      if (match.group(3) != null) {
        _note(path, '$found became {${match.group(3)}}');
      }
      return '{${match.group(1) ?? match.group(2) ?? match.group(3)}}';
    });
  }
}
