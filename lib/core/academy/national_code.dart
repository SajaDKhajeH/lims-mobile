/// Iranian national code (کد ملی) helpers.
abstract final class NationalCode {
  /// Converts Persian (۰-۹) and Arabic-Indic (٠-٩) digits to ASCII and drops
  /// everything that is not a digit (spaces, dashes from copy-paste).
  static String normalize(String input) {
    final buffer = StringBuffer();
    for (final rune in input.runes) {
      if (rune >= 0x30 && rune <= 0x39) {
        buffer.writeCharCode(rune);
      } else if (rune >= 0x06F0 && rune <= 0x06F9) {
        buffer.writeCharCode(rune - 0x06F0 + 0x30);
      } else if (rune >= 0x0660 && rune <= 0x0669) {
        buffer.writeCharCode(rune - 0x0660 + 0x30);
      }
    }
    return buffer.toString();
  }

  /// Official checksum rule:
  ///   s = Σ digit[i] × (10 − i) for i in 0..8, r = s mod 11
  ///   valid if (r < 2 and check == r) or (r ≥ 2 and check == 11 − r)
  /// Codes made of one repeated digit (e.g. 1111111111) pass the checksum but
  /// are not issued, so they are rejected.
  static bool isValid(String code) {
    final digits = normalize(code);
    if (digits.length != 10) return false;
    if (RegExp(r'^(\d)\1{9}$').hasMatch(digits)) return false;

    final values = digits.codeUnits.map((c) => c - 0x30).toList();
    var sum = 0;
    for (var i = 0; i < 9; i++) {
      sum += values[i] * (10 - i);
    }
    final remainder = sum % 11;
    final check = values[9];
    return remainder < 2 ? check == remainder : check == 11 - remainder;
  }

  /// Form validator message, or null when valid.
  static String? validate(String? input) {
    final digits = normalize(input ?? '');
    if (digits.isEmpty) return 'کد ملی را وارد کنید';
    if (digits.length != 10) return 'کد ملی باید ۱۰ رقم باشد';
    if (!isValid(digits)) return 'کد ملی وارد شده معتبر نیست';
    return null;
  }
}
