import 'dart:convert';
import 'dart:io';

import 'cloud.dart';

int? _port(Object? value) {
  final n = int.tryParse('$value');
  return n != null && n > 0 && n <= 65535 ? n : null;
}

/// A provider SSH gateway can be unrelated to an IP attached to the job.
/// Extract host and port only. Never display or execute provider shell text.
String? _ssh(String command) {
  final words = command.trim().split(RegExp(r'\s+'));
  if (words.first != 'ssh') return null;
  int? port;
  String? host;
  for (var i = 1; i < words.length; i++) {
    final part = words[i];
    if (part.startsWith('-p')) {
      if (part == '-p' && i + 1 >= words.length) return null;
      port = _port(part == '-p' ? words[++i] : part.substring(2));
      if (port == null) return null;
    } else if (part == '-l' || part == '-i') {
      i++;
    } else if (!part.startsWith('-') && host == null) {
      final raw = part.split('@').last;
      if (!RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(raw) &&
          InternetAddress.tryParse(raw.replaceAll(RegExp(r'[\[\]]'), '')) ==
              null) {
        return null;
      }
      host = raw.contains(':') && !raw.startsWith('[') ? '[$raw]' : raw;
    }
  }
  return host == null
      ? null
      : '$host:${port ?? 22}${port == null ? " (default)" : ""}';
}

class JobConnections {
  final Map<String, String> ports = {};
  final Map<String, Set<String>> addresses = {};
  String? ssh;
  String? ipNote;
  bool sshFailed = false;
  JobConnections(Json job, List<Json> ips, {String? unavailable}) {
    final invocation = job['status']?['resolvedApplication']?['invocation'];
    for (final kind in ['web', 'vnc']) {
      final port = _port(invocation?[kind]?['port']);
      if (port != null) ports[kind.toUpperCase()] = '$port';
    }
    updates(job['updates']);
    ipNote = unavailable;
    for (final resource in ips) {
      final status = resource['status'];
      final bound = status?['boundTo'];
      if (bound is! List ||
          !bound.any(
            (v) => v != null && v.toString() == job['id']?.toString(),
          )) {
        continue;
      }
      final ip = status['ipAddress'];
      if (ip is! String || InternetAddress.tryParse(ip) == null) {
        ipNote = 'Address pending';
        continue;
      }
      final rules = addresses.putIfAbsent(ip, () => {});
      for (final rule in rows(
        resource['specification']?['firewall']?['openPorts'],
      )) {
        final start = _port(rule['start']),
            end = _port(rule['end'] ?? rule['start']);
        final protocol = rule['protocol'];
        if (start != null &&
            end != null &&
            end >= start &&
            ['TCP', 'UDP'].contains(protocol)) {
          rules.add('${start == end ? start : "$start–$end"}/$protocol');
        }
      }
    }
  }
  void updates(dynamic entries) {
    for (final update in rows(entries)) {
      final text = update['status'];
      if (text is! String) continue;
      for (final raw in const LineSplitter().convert(text)) {
        final line = raw.trim();
        if (line.startsWith('SSH: Failure!')) {
          sshFailed = true;
          ssh = null;
        }
        for (final prefix in ['SSH: Connected! Available at:', 'SSH Access:']) {
          if (line.startsWith(prefix)) {
            sshFailed = false;
            ssh = _ssh(line.substring(prefix.length));
          }
        }
        if (!line.startsWith('Target: ')) continue;
        try {
          final target = jsonDecode(line.substring(8));
          if (target is! Json || target['defaultName'] != null) continue;
          final port = _port(target['port']);
          final rank = target['rank'];
          if (port == null || rank is! int || rank < 0) continue;
          final label = target['target'];
          final name =
              label is String &&
                  RegExp(r'^[a-zA-Z0-9_. -]{1,60}$').hasMatch(label)
              ? label
              : target['type'] == 'VNC'
              ? 'VNC'
              : 'WEB';
          ports['$name · rank $rank'] = '$port';
        } on FormatException {
          continue;
        }
      }
    }
  }

  Json get agentData => {
    'ports': {
      for (final port in ports.entries) port.key: int.parse(port.value),
    },
    'sshEndpoint': sshEndpoint,
    if (ssh != null)
      'sshPort': int.tryParse(ssh!.split(':').last.split(' ').first),
    'publicIps': [
      for (final entry in addresses.entries)
        {'address': entry.key, 'openPorts': entry.value.toList()},
    ],
    'ipNote': ?ipNote,
  };

  String get appPorts => ports.isEmpty
      ? 'Not reported'
      : ports.entries.map((e) => '${e.key} ${e.value}').join('  ·  ');
  String get sshEndpoint => ssh ?? (sshFailed ? 'Unavailable' : 'Not reported');
  String get publicIps => [
    ...addresses.keys,
    ?ipNote,
    if (addresses.isEmpty && ipNote == null) 'None reported',
  ].join(', ');
  Map<String, String> get fields => {
    'App ports': appPorts,
    'SSH': sshEndpoint,
    'Public IP': publicIps,
    for (final a in addresses.entries)
      if (a.value.isNotEmpty)
        'Firewall${addresses.length > 1 ? " · ${a.key}" : ""}': a.value.join(
          ', ',
        ),
  };
}
