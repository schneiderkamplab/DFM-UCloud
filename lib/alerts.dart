import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'apple_transport.dart';
import 'cloud.dart';
import 'sections.dart';
import 'project_data.dart';
import 'thresholds.dart';
part 'alert_editor.dart';
part 'alert_monitor.dart';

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
  void Function(Json)? onTask;
  void Function(Json)? onNotification;
  VoidCallback? onProjects;
  bool Function()? deliver;
  bool get delivering => deliver?.call() ?? true;
  bool connected = false;
  final _seen = <int>{};
  JobFeed? _feed;
  Timer? _timer;
  int _epoch = 0;
  LiveAlerts(this.api, this.show, this.report);
  void stop() {
    connected = false;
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

  Future<void> _deliver(List<Json> events, bool Function() active) async {
    try {
      final prefs = await settings();
      for (final event in events) {
        if (!active() || !delivering) return;
        final label = alertLabel(event, prefs);
        if (label == null) continue;
        try {
          await show((event['id'] as int) & 0x7fffffff, label);
        } catch (_) {
          if (active()) report('Alert delivery failed · Live updates active');
        }
      }
    } catch (_) {
      if (active()) {
        report('Alert preferences unavailable · Live updates active');
      }
    }
  }

  Future<void> start() async {
    stop();
    final epoch = _epoch;
    bool active() => epoch == _epoch && !api.closed;
    if (api.demo || !active()) return;
    try {
      if (!active()) return;
      final feed = await api.notifications();
      if (!active()) {
        feed.close();
        return;
      }
      _feed = feed;
      connected = true;
      report('Listening while connected');
      await for (final raw in feed.messages) {
        if (!active()) break;
        final batch = decodePacket(raw)?['messages'];
        if (batch is! List) continue;
        final events = <Json>[];
        for (final e in batch.whereType<Json>()) {
          if (e['type'] == 'PROJECTS') onProjects?.call();
          if (e['type'] == 'TASK' && e['task'] is Json) onTask?.call(e['task']);
          final event = e['notification'];
          if (e['type'] != 'NOTIFICATION' || event is! Json) continue;
          final id = event['id'];
          if (id is! int || !_seen.add(id)) continue;
          if (_seen.length > 512) _seen.remove(_seen.first);
          onNotification?.call(event);
          if (delivering) events.add(event);
        }
        if (events.isEmpty) continue;
        unawaited(_deliver(events, active));
      }
    } catch (_) {
      // No raw transport or message data in diagnostics.
    } finally {
      if (active()) {
        connected = false;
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

  DateTime? quietUntil;
  Timer? wakeup;
  bool get snoozed => quietUntil?.isAfter(DateTime.now()) == true;
  void armWakeup(DateTime? until) {
    wakeup?.cancel();
    quietUntil = until;
    if (snoozed) {
      wakeup = Timer(until!.difference(DateTime.now()), () {
        update(() => quietUntil = null);
      });
    }
  }

  Future<void> snooze(int minutes) async {
    final until = DateTime.now().add(Duration(minutes: minutes));
    await prefs.setInt('$key.quietUntil', until.millisecondsSinceEpoch);
    update(() => armWakeup(until));
  }

  final plugin = FlutterLocalNotificationsPlugin();
  late final alerts = LiveAlerts(
    api,
    (id, label) => snoozed
        ? Future<void>.value()
        : plugin.show(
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
      if (mounted && enabled) update(() => status = value);
    },
  )..deliver = () => enabled;

  bool _automatic = false, _listening = false;
  void automatic(bool value) {
    _automatic = value;
    _syncFeed();
  }

  void _syncFeed() {
    final listen = mounted && !api.demo && (enabled || _automatic);
    if (_listening == listen) return;
    _listening = listen;
    if (listen) {
      unawaited(alerts.start());
    } else {
      alerts.stop();
    }
  }

  late final key = 'alerts.${sha256.convert(utf8.encode(api.user))}';
  late final prefs = SharedPreferencesAsync();
  bool enabled = false, busy = true, permissionBlocked = false;
  String status = 'Off';

  late final rules = AlertRules((s) => prefs.setString('$key.rules', s));
  bool ready = false, checking = false;
  String monitor = 'No active alerts';
  Timer? timer;
  int epoch = 0;
  Future<void> restore() async {
    try {
      rules.restore(await prefs.getString('$key.rules') ?? '[]');
      ready = true;
    } catch (_) {
      monitor = 'Rules unavailable';
    }

    try {
      final until = await prefs.getInt('$key.quietUntil');
      if (until != null && mounted) {
        armWakeup(DateTime.fromMillisecondsSinceEpoch(until));
      }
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
    wakeup?.cancel();
    timer?.cancel();
    alerts.stop();
    super.dispose();
  }

  Future<bool> prepare(bool request) async {
    // On Apple the initialization result is the authorization decision.
    // With no options requested it is false even after a successful setup.
    final darwin = DarwinInitializationSettings(
      requestAlertPermission: request,
      requestBadgePermission: false,
      requestSoundPermission: request,
    );
    final initialized = await plugin.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings('ic_notification'),
        iOS: darwin,
        macOS: darwin,
        linux: const LinuxInitializationSettings(
          defaultActionName: 'Open UCloud',
        ),
        windows: const WindowsInitializationSettings(
          appName: 'UCloud',
          appUserModelId: 'SDU.UCloud.Desktop',
          guid: 'cd18a909-f79d-4c33-8ec2-7fcfa2cf9a34',
        ),
      ),
    );
    final platform = defaultTargetPlatform;
    if (platform == TargetPlatform.iOS || platform == TargetPlatform.macOS) {
      if (request) return initialized == true;
      final options = platform == TargetPlatform.iOS
          ? await plugin
                .resolvePlatformSpecificImplementation<
                  IOSFlutterLocalNotificationsPlugin
                >()
                ?.checkPermissions()
          : await plugin
                .resolvePlatformSpecificImplementation<
                  MacOSFlutterLocalNotificationsPlugin
                >()
                ?.checkPermissions();
      return options?.isEnabled == true;
    }
    if (initialized != true) return false;
    if (request && platform == TargetPlatform.android) {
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
        permissionBlocked = defaultTargetPlatform == TargetPlatform.iOS;
        status = permissionBlocked
            ? 'Allow notifications in Settings, then retry'
            : 'Check system permissions';
        return;
      }
      if (!mounted) return;

      permissionBlocked = false;
      enabled = value;
      reschedule();
      status = !value
          ? 'Off'
          : alerts.connected
          ? 'Listening while connected'
          : 'Connecting…';
      _syncFeed();
      if (!restore) await prefs.setBool(key, value);
    } catch (_) {
      status = 'Check device settings';
    } finally {
      if (mounted) update(() => busy = false);
    }
  }

  Future<void> openSettings() async {
    try {
      if (await loginChannel.invokeMethod<bool>('notificationSettings') ==
          true) {
        return;
      }
    } catch (_) {
      // The OS may prevent opening Settings.
    }
    update(() => status = 'Open Settings → Notifications → UCloud');
  }

  Widget settings(
    Map<String, String> spaces,
    int index, {
    ValueChanged<Json>? open,
  }) => _AlertSettings(this, spaces, page: index, open: open);
  Widget tile([Map<String, String> spaces = const {}]) => ListenableBuilder(
    listenable: this,
    builder: (context, _) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 10),
      horizontalTitleGap: 8,
      minLeadingWidth: 20,
      leading: Icon(
        enabled
            ? Icons.notifications_active_outlined
            : Icons.notifications_outlined,
        size: 18,
      ),
      title: const Text('System alerts'),
      subtitle: Text(status),
      onTap: () => Navigator.push<void>(
        context,
        MaterialPageRoute(builder: (_) => _AlertSettings(this, spaces)),
      ),
    ),
  );
}

