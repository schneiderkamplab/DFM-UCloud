import 'dart:convert';

import 'cloud.dart';
import 'job_inputs.dart';

Future<List<Json>> catalogMatches(
  Cloud api,
  String? project,
  String query, {
  Map<String, String> discovery = const {},
}) async {
  final parts = query.trim().split(':');
  final explicit = parts.length == 2;
  if (parts.length > 2 || parts.any((s) => s.trim().isEmpty)) {
    throw Problem('Use app-name or app-name:version.');
  }
  Object? failure;
  if (discovery.isEmpty && !parts.first.contains(' ')) {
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
  if (explicit && discovery.isEmpty) {
    throw Problem(
      'Could not resolve $query in this workspace. Check the version and permissions.',
    );
  }
  final page = await api.request(
    'hpc/apps/search',
    project: project,
    body: {'query': parts.first.trim(), 'itemsPerPage': 50, ...discovery},
  );
  final matches = rows(page['items']);
  if (explicit) {
    matches.removeWhere(
      (m) =>
          m['metadata']?['name'] != parts.first ||
          m['metadata']?['version'] != parts.last,
    );
  }
  if (matches.isEmpty && failure != null && failure is! Problem) throw failure;
  return matches;
}

String? publicBinding(Object? type) => switch (type) {
  'network' || 'network_ip' => 'network_ip',
  'ingress' => 'ingress',
  _ => null,
};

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
  factory CloneDraft.from(Json job, {bool checkNetworkLater = false}) {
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
    bool omit(dynamic type) =>
        exclude.contains(type) &&
        !(checkNetworkLater && publicBinding(type) != null);
    draft.parameters.removeWhere((name, v) {
      if (v is Map && omit(v['type'])) {
        draft.omitted.add(name);
        return true;
      }
      return false;
    });
    draft.resources.removeWhere((v) {
      if (omit(v['type'])) {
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
  // Review only. Never include receipts in job parameters, presets or clones.
  final createdResources = <String>[];
  String get creationNotice => createdResources.isEmpty
      ? ''
      : 'Created separately · ${createdResources.join(", ")}. Discarding the job draft keeps these resources. Charges may continue.';
  final Json values;
  final List<Json> resources;
  List<Json> common = [];
  String applicationName = '';
  Json byProvider = {};
  String warning = '';
  JobOptions([CloneDraft? draft])
    : values = jsonDecode(jsonEncode(draft?.parameters ?? {})),
      resources = rows(jsonDecode(jsonEncode(draft?.resources ?? []))).toList();

  Future<void> load(Cloud api, String? project, Json app) async {
    final meta = app['metadata'];
    applicationName = meta['name'] ?? '';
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
        key: {
          'name': key,
          'type': publicBinding(values[key]['type']) ?? values[key]['type'],
          'optional': true,
        },
      for (final entry in values.entries)
        if (entry.value['type'] == 'workflow')
          for (final field in rows(entry.value['specification']?['inputs']))
            if (field['name'] is String &&
                field['type'] != 'workflow' &&
                field['type'] != 'readme')
              field['name']: field,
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

  static const bindings = {
    'private_network': 'private-networks',
    'ucloud_network': 'private-networks',
    'network_ip': 'networkips',
    'ingress': 'ingresses',
    'peer': 'jobs',
    'license_server': 'licenses',
  };
  static const supported = {
    'private_network',
    'ucloud_network',
    'modules',
    'workflow',
    'network_ip',
    'peer',
    'license_server',
    'ingress',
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
    if (bindings.containsKey(type)) {
      return type == 'peer'
          ? {'type': 'peer', 'jobId': '', 'hostname': ''}
          : {'type': type == 'network_ip' ? 'network' : type, 'id': ''};
    }
    final raw = def['defaultValue'];
    if (type == 'modules') {
      return {
        'type': type,
        'modules': [
          if (raw is List)
            ...raw
          else if (raw is Map && raw['modules'] is List)
            ...raw['modules'],
        ],
      };
    }
    if (type == 'workflow') {
      return {
        'type': type,
        'specification': raw is Json
            ? Json.of(raw['specification'] is Json ? raw['specification'] : raw)
            : <String, dynamic>{'inputs': <Json>[], 'language': 'JINJA2'},
      };
    }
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
      if (def == null ||
          bindings.containsKey(def['type']) ||
          {'workflow', 'modules'}.contains(def['type']) ||
          !supported.contains(def['type'])) {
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
      if (bindings.containsKey(def['type'])) {
        final peer = def['type'] == 'peer';
        final id = item[peer ? 'jobId' : 'id'];
        if (item['type'] != initial(def)['type'] ||
            id is! String ||
            id.trim().isEmpty) {
          throw Problem('Select $title.');
        }
        if (peer &&
            (item['hostname'] is! String ||
                !RegExp(r'^[A-Za-z0-9][A-Za-z0-9.-]{0,62}$')
                    .hasMatch(item['hostname']))) {
          throw Problem('Check hostname for $title.');
        }
      }
      if (def['type'] == 'modules') {
        if (item['type'] != 'modules' || item['modules'] is! List) {
          throw Problem('Check the selected modules.');
        }
        item['modules'] = moduleOrder(
          rows(def['supportedModules']),
          List<String>.from(item['modules']),
        );
      }
      if (def['type'] == 'workflow') {
        final spec = item['specification'];
        if (item['type'] != 'workflow' ||
            spec is! Json ||
            spec['inputs'] is! List ||
            spec['language'] != 'JINJA2' ||
            (spec['applicationName'] ?? applicationName) != applicationName) {
          throw Problem('Select a matching workflow for $title.');
        }
        if ((spec['init'] ?? '').toString().trim().isEmpty &&
            (spec['job'] ?? '').toString().trim().isEmpty) {
          throw Problem('Enter a script for $title.');
        }
        item['specification'] = {...spec, 'applicationName': applicationName};
      }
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
