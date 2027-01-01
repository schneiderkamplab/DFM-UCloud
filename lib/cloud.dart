import 'sample_window.dart';

import 'dart:async';

import 'browser_login.dart';
import 'apple_transport.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:qr/qr.dart';
import 'package:url_launcher/url_launcher.dart';

import 'credential_store.dart';
export 'credential_store.dart';

part 'platform_tokens.dart';
part 'trash_selection.dart';
part 'share_departure.dart';
part 'workspace_transfer.dart';

typedef Json = Map<String, dynamic>;
typedef ProviderChannel = ({
  Stream<dynamic> events,
  Future<void> Function(List<int>) send,
  void Function() close,
});
List<Json> rows(dynamic value) => (value as List? ?? []).cast<Json>();

class TemporaryFailure extends Problem {
  TemporaryFailure(super.text, {super.statusCode});
}

class Problem implements Exception {
  final String text;
  final int? statusCode;
  Problem(this.text, {this.statusCode});
  @override
  String toString() => text;
}

String message(Object e) => e is Problem
    ? e.text
    : 'Connection failed. Check your network and try again.';

Future<void> openWeb(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
    throw Problem('Could not open this HTTPS address.');
  }
}

Future<String?> login() async {
  try {
    return await loginChannel.invokeMethod<String>('start');
  } on MissingPluginException {
    throw Problem('The sign-in component is missing. Update the app.');
  } on PlatformException catch (e) {
    if (e.code == 'runtime') {
      throw Problem(
        'Install or update the system web browser component and retry.',
      );
    }
    throw Problem(
      'The login window could not complete sign-in. Please try again.',
    );
  }
}

class RejectedJob extends Problem {
  RejectedJob(super.text);
}

class DuplicateJob extends Problem {
  DuplicateJob()
    : super('A job with the same configuration is already running.');
}

class ExpiredSession extends Problem {
  ExpiredSession() : super('Session expired. Sign in again.');
}

class _Unauthorized extends ExpiredSession {}

class Cloud {
  final _client = RequestClient();
  void Function(String?, String)? onStorageChange;
  final String origin;
  String _refresh;
  String _access = '';
  String user = '';
  bool closed = false;
  bool remembered = false;
  BrowserRegistration? _registration;
  Cloud.browser(BrowserRegistration registration, Json tokens)
    : origin = 'https://cloud.sdu.dk',
      _refresh = tokens['refresh_token'] ?? '',
      _registration = registration {
    _accept(tokens['access_token']);
  }
  Future<void> remember() async {
    if (closed ||
        demo ||
        _registration != null ||
        origin != 'https://cloud.sdu.dk') {
      throw Problem('Cannot save this session.');
    }
    await CredentialStore.session.write(_refresh);
    remembered = true;
  }

  Future<void>? pending;
  DateTime until = DateTime(2000);
  Cloud(this._refresh, {this.origin = 'https://cloud.sdu.dk'});
  bool get personalAvailable => true;
  String? get initialProject => null;
  List<Json>? get tokenProjects => null;
  Future<List<Json>> workspaceProjects() async =>
      tokenProjects ?? await list('projects/v2/browse');
  bool get demo => false;
  void close() {
    closed = true;
    _client.close();
    _access = _refresh = '';
  }

