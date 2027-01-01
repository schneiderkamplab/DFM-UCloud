part of 'main.dart';

typedef _FileStamp = ({String type, int? modified, int? size, String provider});
_FileStamp _fileStamp(Json file) => (
  type: file['status']['type'] as String,
  modified: file['status']['modifiedAt'] as int?,
  size: file['status']['sizeInBytes'] as int?,
  provider: _provider(file),
);

/// A review is bound to the workspace pair and precise paths. Provider transfers
/// are asynchronous and have no conflictPolicy or move option in UCloud.
class FilePlan {
  final Cloud api;
  final String? from, to;
  final String source, target, user;
  final bool move, transfer, restore;
  final bool Function() active;
  FilePlan(
    this.api, {
    required this.from,
    required this.to,
    required this.source,
    required this.target,
    required this.move,
    required this.active,
    this.transfer = false,
    this.restore = false,
  }) : user = api.user;
  String get folder => target.substring(0, target.lastIndexOf('/'));
  void check() {
    if (!active() || api.closed || user != api.user) {
      throw Problem('Workspace or selection changed.');
    }
  }

  Future<Json> _read(String id, String? scope) async {
    check();
    final item = await api.request(
      'files/retrieve',
      project: scope,
      query: {
        'id': id,
        'includePermissions': 'true',
        'includeSupport': 'true',
        'includeTimestamps': 'true',
        'includeSizes': 'true',
      },
    );
    check();
    if (item['id'] != id ||
        item['status'] is! Json ||
        !['FILE', 'DIRECTORY'].contains(item['status']['type']) ||
        item['permissions']?['myself'] is! List ||
        (!_edits(item) && !item['permissions']['myself'].contains('READ'))) {
      throw Problem('Access or file details changed for $id.');
    }
    return item;
  }

  Future<({_FileStamp source, String destination})> _inspect() async {
    if (!_validPath(source) ||
        !_validPath(target) ||
        source.split('/').length < 3 ||
        target.split('/').length < 3 ||
        source == target ||
        target.startsWith('$source/') ||
        source.startsWith('$target/') ||
        transfer && move ||
        restore && (!move || trashRoot(source) == null) ||
        (restore || transfer) && trashRoot(target) != null) {
      throw Problem(
        'Choose a different destination outside the selection and trash.',
      );
    }
    final original = await _read(source, from);
    final visible = from == to || transfer ? original : await _read(source, to);
    final stamp = _fileStamp(original);
    if (stamp != _fileStamp(visible) ||
        move && (!canEditFile(original) || !canEditFile(visible)) ||
        original['status']['icon'] == 'DIRECTORY_TRASH') {
      throw Problem(
        'Source changed or permissions no longer allow this action.',
      );
    }
    if (restore) {
      await verifyTrashRoot(api, from, trashRoot(source)!, active);
      check();
    }
    final dest = await _read(folder, to);
    if (dest['status']['type'] != 'DIRECTORY' || !canEditFile(dest)) {
      throw Problem('Destination is no longer writable.');
    }
    final provider = _provider(dest);
    if (transfer && from != to) {
      // A transfer is started by the source provider. Verify the destination
      // under the same authority that will submit the transfer.
      final visibleTarget = await _read(folder, from);
      if (!canEditFile(visibleTarget) ||
          _fileStamp(visibleTarget) != _fileStamp(dest)) {
        throw Problem('Destination is not writable from the source workspace.');
      }
    }
    if (transfer) {
      if (stamp.type != 'DIRECTORY' ||
          provider.isEmpty ||
          stamp.provider.isEmpty ||
          provider == stamp.provider) {
        throw Problem(
          'Choose a folder on another provider. Use Copy for the same provider.',
        );
      }
    } else if (stamp.provider.isNotEmpty &&
        provider.isNotEmpty &&
        stamp.provider != provider) {
      throw Problem(
        'Use Transfer to provider for folders on different providers. The original stays in place.',
      );
    }
    return (source: stamp, destination: provider);
  }

  Future<Map<String, Json>> _contents(Set<String> wanted) =>
      _destinationContents(api, to, folder, wanted, check);

