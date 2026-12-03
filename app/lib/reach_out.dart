import 'package:abide_core/abide_core.dart';
import 'package:url_launcher/url_launcher.dart';

/// Calls and texts open the phone's own apps. Abide never dials or sends.
class ReachOut {
  const ReachOut._();

  static String _digits(String phone) => phone.replaceAll(RegExp(r'[^0-9+*#]'), '');

  static Future<bool> call(Person p) =>
      launchUrl(Uri(scheme: 'tel', path: _digits(p.phone)));

  /// Opens Messages with an editable draft.
  static Future<bool> text(Person p, String body) => launchUrl(Uri.parse(
      // `sms:` with `?body=` works on both platforms; Uri() would encode
      // spaces as '+', which iOS shows literally.
      'sms:${_digits(p.phone)}?body=${Uri.encodeComponent(body)}'));
}
