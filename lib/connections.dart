import 'dart:convert';
import 'dart:io';

import 'ssh_target.dart';

import 'cloud.dart';

int? _port(Object? value) {
  final n = int.tryParse('$value');
  return n != null && n > 0 && n <= 65535 ? n : null;
}

typedef WebTarget = ({int rank, String? target});

class JobConnections {
  final web = <WebTarget>{};
  final desktops = <WebTarget>{};
  final Map<String, String> ports = {};
  final Map<String, Set<String>> addresses = {};
  SshTarget? target;
  String? get ssh => target?.endpoint;
  String? ipNote;
  bool sshFailed = false;
  JobConnections(Json job, List<Json> ips, {String? unavailable}) {
    final invocation = job['status']?['resolvedApplication']?['invocation'];
    if (invocation?['web'] != null || invocation?['applicationType'] == 'WEB') {
      final replicas = job['specification']?['replicas'];
      final count = replicas is int ? replicas.clamp(1, 10000) : 1;
      for (var i = 0; i < count; i++) {
        web.add((rank: i, target: null));
      }
    }
    if (invocation?['vnc'] != null || invocation?['applicationType'] == 'VNC') {
      final count = job['specification']?['replicas'] ?? 1;
      for (var i = 0; i < (count as int).clamp(1, 10000); i++) {
        desktops.add((rank: i, target: null));
      }
    }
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
    if (entries is! List) return;
    for (final update in entries.whereType<Json>()) {
      final text = update['status'];
      if (text is! String) continue;
      for (final raw in const LineSplitter().convert(text)) {
        final line = raw.trim();
        if (line.startsWith('SSH: Failure!')) {
          sshFailed = true;
          target = null;
        }
        for (final prefix in ['SSH: Connected! Available at:', 'SSH Access:']) {
          if (line.startsWith(prefix)) {
            sshFailed = false;
            target = SshTarget.parse(line.substring(prefix.length));
          }
        }
        if (!line.startsWith('Target: ')) continue;
        try {
          final target = jsonDecode(line.substring(8));
          if (target is! Json || target['defaultName'] != null) continue;
          final port = _port(target['port']);
          final rank = target['rank'];
          if (rank is! int || rank < 0) continue;
          final label = target['target'];
          final valid =
              label is String &&
              RegExp(r'^[a-zA-Z0-9_. -]{1,60}$').hasMatch(label);
          if ((target['type'] == null || target['type'] == 'WEB') &&
              (label == null || valid)) {
            web.add((rank: rank, target: label as String?));
          }
          if (target['type'] == 'VNC' && (label == null || valid)) {
            desktops.add((rank: rank, target: label as String?));
          }
          if (port == null) continue;
          final name = valid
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
    'sshPort': ?target?.port,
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
