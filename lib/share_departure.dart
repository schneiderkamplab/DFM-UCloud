part of 'cloud.dart';

typedef IncomingShare = ({
  String id,
  String owner,
  String user,
  String path,
  String target,
});

IncomingShare? incomingShare(Json item, String user) {
  final owner = item['owner']?['createdBy'],
      spec = item['specification'],
      status = item['status'];
  final path = spec?['sourceFilePath'],
      target = status?['shareAvailableAt'],
      id = item['id'];
  if (user.isEmpty ||
      spec?['sharedWith'] != user ||
      owner is! String ||
      owner.isEmpty ||
      owner == user ||
      status?['state'] != 'APPROVED' ||
      id is! String ||
      id.isEmpty ||
      path is! String ||
      !path.startsWith('/') ||
      target is! String ||
      !target.startsWith('/')) {
    return null;
  }
  return (id: id, owner: owner, user: user, path: path, target: target);
}

Future<void> leaveShare(
  Cloud api,
  String? scope,
  Json reviewed,
  bool Function() active,
) async {
  final expected = incomingShare(reviewed, api.user);
  if (expected == null || !active()) {
    throw StateError('Select an active share received by this account.');
  }
  final refreshed = await api.request(
    'shares/retrieve',
    project: scope,
    query: {'id': expected.id},
  );
  if (!active() || incomingShare(refreshed, api.user) != expected) {
    throw StateError('Share changed. Refresh and review it again.');
  }
  await api.removeResource('shares', scope, expected.id);
}
