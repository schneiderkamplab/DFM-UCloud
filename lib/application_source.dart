import 'package:yaml/yaml.dart';

import 'cloud.dart';

String privateVersionSource(String source, String name, String version) {
  final clean = source.replaceFirstMapped(
    RegExp(r"""^(name:[ \t]*["']?)custom-""", multiLine: true),
    (m) => m[1]!,
  );
  final app = privateApplication(clean);
  if (app['name'] != name || app['version'] != version) {
    throw Problem('The application version changed. Reload the catalog.');
  }
  return clean;
}

Json privateApplication(String source) {
  if (source.length > 262144) {
    throw Problem('The application source exceeds 256 KiB.');
  }
  var remaining = 20000;
  Object? convert(dynamic value, int depth) {
    if (depth > 32 || --remaining < 0) {
      throw Problem('The source has too many nested values.');
    }
    if (value is List) {
      return [for (final item in value) convert(item, depth + 1)];
    }
    if (value is Map) {
      final result = <String, dynamic>{};
      for (final entry in value.entries) {
        if (entry.key is! String) {
          throw Problem('Use text keys in the application source.');
        }
        result[entry.key] = convert(entry.value, depth + 1);
      }
      return result;
    }
    if (value is num && !value.isFinite) throw Problem('Use finite numbers.');
    return value;
  }

  Object? data;
  try {
    data = convert(loadYaml(source), 0);
  } on YamlException catch (e) {
    throw Problem('Check YAML near line ${(e.span?.start.line ?? 0) + 1}.');
  }
  if (data is! Json ||
      data['application'] != 'v2' ||
      data['name'] is! String ||
      data['version'] is! String ||
      data['software'] is! Json) {
    throw Problem(
      'Use application v2, a name, a quoted version and a software block.',
    );
  }
  final name = (data['name'] as String).trim();
  if (name.isEmpty || name.startsWith('custom-') || name != data['name']) {
    throw Problem(
      'Use an application name without the custom- prefix or surrounding spaces.',
    );
  }
  if (data['parameters'] != null && data['parameters'] is! Json) {
    throw Problem('Parameters must be a mapping.');
  }
  return {
    for (final key in [
      'version',
      'software',
      'title',
      'description',
      'license',
      'documentation',
      'features',
      'modules',
      'parameters',
      'sbatch',
      'invocation',
      'ucx',
      'environment',
      'web',
      'vnc',
      'ssh',
      'inference',
      'extensions',
    ])
      if (data.containsKey(key)) key: data[key],
    'name': 'custom-$name',
    'parametersOrder': (data['parameters'] as Json? ?? {}).keys.toList(),
  };
}
