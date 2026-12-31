# Sway

<img align="right" width="280" src="branding/demo.gif" alt="Sway overlay: switch language and RTL/LTR in the example app" />

Switch your app's language and preview RTL from a floating button, and optionally generate type-safe strings from nested JSON.

[![pub package](https://img.shields.io/pub/v/sway.svg)](https://pub.dev/packages/sway)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

<br clear="both" />

## Why Sway?

| You want | Sway gives you |
|------|------|
| Check every language and RTL without changing device settings | An in-app debug bubble. Works with gen-l10n, easy_localization, slang or your own setup |
| `context.t.home.welcome(name: ...)` from nested JSON | `dart run sway:codegen` |
| Leave ARB, easy_localization or slang | `dart run sway:migrate`, which reports everything it cannot convert |

For translation features alone, [slang](https://pub.dev/packages/slang), [easy_localization](https://pub.dev/packages/easy_localization) and Flutter's gen-l10n are more mature and have far more users. Sway's difference is the in-app switcher, which you can add to any of them without adopting the rest.

## Install

```bash
flutter pub add sway material_ui
```

Requires Flutter 3.47 or newer.

## Quickstart

**1.** Create `lib/i18n/en.sway.json`:

```json
{
  "home": {
    "welcome": "Welcome, {name}!",
    "itemCount": {
      "one": "{count} item",
      "other": "{count} items"
    }
  }
}
```

**2.** Generate (add `--watch` to regenerate on every save):

```bash
dart run sway:codegen
```

This writes `sway.g.dart` plus one part file per locale next to the JSON.

**3.** Use it in `lib/main.dart`:

```dart
import 'package:material_ui/material_ui.dart';
import 'package:sway/sway.dart';

import 'i18n/sway.g.dart';

void main() => runApp(const MyApp());

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  final _locale = ValueNotifier(const Locale('en'));

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: _locale,
      builder: (context, locale, _) => MaterialApp(
        locale: locale,
        supportedLocales: SwayTranslations.supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        // In `builder`, so pushed routes can read the translations too.
        builder: (context, child) => SwayScope(
          translations: SwayTranslations.forLocale(locale),
          child: Sway.debugOverlay(
            localeListenable: _locale,
            getLocale: () => _locale.value,
            setLocale: (value) => _locale.value = value,
            supportedLocales: SwayTranslations.supportedLocales,
            child: child!,
          ),
        ),
        home: const HomePage(),
      ),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(t.home.welcome(name: 'Darkmintis')),
            Text(t.home.itemCount(count: 2)),
          ],
        ),
      ),
    );
  }
}
```

Apps still on `package:flutter/material.dart` work too: keep your imports and use the delegates from `flutter_localizations`.

## Overlay only (keep ARB, gen-l10n or anything else)

```dart
builder: (context, child) => Sway.debugOverlay(
  localeListenable: localeService, // any Listenable
  getLocale: () => localeService.locale,
  setLocale: localeService.setLocale,
  supportedLocales: AppLocalizations.supportedLocales,
  child: child!,
),
```

More recipes: [doc/OVERLAY_ONLY.md](doc/OVERLAY_ONLY.md)

## Release builds

The bubble shows in debug and profile builds and is **off in release**.

| Flag | Effect |
|------|--------|
| `enabled: false` | Off in every build |
| `debugOnly: true` | Debug builds only (hidden in profile) |
| `enableInRelease: true` | Also on in release, with a red ring round the bubble and a console warning. Anyone holding that build can change the language |

Long-press hides the bubble until hot reload or restart. The bubble uses its own theme, so it looks the same in every app.

## JSON format

| Rule | Example |
|------|---------|
| File name is the locale | `en.sway.json`, `pt_BR.sway.json`, `zh_Hant.sway.json` |
| Keys are Dart identifiers, not reserved words | `continueLabel`, not `continue` |
| Placeholders | `"Hello {name}"` becomes `hello(name: ...)` |
| Plurals | `zero`, `one`, `two`, `few`, `many`, `other` (required), and exact `=0`, `=1`, `=2`... |
| `zero` and `=N` | Match that exact number in every language. The other categories follow CLDR rules |

The base locale defines the API: translations may leave keys out (the base text is used) but cannot add keys or placeholders. Codegen stops with a message on duplicate keys, lists, numbers and anything else it cannot turn into valid Dart.

`SwayTranslations.forLocale` picks the closest file: `pt_BR`, then `pt`, then another `pt_*`, then the base locale. The Icelandic getter is `SwayTranslations.is_`, because `is` is a Dart keyword.

## Config: `lib/i18n/sway.config.json` (optional)

```json
{
  "baseLocale": "en",
  "localeDir": "lib/i18n",
  "outputFile": "lib/i18n/sway.g.dart",
  "fallbackStrategy": "baseLocale"
}
```

| Field | Meaning |
|-------|---------|
| `baseLocale` | Defines the keys and placeholders |
| `localeDir` | Where the `*.sway.json` files are |
| `outputFile` | Main generated file |
| `fallbackStrategy` | For missing strings: `baseLocale` text or the `key` |

## API

| What | How |
|------|------|
| Strings | `context.t.home.welcome(name: 'x')`, `context.sway`, `SwayTranslations.of(context)` |
| Without a context | `SwayTranslations.forLocale(locale)`, `SwayTranslations.en` |
| Overlay under `MaterialApp.builder` | `Sway.debugOverlay(...)` |
| Overlay inside a route | `SwayOverlay(adapter: ..., child: ...)` |
| Adapters | `ListenableLocaleAdapter`, `SwayFormatAdapter`, `IntlAdapter`, `EasyLocalizationAdapter`, `ManualAdapter` |
| Plural category | `resolvePlural('ar', 3)` |

## Migration

```bash
# Always dry-run first
dart run sway:migrate --from arb --input lib/l10n --output lib/i18n --dry-run
dart run sway:migrate --from arb --input lib/l10n --output lib/i18n
dart run sway:migrate --from easy_localization --input assets/translations --output lib/i18n
dart run sway:migrate --from slang --input lib/i18n --output lib/i18n_migrated
```

Sources are never modified. Anything not migrated is listed and the command exits with an error. See [doc/MIGRATION.md](doc/MIGRATION.md).

## Platforms

Android, iOS, web, macOS, Windows, Linux. The command-line tools run on your development machine.

## Limitations

- Placeholders are `String` (`count` is `num`). Format dates and money before passing them in.
- No ICU `select`, gender or ordinal forms.
- No `build_runner` builder; use `dart run sway:codegen --watch`.
- Migration reads JSON and ARB only (no YAML or CSV) and does not read subfolders.
- Codegen and migration are newer than the overlay: review the output.

## Example

```bash
cd example
flutter run
```

## License

MIT, see [LICENSE](LICENSE).
