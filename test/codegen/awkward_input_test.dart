import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'awkward/sway.g.dart';

/// `awkward/` holds hostile input and the code generated from it. Regenerate
/// with:
/// `dart run sway:codegen --input test/codegen/awkward --output test/codegen/awkward/sway.g.dart`
void main() {
  final root = Directory.current.path;
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  final dart = flutterRoot == null
      ? 'dart'
      : p.join(flutterRoot, 'bin', 'dart');

  Future<ProcessResult> run(List<String> args) =>
      Process.run(dart, args, runInShell: Platform.isWindows);

  test(
    'code generated from awkward input matches and passes the analyzer',
    () async {
      // Inside the package so `package:sway` resolves; not under `build/`,
      // which the analyzer skips.
      final out = Directory(p.join(root, 'test', 'codegen'))
          .createTempSync('out_');
      addTearDown(() => out.deleteSync(recursive: true));

      final generated = await run([
        'run',
        p.join(root, 'bin', 'codegen.dart'),
        '--input',
        p.join(root, 'test', 'codegen', 'awkward'),
        '--output',
        p.join(out.path, 'sway.g.dart'),
      ]);
      expect(generated.exitCode, 0, reason: '${generated.stderr}');

      for (final file in out.listSync().whereType<File>()) {
        final committed = File(
          p.join(root, 'test', 'codegen', 'awkward', p.basename(file.path)),
        ).readAsStringSync().replaceAll('\r\n', '\n');
        expect(file.readAsStringSync(), committed, reason: file.path);
      }

      // Apps on material_ui and on legacy Material must both accept it.
      for (final (name, library) in const [
        ('material_ui', 'package:material_ui/material_ui.dart'),
        ('legacy', 'package:flutter/material.dart'),
      ]) {
        File(p.join(out.path, 'app_$name.dart')).writeAsStringSync('''
// ignore_for_file: deprecated_member_use
import '$library';

import 'sway.g.dart';

Widget app(Locale locale) => MaterialApp(
      supportedLocales: SwayTranslations.supportedLocales,
      builder: (context, child) => SwayScope(
        translations: SwayTranslations.forLocale(locale),
        child: child!,
      ),
      home: Builder(builder: (context) => Text(context.t.size(n: '1'))),
    );
''');
      }

      final analyzed = await run(['analyze', '--fatal-infos', out.path]);
      expect(analyzed.exitCode, 0, reason: '${analyzed.stdout}');
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test('strings keep newlines, quotes, dollars and placeholders', () {
    final t = SwayTranslations.en;
    expect(t.body, 'Line one\nLine two\r\nLine three');
    expect(t.size(n: '4'), '4px');
    expect(t.names(name: 'cat'), 'cats and cat_x');
    expect(t.quotes(name: 'n', x: 'y'), 'it\'s \$5 \\ "ok" \$y */ n');
    expect(t.price(price: '9'), r'$9');
    expect(t.a.b.c, 'ab');
    expect(t.aB.d, 'aB');
    expect(t.title, 'lower');
    expect(t.Title.sub, 'upper');
  });

  test('exact plural forms and zero win over categories', () {
    final t = SwayTranslations.en;
    expect(t.items(count: 0), 'none');
    expect(t.items(count: 1), 'a single item');
    expect(t.items(count: 3), 'three items');
    expect(t.items(count: 5), '5 items');
    expect(t.files(count: 0), 'no files');
    expect(t.onlyOther(count: 2), 'x2y');
  });

  test('untranslated plurals keep the base language rules', () {
    // Icelandic would pick "one" for 21; the fallback text is English.
    expect(SwayTranslations.is_.files(count: 21), '21 files');
  });

  test('regional, script and reserved-word locales resolve', () {
    String code(Locale locale) =>
        SwayTranslations.forLocale(locale).locale.toLanguageTag();

    expect(code(const Locale('pt', 'BR')), 'pt-BR');
    expect(code(const Locale('pt', 'PT')), 'pt-PT');
    expect(code(const Locale('pt', 'AO')), startsWith('pt-'));
    expect(code(const Locale('pt')), startsWith('pt-'));
    expect(code(const Locale('zh', 'TW')), 'zh-Hant');
    expect(code(const Locale('zh', 'CN')), 'zh-Hans');
    expect(code(const Locale('is')), 'is');
    expect(code(const Locale('ar', 'EG')), 'ar-EG');
    expect(code(const Locale('en', 'GB')), 'en');
    expect(code(const Locale('xx')), 'en');

    final arabic = SwayTranslations.forLocale(const Locale('ar', 'EG'));
    expect(arabic.isRtl, isTrue);
    expect(arabic.files(count: 3), '3 قليل');
    expect(
      SwayTranslations.supportedLocales,
      contains(const Locale('pt', 'BR')),
    );
  });
}
