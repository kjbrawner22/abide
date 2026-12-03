/// Broad buckets the native layer maps installed apps into.
enum AppCategory {
  /// Phone, Messages, Maps, Camera, the Abide app itself. Never blockable.
  essential,

  /// Chat apps (Signal, WhatsApp, Telegram…). Not paused by default windows;
  /// during windows only People can notify from them (see
  /// QuietWindow.peopleOnlyMessaging).
  messaging,
  social,
  browser,
  news,
  games,
  video,
  shopping,
  other,
}

/// An app as reported by the platform layer (Android package / iOS token id).
class AppRef {
  const AppRef({
    required this.id,
    required this.category,
    this.isEmergency = false,
  });

  /// Android package name, or an opaque iOS application token identifier.
  final String id;
  final AppCategory category;

  /// Set by the platform layer for the dialer, contacts and emergency-SOS apps.
  /// These are allowed unconditionally — even if the rule engine throws.
  final bool isEmergency;

  @override
  String toString() => 'AppRef($id, ${category.name}${isEmergency ? ', emergency' : ''})';
}
