/// Short code the citizen can read to a ward officer or write down.
///
/// The report document keeps its full id; this code is derived from it, so the
/// same report always shows the same code without a second server-side counter.
/// The alphabet drops I, L, O and U because they get misread by hand.
abstract final class ReportTrackingCode {
  static const prefix = 'NS';

  static const codeLength = 6;

  static const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  /// Derives the display code for [reportId].
  ///
  /// FNV-1a keeps the mapping stable across app versions and platforms.
  static String fromId(String reportId) {
    var hash = 0x811c9dc5;
    for (final unit in reportId.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }

    var value = hash;
    final buffer = StringBuffer();
    for (var index = 0; index < codeLength; index++) {
      buffer.write(_alphabet[value % _alphabet.length]);
      value ~/= _alphabet.length;
    }
    return '$prefix-$buffer';
  }
}
