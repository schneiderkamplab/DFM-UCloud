import 'cloud.dart';

class DeliveryBlocked extends Problem {
  DeliveryBlocked(super.text);
}

/// A single unresolved send per account, workspace and action. Never persist
/// outgoing documents, command lines or credentials. Nothing can be replayed.
class DeliveryJournal {
  DeliveryJournal(this.key, this.read, this.write);
  final String key;
  final Future<Json?> Function() read;
  final Future<void> Function(Json?) write;
  static final _active = <String>{};

  Future<void> acknowledge(String attempt) async {
    if (!_active.add(key)) {
      throw DeliveryBlocked('Submission still in progress.');
    }
    try {
      if ((await read())?['attempt'] != attempt) {
        throw DeliveryBlocked('The submission changed. Reopen this editor.');
      }
      await write(null);
    } finally {
      _active.remove(key);
    }
  }

  Future<Json> send(
    Future<Json> Function() dispatch, {
    required bool Function() valid,
    required bool Function(Object) rejected,
  }) async {
    if (!_active.add(key)) {
      throw DeliveryBlocked('Another submission is in progress.');
    }
    try {
      try {
        if (await read() != null) {
          throw DeliveryBlocked(
            'Check the previous submission before sending again.',
          );
        }
        await write({'attempt': DateTime.now().toUtc().toIso8601String()});
      } on DeliveryBlocked {
        rethrow;
      } catch (_) {
        throw DeliveryBlocked(
          'Cannot record delivery on this device. Nothing sent. Check device storage.',
        );
      }
      Future<void> clear() async {
        try {
          await write(null);
        } catch (_) {
          /* Leave the conservative marker for review. */
        }
      }

      if (!valid()) {
        await clear();
        throw DeliveryBlocked('Workspace changed. Nothing sent.');
      }
      try {
        final response = await dispatch();
        final id = response['id'];
        if (id is String && id.trim().isNotEmpty) await clear();
        return response;
      } catch (e) {
        if (rejected(e)) await clear();
        rethrow;
      }
    } finally {
      _active.remove(key);
    }
  }
}