  Future<Json> _send(
    String path,
    String token,
    String? project,
    Json? body,
    Map<String, String> query, {
    bool delete = false,
  }) async {
    final uri = Uri.parse('$origin$path')
        .replace(queryParameters: query.isEmpty ? null : query);
    final (code, text) = await _client.request(
      uri,
      {
        'Authorization': 'Bearer $token',
        'Project': ?project,
        if (body != null) 'Content-Type': ContentType.json.toString(),
      },
      body == null ? null : jsonEncode(body),
      delete: delete,
    );
    if (this is PlatformCloud && (code == 401 || code == 403)) {
      throw Problem(
        'UCloud denied access. Check token expiry, revocation and project permissions.',
        statusCode: code,
      );
    }

    if (path == '/auth/refresh' && (code == 401 || code == 403)) {
      throw ExpiredSession();
    }
    if (code == 401) {
      // A late rejection must not invalidate an already rotated credential.
      if (token == _access) until = DateTime(2000);
      throw _Unauthorized();
    }
    if (path == '/api/grants/v2/submitRevision' &&
        (code >= 500 || code == 408)) {
      throw const HttpException('Grant submission unconfirmed');
    }
    if (path == '/api/jobs' && code == 409) throw DuplicateJob();
    if (code < 200 || code >= 300) {
      final reason = switch (code) {
        402 => 'Insufficient allocation for this job. Check the machine and duration.',
        403 => 'Access denied for this workspace.',
        429 => 'Rate limit reached. Try again later.',
        _ => 'UCloud returned HTTP $code for $path. Check your selection.',
      };
      if ((path == '/api/jobs' || path == '/api/jobs/extend') &&
          code >= 400 &&
          code < 500 &&
          code != 408) {
        throw RejectedJob(reason);
      }
      if (code >= 500 || code == 408 || code == 429) {
        throw TemporaryFailure(reason, statusCode: code);
      }
      throw Problem(reason, statusCode: code);
    }
    if (path == '/api/features/retrieveEnabled') {
      final flags = jsonDecode(text);
      if (flags is! List || flags.any((v) => v is! String)) {
        throw Problem('Could not read the available features.');
      }
      return {'items': flags};
    }
    return text.trim().isEmpty ? {} : jsonDecode(text) as Json;
  }

  Future<void> authorize() async {
    if (closed) throw Problem('Signed out.');
    if (DateTime.now().isBefore(until)) return;
    await (pending ??= _renew().whenComplete(() => pending = null));
  }

  Future<void> _renew() async {
    final registration = _registration;
    final Json data;
    if (registration != null) {
      if (_refresh.isEmpty) throw ExpiredSession();
      final tokens = await registration.exchange({
        'grant_type': 'refresh_token',
        'refresh_token': _refresh,
      });
      data = {
        'accessToken': tokens['access_token'],
        'refreshToken': tokens['refresh_token'],
      };
    } else {
      data = await _send(
        '/auth/refresh',
        _refresh,
        null,
        {},
        {},
      ).timeout(const Duration(seconds: 18));
    }
    if (closed) throw ExpiredSession();
    _accept(data['accessToken']);
    if (data['refreshToken'] is String && data['refreshToken'].isNotEmpty) {
      final rotated = data['refreshToken'] as String;
      if (rotated != _refresh) {
        _refresh = rotated;
        if (remembered) await remember();
      }
    }
  }

  bool needsAgreement = false, needsSecurity = false;
  Future<void> checkAccount() async {
    until = DateTime(2000);
    await authorize();
  }

  void _accept(String token) {
    final parts = token.split('.');
    if (parts.length != 3) throw ExpiredSession();
    final claims = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    final subject = claims['sub'];
    if (subject is! String ||
        subject.isEmpty ||
        claims['exp'] is! int ||
        user.isNotEmpty && subject != user) {
      throw ExpiredSession();
    }
    final expires = DateTime.fromMillisecondsSinceEpoch(claims['exp'] * 1000);
    if (!expires.isAfter(DateTime.now())) throw ExpiredSession();
    needsAgreement = claims['serviceLicenseAgreement'] == false;
    needsSecurity =
        claims['principalType'] == 'password' &&
        claims['role'] == 'USER' &&
        claims['twoFactorAuthentication'] == false;
    user = subject;
    until = expires.subtract(const Duration(seconds: 45));
    _access = token;
  }

  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    Future<Json> send() async {
      await authorize();
      if (closed) throw ExpiredSession();
      return _send(
        '/api/$path',
        _access,
        project,
        body,
        query,
      ).timeout(const Duration(seconds: 25));
    }

