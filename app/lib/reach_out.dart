import 'package:abide_core/abide_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

/// What happened when Abide tried to open a conversation.
enum ReachResult {
  /// Opened, with the draft filled in.
  opened,

  /// Opened Signal; the draft is on the clipboard to paste.
  openedDraftCopied,

  /// The chosen app isn't installed (or the number is incomplete), so
  /// Messages opened instead.
  fellBackToSms,

  failed,
}

/// Calls and texts open the phone's own apps. Abide never dials or sends.
class ReachOut {
  const ReachOut._();

  static String _digits(String phone) => phone.replaceAll(RegExp(r'[^0-9+*#]'), '');

  /// The phone's region (e.g. "US"), for turning local numbers into
  /// international ones.
  static String? get region => WidgetsBinding.instance.platformDispatcher.locale.countryCode;

  static Future<bool> call(Person p) =>
      launchUrl(Uri(scheme: 'tel', path: _digits(p.phone)));

  /// "Text Mom", "Signal Mom", "WhatsApp Mom".
  static String textLabel(Person p) => switch (p.messenger) {
        Messenger.sms => 'Text ${p.firstName}',
        Messenger.signal => 'Signal ${p.firstName}',
        Messenger.whatsapp => 'WhatsApp ${p.firstName}',
      };

  /// The link that opens a chat with [p], or null if the number can't be
  /// made international. `sms:` with `?body=` works on both platforms (Uri()
  /// would encode spaces as '+', which iOS shows literally).
  static Uri? messageUri(Person p, String body, {String? region}) {
    switch (p.messenger) {
      case Messenger.sms:
        return Uri.parse('sms:${_digits(p.phone)}?body=${Uri.encodeComponent(body)}');
      case Messenger.signal:
        final e164 = PhoneNumbers.toE164(p.phone, region: region);
        return e164 == null ? null : Uri.parse('https://signal.me/#p/$e164');
      case Messenger.whatsapp:
        final e164 = PhoneNumbers.toE164(p.phone, region: region);
        return e164 == null
            ? null
            : Uri.parse('https://wa.me/${e164.substring(1)}?text=${Uri.encodeComponent(body)}');
    }
  }

  /// Opens a conversation with [p] in their app, with [body] as a draft.
  /// Signal and WhatsApp links go straight to the installed app — never a
  /// browser — and fall back to Messages if it isn't there.
  static Future<ReachResult> text(Person p, String body) async {
    final uri = messageUri(p, body, region: region);
    if (p.messenger != Messenger.sms && uri != null) {
      if (!p.messenger.acceptsDraft) await Clipboard.setData(ClipboardData(text: body));
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalNonBrowserApplication)) {
          return p.messenger.acceptsDraft ? ReachResult.opened : ReachResult.openedDraftCopied;
        }
      } catch (_) {
        // Not installed: fall through to Messages.
      }
    }
    final sms = messageUri(p.copyWith(messenger: Messenger.sms), body)!;
    final ok = await launchUrl(sms);
    if (!ok) return ReachResult.failed;
    return p.messenger == Messenger.sms ? ReachResult.opened : ReachResult.fellBackToSms;
  }
}
