part of 'main.dart';

String serviceLabel(String value) =>
    value.trim().replaceFirst(RegExp(r'^[.\s]+'), '');

List<Json> serviceOptions(Json reply) {
  final services = <Json>[];
  for (final entry in (reply['byProvider'] as Json).entries) {
    final options = rows(entry.value['availablePermissions']);
    for (final item in options) {
      final actions = item['actions'];
      if (entry.key.isEmpty ||
          item['name'] is! String ||
          item['name'] == '' ||
          item['title'] is! String ||
          !['project', 'personal'].contains(item['context']) ||
          actions is! Json ||
          actions.isEmpty ||
          actions.values.any((v) => v is! String) ||
          options.where((o) => o['name'] == item['name']).length != 1) {
        continue;
      }
      services.add({...item, 'provider': entry.key});
    }
  }
  return services;
}

class ServiceSelection {
  final String account, label, note;
  final String? project;
  final Json primary;
  final List<Json> compatible;
  final Set<(String, String)> actions;
  final int expiry;
  ServiceSelection(
    this.account,
    this.project,
    this.primary,
    this.compatible,
    Set<(String, String)> choices,
    this.label,
    this.note,
    this.expiry,
  ) : actions = Set.unmodifiable(choices);

  Iterable<String> get summary sync* {
    for (final (name, key) in actions) {
      final service = compatible.singleWhere((s) => s['name'] == name);
      yield '${service["title"]} · ${service["actions"][key]}';
    }
  }

  bool available(List<Json> current) {
    if (label.isEmpty ||
        !actions.any((a) => a.$1 == primary['name']) ||
        (primary['context'] == 'personal' && project != null)) {
      return false;
    }
    for (final (name, key) in actions) {
      final before = compatible.where((s) => s['name'] == name).singleOrNull;
      final after = current
          .where(
            (s) => s['name'] == name && s['provider'] == primary['provider'],
          )
          .singleOrNull;
      if (before == null ||
          after == null ||
          after['context'] != primary['context'] ||
          before['context'] != after['context'] ||
          before['provider'] != after['provider'] ||
          before['title'] != after['title'] ||
          before['description'] != after['description'] ||
          after['actions'][key] == null ||
          before['actions'][key] != after['actions'][key]) {
        return false;
      }
    }
    return true;
  }

  Json get body => {
    'title': label,
    'description': note,
    'expiresAt': expiry,
    'provider': primary['provider'],
    'requestedPermissions': [
      for (final (name, key) in actions) {'name': name, 'action': key},
    ],
    'product': {'category': '', 'id': '', 'provider': ''},
  };

  String receipt(Json response) {
    final spec = response['specification'],
        owner = response['owner'],
        status = response['status'];
    if (spec is Map &&
        owner is Map &&
        status is Map &&
        owner['createdBy'] == account &&
        owner['project'] == project &&
        spec['expiresAt'] == expiry &&
        spec['provider'] == primary['provider'] &&
        spec['title'] == label &&
        status['token'] is String &&
        (status['token'] as String).trim().isNotEmpty) {
      final granted = spec['requestedPermissions'];
      if (granted is List &&
          granted.length == actions.length &&
          actions.every(
            (a) => granted.any(
              (g) => g is Map && g['name'] == a.$1 && g['action'] == a.$2,
            ),
          )) {
        return status['token'];
      }
    }
    throw Problem(
      'Cannot verify issued permissions. Check and revoke the token before retrying.',
    );
  }
}
