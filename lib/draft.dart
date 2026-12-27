import 'dart:convert';

import 'cloud.dart';

Future<List<Json>> catalogMatches(
  Cloud api,
  String? project,
  String query,
) async {
  final parts = query.trim().split(':');
  final explicit = parts.length == 2;
  if (parts.length > 2 || parts.any((s) => s.trim().isEmpty)) {
    throw Problem('Use app-name or app-name:version.');
  }
  Object? failure;
  if (!parts.first.contains(' ')) {
    try {
      final exact = await api.request(
        'hpc/apps/byNameAndVersion',
        project: project,
        query: {'appName': parts.first, if (explicit) 'appVersion': parts.last},
      );
      final m = exact['metadata'];
      if (m?['name'] == parts.first &&
          m['version'] != null &&
          (!explicit || m['version'] == parts.last)) {
        return [exact];
      }
    } catch (e) {
      failure = e;
    }
  }
  if (explicit) {
    throw Problem(
      'Could not resolve $query in this workspace. Check the version and permissions.',
    );
  }
  final page = await api.request(
    'hpc/apps/search',
    project: project,
    body: {'query': query.trim(), 'itemsPerPage': 50},
  );
  final matches = rows(page['items']);
  if (matches.isEmpty && failure != null && failure is! Problem) throw failure;
  return matches;
}

class CloneDraft {
  final Json spec;
  final Json parameters;
  final List<Json> resources;
  final List<String> omitted = [];
  static const exclude = {
    'network',
    'network_ip',
    'ingress',
    'block_storage',
    'api_server',
  };
  String get name => spec['name'] ?? '';
  String? get hostname {
    final value = spec['hostname'] as String?;
    return value == null || value.trim().isEmpty ? null : value;
  }

  bool get sshEnabled => spec['sshEnabled'] == true;

  CloneDraft._(this.spec, this.parameters, this.resources);
  factory CloneDraft.from(Json job) {
    final original = job['specification'] as Json;
    final exported = job['status']?['jobParametersJson']?['request'];
    // The exported request can supply missing fields, never override an
    // explicit setting (especially sshEnabled: false).
    final spec = <String, dynamic>{
      ...original,
      for (final key in [
        'name',
        'hostname',
        'sshEnabled',
        'replicas',
        'timeAllocation',
        'application',
        'product',
        'openedFile',
      ])
        if (original[key] == null && exported?[key] != null) key: exported[key],
    };
    final params = spec['parameters'] ?? exported?['parameters'];
    final attachments = spec['resources'] ?? exported?['resources'];
    if (params == null || attachments == null) {
      throw Problem(
        'UCloud did not return the full configuration for this job.',
      );
    }
    final draft = CloneDraft._(
      spec,
      Map<String, dynamic>.from(params),
      List<Json>.of(rows(attachments)),
    );
    draft.parameters.removeWhere((name, v) {
      if (v is Map && exclude.contains(v['type'])) {
        draft.omitted.add(name);
        return true;
      }
      return false;
    });
    draft.resources.removeWhere((v) {
      if (exclude.contains(v['type'])) {
        draft.omitted.add(v['type']);
        return true;
      }
      return false;
    });
    return draft;
  }
  bool matches(Json p) {
    final original = spec['product'];
    return p['name'] == original['id'] &&
        p['category']['name'] == original['category'] &&
        p['category']['provider'] == original['provider'];
  }
}

Json parseParameters(String text) {
  final data = jsonDecode(text);
  if (data is! Json ||
      data.values.any((v) => v is! Json || v['type'] is! String)) {
    throw const FormatException();
  }
  return data;
}

class JobOptions {
  final Json values;
  final List<Json> resources;
  List<Json> common = [];
  Json byProvider = {};
  String warning = '';
  JobOptions([CloneDraft? draft])
    : values = jsonDecode(jsonEncode(draft?.parameters ?? {})),
      resources = rows(jsonDecode(jsonEncode(draft?.resources ?? []))).toList();

  Future<void> load(Cloud api, String? project, Json app) async {
    final meta = app['metadata'];
    final ref = <String, dynamic>{
      'name': meta['name'],
      'version': meta['version'],
    };
    try {
      var params = app['invocation']?['parameters'];
      if (params == null && !api.demo && meta['version'] != null) {
        final exact = await api.request(
          'hpc/apps/byNameAndVersion',
          project: project,
          query: {'appName': meta['name'], 'appVersion': meta['version']},
        );
        params = exact['invocation']?['parameters'];
      }
      common = rows(params);
    } catch (_) {
      warning = 'Some application options could not be loaded. Check the original settings.';
    }
    try {
      final extra = await api.request(
        'jobs/requestDynamicParameters',
        project: project,
        body: {'application': ref},
      );
      byProvider = extra['parametersByProvider'] ?? {};
    } catch (_) {
      warning +=
          ' Provider options unavailable. Check your settings before launch.';
    }
  }

