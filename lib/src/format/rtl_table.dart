/// Static table of RTL language codes per the Sway format specification.
library;

/// Known RTL language codes.
///
/// These drive codegen's `bool get isRtl` per generated locale class,
/// the overlay's automatic `Directionality` selection, and per-project
/// overrides via `sway.config.json`.
const Set<String> kRtlLanguageCodes = {
  'ar', // Arabic
  'he', // Hebrew
  'fa', // Persian (Farsi)
  'ur', // Urdu
  'ps', // Pashto
  'sd', // Sindhi
  'yi', // Yiddish
  'dv', // Divehi
  'ckb', // Kurdish (Sorani)
};

/// Returns `true` if [languageCode] is written right to left.
///
/// Accepts plain codes (`ar`) and codes with a script or region (`ar_EG`,
/// `pa-Arab`).
bool isRtlLanguage(String languageCode) {
  final parts = languageCode.toLowerCase().split(RegExp('[_-]'));
  if (parts.length > 1) {
    final second = parts[1];
    if (second == 'arab' || second == 'hebr') return true;
    if (second == 'latn' || second == 'cyrl') return false;
  }
  return kRtlLanguageCodes.contains(parts.first);
}
