part of 'cloud.dart';

/// Versioned, fixed-width encoding. The payload is as sensitive as each token.
/// 55 x 40 bytes plus Base64 and the header fits a version 40-L byte QR.
class WorkspaceTransfer {
  static const limit = 55;
  static const _prefix = 'DFMU1:';
  final List<WorkspaceToken> tokens;
  WorkspaceTransfer(Iterable<WorkspaceToken> values)
    : tokens = List.unmodifiable(values) {
    if (tokens.isEmpty ||
        tokens.length > limit ||
        tokens.any((t) => t.account != tokens.first.account) ||
        tokens.map((t) => t.project).toSet().length != tokens.length) {
      throw Problem(
        'Choose up to $limit different workspaces for one account.',
      );
    }
  }

  DateTime get expires =>
      tokens.map((t) => t.expires).reduce((a, b) => a.isBefore(b) ? a : b);
  String get title =>
      tokens.length == 1 ? tokens.single.title : '${tokens.length} workspaces';

  QrImage transferQr() {
    if (!expires.isAfter(DateTime.now())) throw ExpiredSession();
    if (tokens.length == 1) return tokens.single.transferQr();
    final bytes = <int>[tokens.length];
    for (final t in tokens) {
      final parts = t._secret.substring(2).split('-');
      final hex = parts.first.padLeft(16, '0') + parts.last;
      for (var i = 0; i < hex.length; i += 2) {
        bytes.add(int.parse(hex.substring(i, i + 2), radix: 16));
      }
    }
    return QrImage(
      QrCode.fromData(
        data: '$_prefix${base64Url.encode(bytes)}',
        errorCorrectLevel: tokens.length <= 43
            ? QrErrorCorrectLevel.M
            : QrErrorCorrectLevel.L,
      ),
    );
  }

  static List<String>? decode(String value) {
    if (value.length > 2953) return null;
    if (WorkspaceToken.resourceId(value) != null) return [value];
    if (!value.startsWith(_prefix)) return null;
    final encoded = value.substring(_prefix.length);
    try {
      final bytes = base64Url.decode(encoded);
      if (bytes.isEmpty ||
          bytes.first < 2 ||
          bytes.first > limit ||
          bytes.length != 1 + 40 * bytes.first ||
          base64Url.encode(bytes) != encoded) {
        return null;
      }
      final ids = <int>{};
      final result = <String>[];
      for (var i = 1; i < bytes.length; i += 40) {
        final hex = bytes
            .sublist(i, i + 40)
            .map((b) => b.toRadixString(16).padLeft(2, '0'))
            .join();
        final id = int.tryParse(hex.substring(0, 16), radix: 16);
        if (id == null || id <= 0 || !ids.add(id)) return null;
        result.add('uc${id.toRadixString(16)}-${hex.substring(16)}');
      }
      return result;
    } on FormatException {
      return null;
    }
  }
}

extension DeviceProvisioning on Cloud {
  bool get canProvision =>
      !demo &&
      !closed &&
      this is! PlatformCloud &&
      origin == 'https://cloud.sdu.dk' &&
      user.isNotEmpty;

  Future<WorkspaceToken> createDeviceToken({
    required String account,
    required String? project,
    required String title,
    required DateTime expires,
    required String label,
  }) async {
    if (!canProvision ||
        user != account ||
        !expires.isAfter(DateTime.now()) ||
        (project != null && project.trim().isEmpty)) {
      throw ExpiredSession();
    }
    final expiry = expires.millisecondsSinceEpoch;
    final result = await request(
      'tokens',
      project: project,
      body: {
        'title': label,
        'description': 'DFM UCloud device transfer',
        'requestedPermissions': <Json>[],
        'provider': null,
        'expiresAt': expiry,
      },
    );
    final status = result['status'],
        owner = result['owner'],
        spec = result['specification'];
    final secret = status is Json ? status['token'] : null;
    final id = secret is String ? WorkspaceToken.resourceId(secret) : null;
    if (!canProvision ||
        user != account ||
        secret is! String ||
        id == null ||
        result['id'] != id.toString() ||
        owner is! Json ||
        owner['createdBy'] != account ||
        !owner.containsKey('project') ||
        owner['project'] != project ||
        spec is! Json ||
        !spec.containsKey('provider') ||
        spec['provider'] != null ||
        spec['jobId'] != null ||
        spec['expiresAt'] != expiry ||
        spec['title'] != label) {
      throw Problem('Could not confirm the created workspace token.');
    }
    return WorkspaceToken._(secret, account, project, title, expires);
  }
}
