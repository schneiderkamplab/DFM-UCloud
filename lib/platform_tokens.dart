part of 'cloud.dart';

class WorkspaceToken {
  final String _secret, account, title;
  final String? project;
  final DateTime expires;
  WorkspaceToken._(
    this._secret,
    this.account,
    this.project,
    this.title,
    this.expires,
  );

  QrImage transferQr() {
    if (!expires.isAfter(DateTime.now())) throw ExpiredSession();
    return QrImage(
      QrCode.fromData(data: _secret, errorCorrectLevel: QrErrorCorrectLevel.M),
    );
  }

  static int? resourceId(String secret) {
    final match = RegExp(r'^uc([0-9a-f]{1,16})-[0-9a-f]{64}$')
        .firstMatch(secret);
    final id = match == null ? null : int.tryParse(match[1]!, radix: 16);
    return id != null && id > 0 ? id : null;
  }

  // The token prefix contains a hex resource ID. Browse returns decimal IDs,
  // and may also include unrelated personal and provider resources.
  static Future<WorkspaceToken> verify(
    String input,
    Future<Json> Function(String path, Map<String, String> query) read,
  ) async {
    final secret = input.trim();
    final id = resourceId(secret);
    if (id == null) {
      throw Problem('Enter a UCloud platform API token.');
    }
    final invalid = Problem(
      'Could not verify the token owner and workspace. Check the token in UCloud.',
    );
    Json? resource;
    final seen = <String>{};
    String? next;
    do {
      final page = await read('tokens/browse', {
        'itemsPerPage': '100',
        'next': ?next,
      });
      for (final item in rows(page['items'])) {
        if (item['id'] != id.toString()) continue;
        if (resource != null) throw invalid;
        resource = item;
      }
      next = page['next'];
      if (next != null && !seen.add(next)) throw invalid;
    } while (next != null && next.isNotEmpty);
    final owner = resource?['owner'], spec = resource?['specification'];
    if (owner is! Json ||
        spec is! Json ||
        !owner.containsKey('project') ||
        !spec.containsKey('provider') ||
        spec['provider'] != null ||
        spec['jobId'] != null ||
        spec['expiresAt'] is! int) {
      throw invalid;
    }
    final account = owner['createdBy'], project = owner['project'];
    if (account is! String ||
        account.trim().isEmpty ||
        (project != null && (project is! String || project.trim().isEmpty))) {
      throw invalid;
    }
    final expires = DateTime.fromMillisecondsSinceEpoch(spec['expiresAt']);
    if (!expires.isAfter(DateTime.now())) {
      throw Problem('Token expired. Generate a replacement in UCloud.');
    }
    var title = 'My workspace';
    if (project is String) {
      final info = await read('projects/v2/retrieve', {'id': project});
      final name = info['specification']?['title'];
      if (info['id'] != project || name is! String || name.trim().isEmpty) {
        throw invalid;
      }
      title = name;
    }
    return WorkspaceToken._(secret, account, project, title, expires);
  }
}

class PlatformCloud extends Cloud {
  final _tokens = <String?, WorkspaceToken>{};
  PlatformCloud() : super('');
  List<WorkspaceToken> get connected => _tokens.values.toList(growable: false);
  @override
  bool get personalAvailable => _tokens.containsKey(null);
  @override
  String? get initialProject => personalAvailable ? null : _tokens.keys.first;
  @override
  List<Json> get tokenProjects => [
    for (final t in connected)
      if (t.project != null)
        {
          'id': t.project,
          'specification': {'title': t.title},
        },
  ];

  Future<WorkspaceToken> check(String input) async {
    if (closed) throw ExpiredSession();
    try {
      return await WorkspaceToken.verify(
        input,
        (path, query) => _send(
          '/api/$path',
          input.trim(),
          null,
          null,
          query,
        ).timeout(const Duration(seconds: 20)),
      );
    } on Problem {
      rethrow;
    } on TimeoutException {
      throw Problem(
        'Token verification timed out. Check your connection and retry.',
      );
    } on TlsException {
      throw Problem(
        'The secure TLS connection to UCloud failed. Check the system clock and trusted certificates.',
      );
    } on SocketException {
      throw Problem(
        'Could not reach UCloud. Check network access and DNS settings.',
      );
    } on FormatException {
      throw Problem('UCloud returned an unreadable verification response.');
    } catch (_) {
      throw Problem('Unable to verify this token. Please try again.');
    }
  }

  Future<void> importTransfer(String input) async {
    final values = WorkspaceTransfer.decode(input.trim());
    if (values == null) throw Problem('Enter a UCloud platform API token.');
    final verified = <WorkspaceToken>[];
    for (final value in values) {
      if (closed) throw ExpiredSession();
      verified.add(await check(value));
    }
    // Commit only after every credential has passed verification.
    final updated = {..._tokens};
    for (final token in verified) {
      _insert(updated, token);
    }
    _tokens.addAll(updated);
    user = verified.first.account;
  }

  void add(WorkspaceToken t) {
    _insert(_tokens, t);
    user = t.account;
  }

  void _insert(Map<String?, WorkspaceToken> destination, WorkspaceToken t) {
    if (closed || !t.expires.isAfter(DateTime.now())) throw ExpiredSession();
    if (destination.isNotEmpty &&
        t.account != destination.values.first.account) {
      throw Problem('Use tokens belonging to the same UCloud account.');
    }
    if (destination.containsKey(t.project)) {
      throw Problem(
        'Workspace already added. Remove it before replacing its token.',
      );
    }
    destination[t.project] = t;
  }

  void remove(String? id) {
    _tokens.remove(id);
    if (_tokens.isEmpty) user = '';
  }

  Future<void> saveTokens() => CredentialStore.workspaces.write(
    jsonEncode([for (final t in connected) t._secret]),
  );

  @override
  Future<void> remember() async =>
      throw Problem('Use the platform token store.');
  @override
  Future<void> authorize() async {
    if (closed || _tokens.isEmpty) throw ExpiredSession();
  }

  String _credential(String? project) {
    final t = _tokens[project];
    if (closed || t == null) {
      throw Problem('No verified token for this workspace.');
    }
    if (!t.expires.isAfter(DateTime.now())) {
      throw Problem('Token expired for ${t.title}. Sign out and replace it.');
    }
    return t._secret;
  }

  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    final secret = _credential(project);
    if (path == 'projects/v2/retrieve' && query['id'] != project) {
      throw Problem('Workspace mismatch.');
    }
    return _send(
      '/api/$path',
      secret,
      null,
      body,
      query,
    ).timeout(const Duration(seconds: 25));
  }

  @override
  Future<JobFeed> notifications() async =>
      _notifications(_credential(initialProject));
  @override
  Future<JobFeed> follow(String? project, String id) async {
    final secret = _credential(project);
    return _connect(null, id, secret);
  }

  @override
  void close() {
    _tokens.clear();
    super.close();
  }
}
