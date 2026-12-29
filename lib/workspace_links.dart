enum Destination { job, grant, app, folder }

typedef WorkspaceLink = (Destination, String);

bool _folder(String path) =>
    RegExp(r'^/[0-9]+(?:/[^/]+)*$').hasMatch(path) &&
    !path
        .split('/')
        .any(
          (s) => s == '.' || s == '..' || s.contains(RegExp(r'[\x00-\x1f\\]')),
        );

WorkspaceLink? workspaceLink(String origin, String input) {
  try {
    return _parseLink(origin, input);
  } on FormatException {
    return null;
  } on StateError {
    return null;
  }
}

WorkspaceLink? _parseLink(String origin, String input) {
  final u = Uri.tryParse(input);
  if (u == null ||
      u.scheme != 'https' ||
      !u.hasAuthority ||
      u.host.isEmpty ||
      u.userInfo.isNotEmpty ||
      u.origin != origin ||
      u.hasFragment ||
      input.contains('\\')) {
    return null;
  }
  final params = u.queryParametersAll;
  if (params.values.any((v) => v.length != 1)) return null;
  final q = u.queryParameters;
  final job = RegExp(r'^/app/jobs/properties/([0-9]+)$').firstMatch(u.path);
  if (job != null && !u.hasQuery) return (Destination.job, job[1]!);
  if (u.path == '/app/grants' &&
      q.length == 1 &&
      RegExp(r'^\d+$').hasMatch(q['id'] ?? '')) {
    return (Destination.grant, q['id']!);
  }
  if (u.path == '/app/files' && q.length == 1 && _folder(q['path'] ?? '')) {
    return (Destination.folder, q['path']!);
  }
  if (u.path == '/app/jobs/create' &&
      q.containsKey('app') &&
      q.entries.every(
        (e) =>
            {'app', 'version'}.contains(e.key) &&
            RegExp(r'^[\w.+-]+$').hasMatch(e.value),
      )) {
    return (
      Destination.app,
      [q['app']!, if (q.containsKey('version')) q['version']!].join(':'),
    );
  }
  return null;
}

String? workspaceUrl(String origin, Destination kind, String id) {
  final url = Uri.parse(origin)
      .replace(
        path: switch (kind) {
          Destination.job => '/app/jobs/properties/$id',
          Destination.grant => '/app/grants',
          Destination.folder => '/app/files',
          Destination.app => '/app/jobs/create',
        },
        queryParameters: switch (kind) {
          Destination.job => null,
          Destination.folder => {'path': id},
          Destination.grant => {'id': id},
          Destination.app => {
            'app': id.split(':').first,
            if (id.contains(':')) 'version': id.split(':').last,
          },
        },
      )
      .toString();
  return workspaceLink(origin, url) == (kind, id) ? url : null;
}
