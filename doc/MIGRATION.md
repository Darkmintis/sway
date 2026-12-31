# Migration guide

Convert existing localization files into Sway's `.sway.json` format.

```bash
dart run sway:migrate --from <arb|easy_localization|slang> \
  --input <source_dir> \
  --output <dest_dir> \
  [--dry-run] [--force] [--nest-on-prefix] [--base-locale <code>]
```

**Always run `--dry-run` first.** Sources are never modified.

Nothing is dropped silently. The report has three lists:

| List | Meaning |
|------|---------|
| Errors | Not migrated (the command exits with code 1): lists, `null`, YAML/CSV, subfolders, two files for one locale, duplicate keys |
| Needs manual conversion | Copied as it was: ICU `select`, nested ICU, linked messages, formatted placeholders, unsupported slang modifiers |
| Warnings | Converted with a change worth checking, plus anything `sway:codegen` will reject |

## ARB / Flutter gen-l10n

```bash
dart run sway:migrate --from arb --input lib/l10n --output lib/i18n --dry-run
dart run sway:migrate --from arb --input lib/l10n --output lib/i18n
```

| ARB | Sway |
|-----|------|
| `app_en.arb`, `app_pt_BR.arb` | `en.sway.json`, `pt_BR.sway.json` (`@@locale` wins) |
| `@key` metadata | Dropped (placeholders inferred from `{name}`) |
| `{count, plural, one{…} other{…}}` | `{ "one": "…", "other": "…" }` |
| `=0` | `zero` |
| `=1` / `=2` | `one` / `two` where the language means exactly that number, otherwise kept as `=1` / `=2` |
| Other exact forms (`=3`, …) | Kept |
| Text around a plural | Copied into every form |
| `{sex, select, …}` | Left as string + listed under “Needs manual conversion” |
| Flat `home_title` | Flat key, or nest with `--nest-on-prefix` → `home.title` (kept flat if nesting would collide) |

Then:

```bash
dart run sway:codegen --input lib/i18n --output lib/i18n/sway.g.dart
```

## easy_localization

JSON files are supported directly:

```bash
dart run sway:migrate --from easy_localization --input assets/translations --output lib/i18n
```

- Nested maps copy through.
- Positional `{}` / `{0}` become `{arg1}`, `{arg2}` (rename for clarity — warned in the report).
- `{}` inside a plural form is the number, so it becomes `{count}`.
- YAML/CSV: convert to JSON first.

## slang

```bash
dart run sway:migrate --from slang --input lib/i18n --output lib/i18n_migrated
```

- `$name` and `${name}` → `{name}`; `\$` stays a dollar sign
- `strings.i18n.json` is the base locale (`--base-locale`), `strings_de.i18n.json` is `de`
- Plural maps with CLDR category keys are converted; `n` or `(param=x)` becomes `count`
- slang-only context/enum variants are flagged for manual cleanup

## Safety flags

| Flag | Behavior |
|------|----------|
| `--dry-run` | Report only; write nothing |
| `--force` | Allow writing into a non-empty output dir that already has `*.sway.json` |
| `--base-locale` | Locale of slang files that have none in their name (default `en`) |
| `--nest-on-prefix` | ARB: split `foo_bar` keys into nested `foo.bar` |

If the output directory already has Sway files and you omit `--force`, the CLI exits non-zero.

## After migration

1. Open the report: fix any “Needs manual conversion” keys.
2. Align all locales to the base locale schema (`baseLocale` in `sway.config.json`).
3. Run `dart run sway:codegen`.
4. Swap call sites to `context.t.…` (see [INTEGRATION.md](INTEGRATION.md)).
