part of 'main.dart';

class StorageSources {
  final Cloud api;
  final String? compute;
  final String title;
  final bool agent;
  StorageSources(this.api, this.compute, this.title, this.agent);
  late final names = <String, String>{compute ?? '': title};
  final listings = <String, Map<String, Json>>{};
  final sources = <String, String>{};
  final recent = <String>[];
  String lastPath = '';
  String scope(String path) =>
      sources[path.split('/').elementAtOrNull(1)] ?? compute ?? '';
  String label(String path) => names[scope(path)] ?? 'Unavailable workspace';
  Future<void> directory() async {
    if (agent) return;
    final projects = await api.workspaceProjects();
    names
      ..clear()
      ..addAll({
        if (api.personalAvailable) '': 'My workspace',
        for (final p in projects) p['id']: p['specification']['title'],
      });
  }

  Future<void> read(
    String key, {
    bool details = false,
    bool showMembers = true,
  }) async {
    if (agent && key != (compute ?? '')) {
      throw Problem('Outside request scope.');
    }
    final list = await api.list(
      'files/collections/browse',
      project: key == '' ? null : key,
      query: {
        'filterMemberFiles': showMembers
            ? 'DONT_FILTER_COLLECTIONS'
            : 'SHOW_ONLY_MINE',
        if (details) ...{'includeOthers': 'true', 'includeSupport': 'true'},
      },
    );
    listings[key] = {
      for (final d in list)
        if (d['id'] is String && d['specification']?['title'] is String)
          d['id']: d,
    };
  }

  Future<Map<String, bool>> shortcuts(
    String key, {
    required bool favorites,
    required bool files,
    required String? providerName,
  }) async {
    if (agent) throw Problem('Use the job workspace for agent requests.');
    final project = key.isEmpty ? null : key;
    if (!favorites) {
      final list = await api.list(
        'files/collections/browse',
        project: project,
        query: {'filterMemberFiles': 'SHOW_ONLY_MEMBER_FILES'},
      );
      final drives = listings.putIfAbsent(key, () => {});
      final result = <String, bool>{};
      for (final d in list) {
        if (d['id'] is! String ||
            d['specification']?['title'] is! String ||
            (providerName != null && provider(d) != providerName)) {
          continue;
        }
        drives[d['id']] = d;
        result['/${d["id"]}'] = true;
      }
      return result;
    }
    final items = await api.list(
      'files/metadata/browse',
      project: project,
      query: {'filterActive': 'true', 'filterTemplate': 'Favorite'},
    );
    final result = <String, bool>{};
    for (final v in items) {
      final path = v['path'];
      if (path is! String ||
          !path.startsWith('/') ||
          path.split('/').contains('..')) {
        continue;
      }
      final id = path.split('/')[1];
      final d = listings[key]?[id];
      if (d == null || providerName != null && provider(d) != providerName) {
        continue;
      }
      try {
        final file = await api.request(
          'files/retrieve',
          project: project,
          query: {'id': path},
        );
        if (file['id'] != path) continue;
        final type = file['status']?['type'];
        if (type == 'DIRECTORY' || files && type == 'FILE') {
          result[path] = type == 'DIRECTORY';
        }
      } catch (_) {
        continue;
      }
    }
    return result;
  }

  String? provider(Json? drive) =>
      drive?['specification']?['product']?['provider'];
  Map<String, String> titles(String key) => {
    for (final d in listings[key]?.values ?? <Json>[])
      d['id']: d['specification']['title'],
  };
  void choose(String key, String path, {bool file = false}) {
    final id = path.split('/')[1];
    sources[id] = key;
    recent
      ..remove(key)
      ..insert(0, key);
    lastPath = file ? path.substring(0, path.lastIndexOf('/')) : path;
  }

