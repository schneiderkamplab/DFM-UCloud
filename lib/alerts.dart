import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'apple_transport.dart';
import 'cloud.dart';

// Only render local labels. UCloud messages can contain names and private text.
String? alertLabel(Json event, Json settings) {
  final meta = event['meta'];
  final title = meta is Json ? meta['title'] : null;
  final rule = switch (event['type']) {
    'JOB_STARTED' => ('jobStarted', 'Job started'),
    'JOB_COMPLETED' => ('jobStopped', 'Job completed'),
    'JOB_FAILED' => ('jobStopped', 'Job failed'),
    'JOB_EXPIRED' => ('jobStopped', 'Job expired'),
    'PROJECT_INVITE' => ('projectUserInvite', 'Project invitation'),
    'PROJECT_USER_REMOVED' => ('projectUserRemoved', 'Project member removed'),
    'PROJECT_USER_LEFT' => ('userLeft', 'Member left a project'),
    'PROJECT_ROLE_CHANGE' => ('userRoleChange', 'Project role changed'),
    'LOW_FUNDS' => ('lowFunds', 'Project balance is low'),
    'VERIFICATION_REMINDER' => (
      'verificationReminder',
      'Verification reminder',
    ),
    'GRANT_NEW_APPLICATION' ||
    'NEW_GRANT_APPLICATION' => ('newGrantApplication', 'New grant application'),
    'GRANT_NEW_COMMENT' ||
    'NEW_GRANT_COMMENT' => ('newCommentOnApplication', 'New grant comment'),
    'GRANT_APPLICATION_RESPONSE' => switch (title) {
      'Grant awarded' => ('grantApplicationApproved', 'Grant awarded'),
      'Grant rejected' => ('grantApplicationRejected', 'Grant rejected'),
      'Grant withdrawn' => ('grantApplicationWithdrawn', 'Grant withdrawn'),
      _ => null,
    },
    'GRANT_APPLICATION_UPDATED'
        when title is String &&
            title.trimLeft().startsWith('Application has been transferred:') =>
      ('applicationTransfer', 'Grant application transferred'),
    'GRANT_APPLICATION_UPDATED' => (
      'grantApplicationUpdated',
      'Grant application updated',
    ),
    'GRANT_APPLICATION_STATUS_CHANGE' => (
      'applicationStatusChange',
      'Grant status changed',
    ),
    _ => null,
  };
  if (rule == null || settings[rule.$1] != true) return null;
  final ids = meta is Json ? meta['jobIds'] : null;
  return ids is List && ids.length > 1 && rule.$2.startsWith('Job ')
      ? '${ids.length} jobs ${rule.$2.substring(4)}'
      : rule.$2;
}

class LiveAlerts {
  final Cloud api;
  final Future<void> Function(int, String) show;
  final void Function(String) report;
  final _seen = <int>{};
  JobFeed? _feed;
  Timer? _timer;
  int _epoch = 0;
  LiveAlerts(this.api, this.show, this.report);
  void stop() {
    _epoch++;
    _timer?.cancel();
    _feed?.close();
    _feed = null;
  }

  Future<Json> settings() async {
    final result = await api.request(
      'mail/retrieveEmailSettings',
      project: api.initialProject,
    );
    return result['settings'] as Json;
  }

