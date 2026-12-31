import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sway/src/migrate/migrator.dart';

void main() {
  late Directory root;
  late Directory input;
  late Directory output;

  setUp(() {
    root = Directory.systemTemp.createTempSync('sway_migrate_');
    input = Directory(p.join(root.path, 'in'))..createSync();
    output = Directory(p.join(root.path, 'out'));
  });
  tearDown(() => root.deleteSync(recursive: true));

  void source(String name, Object content) {
    final file = File(p.join(input.path, name));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(content is String ? content : json.encode(content));
  }

  MigrationReport run(String from, {bool nest = false}) => migrateLocales(
    from: from,
    input: input,
    output: output,
    nestOnPrefix: nest,
  );

  Map<String, dynamic> read(String locale) => json.decode(
    File(p.join(output.path, '$locale.sway.json')).readAsStringSync(),
  ) as Map<String, dynamic>;

  test('regional ARB files keep their own locale', () {
    source('app_en_US.arb', {'hello': 'Howdy'});
    source('app_es_US.arb', {'hello': 'Hola'});
    source('app_zh_Hant.arb', {'hello': '妳好'});

    expect(run('arb').errors, isEmpty);
    expect(read('en_US'), {'hello': 'Howdy'});
    expect(read('es_US'), {'hello': 'Hola'});
    expect(read('zh_Hant'), {'hello': '妳好'});
  });

  test('two files for one locale are reported, not overwritten', () {
    source('app_en.arb', {'a': '1'});
    source('intl_en.arb', {'a': '2'});
    source('app_de.arb', {'a': '3'});

    final report = run('arb');
    expect(report.errors.single, contains('are all "en"'));
    expect(File(p.join(output.path, 'en.sway.json')).existsSync(), isFalse);
    expect(read('de'), {'a': '3'});
  });

  test('slang default file names map to locales', () {
    source('strings.i18n.json', {'a': 'x'});
    source('strings_de.i18n.json', {'a': 'y'});

    expect(run('slang').errors, isEmpty);
    expect(read('en'), {'a': 'x'});
    expect(read('de'), {'a': 'y'});
  });

  test('values Sway cannot hold are errors, numbers are kept as text', () {
    source('en.json', {
      'list': ['a', 'b'],
      'nothing': null,
      'n': 5,
      'nested': {
        'deep': [1],
      },
    });

    final report = run('easy_localization');
    expect(report.errors, hasLength(3));
    expect(report.errors.join(), contains('"nested.deep"'));
    expect(report.errors.join(), contains('["a","b"]'));
    expect(read('en')['n'], '5');
  });

  test('text around an ICU plural is kept in every form', () {
    source('app_en.arb', {
      'files': 'You have {n, plural, one{1 file} other{{n} files}} selected.',
    });

    expect(run('arb').errors, isEmpty);
    expect(read('en')['files'], {
      'one': 'You have 1 file selected.',
      'other': 'You have {count} files selected.',
    });
  });

  test('ICU that cannot be converted is kept and flagged', () {
    const values = {
      'noSpace': '{g,select, male{he} other{they}}',
      'two': '{a, plural, other{x}} {b, plural, other{y}}',
      'offset': '{n, plural, offset:1 other{#}}',
    };
    source('app_en.arb', {
      ...values,
      'price': '{value}',
      '@price': {
        'placeholders': {
          'value': {'type': 'double', 'format': 'currency'},
        },
      },
      'pick': '{n, plural, one{Please select one} other{Please select {n}}}',
    });

    final report = run('arb');
    expect(
      report.manualKeys,
      unorderedEquals(['en: noSpace', 'en: two', 'en: offset', 'en: price']),
    );
    final en = read('en');
    for (final entry in values.entries) {
      expect(en[entry.key], entry.value);
    }
    expect((en['pick'] as Map)['other'], 'Please select {count}');
  });

  test('exact ARB plurals stay exact when a category would change them', () {
    const icu =
        '{count, plural, =1{one} =2{a pair} =5{five} other{{count} things}}';
    source('app_en.arb', {'k': icu});
    source('app_fr.arb', {'k': icu});

    run('arb');
    expect((read('en')['k'] as Map).keys, ['one', '=2', '=5', 'other']);
    // French "one" includes 0, so "=1" must not become "one".
    expect((read('fr')['k'] as Map).keys, ['=1', '=2', '=5', 'other']);
  });

  test('slang interpolation, escapes and plural parameters', () {
    source('en.i18n.json', {
      'brace': r'Hi ${name}!',
      'price': r'Costs $5 or \$x',
      'apples': {'one': r'$n apple', 'other': r'$n apples'},
      'pears(param=amount)': {'other': r'$amount pears'},
      'expr': r'${name.length} letters',
      'link': '@:brace',
    });

    final report = run('slang');
    final en = read('en');
    expect(en['brace'], 'Hi {name}!');
    expect(en['price'], r'Costs $5 or $x');
    expect((en['apples'] as Map)['other'], '{count} apples');
    expect((en['pears'] as Map)['other'], '{count} pears');
    expect(report.manualKeys, ['en: expr', 'en: link']);
  });

  test('easy_localization plural {} becomes {count}', () {
    source('en.json', {
      'items': {'one': '{} item', 'other': '{} items'},
    });

    expect(run('easy_localization').errors, isEmpty);
    expect(read('en')['items'], {
      'one': '{count} item',
      'other': '{count} items',
    });
  });

  test('--nest-on-prefix never drops or reshapes colliding keys', () {
    source('app_en.arb', {
      'home': 'Home',
      'home_title': 'Title',
      'filter_one': 'One',
      'filter_other': 'Others',
      'action_continue': 'Go',
      'page_name': 'Name',
    });

    expect(run('arb', nest: true).errors, isEmpty);
    expect(read('en'), {
      'home': 'Home',
      'home_title': 'Title',
      'filter_one': 'One',
      'filter_other': 'Others',
      'action_continue': 'Go',
      'page': {'name': 'Name'},
    });
  });

  test('duplicate keys, subfolders and unknown names are errors', () {
    source('en.json', '{"a": "1", "a": "2"}');
    source('config.json', {'x': 'y'});
    source(p.join('extra', 'de.json'), {'a': 'b'});

    final errors = run('easy_localization').errors.join('\n');
    expect(errors, contains('duplicate keys a'));
    expect(errors, contains('cannot tell its locale'));
    expect(errors, contains('subfolders are not read'));
  });

  test('keys codegen would reject are reported during migration', () {
    source('en.json', {'default': 'x'});

    expect(
      run('easy_localization').warnings.join(),
      contains('codegen will reject this'),
    );
    expect(read('en'), {'default': 'x'});
  });
}
