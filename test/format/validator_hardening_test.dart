import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sway/src/format/locale_file.dart';
import 'package:sway/src/format/locale_id.dart';
import 'package:sway/src/format/rtl_table.dart';
import 'package:sway/src/format/validator.dart';

ParsedLocaleFile _file(String code, Map<String, dynamic> data) =>
    ParsedLocaleFile(languageCode: code, data: data, filePath: '');

List<String> _errors(Map<String, dynamic> en, [Map<String, dynamic>? fr]) =>
    SwayValidator.validate([
      _file('en', en),
      if (fr != null) _file('fr', fr),
    ], baseLocale: 'en').errors;

void main() {
  test('rejects reserved words and names the generated code already uses', () {
    for (final key in ['default', 'continue', 'locale', 'isRtl', 'String']) {
      expect(_errors({key: 'x'}), hasLength(1), reason: key);
    }
    // `locale` is only taken at the root.
    expect(
      _errors({
        'settings': <String, dynamic>{'locale': 'x'},
      }),
      isEmpty,
    );
    expect(_errors({'en': 'English'}).single, contains('locale code'));
  });

  test('rejects values and placeholders that cannot be generated', () {
    expect(_errors({'a': 1}).single, contains('string or an object'));
    expect(
      _errors({
        'a': <dynamic>['x'],
      }).single,
      contains('got a list'),
    );
    expect(_errors({'a': 'x {1}'}).single, contains('invalid placeholder'));
    expect(_errors({'a': 'x {class}'}).single, contains('reserved'));
  });

  test('rejects translations that do not fit the base signature', () {
    expect(
      _errors({'hi': 'Hello'}, {'hi': 'Salut {name}'}).single,
      contains('base locale does not have'),
    );
    expect(
      _errors(
        {
          'n': <String, dynamic>{'other': '{count}'},
        },
        {'n': 'x'},
      ).single,
      contains('base locale has a plural'),
    );
    expect(
      _errors(
        {
          'n': <String, dynamic>{'other': '{count} {name}'},
        },
        {
          'n': <String, dynamic>{'other': '{count} {other_name}'},
        },
      ).single,
      contains('{other_name}'),
    );
  });

  test('finds real duplicate keys and nothing else', () {
    expect(ParsedLocaleFile.detectDuplicateKeys('{"title":"a","title":"b"}'), [
      'title',
    ]);
    expect(
      ParsedLocaleFile.detectDuplicateKeys(
        '{\n "a": {\n  "x": "1",\n  "x": "2"\n }\n}',
      ),
      ['a.x'],
    );
    expect(
      ParsedLocaleFile.detectDuplicateKeys(
        '{"a":{"x":"{\\"x\\":1}"},"b":{"x":"x: }"},"c":[{"x":1},{"x":2}]}',
      ),
      isEmpty,
    );
  });

  test('a duplicate key in a file fails validation', () {
    final dir = Directory.systemTemp.createTempSync('sway_dup_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = p.join(dir.path, 'en.sway.json');
    File(path).writeAsStringSync('{"title": "a", "title": "b"}');

    final result = SwayValidator.validate([ParsedLocaleFile.load(path)]);
    expect(result.errors.single, contains('duplicate key "title"'));
  });

  test('locale codes are canonical and file names are checked', () {
    expect(SwayLocaleId.tryParse('pt-br')?.code, 'pt_BR');
    expect(SwayLocaleId.tryParse('zh_hant_tw')?.code, 'zh_Hant_TW');
    expect(SwayLocaleId.tryParse('strings'), isNull);
    expect(SwayLocaleId.fromFileStem('app_en_US')?.code, 'en_US');
    expect(SwayLocaleId.fromFileStem('app_en')?.code, 'en');
    expect(SwayLocaleId.fromFileStem('strings_de')?.code, 'de');
    expect(SwayLocaleId.fromFileStem('strings'), isNull);
    expect(isRtlLanguage('ar_EG'), isTrue);
    expect(isRtlLanguage('pa_Arab'), isTrue);
    expect(isRtlLanguage('en_US'), isFalse);
  });
}