  Future<void> start() async {
    stop();
    final epoch = _epoch;
    bool active() => epoch == _epoch && !api.closed;
    if (api.demo || !active()) return;
    try {
      await settings();
      if (!active()) return;
      final feed = await api.notifications();
      if (!active()) {
        feed.close();
        return;
      }
      _feed = feed;
      report('Listening while connected');
      await for (final raw in feed.messages) {
        if (!active()) break;
        final batch = decodePacket(raw)?['messages'];
        if (batch is! List) continue;
        final events = batch
            .whereType<Json>()
            .where((entry) => entry['type'] == 'NOTIFICATION')
            .map((entry) => entry['notification'])
            .whereType<Json>();
        if (events.isEmpty) continue;
        final prefs = await settings();
        for (final event in events) {
          if (!active()) return;
          final id = event['id'];
          if (id is! int || !_seen.add(id)) continue;
          if (_seen.length > 512) _seen.remove(_seen.first);
          final label = alertLabel(event, prefs);
          if (label != null) await show(id & 0x7fffffff, label);
        }
      }
    } catch (_) {
      // No raw transport or message data in diagnostics.
    } finally {
      if (active()) {
        _feed?.close();
        _feed = null;
        report('Unavailable · retrying');
        _timer = Timer(const Duration(seconds: 30), start);
      }
    }
  }
}

class DeviceAlerts extends ChangeNotifier {
  final Cloud api;
  bool mounted = true;
  DeviceAlerts(this.api);
  void update(VoidCallback change) {
    if (mounted) {
      change();
      notifyListeners();
    }
  }

  final plugin = FlutterLocalNotificationsPlugin();
  late final alerts = LiveAlerts(
    api,
    (id, label) => plugin.show(
      id: id,
      title: 'UCloud',
      body: label,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'ucloud_events',
          'UCloud events',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(),
        macOS: DarwinNotificationDetails(),
        linux: LinuxNotificationDetails(),
        windows: WindowsNotificationDetails(),
      ),
    ),
    (value) {
      if (mounted) update(() => status = value);
    },
  );
  late final key = 'alerts.${sha256.convert(utf8.encode(api.user))}';
  late final prefs = SharedPreferencesAsync();
  bool enabled = false, busy = true;
  String status = 'Off';

  Future<void> restore() async {
    try {
      if (await prefs.getBool(key) == true && mounted) {
        await toggle(true, restore: true);
      }
    } catch (_) {
      /* Device preferences unavailable. Default to off. */
    }
    if (mounted) update(() => busy = false);
  }

  @override
  void dispose() {
    mounted = false;
    alerts.stop();
    super.dispose();
  }

  Future<bool> prepare(bool request) async {
    const darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    final initialized = await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
        iOS: darwin,
        macOS: darwin,
        linux: LinuxInitializationSettings(defaultActionName: 'Open UCloud'),
        windows: WindowsInitializationSettings(
          appName: 'UCloud',
          appUserModelId: 'SDU.UCloud.Desktop',
          guid: 'cd18a909-f79d-4c33-8ec2-7fcfa2cf9a34',
        ),
      ),
    );
    if (initialized != true) return false;
    if (!request) return true;
    if (Platform.isIOS) {
      return await plugin
              .resolvePlatformSpecificImplementation<
                IOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true, sound: true) ==
          true;
    }
    if (Platform.isMacOS) {
      return await plugin
              .resolvePlatformSpecificImplementation<
                MacOSFlutterLocalNotificationsPlugin
              >()
              ?.requestPermissions(alert: true, sound: true) ==
          true;
    }
    if (Platform.isAndroid) {
      return await plugin
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >()
              ?.requestNotificationsPermission() ==
          true;
    }
    return true;
  }

  Future<void> toggle(bool value, {bool restore = false}) async {
    update(() => busy = true);
    try {
      if (value && !await prepare(!restore)) {
        status = 'Check system permissions';
        return;
      }
      if (!mounted) return;
      if (!value) alerts.stop();
      enabled = value;
      status = value ? 'Connecting…' : 'Off';
      if (value) unawaited(alerts.start());
      if (!restore) await prefs.setBool(key, value);
    } catch (_) {
      status = 'Check device settings';
    } finally {
      if (mounted) update(() => busy = false);
    }
  }

  Widget tile() => ListenableBuilder(
    listenable: this,
    builder: (context, _) => SwitchListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10),
      title: const Text('System alerts'),
      subtitle: Text('$status · Uses email preferences'),
      value: enabled,
      onChanged: busy ? null : toggle,
    ),
  );
}
