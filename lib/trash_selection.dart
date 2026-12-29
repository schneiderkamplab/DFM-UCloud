part of 'cloud.dart';

/// Only offer permanent removal for confirmed children of this drive's
/// actual trash, never a path that merely contains a matching folder name.
String? trashRoot(String path) {
  final parts = path.split('/');
  if (parts.length < 4 ||
      parts.first != '' ||
      parts[2] != 'Trash' ||
      parts
          .skip(1)
          .any(
            (s) =>
                s.isEmpty ||
                s == '.' ||
                s == '..' ||
                s.contains('\u0000') ||
                s.contains(r'\'),
          )) {
    return null;
  }
  return '/${parts[1]}/Trash';
}

typedef TrashItem = ({String id, String type, int modified});

TrashItem? trashIdentity(Json item) {
  final path = item['id'], status = item['status'];
  if (path is! String ||
      trashRoot(path) == null ||
      status is! Json ||
      status['icon'] == 'DIRECTORY_TRASH') {
    return null;
  }
  final type = status['type'], stamp = status['modifiedAt'];
  if (stamp is! int || !['FILE', 'DIRECTORY'].contains(type)) return null;
  return (id: path, type: type as String, modified: stamp);
}

bool canEditFile(Json item) {
  final rights = item['permissions']?['myself'];
  return rights is List &&
      rights.any((r) => r == 'ADMIN' || r == 'EDIT') &&
      item['status']?['resolvedSupport']?['support']?['files']?['isReadOnly'] !=
          true;
}

Future<Json> _verifyTrashEntry(
  Cloud api,
  String? scope,
  String id,
  bool Function() active,
) async {
  if (!active() || api.closed) throw Problem('Trash selection expired.');
  final v = await api.request(
    'files/retrieve',
    project: scope,
    query: {
      'id': id,
      'includePermissions': 'true',
      'includeSupport': 'true',
      'includeTimestamps': 'true',
    },
  );

  if (!active() || api.closed || v['id'] != id || !canEditFile(v)) {
    throw Problem('Trash location or permissions changed.');
  }
  return v;
}

Future<void> verifyTrashRoot(
  Cloud api,
  String? scope,
  String root,
  bool Function() active,
) async {
  if (trashRoot('$root/entry') != root) {
    throw Problem('Invalid trash location.');
  }
  final folder = await _verifyTrashEntry(api, scope, root, active);
  if (folder['status']?['icon'] != 'DIRECTORY_TRASH' ||
      folder['status']?['type'] != 'DIRECTORY') {
    throw Problem('Trash folder not verified.');
  }
}

Future<void> removeTrashItem(
  Cloud api,
  String? scope,
  TrashItem item,
  bool Function() active,
) async {
  final root = trashRoot(item.id);
  if (root == null || !active()) throw Problem('Trash selection expired.');
  await verifyTrashRoot(api, scope, root, active);
  final target = await _verifyTrashEntry(api, scope, item.id, active);
  if (trashIdentity(target) != item || !active()) {
    throw Problem('File changed. Refresh and review it again.');
  }
  await api._deleteResource('files', scope, item.id, trashEntry: true);
}
