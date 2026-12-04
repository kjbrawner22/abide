import 'dart:async';
import 'dart:convert';

import 'package:abide_core/abide_core.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'abide_platform.dart';

/// Talks to `MainActivity.kt` (Android) and `AbidePlugin.swift` (iOS) over a
/// single method channel. Method names are mirrored in both.
class ChannelPlatform implements AbidePlatform {
  ChannelPlatform(this.kind) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'pauseRequested') {
        _pauses.add(PauseRequest.fromMap(call.arguments as Map<Object?, Object?>));
      } else if (call.method == 'homePressed') {
        _homes.add(null);
      }
      return null;
    });
  }

  static const _channel = MethodChannel('org.abide/platform');
  final _pauses = StreamController<PauseRequest>.broadcast();
  final _homes = StreamController<void>.broadcast();

  @override
  Stream<void> get homePresses => _homes.stream;

  @override
  final PlatformKind kind;

  @override
  Stream<PauseRequest> get pauseRequests => _pauses.stream;

  @override
  Future<BlockingStatus> status() async {
    final m = await _channel.invokeMapMethod<String, Object?>('status') ?? const {};
    return BlockingStatus(
      supported: true,
      authorized: m['authorized'] as bool? ?? false,
      isDefaultLauncher: m['isDefaultLauncher'] as bool? ?? false,
      notificationAccess: m['notificationAccess'] as bool? ?? false,
      quietModeAccess: m['quietModeAccess'] as bool? ?? false,
    );
  }

  @override
  Future<void> requestBlocking() => _channel.invokeMethod('requestBlocking');

  @override
  Future<void> openLauncherSettings() => _channel.invokeMethod('openLauncherSettings');

  @override
  Future<void> openAppInfo() => _channel.invokeMethod('openAppInfo');

  @override
  Future<List<InstalledApp>> installedApps() async {
    if (kind != PlatformKind.android) return const [];
    final list = await _channel.invokeListMethod<Object?>('installedApps') ?? const [];
    return [for (final m in list) InstalledApp.fromMap(m as Map<Object?, Object?>)]
      ..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
  }

  @override
  Future<Map<Essential, String>> essentialApps() async {
    if (kind != PlatformKind.android) return const {};
    final m = await _channel.invokeMapMethod<String, String>('essentialApps') ?? const {};
    return {
      for (final e in m.entries)
        if (Essential.values.any((x) => x.name == e.key)) Essential.values.byName(e.key): e.value
    };
  }

  @override
  Future<void> launchApp(String id) => _channel.invokeMethod('launchApp', {'id': id});

  @override
  Future<int?> chooseAppsForWindow(String windowId, {bool allowedList = false}) =>
      _channel.invokeMethod<int>('chooseAppsForWindow',
          {'windowId': windowId, 'list': allowedList ? 'allowed' : 'blocked'});

  @override
  Future<void> sync({
    required AbideState state,
    required String ambientReference,
    required String ambientText,
    List<WidgetEntry> timeline = const [],
  }) =>
      _channel.invokeMethod('sync', {
        'json': jsonEncode({
          'policy': state.policy.toJson(),
          'passes': [for (final p in state.passes) p.toJson()],
          // For notifications that break through from People.
          'people': [for (final p in state.people) {'name': p.name, 'phone': p.phone}],
          'widget': {
            'reference': ambientReference,
            'text': ambientText,
            'timeline': [for (final e in timeline) e.toJson()],
          },
        }),
      });

  @override
  Future<PickedContact?> pickContact() async {
    final m = await _channel.invokeMapMethod<String, String>('pickContact');
    if (m == null || (m['phone'] ?? '').isEmpty) return null;
    return PickedContact(name: m['name'] ?? m['phone']!, phone: m['phone']!);
  }

  @override
  Future<VaultInfo?> pickVault() async {
    final m = await _channel.invokeMapMethod<Object?, Object?>('pickVault');
    return m == null ? null : VaultInfo.fromMap(m);
  }

  @override
  Future<String?> vaultRead(String uri, String path) =>
      _channel.invokeMethod<String>('vaultRead', {'uri': uri, 'path': path});

  @override
  Future<bool> vaultWrite(String uri, String path, String content) async =>
      await _channel.invokeMethod<bool>('vaultWrite', {'uri': uri, 'path': path, 'content': content}) ?? false;

  @override
  Future<List<String>?> vaultList(String uri, String dir) =>
      _channel.invokeListMethod<String>('vaultList', {'uri': uri, 'dir': dir});

  @override
  Future<void> releaseVault(String uri) => _channel.invokeMethod('releaseVault', {'uri': uri});

  @override
  Future<bool> openInObsidian(String vaultName, String path) async {
    final uri = Uri.parse('obsidian://open?vault=${Uri.encodeComponent(vaultName)}'
        '&file=${Uri.encodeComponent(path.replaceFirst(RegExp(r'\.md$'), ''))}');
    if (kind == PlatformKind.android) {
      // Keep notifications held while Obsidian is in front (renewed natively).
      await _channel.invokeMethod('startAppFocus', {
        'package': 'md.obsidian',
        'untilMs': DateTime.now().add(const Duration(minutes: 2)).millisecondsSinceEpoch,
      });
    }
    try {
      // iOS treats "non-browser" as universal-links-only, which rules out a
      // custom scheme like obsidian://; no browser handles it anyway.
      return await launchUrl(uri,
          mode: kind == PlatformKind.ios ? LaunchMode.externalApplication : LaunchMode.externalNonBrowserApplication);
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> setFocus(DateTime? until) async {
    if (kind != PlatformKind.android) return;
    await _channel.invokeMethod('setFocus', {'untilMs': until?.millisecondsSinceEpoch ?? 0});
  }

  @override
  Future<PrivacyCheck> privacyCheck() async {
    final m = await _channel.invokeMapMethod<String, Object?>('privacyCheck') ?? const {};
    List<String> list(String k) => [for (final x in m[k] as List? ?? const []) x as String];
    return PrivacyCheck(
      checked: true,
      internet: m['internet'] as bool?,
      networkPermissions: list('networkPermissions'),
      permissions: list('allPermissions'),
      backupAllowed: m['backupAllowed'] as bool?,
      backupsExcluded: m['backupsExcluded'] as bool?,
    );
  }

  @override
  Future<void> requestNotificationAccess() => _channel.invokeMethod('requestNotificationAccess');

  @override
  Future<void> requestQuietModeAccess() => _channel.invokeMethod('requestQuietModeAccess');

  @override
  Future<List<HeldNotification>> heldNotifications() async {
    if (kind != PlatformKind.android) return const [];
    final list = await _channel.invokeListMethod<Object?>('heldNotifications') ?? const [];
    return [for (final m in list) HeldNotification.fromMap(m as Map<Object?, Object?>)];
  }

  @override
  Future<int> clearHeldNotifications(List<String> keys) async =>
      await _channel.invokeMethod<int>('clearHeldNotifications', {'keys': keys}) ?? 0;

  @override
  Future<bool> openNotification(String key) async =>
      await _channel.invokeMethod<bool>('openNotification', {'key': key}) ?? false;

  @override
  Future<PauseRequest?> takeInitialPauseRequest() async {
    final m = await _channel.invokeMapMethod<Object?, Object?>('takeInitialPauseRequest');
    return m == null ? null : PauseRequest.fromMap(m);
  }

  @override
  Future<void> goHome() => _channel.invokeMethod('goHome');
}