    try {
      return await send();
    } on _Unauthorized {
      // A POST can be billable. Only replay a read, and only once.
      if (body != null) rethrow;
      return send();
    }
  }

  // Delete is a separate operation so a failed write cannot enter read retry logic.
  Future<void> removeResource(String type, String? project, String id) =>
      _deleteResource(type, project, id);
  Future<void> deleteStack(
    String? project,
    String id, {
    required bool deleteStateDrive,
  }) => _deleteResource(
    'jobs/stacks',
    project,
    id,
    deleteStateDrive: deleteStateDrive,
  );
  Future<void> removeMetadata(String? scope, String id, String reason) =>
      _deleteResource('files/metadata', scope, id, reason: reason);
  Future<void> _deleteResource(
    String type,
    String? project,
    String id, {
    bool trashEntry = false,
    String? reason,
    bool deleteStateDrive = false,
  }) async {
    if (!const {
              'ssh',
              'networkips',
              'ingresses',
              'licenses',
              'private-networks',
              'private-network-ips',
              'shares',
              'files/collections',
              'files/metadata',
              'jobs/stacks',
              'containerRepositories',
            }.contains(type) &&
            !(trashEntry && type == 'files' && trashRoot(id) != null) ||
        id.trim().isEmpty ||
        demo) {
      throw Problem('Cannot remove this resource.');
    }
    final client = this;
    if (client is! PlatformCloud) await authorize();
    if (closed) throw ExpiredSession();
    await _send(
      '/api/$type',
      client is PlatformCloud ? client._credential(project) : _access,
      client is PlatformCloud ? null : project,
      {
        'items': [
          {
            'id': id,
            if (type == 'jobs/stacks') 'deleteStateDrive': deleteStateDrive,
            if (type == 'files/metadata')
              'changeLog': reason ?? 'Remove favorite',
          },
        ],
      },
      {},
      delete: true,
    ).timeout(const Duration(seconds: 25));
  }

  Future<List<Json>> list(
    String path, {
    String? project,
    Map<String, String> query = const {},
  }) async {
    final result = <Json>[];
    final seen = <String>{};
    String? next;
    do {
      final page = await request(
        path,
        project: project,
        query: {'itemsPerPage': '100', ...query, 'next': ?next},
      );
      result.addAll(rows(page['items']));
      next = page['next'];
      if (next != null && !seen.add(next)) {
        throw Problem('Invalid page cursor.');
      }
    } while (next != null && next.isNotEmpty);
    return result;
  }

  Future<Json> bulk(String path, String? project, Json item) async {
    final data = await request(
      path,
      project: project,
      body: {
        'items': [item],
      },
    );
    if (const {
          'files/folder',
          'files/trash',
          'files/emptyTrash',
        }.contains(path) &&
        item['id'] is String) {
      onStorageChange?.call(project, item['id'] as String);
    }
    return data['responses']?.first ?? {};
  }

  /// Keep provider download URLs and file contents out of persisted UI state.
  Future<void> withTemporaryDownload(
    String? project,
    String path,
    RequestClient client, {
    required bool Function() active,
    required void Function(int, int) progress,
    required Future<void> Function(File) consume,
  }) async {
    if (closed || demo || !active()) throw Problem('File unavailable.');
    final userAtStart = user;
    final result = await bulk('files/download', project, {'id': path});
    if (closed || user != userAtStart || !active()) throw ExpiredSession();
    final file = await client.temporaryDownload(
      Uri.parse(result['endpoint']),
      progress,
    );
    try {
      if (closed || user != userAtStart || !active()) throw ExpiredSession();
      await consume(file);
    } finally {
      try {
        await file.delete();
        if (!appleTransport) await file.parent.delete();
      } on FileSystemException {
        // Temporary storage may already have been reclaimed.
      }
    }
  }

  Future<List<int>> fileBytes(
    String? project,
    String path, {
    int limit = 1048576,
  }) async {
    if (closed || demo) throw Problem('File unavailable.');
    final reply = await bulk('files/download', project, {'id': path});
    if (closed) throw ExpiredSession();
    final client = RequestClient();
    try {
      return await client
          .download(Uri.parse(reply['endpoint']), limit)
          .timeout(const Duration(seconds: 60));
    } finally {
      client.close();
    }
  }

  Future<List<int>> providerBytes(
    Uri provider,
    Uri url, {
    int limit = 131072,
    String? imageTicket,
  }) async {
    if (closed ||
        (imageTicket != null && url.path != '${provider.path}/images') ||
        demo ||
        url.scheme != 'https' ||
        url.userInfo.isNotEmpty ||
        url.host.isEmpty ||
        url.authority != provider.authority ||
        !url.path.startsWith('/api/inference/')) {
      throw Problem('Provider file unavailable.');
    }
    final client = RequestClient();
    try {
      return await client
          .download(url, limit, playgroundTicket: imageTicket)
          .timeout(const Duration(seconds: 60));
    } finally {
      client.close();
    }
  }

  Future<ProviderChannel> providerChannel(Json session) async {
    if (demo || closed) throw Problem('Provider unavailable.');
    final uri = Uri.parse(session['connectTo']);
    final String ticket = session['sessionToken'];
    if (!['https', 'wss'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        !uri.path.endsWith('/inference/playground') ||
        ticket.isEmpty) {
      throw const FormatException();
    }
    return _ucxChannel(uri.replace(scheme: 'wss').toString(), ticket);
  }

  Future<ProviderChannel> applicationChannel(
    String? project,
    List<int> hello,
  ) => _applicationChannel(project, hello, job: false);
  Future<ProviderChannel> stackChannel(String? project, List<int> hello) =>
      _applicationChannel(project, hello, job: true);
  Future<ProviderChannel> syncChannel(List<int> hello) =>
      _applicationChannel(null, hello, job: true);
  Future<ProviderChannel> _applicationChannel(
    String? project,
    List<int> hello, {
    required bool job,
  }) async {
    if (demo ||
        closed ||
        origin != 'https://cloud.sdu.dk' ||
        (project ?? '').contains(RegExp(r'[\r\n]'))) {
      throw Problem('Provider unavailable.');
    }
    final client = this;
    if (client is! PlatformCloud) await authorize();
    final credential = client is PlatformCloud
        ? client._credential(project)
        : _access;
    if (closed || credential.isEmpty) throw ExpiredSession();
    return _ucxChannel(
      'wss://cloud.sdu.dk/api/hpc/apps/ucx/${job ? 'connectJob' : 'connect'}',
      '$credential\n${client is PlatformCloud ? "" : project ?? ""}',
      hello: hello,
    );
  }

  Future<ProviderChannel> _ucxChannel(
    String url,
    String ticket, {
    List<int>? hello,
  }) async {
    if (appleTransport) {
      final events = StreamController<dynamic>();
      late final AppleCall call;
      Future<void> transmit(List<int> frame) async {
        if (await call.send('playgroundFrame', {
              'frame': base64Encode(frame),
            }) !=
            true) {
          throw const FormatException();
        }
      }

      call = AppleCall((event, value) {
        if (!events.isClosed && event == 'formReady' && hello != null) {
          unawaited(
            transmit(hello).catchError((Object error) {
              if (!events.isClosed) events.addError(const FormatException());
            }),
          );
        }
        if (!events.isClosed && event == 'data') events.add(value);
        if (event == 'end') events.close();
      });
      try {
        if (await call.send('playground', {'url': url, 'text': ticket}) !=
            true) {
          throw const FormatException();
        }
      } catch (_) {
        call.close();
        events.close();
        rethrow;
      }
      return (
        events: events.stream,
        close: () {
          call.close();
          events.close();
        },
        send: transmit,
      );
    }
    final socket = await WebSocket.connect(url)
        .timeout(const Duration(seconds: 15));
    socket.add(ticket);
    if (hello != null) socket.add(hello);
    return (
      events: socket,
      send: (frame) async {
        socket.add(frame);
      },
      close: () {
        socket.close();
      },
    );
  }

  Future<Json> accountInfo({required bool research, Json? changes}) async {
    if (demo || this is PlatformCloud) {
      throw Problem('Browser sign-in required.');
    }
    await authorize();
    if (closed) throw ExpiredSession();
    final route = research
        ? (changes == null ? 'retrieveOptionalInfo' : 'optionalInfo')
        : (changes == null ? 'userInfo' : 'updateUserInfo');
    return _send(
      '/auth/users/$route',
      _access,
      null,
      changes,
      {},
    ).timeout(const Duration(seconds: 25));
  }

  Future<void> revokeBrowserSessions() async {
    if (demo || this is PlatformCloud) {
      throw Problem('Browser sign-in required.');
    }
    await authorize();
    if (closed) throw ExpiredSession();
    await _send(
      '/auth/sessions',
      _access,
      null,
      null,
      {},
      delete: true,
    ).timeout(const Duration(seconds: 25));
  }

  Future<List<Json>> userSessions() async {
    if (demo) return [];
    if (this is PlatformCloud) throw Problem('Browser sign-in required.');
    final sessions = <Json>[];
    for (int page = 0; page < 100; page++) {
      await authorize();
      if (closed) throw ExpiredSession();
      final response = await _send('/auth/sessions', _access, null, null, {
        'itemsPerPage': '50',
        'page': '$page',
      }).timeout(const Duration(seconds: 25));
      final items = rows(response['items']);
      sessions.addAll(items);
      if (items.isEmpty ||
          sessions.length >= (response['total'] ?? sessions.length)) {
        break;
      }
    }
    return sessions;
  }

  Future<JobFeed> notifications() async {
    await authorize();
    return _notifications(_access);
  }

  Future<JobFeed> _notifications(String bearer) => openFeed(
    "${origin.replaceFirst('http', 'ws')}/api/tasks",
    jsonEncode({
      'call': 'core2',
      'streamId': '0',
      'payload': {},
      'bearer': bearer,
    }),
    handshake: true,
  );
  Future<JobFeed> searchFiles(
    String? project,
    String folder,
    String query,
    bool hidden,
  ) async {
    if (demo) throw Problem('Index unavailable');
    await authorize();
    return _searchFeed(project, folder, query, hidden, _access);
  }

  Future<JobFeed> _searchFeed(
    String? project,
    String folder,
    String query,
    bool hidden,
    String bearer,
  ) => openFeed(
    "${origin.replaceFirst('http', 'ws')}/api/files",
    jsonEncode({
      'call': 'files.streamingSearch',
      'streamId': '0',
      'bearer': bearer,
      'project': ?project,
      'payload': {
        'query': query,
        'currentFolder': folder,
        'flags': {'filterHiddenFiles': !hidden},
      },
    }),
  );
  Future<JobFeed> follow(String? project, String id) async {
    await authorize();
    return _connect(project, id, _access);
  }

  Future<JobFeed> _connect(String? project, String id, String bearer) async {
    final socket = await openFeed(
      '${origin.replaceFirst('http', 'ws')}/api/jobs',
      jsonEncode({
        'call': 'jobs.follow',
        'streamId': '0',
        'payload': {'id': id},
        'bearer': bearer,
        'project': ?project,
      }),
    );
    return socket;
  }
}

