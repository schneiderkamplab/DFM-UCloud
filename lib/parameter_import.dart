import 'dart:convert';

import 'cloud.dart';
import 'draft.dart';

class ParameterImport {
  final Json request;
  final bool legacy;
  ParameterImport._(this.request, this.legacy);
  factory ParameterImport.parse(String text) {
    final value = jsonDecode(text);
    if (value is! Json || ![1, 2, 3].contains(value['siteVersion'])) {
      throw Problem('Expected JobParameters.json version 1, 2 or 3.');
    }
    final legacy = value['siteVersion'] == 1;
    final req = legacy ? value : value['request'];
    if (req is! Json ||
        req['application'] is! Json ||
        req['parameters'] is! Json ||
        (!legacy && req['resources'] is! List)) {
      throw Problem('Missing application, parameters or resources.');
    }
    for (final key in ['name', 'version']) {
      final s = req['application'][key];
      if (s is! String || s.trim().isEmpty || s.contains(':')) {
        throw Problem('Missing or invalid app $key.');
      }
    }
    return ParameterImport._(req, legacy);
  }
  String get reference =>
      '${request["application"]["name"]}:${request["application"]["version"]}';
  Json? get machine {
    if (!legacy) return request['product'];
    final m = request['machineType'];
    if (m == null) return null;
    return {
      'id': m['id'],
      'category': m['category']['id'],
      'provider': m['category']['provider'],
    };
  }

  Map<String, List<String>> alternatives(Map<String, Json> definitions) {
    final inputs = request['parameters'] as Json;
    return {
      for (final entry in inputs.entries)
        if (!definitions.containsKey(entry.key) &&
            !sensitiveSetting.hasMatch(jsonEncode({entry.key: entry.value})))
          entry.key: [
            for (final def in definitions.entries)
              if (!inputs.containsKey(def.key) &&
                  !sensitiveSetting.hasMatch(jsonEncode({def.key: ''})) &&
                  JobOptions.supported.contains(def.value['type']) &&
                  !JobOptions.bindings.containsKey(def.value['type']) &&
                  !{'workflow', 'modules'}.contains(def.value['type']) &&
                  (legacy ||
                      entry.value is Json &&
                          entry.value['type'] ==
                              JobOptions.initial(def.value)['type']))
                def.key,
          ],
    }..removeWhere((k, v) => v.isEmpty);
  }

  CloneDraft prepare(
    Map<String, Json> definitions, {
    Map<String, String> mapping = const {},
  }) {
    if (mapping.isNotEmpty) {
      final choices = alternatives(definitions);
      if (mapping.values.toSet().length != mapping.length ||
          mapping.entries.any(
            (e) => !(choices[e.key]?.contains(e.value) ?? false),
          )) {
        throw Problem('Choose one compatible destination for each input.');
      }
    }
    final parameters = <String, dynamic>{}, skipped = <String>[];
    bool validPath(dynamic path) =>
        path is String &&
        path.startsWith('/') &&
        path
            .substring(1)
            .split('/')
            .every(
              (s) =>
                  s.isNotEmpty &&
                  s != '.' &&
                  s != '..' &&
                  !s.contains('\u0000'),
            );
    Json? file(dynamic path, bool readOnly) => validPath(path)
        ? {'type': 'file', 'path': path, 'readOnly': readOnly}
        : null;
    for (final entry in (request['parameters'] as Json).entries) {
      final key = mapping[entry.key] ?? entry.key;
      final def = definitions[key], v = entry.value;
      if (sensitiveSetting.hasMatch(jsonEncode({key: v}))) {
        skipped.add('private input');
        continue;
      }
      Json? result;
      if (def != null &&
          !JobOptions.bindings.containsKey(def['type']) &&
          JobOptions.supported.contains(def['type'])) {
        final type = JobOptions.initial(def)['type'];
        if (legacy ||
            v is Json &&
                (v['type'] == type ||
                    type == 'text' && v['type'] == 'textarea')) {
          if (type == 'modules' &&
              !legacy &&
              v['modules'] is List &&
              (v['modules'] as List).every((m) => m is String)) {
            result = {'type': 'modules', 'modules': v['modules']};
          } else if (type == 'file') {
            result = file(
              legacy ? (v is Map ? v['source'] ?? v['ref'] : v) : v['path'],
              !legacy && v['readOnly'] != false,
            );
          } else {
            final raw = legacy ? v : v['value'];
            final normalized = switch (type) {
              'integer' => int.tryParse('$raw'),
              'floating_point' => double.tryParse('$raw'),
              'boolean' =>
                raw is bool
                    ? raw
                    : legacy
                    ? {'Yes': true, 'No': false}[raw]
                    : null,
              _ => raw is String ? raw : null,
            };
            if (normalized != null &&
                !(normalized is num && !normalized.isFinite)) {
              result = {'type': type, 'value': normalized};
            }
          }
        }
      }
      if (result == null) {
        skipped.add(entry.key);
      } else {
        parameters[key] = result;
      }
    }
    final resources = <Json>[];
    for (final item in rows(request[legacy ? 'mountedFolders' : 'resources'])) {
      final r = legacy
          ? file(item['ref'], false)
          : item['type'] == 'file'
          ? file(item['path'], item['readOnly'] != false)
          : null;
      if (r == null) {
        skipped.add(item['type'] ?? 'resource');
      } else {
        resources.add(r);
      }
    }
    final spec = <String, dynamic>{
      'name': request[legacy ? 'jobName' : 'name'] ?? '',
      'product': machine,
      'parameters': parameters,
      'resources': resources,
      'timeAllocation': request[legacy ? 'maxTime' : 'timeAllocation'],
      'replicas': request[legacy ? 'numberOfNodes' : 'replicas'],
      'application': request['application'],
      'hostname': request['hostname'],
      'sshEnabled': request['sshEnabled'] == true,
      if (validPath(request['openedFile'])) 'openedFile': request['openedFile'],
    };
    if (spec['name'] is! String ||
        spec['hostname'] != null && spec['hostname'] is! String ||
        spec['timeAllocation'] != null && spec['timeAllocation'] is! Json) {
      throw Problem('Invalid job metadata.');
    }
    return CloneDraft.from({'specification': spec})..omitted.addAll(skipped);
  }
}

