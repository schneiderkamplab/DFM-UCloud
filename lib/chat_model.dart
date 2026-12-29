import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'allocation.dart';
import 'embedded_chat.dart';
import 'context_window.dart';
import 'model_files.dart';
import 'system_chat.dart';
import 'apple_transport.dart';
import 'cloud.dart';

Uri modelBase(String input) {
  final text = input.trim();
  final u = Uri.tryParse(text);
  if (u == null ||
      u.host.isEmpty ||
      u.userInfo.isNotEmpty ||
      u.hasQuery ||
      u.hasFragment ||
      u.port < 1 ||
      u.port > 65535 ||
      RegExp(r'[\s\\@%]').hasMatch(text) ||
      (u.scheme != 'https' &&
          !(u.scheme == 'http' &&
              const {'localhost', '127.0.0.1', '::1'}.contains(u.host)))) {
    throw Problem(
      'Enter an HTTPS base URL without credentials or query. HTTP is allowed on loopback only.',
    );
  }
  return u.replace(path: u.path.replaceFirst(RegExp(r'/+$'), ''));
}

class ChatProfile {
  final int contextSize;
  void Function(ContextUsage)? onUsage;
  final Uri base;
  final String model, token;
  final String? billing;
  final DateTime? expires;
  ChatProfile(String url, this.model, this.token, {this.billing, this.expires})
    : contextSize = 0,
      base = modelBase(url) {
    if (model.trim().isEmpty ||
        model.length > 250 ||
        RegExp(r'[\x00-\x1f]').hasMatch(model) ||
        RegExp(r'\s').hasMatch(token) ||
        WorkspaceToken.resourceId(token) != null) {
      throw Problem(
        'Choose a model and use a separate inference key. Workspace tokens cannot be used here.',
      );
    }
  }
  ChatProfile.builtin(
    String kind,
    this.model, {
    String digest = '',
    this.contextSize = 0,
  }) : base = Uri(scheme: kind, path: digest),
       token = '',
       billing = null,
       expires = null {
    if (!ContextWindow.choices.contains(contextSize)) {
      throw Problem('Invalid context size.');
    }
    if (kind == 'gguf'
        ? !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)
        : !systemModels.containsKey(kind)) {
      throw Problem('Invalid model.');
    }
  }
  bool get builtin =>
      base.scheme == 'gguf' || systemModels.containsKey(base.scheme);
  String get source => base.scheme == 'gguf'
      ? 'On device · llama.cpp'
      : systemModels[base.scheme] ?? base.toString();
  EmbeddedChat? _local;
  SystemChat? _system;
  int _epoch = 0;
  final _pending = <RequestClient>{};
  Future<void> release() async {
    onUsage = null;
    _epoch++;
    for (final client in _pending) {
      client.close();
    }
    _pending.clear();
    _system?.cancel();
    _system = null;
    final local = _local;
    _local = null;
    await local?.close();
  }

  static const storage = FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
    aOptions: AndroidOptions(resetOnError: false),
  );
  static String key(String account) =>
      'chat.model.${sha256.convert(utf8.encode(account))}';
  Future<void> save(String account) => storage.write(
    key: key(account),
    value: jsonEncode({
      if (builtin) 'builtin': base.scheme,
      if (base.scheme == 'gguf') 'contextSize': contextSize,
      'base': base.toString(),
      'model': model,
      'token': token,
      'billing': billing,
      'expires': expires?.toIso8601String(),
    }),
  );
  static Future<ChatProfile?> load(String account) async {
    final raw = await storage.read(key: key(account));
    if (raw == null) return null;
    final v = jsonDecode(raw);
    if (v['builtin'] != null) {
      return ChatProfile.builtin(
        v['builtin'],
        v['model'],
        digest: Uri.parse(v['base']).path,
        contextSize: v['contextSize'] ?? 0,
      );
    }
    return ChatProfile(
      v['base'],
      v['model'],
      v['token'],
      billing: v['billing'],
      expires: DateTime.tryParse(v['expires'] ?? ''),
    );
  }

  static Future<void> forget(String account) =>
      storage.delete(key: key(account));
  Future<Json> request([Json? payload]) async {
    if (builtin) {
      if (payload == null) throw Problem('Select a model first.');
      if (base.scheme != 'gguf') {
        return (_system ??= SystemChat()).request(base.scheme, payload);
      }
      if (!supportsGguf) {
        throw Problem('Choose a model supported by this device.');
      }
      final current = _epoch;
      final file = await ModelFile.file(base.path);
      if (!await file.exists()) {
        throw Problem('Model removed. Download it again in model settings.');
      }
      if (current != _epoch) throw Problem('Cancelled.');
      return (_local ??= EmbeddedChat(
        file.path,
        contextSize: contextSize,
        onUsage: onUsage,
      )).request(payload);
    }
    if (expires?.isAfter(DateTime.now()) == false) {
      throw Problem('Inference token expired. Replace it in model settings.');
    }
    final transport = RequestClient(model: true);
    _pending.add(transport);
    try {
      final uri = base.replace(
        path: '${base.path}/${payload == null ? "models" : "chat/completions"}',
      );
      final (code, body) = await transport
          .request(uri, {
            'Content-Type': 'application/json',
            if (token.isNotEmpty) 'Authorization': 'Bearer $token',
          }, payload == null ? null : jsonEncode(payload))
          .timeout(const Duration(seconds: 120));
      if (code == 401 || code == 403) {
        throw Problem(
          'Model access denied. Check the key, expiry and project permissions.',
        );
      }
      if (code == 402 || code == 429) {
        throw Problem(
          'Provider quota or rate limit reached. Check the AI allowance.',
        );
      }
      if (code != 200 || body.length > 4000000) {
        throw Problem(
          'Model request failed (HTTP $code). Check the base URL, model and tool support.',
        );
      }
      return jsonDecode(body) as Json;
    } on Problem {
      rethrow;
    } catch (_) {
      throw Problem(
        'Model unavailable or response invalid. Check the endpoint and connection.',
      );
    } finally {
      _pending.remove(transport);
      transport.close();
    }
  }
}