class Metrics {
  final samples = SampleWindow(3600, 900000);
  final logs = <String>[];
  String? state;
  void receive(Json data, int rank) {
    final initial = data['initialJob'];
    final status =
        data['newStatus'] ?? (initial is Json ? initial['status'] : null);
    if (status is Json && status['state'] is String) state = status['state'];
    final log = data['log'];
    if (log is! List) return;
    for (final line in log.whereType<Json>()) {
      if ((line['rank'] ?? 0) != rank) continue;
      final content = line['stdout'] ?? line['stderr'] ?? '';
      if (content is! String) continue;
      switch (line['channel']) {
        case 'utilization-data-reset':
          samples.clear();
        case 'utilization-data':
          for (final text in const LineSplitter().convert(content)) {
            final values = text
                .split(',')
                .map((v) => double.tryParse(v) ?? double.nan)
                .toList();
            if (values.length < 3 ||
                values.take(3).any((x) => !x.isFinite || x < 0)) {
              continue;
            }
            samples.append(values);
          }
        case null:
          logs.add(content.substring(0, min(2048, content.length)));
          if (logs.length > 80) logs.removeAt(0);
      }
    }
  }
}

class Preview extends Cloud {
  Preview() : super('') {
    user = 'alex';
  }
  @override
  bool get demo => true;
  @override
  Future<JobFeed> notifications() async =>
      (messages: const Stream.empty(), close: () {});
  final people = <Json>[
    {'username': 'alex', 'role': 'PI'},
    {'username': 'Nora Jensen', 'role': 'USER'},
  ];
  final jobs = <Json>[];
  final expiries = <(String?, String), int>{};
  final stopped = <(String?, String)>{};
  static Json job(String id, String name, String app, String state) => {
    'id': id,
    'owner': {'createdBy': id == '23' ? 'Nora' : 'alex'},
    'specification': {
      'name': name,
      'application': {'name': app},
      'replicas': 1,
      'product': {'id': 'uc-16', 'provider': 'ucloud', 'category': 'uc'},
      'parameters': {
        'threads': {'type': 'integer', 'value': 4},
      },
      'resources': [],
      'timeAllocation': {'hours': 2, 'minutes': 15, 'seconds': 0},
      'sshEnabled': true,
    },
    'status': {
      'state': state,
      'resolvedApplication': {
        'invocation': {
          'web': {'port': 8888},
        },
      },
    },
    'updates': [
      {
        'status': 'SSH: Connected! Available at: ssh ucloud@gateway.example.org -p 22441',
      },
    ],
  };
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    final item = body?['items']?.first;
    switch (path) {
      case 'features/retrieveEnabled':
        return {
          'items': ['custom-applications', 'usage-v2', 'allocations-v2'],
        };
      case 'grants/v2/browse':
        return {'items': <Json>[]};
      case 'grants/v2/retrieveGrantGivers':
        const question = {
          'name': 'purpose',
          'title': 'Research purpose',
          'description': 'How will you use these resources?',
          'optional': false,
          'maxLength': 1000,
          'rows': 3,
        };
        return {
          'grantGivers': [
            {
              'id': 'demo-fund',
              'title': 'Research computing',
              'description': 'Demo grant giver',
              'templates': {
                'type': 'structured',
                'structured': {
                  'personalProject': [question],
                  'newProject': [question],
                  'existingProject': [question],
                  'revisionNumber': 1,
                },
              },
              'categories': [
                for (final n in ['CPU', 'GPU'])
                  {
                    'name': n,
                    'provider': 'ucloud',
                    'productType': 'COMPUTE',
                    'accountingFrequency': 'PERIODIC_MINUTE',
                    'accountingUnit': {
                      'name': n,
                      'namePlural': n,
                      'displayFrequencySuffix': true,
                    },
                  },
              ],
            },
          ],
        };
      case 'grants/v2/submitRevision':
        return {'id': 'demo'};
      case 'projects/v2/browse':
        return {
          'items': [
            {
              'id': 'nlp',
              'specification': {'title': 'Language lab'},
            },
            {
              'id': 'vision',
              'specification': {'title': 'Medical imaging'},
            },
          ],
        };
      case 'projects/v2/retrieve':
        return {
          'status': {
            'myRole': project == 'nlp' ? 'PI' : 'USER',
            'members': project == 'nlp'
                ? people
                : [
                    {'username': 'alex', 'role': 'USER'},
                  ],
          },
        };
      case 'projects/v2/changeRole':
        people.firstWhere((p) => p['username'] == item['username'])['role'] =
            item['role'];
        return {};
      case 'projects/v2/deleteMember':
        people.removeWhere((p) => p['username'] == item['username']);
        return {};
      case 'projects/v2/invites':
        return {};
      case 'networkips/browse':
        return {
          'items': [
            {
              'status': {
                'boundTo': [project == 'nlp' ? '23' : '41'],
                'ipAddress': '192.0.2.41',
              },
              'specification': {
                'firewall': {
                  'openPorts': [
                    {'start': 8000, 'end': 8010, 'protocol': 'TCP'},
                  ],
                },
              },
            },
          ],
        };
      case 'files/browse':
        final folder = query['path'];
        return {
          'items': [
            for (final name in switch (folder) {
              '/1' => ['input', 'scripts'],
              '/1/input' => ['sample'],
              '/2' => ['output'],
              _ => <String>[],
            })
              {
                'id': '$folder/$name',
                'status': {'type': 'DIRECTORY'},
              },
            if (folder == '/1/scripts')
              {
                'id': '/1/scripts/start.sh',
                'status': {'type': 'FILE'},
              },
          ],
        };
      case 'files/collections/browse':
        return {
          'items': [
            {
              'id': '1',
              'specification': {'title': 'Research data'},
            },
            {
              'id': '2',
              'specification': {'title': 'Shared results'},
            },
          ],
        };
      case 'jobs/retrieve':
        final data = await request('jobs/browse', project: project);
        final j = jsonDecode(
          jsonEncode(
            rows(data['items']).firstWhere((j) => j['id'] == query['id']),
          ),
        ) as Json;
        if (query['includeSupport'] == 'true') {
          j['owner']['project'] = project;
          j['permissions'] = {
            'myself': ['EDIT'],
          };
          j['status']['expiresAt'] = expiries.putIfAbsent(
            (project, j['id'] as String),
            () => DateTime.now()
                .add(const Duration(hours: 4))
                .millisecondsSinceEpoch,
          );
          j['status']['resolvedApplication']['invocation']['tool'] = {
            'tool': {
              'description': {'backend': 'DOCKER'},
            },
          };
          j['status']['resolvedSupport'] = {
            'support': {
              'docker': {'timeExtension': true, 'timeReduction': true},
            },
          };
        }
        return j;
      case 'jobs/extend':
        final key = (project, item['jobId'] as String);
        final d = item['requestedTime'];
        expiries[key] =
            expiries[key]! +
            Duration(hours: d['hours'], minutes: d['minutes']).inMilliseconds;
        return {
          'responses': [{}],
        };
      case 'hpc/apps/byNameAndVersion':
        if (query['appName'] != 'terminal-ubuntu') {
          throw Problem('No exact match.');
        }
        return {
          'metadata': {
            'name': 'terminal-ubuntu',
            'title': 'Terminal Ubuntu',
            'version': query['appVersion'] ?? 'Aug2025-1',
          },
        };
      case 'jobs/terminate':
        stopped.add((project, item['id'] as String));
        return {
          'responses': [null],
        };
      case 'jobs/browse':
        return {
          'items':
              <Json>[
                    ...jobs.where((j) => j['workspace'] == project),
                    if (project == 'nlp')
                      job('23', 'Corpus analysis', 'RStudio', 'RUNNING')
                    else
                      job(
                        '41',
                        project == null ? 'Model training' : 'Segmentation',
                        'JupyterLab',
                        'RUNNING',
                      ),
                    job('42', 'Data preparation', 'Ubuntu', 'IN_QUEUE'),
                    if (!query.containsKey('filterState'))
                      job('43', 'Previous analysis', 'Ubuntu', 'SUCCESS'),
                  ]
                  .where((j) => !stopped.contains((project, j['id'] as String)))
                  .toList(),
        };
      case 'accounting/v2/browseWallets':
        return {
          'items': [
            for (final n in ['CPU hours', 'GPU hours'])
              {
                'paysFor': {
                  'name': n,
                  'provider': 'ucloud',
                  'accountingUnit': {'namePlural': 'hours'},
                },
                'totalUsage': n.startsWith('C') ? 1240 : 68,
                'quota': n.startsWith('C') ? 2000 : 250,
              },
          ],
        };
      case 'products/v2/browse':
        return {
          'items': [
            for (final n in [4, 16, 32])
              {
                'name': 'uc-$n',
                'cpu': n,
                'memoryInGigs': n * 4,
                'category': {'name': 'uc', 'provider': 'ucloud'},
              },
          ],
        };
      case 'hpc/apps/search':
        return {
          'items': [
            for (final name in ['JupyterLab', 'RStudio', 'Ubuntu'])
              if (name.toLowerCase().contains(body!['query'].toLowerCase()))
                {
                  'metadata': {'name': name, 'title': name, 'version': '1.0'},
                },
          ],
        };
      case 'jobs/retrieveProducts':
        return {
          'productsByProvider': {
            'ucloud': [
              for (final n in [4, 16, 32])
                {
                  'product': {
                    'name': 'uc-$n',
                    'category': {'name': 'uc', 'provider': 'ucloud'},
                  },
                  'support': {
                    'queueStatus': n == 4
                        ? 'AVAILABLE'
                        : n == 16
                        ? 'BUSY'
                        : 'FULL',
                  },
                },
            ],
          },
        };
      case 'jobs/requestDynamicParameters':
        return {'parametersByProvider': <String, dynamic>{}};
      case 'jobs':
        final id = 'demo-${jobs.length + 1}';
        jobs.add({
          ...job(id, item['name'], item['application']['name'], 'RUNNING'),
          'workspace': project,
        });
        return {
          'responses': [
            {'id': id},
          ],
        };
      default:
        throw Problem('Unavailable in the offline demo.');
    }
  }
}
