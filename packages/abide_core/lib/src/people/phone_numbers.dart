/// Turns a phone number as typed or picked ("(555) 010-1234", "07700 900123")
/// into international E.164 form ("+15550101234", "+447700900123"), which
/// Signal and WhatsApp links need. Works offline from the phone's region.
class PhoneNumbers {
  const PhoneNumbers._();

  /// Country calling codes for regions (ISO 3166 alpha-2). Not exhaustive:
  /// numbers from elsewhere just need to be entered with their "+".
  static const callingCodes = {
    'US': '1', 'CA': '1', 'PR': '1', 'GB': '44', 'IE': '353', 'AU': '61', 'NZ': '64',
    'ZA': '27', 'NG': '234', 'KE': '254', 'GH': '233', 'UG': '256', 'IN': '91', 'PK': '92',
    'PH': '63', 'SG': '65', 'MY': '60', 'ID': '62', 'KR': '82', 'JP': '81', 'CN': '86',
    'DE': '49', 'FR': '33', 'ES': '34', 'IT': '39', 'NL': '31', 'BE': '32', 'CH': '41',
    'AT': '43', 'SE': '46', 'NO': '47', 'DK': '45', 'FI': '358', 'PL': '48', 'PT': '351',
    'MX': '52', 'BR': '55', 'AR': '54', 'CO': '57', 'CL': '56', 'PE': '51',
  };

  /// E.164 for [raw], or null when it can't be known without a country code.
  /// [region] is the phone's region, e.g. "US".
  static String? toE164(String raw, {String? region}) {
    final trimmed = raw.trim();
    final digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 7) return null;
    if (trimmed.startsWith('+')) return '+$digits';
    if (digits.startsWith('00')) return '+${digits.substring(2)}'; // international prefix
    final cc = callingCodes[region?.toUpperCase()];
    if (cc == null) return null;
    if (cc == '1') {
      // North America: 10 digits, or 11 starting with the 1.
      if (digits.length == 10) return '+1$digits';
      if (digits.length == 11 && digits.startsWith('1')) return '+$digits';
      return null;
    }
    // Elsewhere a single leading 0 is the national trunk prefix.
    final national = digits.startsWith('0') ? digits.substring(1) : digits;
    return '+$cc$national';
  }
}