  final Map<String, Json> _saved = {};
  void changeMachine(Json? from, Json? to) {
    final previous = from?['category']['provider'],
        next = to?['category']['provider'];
    if (previous == next) return;
    if (previous != null) {
      final local = <String, dynamic>{};
      for (final def in rows(byProvider[previous])) {
        final name = def['name'];
        if (values.containsKey(name) && !common.any((d) => d['name'] == name)) {
          local[name] = values.remove(name);
        }
      }
      _saved[previous] = local;
    }
    values.addAll(_saved[next] ?? {});
  }

  Map<String, Json> fields(Json product) {
    final provider = product['category']['provider'];
    return {
      for (final key in values.keys)
        key: {'name': key, 'type': values[key]['type'], 'optional': true},
      for (final def in [...common, ...rows(byProvider[provider])])
        if (def['name'] is String && def['type'] != 'readme') def['name']: def,
    };
  }

  static String label(Json def) {
    final title = def['title'];
    if (title is String && title.trim().isNotEmpty) return title;
    final text = (def['name'] as String)
        .replaceAll(RegExp('[-_]+'), ' ')
        .replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
        .trim();
    return text.isEmpty ? 'Option' : text[0].toUpperCase() + text.substring(1);
  }

  static const supported = {
    'integer',
    'floating_point',
    'text',
    'textarea',
    'boolean',
    'enumeration',
    'input_file',
    'input_directory',
    'file',
  };
  static Json initial(Json def) {
    final type = def['type'];
    final raw = def['defaultValue'];
    final value = raw is Map ? raw['value'] ?? raw['path'] : raw;
    if ({'file', 'input_file', 'input_directory'}.contains(type)) {
      return {'type': 'file', 'path': value ?? '', 'readOnly': false};
    }
    return {
      'type': {'enumeration', 'textarea'}.contains(type) ? 'text' : type,
      'value': value ?? (type == 'boolean' ? false : ''),
    };
  }

  void applyInputs(Json inputs, Json? product) {
    final defs = fields(
      product ??
          {
            'category': {'provider': null},
          },
    );
    for (final e in inputs.entries) {
      final def = defs[e.key], v = e.value;
      if (def == null || !supported.contains(def['type'])) {
        throw Problem(
          'Unknown or unsupported input ${e.key}. Check the app version and machine.',
        );
      }
      final valid = switch (def['type']) {
        'boolean' => v is bool,
        'integer' => v is int,
        'floating_point' => v is num,
        _ => v is String,
      };
      if (!valid) throw Problem('Wrong value type for ${label(def)}.');
      final item = Json.from(values[e.key] ?? initial(def));
      if (item['type'] == 'file') {
        item['path'] = v;
        item['readOnly'] = true;
      } else {
        item['value'] = v;
      }
      values[e.key] = item;
    }
  }

  Json validated(Json product) {
    final result = <String, dynamic>{};
    for (final entry in fields(product).entries) {
      final def = entry.value, name = entry.key, title = label(def);
      if (!values.containsKey(name) && def['optional'] == true) continue;
      if (!values.containsKey(name) && !supported.contains(def['type'])) {
        throw Problem(
          'Configure $title in Advanced settings or use the UCloud portal.',
        );
      }
      final item = Json.from(values[name] ?? initial(def));
      final raw = item['value'];
      if (item['type'] == 'file') checkPath(item, title);
      if ({'integer', 'floating_point'}.contains(item['type'])) {
        final n = item['type'] == 'integer'
            ? int.tryParse('$raw')
            : double.tryParse('$raw');
        if (n == null || !n.isFinite) {
          throw Problem(
            'Enter a valid ${item['type'] == 'integer' ? 'whole number' : 'number'} for $title.',
          );
        }
        if (def['min'] is num && n < def['min']) {
          throw Problem('$title must be at least ${def['min']}.');
        }
        if (def['max'] is num && n > def['max']) {
          throw Problem('$title must be at most ${def['max']}.');
        }
        item['value'] = n;
      } else if (def['type'] == 'enumeration') {
        if (!rows(def['options']).any((v) => v['value'] == raw)) {
          throw Problem('Select a value for $title.');
        }
      } else if (item['type'] == 'text' && (raw == null || raw == '')) {
        throw Problem('Enter $title or remove the optional setting.');
      }
      result[name] = item;
    }
    for (final item in resources) {
      if (item['type'] == 'file') checkPath(item, 'mounted folder');
    }
    return result;
  }

  static void checkPath(Json item, String title) {
    bool valid(dynamic path) =>
        path is String &&
        path.startsWith('/') &&
        path.length > 1 &&
        !path.startsWith('//') &&
        !path.split('/').any((s) => s == '.' || s == '..') &&
        !path.contains('\u0000');
    if (item.containsKey('readOnly') && item['readOnly'] is! bool) {
      throw Problem('Read-only access must be true or false.');
    }
    if (item['mountPath'] != null &&
        item['mountPath'] != '' &&
        !valid(item['mountPath'])) {
      throw Problem('Use an absolute path inside the job.');
    }
    if (!valid(item['path'])) {
      throw Problem(
        'Enter an absolute UCloud path for $title, starting with / and the drive ID.',
      );
    }
  }
}
