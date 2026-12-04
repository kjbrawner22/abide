import 'dart:async';

import 'package:abide_core/abide_core.dart';

import 'abide_platform.dart';

/// Used on web/desktop previews and in widget tests. Pretends to be an
/// Android phone with a handful of apps so every screen can be exercised.
class DemoPlatform implements AbidePlatform {
  DemoPlatform({this.kind = PlatformKind.other});

  @override
  final PlatformKind kind;

  final _pauses = StreamController<PauseRequest>.broadcast();
  final _homes = StreamController<void>.broadcast();

  @override
  Stream<void> get homePresses => _homes.stream;

  void simulateHome() => _homes.add(null);
  final launched = <String>[];
  Map<String, Object?>? lastSync;
  PauseRequest? initialPause;
  PickedContact? nextContact;
  int goHomeCount = 0;
  final opened = <String>[];

  /// What a peek shows in previews and tests.
  List<HeldNotification> held = [
    HeldNotification(
      key: 'k1', appId: 'com.instagram.android', label: 'Instagram', category: AppCategory.social,
      title: 'jordan.m', text: 'liked your photo', postTime: DateTime(2026, 12, 7, 21, 40)),
    HeldNotification(
      key: 'k2', appId: 'com.reddit.frontpage', label: 'Reddit', category: AppCategory.social,
      title: 'r/woodworking', text: 'Trending: a walnut desk build', postTime: DateTime(2026, 12, 7, 22, 5)),
  ];

  static const apps = [
    InstalledApp(id: 'com.android.dialer', label: 'Phone', category: AppCategory.essential, isEmergency: true),
    InstalledApp(id: 'com.google.android.apps.messaging', label: 'Messages', category: AppCategory.essential),
    InstalledApp(id: 'com.google.android.apps.maps', label: 'Maps', category: AppCategory.essential),
    InstalledApp(id: 'com.android.camera', label: 'Camera', category: AppCategory.essential),
    InstalledApp(id: 'com.instagram.android', label: 'Instagram', category: AppCategory.social),
    InstalledApp(id: 'com.google.android.youtube', label: 'YouTube', category: AppCategory.video),
    InstalledApp(id: 'com.android.chrome', label: 'Chrome', category: AppCategory.browser),
    InstalledApp(id: 'com.chase.sig.android', label: 'Chase', category: AppCategory.other),
    InstalledApp(id: 'com.ubercab', label: 'Uber', category: AppCategory.other),
    InstalledApp(id: 'com.reddit.frontpage', label: 'Reddit', category: AppCategory.social),
    InstalledApp(id: 'org.thoughtcrime.securesms', label: 'Signal', category: AppCategory.messaging),
  ];

  /// Lets a preview trigger the Pause as if Instagram had been opened.
  void simulatePause(PauseRequest r) => _pauses.add(r);

  @override
  Stream<PauseRequest> get pauseRequests => _pauses.stream;

  /// Tests can pretend to be an Android phone with notification access.
  BlockingStatus statusValue = const BlockingStatus(supported: false, authorized: false);

  @override
  Future<BlockingStatus> status() async => statusValue;

  @override
  Future<void> requestBlocking() async {}

  @override
  Future<void> openLauncherSettings() async {}

  @override
  Future<void> openAppInfo() async {}

  @override
  Future<List<InstalledApp>> installedApps() async => apps;

  @override
  Future<Map<Essential, String>> essentialApps() async => {
        Essential.phone: 'com.android.dialer',
        Essential.messages: 'com.google.android.apps.messaging',
        Essential.maps: 'com.google.android.apps.maps',
        Essential.camera: 'com.android.camera',
      };

  @override
  Future<void> launchApp(String id) async => launched.add(id);

  @override
  Future<int?> chooseAppsForWindow(String windowId, {bool allowedList = false}) async => null;

  @override
  Future<void> sync({
    required AbideState state,
    required String ambientReference,
    required String ambientText,
    List<WidgetEntry> timeline = const [],
  }) async {
    lastSync = {
      'passes': state.passes.length,
      'reference': ambientReference,
      'text': ambientText,
      'timeline': timeline,
    };
  }

  @override
  Future<PickedContact?> pickContact() async => nextContact;

  /// Tests can pretend to be an installed app.
  PrivacyCheck privacy = const PrivacyCheck(checked: false);

  @override
  Future<PrivacyCheck> privacyCheck() async => privacy;

  /// An in-memory vault for previews and tests: path → content.
  final vaultFiles = <String, String>{};
  VaultInfo? nextVault =
      const VaultInfo(uri: 'demo://vault', name: 'Notes', isVault: true);
  final obsidianOpened = <String>[];
  bool obsidianInstalled = true;

  @override
  Future<VaultInfo?> pickVault() async => nextVault;

  @override
  Future<String?> vaultRead(String uri, String path) async => vaultFiles[path];

  @override
  Future<bool> vaultWrite(String uri, String path, String content) async {
    vaultFiles[path] = content;
    return true;
  }

  @override
  Future<List<String>?> vaultList(String uri, String dir) async {
    final prefix = dir.isEmpty ? '' : '$dir/';
    final names = [
      for (final p in vaultFiles.keys)
        if (p.startsWith(prefix) && !p.substring(prefix.length).contains('/')) p.substring(prefix.length)
    ];
    return names.isEmpty && !vaultFiles.keys.any((p) => p.startsWith(prefix)) ? null : names;
  }

  @override
  Future<void> releaseVault(String uri) async {}

  @override
  Future<bool> openInObsidian(String vaultName, String path) async {
    obsidianOpened.add('$vaultName/$path');
    return obsidianInstalled;
  }

  /// Every focus call, newest last (null = ended).
  final focusCalls = <DateTime?>[];

  @override
  Future<void> setFocus(DateTime? until) async => focusCalls.add(until);

  @override
  Future<void> requestNotificationAccess() async {}

  @override
  Future<void> requestQuietModeAccess() async {}

  @override
  Future<List<HeldNotification>> heldNotifications() async => held;

  final cleared = <String>[];

  @override
  Future<int> clearHeldNotifications(List<String> keys) async {
    final before = held.length;
    held = held.where((n) => !keys.contains(n.key)).toList();
    cleared.addAll(keys);
    return before - held.length;
  }

  @override
  Future<bool> openNotification(String key) async {
    opened.add(key);
    return true;
  }

  @override
  Future<PauseRequest?> takeInitialPauseRequest() async {
    final r = initialPause;
    initialPause = null;
    return r;
  }

  @override
  Future<void> goHome() async => goHomeCount++;
}
