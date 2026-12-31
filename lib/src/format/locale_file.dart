/// Loads and parses a single locale JSON file for the Sway format.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'exceptions.dart';
import 'locale_id.dart';

/// Represents a parsed Sway locale file.
class ParsedLocaleFile {
  /// The language code (e.g. `en`, `ar`).
  final String languageCode;

  /// The parsed key-value map from the JSON file.
  final Map<String, dynamic> data;

  /// The source file path.
  final String filePath;

  /// Creates a [ParsedLocaleFile].
  const ParsedLocaleFile({
    required this.languageCode,
    required this.data,
    required this.filePath,
  });

  /// Loads and parses a `.sway.json` file from disk.
  ///
  /// Throws [SwayJsonParseException] for malformed JSON,
  /// [SwayEncodingException] for non-UTF8 files.
  factory ParsedLocaleFile.load(String path) {
    final file = File(path);
    if (!file.existsSync()) {
      throw SwayJsonParseException('Locale file not found', filePath: path);
    }

    String content;
    try {
      content = file.readAsStringSync(encoding: utf8);
    } on FileSystemException {
      throw SwayEncodingException(
        'Non-UTF8 encoding detected in file',
        filePath: path,
      );
    }

    final parsed = _parseJson(content, path);
    final languageCode = _extractLanguageCode(path);

    return ParsedLocaleFile(
      languageCode: languageCode,
      data: parsed,
      filePath: path,
    );
  }

  /// Parses JSON content with detailed error reporting.
  static Map<String, dynamic> _parseJson(String content, String filePath) {
    try {
      final decoded = json.decode(content);
      if (decoded is! Map<String, dynamic>) {
        throw SwayJsonParseException(
          'Root value must be a JSON object, got ${decoded.runtimeType}',
          filePath: filePath,
        );
      }
      return decoded;
    } on FormatException catch (e) {
      throw SwayJsonParseException(e.message, filePath: filePath);
    }
  }

  /// Extracts the language code from a `.sway.json` filename.
  ///
  /// `en.sway.json` → `en`, `ar.sway.json` → `ar`.
  static String _extractLanguageCode(String path) {
    final basename = p.basename(path);
    final parts = basename.split('.');
    if (parts.length < 3 ||
        parts.last != 'json' ||
        parts[parts.length - 2] != 'sway') {
      throw SwayJsonParseException(
        'Invalid Sway locale filename format. Expected <locale>.sway.json, got: $basename',
        filePath: path,
      );
    }
    // `pt_BR.sway.json` and `pt-BR.sway.json` both mean `pt_BR`.
    final stem = parts.sublist(0, parts.length - 2).join('.');
    final locale = SwayLocaleId.tryParse(stem);
    if (locale == null) {
      throw SwayJsonParseException(
        '"$stem" is not a locale code. Use names like en.sway.json, '
        'pt_BR.sway.json or zh_Hant.sway.json',
        filePath: path,
      );
    }
    return locale.code;
  }

  /// Detects keys defined more than once in the same object of a JSON string.
  ///
  /// `json.decode` silently keeps the last value, so this scans the source.
  /// Returns the dot-separated paths of duplicated keys.
  static List<String> detectDuplicateKeys(String content) {
    final duplicates = <String>{};
    // One entry per open object or array; `null` marks an array.
    final scopes = <({Set<String>? keys, String path})>[];
    var lastKey = '';

    var i = 0;
    while (i < content.length) {
      final char = content[i];
      if (char == '{' || char == '[') {
        final parent = scopes.isEmpty ? '' : scopes.last.path;
        final path = lastKey.isEmpty
            ? parent
            : (parent.isEmpty ? lastKey : '$parent.$lastKey');
        scopes.add((keys: char == '{' ? <String>{} : null, path: path));
        lastKey = '';
      } else if (char == '}' || char == ']') {
        if (scopes.isNotEmpty) scopes.removeLast();
        lastKey = '';
      } else if (char == ',') {
        lastKey = '';
      } else if (char == '"') {
        var end = i + 1;
        while (end < content.length && content[end] != '"') {
          end += content[end] == r'\' ? 2 : 1;
        }
        if (end >= content.length) break;
        var next = end + 1;
        while (next < content.length && ' \t\r\n'.contains(content[next])) {
          next++;
        }
        final keys = scopes.isEmpty ? null : scopes.last.keys;
        if (keys != null && next < content.length && content[next] == ':') {
          lastKey = json.decode(content.substring(i, end + 1)) as String;
          if (!keys.add(lastKey)) {
            final path = scopes.last.path;
            duplicates.add(path.isEmpty ? lastKey : '$path.$lastKey');
          }
        }
        i = end;
      }
      i++;
    }
    return duplicates.toList();
  }
}
