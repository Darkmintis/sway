/// Sway Migration CLI — converts ARB, easy_localization, or slang formats
/// into Sway's `.sway.json` format.
///
/// Usage: `dart run sway:migrate --from arb --input dir --output dir`
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sway/src/migrate/migrator.dart';

void main(List<String> arguments) {
  String? from;
  String? input;
  String? output;
  var baseLocale = 'en';
  var dryRun = false;
  var force = false;
  var nestOnPrefix = false;
  var help = false;

  for (var i = 0; i < arguments.length; i++) {
    final hasValue = i + 1 < arguments.length;
    switch (arguments[i]) {
      case '--from':
        if (hasValue) from = arguments[++i];
      case '--input':
        if (hasValue) input = arguments[++i];
      case '--output':
        if (hasValue) output = arguments[++i];
      case '--base-locale':
        if (hasValue) baseLocale = arguments[++i];
      case '--dry-run':
        dryRun = true;
      case '--force':
        force = true;
      case '--nest-on-prefix':
        nestOnPrefix = true;
      case '--help':
      case '-h':
        help = true;
    }
  }

  String? problem;
  if (!help) {
    if (from == null || input == null) {
      problem = '--from and --input are required';
    } else if (!kMigrationFormats.contains(from)) {
      problem = '--from must be one of: ${kMigrationFormats.join(', ')}';
    } else if (!Directory(input).existsSync()) {
      problem = 'input directory does not exist: $input';
    }
  }
  if (help || problem != null) {
    if (problem != null) stderr.writeln('Error: $problem');
    _printUsage();
    exit(help ? 0 : 1);
  }

  try {
    final report = migrateLocales(
      from: from!,
      input: Directory(input!),
      output: Directory(output ?? p.join(input, '..', 'i18n_migrated')),
      dryRun: dryRun,
      force: force,
      nestOnPrefix: nestOnPrefix,
      baseLocale: baseLocale,
    );
    _printReport(report);
    exit(report.errors.isEmpty ? 0 : 1);
  } catch (e) {
    stderr.writeln('Error: $e');
    exit(1);
  }
}

void _printUsage() {
  stdout.writeln('''
Sway Migration CLI

Usage:
  dart run sway:migrate --from <format> --input <dir> [options]

Options:
  --from <format>        Source format: arb, easy_localization, slang
  --input <dir>          Directory containing source locale files
  --output <dir>         Output directory (default: ../i18n_migrated)
  --base-locale <code>   Locale of slang files without one (default: en)
  --dry-run              Print summary without writing files
  --force                Write into non-empty output directory
  --nest-on-prefix       Split underscore-separated ARB keys into nesting
  -h, --help             Show this help''');
}

void _printReport(MigrationReport report) {
  stdout.writeln();
  stdout.writeln('=== Sway Migration Report ===');
  stdout.writeln();

  if (report.migratedKeys.isNotEmpty) {
    stdout.writeln('Migrated:');
    for (final entry in report.migratedKeys.entries) {
      stdout.writeln('  ${entry.key}: ${entry.value} keys');
    }
    stdout.writeln(
      '  Total: ${report.migratedKeys.values.fold(0, (a, b) => a + b)} keys',
    );
  }

  void section(String title, String bullet, List<String> lines) {
    if (lines.isEmpty) return;
    stdout.writeln();
    stdout.writeln('$title (${lines.length}):');
    for (final line in lines) {
      stdout.writeln('  $bullet $line');
    }
  }

  section('Needs manual conversion', '•', report.manualKeys);
  section('Warnings', '!', report.warnings);
  section('Errors', 'x', report.errors);
  stdout.writeln();
}
