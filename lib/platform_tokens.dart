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
      throw _ExpiredToken();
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

class _ExpiredToken extends Problem {
  _ExpiredToken() : super('Token expired. Generate a replacement in UCloud.');
}

class _Offline extends Problem {
  _Offline(super.text);
}

enum TokenIssue { expired, offline, unverified }

class PlatformCloud extends Cloud {
  // Unverified credentials must survive a partial restore, but must never
  // authorize requests or appear in the workspace picker.
  final _pending = <String, TokenIssue>{};
  List<TokenIssue> get issues => _pending.values.toList(growable: false);
  int get total => _pending.length + _tokens.length;
  bool get expired =>
      _tokens.values.any((t) => !t.expires.isAfter(DateTime.now()));
  DateTime? checkedAt;
  bool storageUnavailable = false;

  void excludeExpired({DateTime? at}) {
    final now = at ?? DateTime.now();
    _tokens.removeWhere((_, token) {
      if (token.expires.isAfter(now)) return false;
      _pending[token._secret] = TokenIssue.expired;
      return true;
    });
  }

  PlatformCloud draft() {
    final copy = PlatformCloud()
      ..user = user
      ..remembered = remembered
      ..checkedAt = checkedAt
      ..storageUnavailable = storageUnavailable;
    copy._tokens.addAll(_tokens);
    copy._pending.addAll(_pending);
    return copy;
  }

  List<String> get _values => [
    for (final t in _tokens.values) t._secret,
    ..._pending.keys,
  ];
  void removeIssue(int index) =>
      _pending.remove(_pending.keys.elementAt(index));

  Future<void> restoreTokens({void Function(int, int)? progress}) async {
    List<String> values;
    try {
      final raw = await CredentialStore.workspaces.read();
      values = raw == null ? [] : List<String>.from(jsonDecode(raw) as List);
      storageUnavailable = false;
    } catch (_) {
      storageUnavailable = true;
      return;
    }
    remembered = values.isNotEmpty;
    await _verifyList(values, progress);
  }

  Future<void> recheck({void Function(int, int)? progress}) =>
      _verifyList(_values, progress);

  Future<void> _verifyList(
    List<String> values,
    void Function(int, int)? progress,
  ) async {
    final results = await _checkAll(values, progress);
    if (closed) return;
    _tokens.clear();
    _pending.clear();
    user = '';
    for (final (index, result) in results.indexed) {
      if (result case WorkspaceToken token) {
        try {
          add(token);
          continue;
        } on Problem {
          /* Keep conflicts for explicit removal. */
        }
      }
      _pending[values[index]] = switch (result) {
        _ExpiredToken() => TokenIssue.expired,
        _Offline() => TokenIssue.offline,
        _ => TokenIssue.unverified,
      };
    }
    checkedAt = DateTime.now();
  }

  // Bound simultaneous requests and preserve input order even if responses race.
  Future<List<Object>> _checkAll(
    List<String> values,
    void Function(int, int)? progress,
  ) async {
    final results = <Object>[];
    progress?.call(0, values.length);
    int completed = 0;
    for (var i = 0; i < values.length; i += 4) {
      if (closed) break;
      results.addAll(
        await Future.wait(
          values.skip(i).take(4).map((value) async {
            try {
              return await check(value) as Object;
            } on Problem catch (e) {
              return e;
            } finally {
              progress?.call(++completed, values.length);
            }
          }),
        ),
      );
    }
    return results;
  }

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
      throw _Offline(
        'Token verification timed out. Check your connection and retry.',
      );
    } on TlsException {
      throw Problem(
        'The secure TLS connection to UCloud failed. Check the system clock and trusted certificates.',
      );
    } on SocketException {
      throw _Offline(
        'Could not reach UCloud. Check network access and DNS settings.',
      );
    } on FormatException {
      throw Problem('UCloud returned an unreadable verification response.');
    } catch (_) {
      throw Problem('Unable to verify this token. Please try again.');
    }
  }

  Future<void> importTransfer(
    String input, {
    void Function(int, int)? progress,
    WorkspaceToken? replace,
  }) async {
    final values = WorkspaceTransfer.decode(input.trim());
    if (values == null) throw Problem('Enter a UCloud platform API token.');
    final results = await _checkAll(values, progress);
    if (closed) throw ExpiredSession();
    for (final result in results) {
      if (result is Problem) throw result;
    }
    final verified = results.cast<WorkspaceToken>();
    if (replace != null &&
        (verified.length != 1 ||
            verified.single.project != replace.project ||
            verified.single.account != replace.account)) {
      throw Problem('Choose one token for the same workspace and account.');
    }
    // Commit only after every credential has passed verification.
    final updated = {..._tokens};
    if (replace != null) updated.remove(replace.project);
    for (final token in verified) {
      _insert(updated, token);
    }
    if (_tokens.isEmpty) checkedAt = DateTime.now();
    _tokens.addAll(updated);
    for (final value in values) {
      _pending.remove(value);
    }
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
        'Workspace already added. Open its menu and choose Replace token.',
      );
    }
    destination[t.project] = t;
  }

  void remove(String? id) {
    _tokens.remove(id);
    if (_tokens.isEmpty) user = '';
  }

  Future<void> saveTokens() =>
      CredentialStore.workspaces.write(jsonEncode(_values));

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
  Future<JobFeed> searchFiles(
    String? project,
    String folder,
    String query,
    bool hidden,
  ) async => _searchFeed(null, folder, query, hidden, _credential(project));
  @override
  Future<JobFeed> follow(String? project, String id) async {
    final secret = _credential(project);
    return _connect(null, id, secret);
  }

  @override
  void close() {
    _tokens.clear();
    _pending.clear();
    super.close();
  }
}