List<Json> parseFirewall(String text) {
  final result = <Json>[];
  for (final line in const LineSplitter().convert(text)) {
    if (line.trim().isEmpty) continue;
    final m = RegExp(r'^(TCP|UDP)\s+([0-9]+)(?:\s*-\s*([0-9]+))?$')
        .firstMatch(line.trim().toUpperCase());
    if (m == null) throw Problem('Use TCP or UDP followed by a port or range.');
    final start = int.tryParse(m[2]!) ?? 0,
        end = int.tryParse(m[3] ?? m[2]!) ?? 0;
    if (start < 1 || start > end || end > 65535) {
      throw Problem('Use ascending ports from 1 to 65535.');
    }
    if (result.any(
      (e) => e['protocol'] == m[1] && e['start'] <= end && e['end'] >= start,
    )) {
      throw Problem('Overlapping ${m[1]} ranges.');
    }
    result.add({'protocol': m[1], 'start': start, 'end': end});
  }
  return result;
}

final sensitiveSetting = RegExp(
  r'uc[0-9a-f]{1,16}-[0-9a-f]{64}|uci-\d+-[\w-]+|Bearer\s+\S+|sk-[\w-]{12,}|-----BEGIN [^-]*PRIVATE KEY-----|password|passphrase|api[_ -]?key|secret|token[" =:]',
  caseSensitive: false,
);

String portableParameters(Json snapshot) {
  final m = snapshot['machine'];
  Json? portable(Json item) {
    switch (item['type']) {
      case 'integer':
      case 'floating_point':
      case 'boolean':
        final raw = item['value'];
        if (raw is bool || num.tryParse('$raw')?.isFinite == true) {
          return {'type': item['type'], 'value': raw};
        }
      case 'file':
        return {
          'type': 'file',
          'path': item['path'],
          'readOnly': item['readOnly'] == true,
        };
      case 'modules':
        return {
          'type': 'modules',
          'modules': List<String>.from(item['modules']),
        };
    }
    return null;
  }

  final data = {
    'siteVersion': 3,
    'request': {
      'application': {'name': snapshot['app'], 'version': snapshot['version']},
      'product': {'provider': m[0], 'category': m[1], 'id': m[2]},
      'replicas': int.tryParse(snapshot['nodes']),
      'timeAllocation': {
        for (final unit in ['hours', 'minutes', 'seconds'])
          unit: int.tryParse(snapshot[unit]),
      },
      'name': snapshot['name'],
      'hostname': snapshot['host'],
      'sshEnabled': snapshot['ssh'],
      'parameters': {
        for (final e in (snapshot['values'] as Json).entries)
          if (!sensitiveSetting.hasMatch(jsonEncode({e.key: e.value})))
            e.key: ?portable(e.value),
      },
      'resources': [
        for (final r in rows(snapshot['resources']))
          if (r['type'] == 'file') portable(r),
      ],
    },
  };
  final result = const JsonEncoder.withIndent('  ').convert(data);
  if (sensitiveSetting.hasMatch(result) ||
      utf8.encode(result).length > 1048576) {
    throw Problem('Check private fields and the 1 MiB export limit.');
  }
  return result;
}