typedef AiWallet = ({
  String? project,
  String title,
  String provider,
  String balance,
});

class InferenceCatalog {
  final Cloud api;
  final String account;
  InferenceCatalog(this.api) : account = api.user;
  bool partial = false;
  Future<List<AiWallet>> wallets(Map<String, String> spaces) async {
    partial = false;
    final result = <AiWallet>[];
    for (final e in spaces.entries) {
      if (api.closed || api.user != account) throw ExpiredSession();
      final project = e.key == 'personal' ? null : e.key;
      try {
        for (final w in await api.list(
          'accounting/v2/browseWallets',
          project: project,
        )) {
          if (w['paysFor']?['productType'] != 'INFERENCE' ||
              w['locked'] == true) {
            continue;
          }
          final a = Allocation.from(w);
          if (!a.free &&
              a.quota != null &&
              a.quota! >= 0 &&
              a.quota! <= (a.usage ?? 0)) {
            continue;
          }
          final balance = a.free
              ? 'Free'
              : a.unknown
              ? 'Balance unknown'
              : '${Allocation.format(a.quota! - a.usage!)} ${a.unit} remaining';
          result.add((
            project: project,
            title: e.value,
            provider: a.provider,
            balance: balance,
          ));
        }
      } catch (_) {
        partial = true;
      }
    }
    return result;
  }

  Future<({Uri base, List<String> models})> models(AiWallet w) async {
    final data = await api.request(
      'jobs/inference/retrieveModels',
      project: w.project,
      query: {'providerId': w.provider},
    );
    final base = modelBase(data['server']);
    if (data['providerId'] != w.provider || base.scheme != 'https') {
      throw Problem('Unexpected inference provider.');
    }
    return (
      base: base,
      models: [
        for (final m in rows(data['models']))
          if (m['capabilities'] is List &&
              m['capabilities'].contains('TextGeneration') &&
              m['chatSettings']?['disableTools'] != true)
            m['name'] as String,
      ],
    );
  }

  Future<ChatProfile> issue(AiWallet w, Uri base, String model) async {
    if (!api.canProvision || api.user != account || base.scheme != 'https') {
      throw Problem('Browser sign-in required for token creation.');
    }
    final expiry = DateTime.now().add(const Duration(days: 30));
    const permissions = [
      {'name': 'inference', 'action': 'use'},
    ];
    try {
      final data = await api.request(
        'tokens',
        project: w.project,
        body: {
          'title': 'DFM UCloud chat',
          'description': 'Inference access',
          'provider': w.provider,
          'requestedPermissions': permissions,
          'product': {'category': '', 'id': '', 'provider': ''},
          'expiresAt': expiry.millisecondsSinceEpoch,
        },
      );
      final owner = data['owner'],
          spec = data['specification'],
          status = data['status'];
      if (api.closed ||
          api.user != account ||
          owner['createdBy'] != account ||
          !owner.containsKey('project') ||
          owner['project'] != w.project ||
          spec['provider'] != w.provider ||
          spec['expiresAt'] != expiry.millisecondsSinceEpoch ||
          spec['requestedPermissions'].length != 1 ||
          spec['requestedPermissions'][0]['name'] != 'inference' ||
          spec['requestedPermissions'][0]['action'] != 'use' ||
          modelBase(status['server']) != base ||
          status['token'] is! String ||
          status['token'].isEmpty) {
        throw const FormatException();
      }
      return ChatProfile(
        base.toString(),
        model,
        status['token'],
        billing: w.title,
        expires: expiry,
      );
    } catch (_) {
      throw Problem(
        'Token creation unconfirmed. Check API tokens in UCloud before trying again.',
      );
    }
  }
}
