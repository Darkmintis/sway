// The overlay must also work in apps still on the deprecated Material library.
// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as ui show Icons;
import 'package:sway/sway.dart';

void main() {
  testWidgets('works under a legacy MaterialApp builder', (tester) async {
    SwayOverlay.clearPersistedPositionForTest();
    addTearDown(SwayOverlay.clearPersistedPositionForTest);
    final locale = ValueNotifier<Locale>(const Locale('en'));
    final codes = [
      for (final code in 'en ar de es fr it ja ko pl'.split(' ')) Locale(code),
    ];

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => Sway.debugOverlay(
          localeListenable: locale,
          getLocale: () => locale.value,
          setLocale: (value) => locale.value = value,
          supportedLocales: codes,
          child: child!,
        ),
        home: const Scaffold(body: Text('body')),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(ui.Icons.translate_rounded));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Nine locales, so the search field (the pickiest widget) is shown.
    await tester.enterText(find.byType(EditableText), 'deu');
    await tester.pumpAndSettle();
    await tester.longPress(find.byType(EditableText));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Deutsch'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(locale.value, const Locale('de'));
  });
}