  Future<void> validate(List<Json> files, String computeProvider) async {
    final checked = <String>{};
    for (final item in files) {
      final String path = item['path'];
      final id = path.split('/')[1], key = scope(path);
      final cross = key != (compute ?? '');
      if (cross) {
        if (agent) throw Problem('Storage is outside the agent workspace.');
        if (checked.add(key)) await read(key);
        if (listings[key]?[id] == null) {
          throw Problem(
            'Drive $id is no longer available. Choose another folder.',
          );
        }
      }
      final d = listings[key]?[id];
      final host = provider(d);
      if (host != null && host != computeProvider) {
        throw Problem(
          'Drive $id uses $host. Choose storage on $computeProvider.',
        );
      }
      if (cross || !api.demo) {
        if (agent && d == null) {
          throw Problem('Drive $id is not in the agent workspace.');
        }
        // Recheck with the credential that will submit the job.
        final visible = await api.request(
          'files/collections/retrieve',
          project: compute,
          query: {'id': id, 'includeOthers': 'false'},
        );
        if (visible['id'] != id ||
            (provider(visible) ?? host) != computeProvider) {
          throw Problem('Cannot verify drive $id for $title.');
        }
        final rights = visible['permissions']?['myself'];
        if (rights is! List ||
            !rights.any((r) => ['READ', 'EDIT', 'ADMIN'].contains(r))) {
          throw Problem('No verified read access to drive $id from $title.');
        }
        if (!api.demo) {
          final file = await api.request(
            'files/retrieve',
            project: compute,
            query: {'id': path},
          );
          if (file['id'] != path) {
            throw Problem('Unable to verify this path in $title.');
          }
        }
        final edit = rights.contains('EDIT') || rights.contains('ADMIN');
        if (edit && item['readOnly'] == true) {
          throw Problem(
            'This provider may mount drive $id as writable. Choose a read-only source or explicitly request write access.',
          );
        }
        if (!edit && item['readOnly'] == false) {
          throw Problem('Drive $id permits read access only.');
        }
      }
    }
  }
}

Future<void> _uploadInput(
  Cloud api,
  String? project,
  String path,
  XFile? file, {
  bool replace = false,
  _ChunkCursor? cursor,
  bool Function()? paused,
  void Function(int, int)? progress,
}) async {
  final total = file == null ? 0 : await file.length();
  if (cursor != null && cursor.total != total) {
    throw Problem('File size changed. Choose the original source again.');
  }
  final strategy =
      cursor?.strategy ??
      await api.bulk('files/upload', project, {
        'id': path,
        'type': 'FILE',
        'conflictPolicy': replace ? 'REPLACE' : 'REJECT',
        'supportedProtocols': ['CHUNKED'],
      });
  final uri = Uri.tryParse(strategy['endpoint'] ?? '');
  if (api.demo ||
      strategy['protocol'] != 'CHUNKED' ||
      uri == null ||
      uri.scheme != 'https' ||
      uri.userInfo.isNotEmpty ||
      uri.host.isEmpty ||
      strategy['token'] is! String) {
    throw Problem('No supported upload destination returned.');
  }
  final client = RequestClient();
  try {
    int offset = cursor?.offset ?? 0;
    cursor?.strategy = strategy;
    do {
      if (paused?.call() == true) {
        throw Problem('Paused. Open Transfers to continue.');
      }
      if (api.closed) throw Problem('Signed out.');
      final end = math.min(offset + 1024 * 1024, total);
      final bytes = file == null || total == 0
          ? <int>[]
          : await file.openRead(offset, end).expand((c) => c).toList();
      if (bytes.length != end - offset) {
        throw Problem('File changed during upload.');
      }
      if (paused?.call() == true) {
        throw Problem('Paused. Open Transfers to continue.');
      }
      cursor?.unconfirmed = true;
      final status = await client
          .upload(uri, {
            'Chunked-Upload-Token': strategy['token'],
            'Chunked-Upload-Offset': '$offset',
            'Chunked-Upload-Total-Size': '$total',
            'UCloud-Username': base64Encode(utf8.encode(api.user)),
          }, bytes)
          .timeout(const Duration(seconds: 60));
      if (status < 200 || status >= 300) {
        throw Problem(
          'Upload not confirmed. Check the folder before retrying.',
        );
      }
      offset = end;
      cursor?.offset = end;
      cursor?.unconfirmed = false;
      progress?.call(offset, total);
    } while (offset < total);
    api.onStorageChange?.call(project, path);
  } finally {
    client.close();
  }
}