class _AlertSettings extends StatefulWidget {
  const _AlertSettings(this.device, this.spaces, {this.page, this.open});
  final ValueChanged<Json>? open;
  final int? page;
  bool get tabs => page != null;
  final Map<String, String> spaces;
  final DeviceAlerts device;
  @override
  State<_AlertSettings> createState() => _AlertSettingsState();
}

class _AlertSettingsState extends State<_AlertSettings> {
  int get index => widget.page ?? 0;
  late Future<Json> inbox = fetch();
  Future<Json> fetch() => widget.device.api.request(
    'notifications',
    project: widget.device.api.initialProject,
    query: const {'itemsPerPage': '250'},
  );
  bool updating = false;
  Future<void> change(
    String title,
    String detail,
    Future<void> Function(Cloud) operation, {
    bool mail = false,
  }) async {
    final account = widget.device.api;
    if (updating || account.closed) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        scrollable: true,
        content: Text('${account.user} · Account-wide\n$detail'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    if (!mounted ||
        ok != true ||
        account.closed ||
        widget.device.api != account ||
        updating) {
      return;
    }
    setState(() => updating = true);
    try {
      await operation(account);
      if (!mounted || widget.device.api != account) return;
      if (mail) {
        await check();
      } else {
        setState(() {
          inbox = fetch();
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Change not confirmed. Refresh before trying again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => updating = false);
    }
  }

  void mark(List<int> ids) {
    if (ids.isEmpty) return;
    change('Mark as read?', '${ids.length} notifications', (api) async {
      await api.request(
        'notifications/read',
        project: api.initialProject,
        body: {'ids': ids.join(',')},
      );
    });
  }

  void toggleMail(String key, bool on) {
    final original = settings?[key];
    change(
      on ? 'Enable email?' : 'Disable email?',
      '${categories[key]} · This also changes live event alerts.',
      (api) async {
        final fresh = await widget.device.alerts.settings();
        if (fresh[key] != original ||
            api.closed ||
            !mounted ||
            api != widget.device.api) {
          throw Problem('Preferences changed.');
        }
        await api.request(
          'mail/toggleEmailSettings',
          project: api.initialProject,
          body: {
            'items': [
              {
                'settings': {...fresh, key: on},
              },
            ],
          },
        );
      },
      mail: true,
    );
  }

  Widget messages() => FutureBuilder<Json>(
    future: inbox,
    builder: (c, s) {
      final entries = rows(s.data?['items']);
      return Column(
        children: [
          OutlinedButton.icon(
            onPressed: () => setState(() {
              inbox = fetch();
            }),
            icon: const Icon(Icons.refresh),
            label: const Text('Refresh inbox'),
          ),
          if (entries.any((v) => v['id'] is int && v['read'] == false))
            OutlinedButton(
              onPressed: updating
                  ? null
                  : () => mark([
                      for (final v in entries)
                        if (v['id'] is int && v['read'] == false) v['id'],
                    ]),
              child: const Text('Mark displayed notifications as read'),
            ),
          if (s.connectionState != ConnectionState.done)
            const LinearProgressIndicator()
          else if (s.hasError)
            const SettingNotice('Unable to load the inbox.')
          else if (entries.isEmpty)
            const Text('No notifications')
          else
            for (final item in entries)
              ListTile(
                onTap:
                    widget.open != null &&
                        {
                          'PROJECT_INVITE',
                          'SHARE_REQUEST',
                          'NETWORK_RECLAIM_PENDING',
                          'JOB_STARTED',
                          'JOB_COMPLETED',
                          'JOB_EXPIRED',
                          'JOB_FAILED',
                          'NEW_GRANT_APPLICATION',
                          'GRANT_NEW_APPLICATION',
                          'NEW_GRANT_COMMENT',
                          'GRANT_NEW_COMMENT',
                          'COMMENT_GRANT_APPLICATION',
                          'GRANT_APPLICATION_RESPONSE',
                          'UPDATED_GRANT_APPLICATION',
                          'GRANT_APPLICATION_UPDATED',
                        }.contains(item['type'])
                    ? () => widget.open!(item)
                    : null,
                trailing: item['read'] == false && item['id'] is int
                    ? IconButton(
                        tooltip: 'Mark as read',
                        onPressed: updating ? null : () => mark([item['id']]),
                        icon: const Icon(Icons.done),
                      )
                    : null,
                leading: Icon(
                  item['read'] == true
                      ? Icons.drafts_outlined
                      : Icons.mark_email_unread_outlined,
                ),
                title: Text(item['message'] ?? item['type'] ?? 'Notification'),
                subtitle: item['ts'] is int
                    ? Text(
                        DateTime.fromMillisecondsSinceEpoch(item['ts'])
                            .toString()
                            .split('.')
                            .first,
                      )
                    : null,
              ),
        ],
      );
    },
  );
  bool checking = false, failed = false;
  Json? settings;
  Future<void> check() async {
    setState(() {
      checking = true;
      failed = false;
      settings = null;
    });
    try {
      settings = await widget.device.alerts.settings();
    } catch (_) {
      failed = true;
    }
    if (mounted) setState(() => checking = false);
  }

  static const categories = {
    'jobStarted': 'Job started',
    'jobStopped': 'Job ended or failed',
    'projectUserInvite': 'Project invitations',
    'projectUserRemoved': 'Member removed',
    'userLeft': 'Member left',
    'userRoleChange': 'Role changed',
    'lowFunds': 'Low balance',
    'verificationReminder': 'Verification reminders',
    'newGrantApplication': 'New applications',
    'newCommentOnApplication': 'Grant comments',
    'grantApplicationApproved': 'Grant awarded',
    'grantApplicationRejected': 'Grant rejected',
    'grantApplicationWithdrawn': 'Grant withdrawn',
    'applicationTransfer': 'Application transferred',
    'grantApplicationUpdated': 'Application updated',
    'applicationStatusChange': 'Grant status changed',
  };
  @override
  Widget build(BuildContext context) {
    final d = widget.device;
    return Scaffold(
      appBar: widget.tabs ? null : AppBar(title: const Text('System alerts')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580),
            child: ListenableBuilder(
              listenable: d,
              builder: (_, _) => ListView(
                key: ValueKey(index),
                padding: const EdgeInsets.all(16),
                children: [
                  if (widget.tabs && index == 0) messages(),
                  if (!widget.tabs || index == 2)
                    SettingsSection('This device', [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Enable system alerts'),
                        value: d.enabled,
                        onChanged: d.busy ? null : d.toggle,
                      ),
                      if (d.enabled)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            d.snoozed
                                ? 'Alerts paused until ${d.quietUntil.toString().split(".").first}'
                                : 'Pause alerts on this device',
                          ),
                          trailing: PopupMenuButton<int>(
                            tooltip: 'Snooze alerts',
                            icon: const Icon(
                              Icons.notifications_paused_outlined,
                            ),
                            itemBuilder: (_) => [
                              if (d.snoozed)
                                const PopupMenuItem(
                                  value: 0,
                                  child: Text('Resume now'),
                                ),
                              for (final n in [15, 60, 240])
                                PopupMenuItem(
                                  value: n,
                                  child: Text(
                                    n < 60
                                        ? '15 minutes'
                                        : n == 60
                                        ? '1 hour'
                                        : '4 hours',
                                  ),
                                ),
                            ],
                            onSelected: (n) async {
                              try {
                                await d.snooze(n);
                              } catch (_) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Could not save pause.'),
                                    ),
                                  );
                                }
                              }
                            },
                          ),
                        ),
                      SettingDetail(
                        'Permission',
                        d.permissionBlocked
                            ? 'Blocked'
                            : d.enabled
                            ? (defaultTargetPlatform == TargetPlatform.iOS ||
                                      defaultTargetPlatform ==
                                          TargetPlatform.macOS
                                  ? 'Allowed'
                                  : 'Check system settings')
                            : 'Not verified',
                      ),
                      SettingDetail('Live delivery', d.status),
                      if (d.permissionBlocked)
                        OutlinedButton(
                          onPressed: d.busy ? null : d.openSettings,
                          child: const Text('Open notification settings'),
                        ),
                      const SettingNotice(
                        'Alerts require the app to be running with a live connection.',
                      ),
                    ]),
                  if (!widget.tabs || index == 1)
                    _ruleSection(context, d, widget.spaces),
                  if (!widget.tabs || index == 2)
                    SettingsSection('UCloud email preferences', [
                      Text(d.api.user),
                      const Text(
                        'Event alerts follow your UCloud email preferences. Threshold alerts use your configured rules.',
                      ),
                      if (failed)
                        const SettingNotice(
                          'Could not read preferences. Check your connection and try again.',
                          warning: true,
                        ),
                      if (checking) const LinearProgressIndicator(),
                      if (settings != null)
                        for (final e in categories.entries)
                          if (settings![e.key] is bool)
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(e.value),
                              value: settings![e.key],
                              onChanged: checking || updating
                                  ? null
                                  : (on) => toggleMail(e.key, on),
                            )
                          else
                            SettingDetail(e.value, 'Not reported'),
                      OutlinedButton(
                        onPressed: checking ? null : check,
                        child: Text(
                          settings == null
                              ? 'Check preferences'
                              : 'Refresh preferences',
                        ),
                      ),
                    ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
