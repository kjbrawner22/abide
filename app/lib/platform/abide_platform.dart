import 'package:abide_core/abide_core.dart';

enum PlatformKind { android, ios, other }

/// An installed app as the native layer reports it (Android only; iOS never
/// reveals the list of installed apps).
class InstalledApp {
  const InstalledApp({
    required this.id,
    required this.label,
    required this.category,
    this.isEmergency = false,
  });

  final String id;
  final String label;
  final AppCategory category;
  final bool isEmergency;

  AppRef get ref => AppRef(id: id, category: category, isEmergency: isEmergency);

  factory InstalledApp.fromMap(Map<Object?, Object?> m) => InstalledApp(
        id: m['id'] as String,
        label: m['label'] as String,
        category: AppCategory.values.byName(m['category'] as String),
        isEmergency: m['emergency'] as bool? ?? false,
      );
}

/// Which essential apps the home screen lists, in order.
enum Essential { phone, messages, maps, camera }

/// Native asks Dart to show the Pause.
///
/// On Android the accessibility service (or our own launcher) reports the app
/// id and category. On iOS the shield only knows an opaque token, so the
/// native side passes the window that shielded it and a token key as [appId].
class PauseRequest {
  const PauseRequest({
    required this.appId,
    required this.label,
    this.category = AppCategory.other,
    this.windowId,
    this.notificationKey,
  });

  final String appId;
  final String label;
  final AppCategory category;
  final String? windowId;

  /// Set when opening a held notification from a peek: after the Pause,
  /// open what the notification points to instead of the app's front door.
  final String? notificationKey;

  factory PauseRequest.fromMap(Map<Object?, Object?> m) => PauseRequest(
        appId: m['appId'] as String,
        label: m['label'] as String? ?? 'this app',
        category: AppCategory.values.byName(m['category'] as String? ?? 'other'),
        windowId: m['windowId'] as String?,
      );
}

class BlockingStatus {
  const BlockingStatus({
    required this.supported,
    required this.authorized,
    this.isDefaultLauncher = false,
    this.notificationAccess = false,
    this.quietModeAccess = false,
  });

  /// Android: Abide may hold notifications (notification listener access).
  final bool notificationAccess;

  /// Android: Abide may turn on its Do Not Disturb mode.
  final bool quietModeAccess;

  /// False on web/desktop previews.
  final bool supported;

  /// Android: accessibility service enabled. iOS: Screen Time authorized.
  final bool authorized;

  /// Android only.
  final bool isDefaultLauncher;

  bool get ready => supported && authorized;
}

/// One passage the home/lock-screen widget should show from [at] onward.
class WidgetEntry {
  const WidgetEntry({required this.at, required this.reference, required this.text});
  final DateTime at;
  final String reference;
  final String text;

  Map<String, Object?> toJson() =>
      {'at': at.toIso8601String(), 'reference': reference, 'text': text};
}

/// A notification Abide is holding, read live for a peek (never stored).
class HeldNotification {
  const HeldNotification({
    required this.key,
    required this.appId,
    required this.label,
    required this.category,
    required this.title,
    required this.text,
    required this.postTime,
  });

  final String key;
  final String appId;
  final String label;
  final AppCategory category;
  final String title;
  final String text;
  final DateTime postTime;

  factory HeldNotification.fromMap(Map<Object?, Object?> m) => HeldNotification(
        key: m['key'] as String,
        appId: m['appId'] as String,
        label: m['label'] as String? ?? m['appId'] as String,
        category: AppCategory.values.asNameMap()[m['category']] ?? AppCategory.other,
        title: m['title'] as String? ?? '',
        text: m['text'] as String? ?? '',
        postTime: DateTime.fromMillisecondsSinceEpoch((m['postTime'] as num?)?.toInt() ?? 0),
      );
}

/// What the phone itself says about Abide's privacy, read live.
class PrivacyCheck {
  const PrivacyCheck({
    required this.checked,
    this.internet,
    this.networkPermissions = const [],
    this.permissions = const [],
    this.backupAllowed,
    this.backupsExcluded,
  });

  /// False on previews, where there is no installed app to inspect.
  final bool checked;

  /// Android: whether Abide holds the INTERNET permission.
  final bool? internet;
  final List<String> networkPermissions;
  final List<String> permissions;

  /// Android: whether Android may back up Abide's data automatically.
  final bool? backupAllowed;