  static Future<List<FileReview>> prepare(List<FilePlan> plans) async {
    if (plans.isEmpty) return [];
    final first = plans.first;
    final targets = {for (final p in plans) p.target};
    if (targets.length != plans.length ||
        plans.any(
          (p) =>
              p.api != first.api ||
              p.from != first.from ||
              p.to != first.to ||
              p.target.lastIndexOf('/') < 1 ||
              p.folder != first.folder,
        )) {
      throw Problem('Choose distinct file names in one folder.');
    }
    final checked = [for (final plan in plans) await plan._inspect()];
    final found = await first._contents(targets);
    return [
      for (final (i, p) in plans.indexed)
        FileReview._(
          p,
          checked[i].source,
          checked[i].destination,
          found[p.target],
        ),
    ];
  }
}

enum FileDecision { skip, keepBoth, replace }

class FileReview {
  bool _submitted = false;
  final FilePlan plan;
  final _FileStamp _source;
  final String destinationProvider;
  final Json? _existing;
  FileReview._(
    this.plan,
    this._source,
    this.destinationProvider,
    this._existing,
  );
  String get sourceProvider => _source.provider;
  bool get collision => _existing != null;
  bool get canReplace =>
      !plan.transfer &&
      !plan.restore &&
      _source.type == 'FILE' &&
      _existing?['status']?['type'] == 'FILE' &&
      _existing?['status']?['modifiedAt'] is int &&
      _existing?['status']?['sizeInBytes'] is int &&
      destinationProvider.isNotEmpty &&
      _provider(_existing!) == destinationProvider &&
      canEditFile(_existing);

  Future<void> send(FileDecision decision) async {
    if (decision == FileDecision.skip) return;
    final fresh = await plan._inspect();
    if (fresh.source != _source || fresh.destination != destinationProvider) {
      throw Problem('Source or provider changed. Review the files again.');
    }
    if (plan.transfer || decision == FileDecision.replace || !collision) {
      final current = (await plan._contents({plan.target}))[plan.target];
      if (decision == FileDecision.replace) {
        if (!canReplace ||
            current == null ||
            !canEditFile(current) ||
            _fileStamp(current) != _fileStamp(_existing!)) {
          throw Problem('Replacement target changed. Review the files again.');
        }
      } else if (current != null) {
        throw Problem(
          'A file with that name now exists. Review the destination again.',
        );
      }
    }
    plan.check();
    if (_submitted) {
      throw Problem(
        'Already requested. Check the destination before retrying.',
      );
    }
    _submitted = true;
    final receipt = await plan.api.request(
      plan.transfer
          ? 'files/transfer'
          : plan.move
          ? 'files/move'
          : 'files/copy',
      project: plan.transfer ? plan.from : plan.to,
      body: {
        'items': [
          if (plan.transfer)
            {'sourcePath': plan.source, 'destinationPath': plan.target}
          else
            {
              'oldId': plan.source,
              'newId': plan.target,
              'conflictPolicy': decision == FileDecision.replace
                  ? 'REPLACE'
                  : 'RENAME',
            },
        ],
      },
    );
    plan.api.onStorageChange?.call(plan.to, plan.target);
    if (plan.move) plan.api.onStorageChange?.call(plan.from, plan.source);
    final responses = receipt['responses'];
    if (plan.transfer
        ? receipt.isNotEmpty
        : responses is! List ||
              responses.length != 1 ||
              !(responses.single == null ||
                  responses.single is Json &&
                      (responses.single as Json).isEmpty)) {
      throw Problem(
        'Request outcome unknown. Check the destination and Background tasks.',
      );
    }
  }
}

/// Examine all pages including hidden files. A failed or partial listing
/// never counts as proof that a name is unused.
Future<Map<String, Json>> _destinationContents(
  Cloud api,
  String? to,
  String folder,
  Set<String> wanted,
  void Function() check,
) async {
  final found = <String, Json>{}, cursors = <String>{};
  String? next;
  do {
    check();
    final Json page;
    try {
      page = await _readFolder(
        api,
        to,
        folder,
        next,
        hidden: true,
        requireComplete: true,
      );
    } on FormatException {
      throw Problem(
        'Incomplete destination listing. Refresh the folder and try again.',
      );
    }
    check();
    for (final file in rows(page['items'])) {
      final id = file['id'] as String;
      if (!wanted.contains(id)) continue;
      if (found.containsKey(id)) {
        throw Problem('Duplicate destination. Refresh before continuing.');
      }
      found[id] = file;
    }
    next = page['next'];
    if (next != null && !cursors.add(next)) {
      throw Problem('Cannot verify all destination files.');
    }
  } while (next != null && next.isNotEmpty);
  return found;
}