  /// iOS: whether Abide's data folders are excluded from iCloud/computer backups.
  final bool? backupsExcluded;
}

/// A folder picked as an Obsidian vault.
class VaultInfo {
  const VaultInfo({required this.uri, required this.name, required this.isVault, this.dailyNotesJson});
  final String uri;
  final String name;

  /// Whether it has an `.obsidian` folder.
  final bool isVault;

  /// The vault's `.obsidian/daily-notes.json`, if any.
  final String? dailyNotesJson;

  factory VaultInfo.fromMap(Map<Object?, Object?> m) => VaultInfo(
        uri: m['uri'] as String,
        name: m['name'] as String? ?? 'Vault',
        isVault: m['isVault'] as bool? ?? false,
        dailyNotesJson: m['dailyNotesJson'] as String?,
      );
}

class PickedContact {
  const PickedContact({required this.name, required this.phone});
  final String name;
  final String phone;
}

/// Everything Abide needs from the operating system. Calls and texts go
/// through `tel:` / `sms:` links instead, which need no native code.
abstract class AbidePlatform {
  PlatformKind get kind;

  Future<BlockingStatus> status();

  /// Android: opens Accessibility settings. iOS: asks for Screen Time access.
  Future<void> requestBlocking();

  /// Android: opens the default-home-app chooser.
  Future<void> openLauncherSettings();

  /// Android: opens Abide's App info page (for "Allow restricted settings").
  Future<void> openAppInfo();

  /// Android only; empty elsewhere.
  Future<List<InstalledApp>> installedApps();

  /// Android: the app ids that fill each essential slot, when present.
  Future<Map<Essential, String>> essentialApps();

  Future<void> launchApp(String id);

  /// iOS: shows Apple's app picker for a window. Returns how many apps and
  /// categories are selected, or null if cancelled / unsupported.
  /// [allowedList]: choose the window's whitelist instead of what it pauses.
  Future<int?> chooseAppsForWindow(String windowId, {bool allowedList = false});

  /// Sends rules, passes and the ambient passage to the native enforcement
  /// layer and home/lock-screen widget.
  Future<void> sync({
    required AbideState state,
    required String ambientReference,
    required String ambientText,
    List<WidgetEntry> timeline = const [],
  });

  Future<PickedContact?> pickContact();

  /// Android: open the setting that lets Abide hold notifications.
  Future<void> requestNotificationAccess();

  /// Android: open the setting that lets Abide run its quiet mode (DND).
  Future<void> requestQuietModeAccess();

  /// Android: hold notifications until [until] (renewed while a prayer or
  /// reading screen stays open); null ends it now.
  Future<void> setFocus(DateTime? until);

  // ---- Obsidian vault (files only; never the network) ----------------------

  /// Asks the person to pick their vault folder; null if cancelled.
  Future<VaultInfo?> pickVault();

  Future<String?> vaultRead(String uri, String path);

  /// Creates folders and the file as needed; false if it couldn't.
  Future<bool> vaultWrite(String uri, String path, String content);

  /// File names directly in [dir]; null if the folder doesn't exist.
  Future<List<String>?> vaultList(String uri, String dir);

  /// Gives up access to the folder (on disconnect). Files stay.
  Future<void> releaseVault(String uri);

  /// Opens [path] in Obsidian, holding notifications while Obsidian stays in
  /// front (Android). False if Obsidian isn't installed.
  Future<bool> openInObsidian(String vaultName, String path);

  /// Reads Abide's own permissions and backup settings from the OS.
  Future<PrivacyCheck> privacyCheck();

  /// Android: notifications Abide is holding right now.
  Future<List<HeldNotification>> heldNotifications();

  /// Android: clear held notifications for good, so they don't come back
  /// when the hold ends. Returns how many were cleared.
  Future<int> clearHeldNotifications(List<String> keys);

  /// Android: open what a held notification points to.
  Future<bool> openNotification(String key);

  /// A Pause the native layer asked for before Flutter was listening.
  Future<PauseRequest?> takeInitialPauseRequest();

  Stream<PauseRequest> get pauseRequests;

  /// Android launcher: the Home button was pressed while Abide was in front.
  Stream<void> get homePresses;

  /// Leave Abide after stepping away (Android: go to our home screen; it is
  /// the launcher. iOS: nothing — the shield already closed the app).
  Future<void> goHome();
}
