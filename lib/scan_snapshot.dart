part of 'scan_estimates.dart';

// Encode off the UI isolate and replace the old snapshot only after the
// complete new file has flushed. Stream records to avoid a giant JSON string.
Future<void> _write(
  File file,
  _Records entries,
  Map<String, String> drives,
  Map<String, PartialSize> partials,
  Set<String> invalidated,
  String? tree,
) => Isolate.run(() async {
  await file.parent.create(recursive: true);
  final tmp = File('${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
  try {
    final out = tmp.openWrite();
    try {
      if (tree != null) out.writeln(jsonEncode(['tree', tree]));
      for (final entry in drives.entries) {
        out.writeln(jsonEncode(['drive', entry.key, entry.value]));
      }
      for (final entry in partials.entries) {
        out.writeln(
          jsonEncode([
            'partial',
            entry.key,
            entry.value.at.millisecondsSinceEpoch,
            entry.value.bytes,
          ]),
        );
      }
      var pending = 0;
      for (final entry in entries.entries) {
        final v = entry.value, scan = v.scan;
        out.writeln(
          jsonEncode([
            entry.key,
            v.root,
            v.at.millisecondsSinceEpoch,
            v.bytes,
            scan?.files,
            scan?.folders,
            scan?.trashBytes,
            v.stamp?.modified,
            v.stamp?.reported,
            v.verified?.millisecondsSinceEpoch,
            v.estimated,
            v.stamp?.files,
            v.stamp?.folders,
            v.jobIndex ? indexFormat : false,
            invalidated.contains(entry.key),
          ]),
        );
        if (++pending % 1024 == 0) await out.flush();
      }
      await out.flush();
    } finally {
      await out.close();
    }
    await tmp.rename(file.path);
  } finally {
    if (await tmp.exists()) await tmp.delete();
  }
});

Future<
  ({
    String? tree,
    _Records entries,
    Set<String> invalidated,
    Map<String, String> drives,
    Map<String, PartialSize> partials,
  })
>
_read(File file) => Isolate.run(() async {
  String? tree;
  final drives = <String, String>{};
  final partials = <String, PartialSize>{};
  final invalidated = <String>{};
  final records = <String, SizeEstimate>{};
  final times = <int, DateTime>{};
  await for (final line
      in file
          .openRead()
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
    final row = jsonDecode(line) as List;
    if (row.length == 2 && row[0] == 'tree') {
      tree = row[1] as String;
      continue;
    }
    if (row.length == 3 && row[0] == 'drive') {
      drives[row[1] as String] = row[2] as String;
      continue;
    }
    if (row.length != 4 &&
        row.length != 7 &&
        row.length != 13 &&
        row.length != 14 &&
        row.length != 15) {
      throw const FormatException();
    }
    final int time = row[2], bytes = row[3];
    if (bytes < 0 || time <= 0) throw const FormatException();
    if (row[0] == 'partial') {
      partials[row[1] as String] = (
        bytes: bytes,
        at: DateTime.fromMillisecondsSinceEpoch(time),
      );
      continue;
    }
    if (row.length >= 14 && row[13] != false && row[13] != indexFormat) {
      continue;
    }
    if (row.length == 15 && row[14] == true) invalidated.add(row[0] as String);
    records[row[0] as String] = (
      root: row[1] as String,
      at: times.putIfAbsent(
        time,
        () => DateTime.fromMillisecondsSinceEpoch(time),
      ),
      bytes: bytes,
      jobIndex: row.length >= 14 && row[13] == indexFormat,
      estimated: row.length >= 13 && row[10] == true,
      verified: row.length == 7
          ? times[time]
          : row.length >= 13 && row[9] is int
          ? DateTime.fromMillisecondsSinceEpoch(row[9] as int)
          : null,
      stamp: row.length >= 13 && row[7] is int
          ? (
              modified: row[7] as int,
              reported: row[8] as int?,
              files: row[11] as int?,
              folders: row[12] as int?,
            )
          : null,
      scan: row.length == 4 || row[4] == null
          ? null
          : (
              bytes: bytes,
              files: row[4] as int,
              folders: row[5] as int,
              trashBytes: row[6] as int?,
            ),
    );
  }
  return (
    tree: tree,
    entries: records,
    invalidated: invalidated,
    drives: drives,
    partials: partials,
  );
});

Future<String> _encodeBranches(
  ScanJournal protection,
  Map<String, FolderContents> branches,
  Map<String, SavedListing> retained,
) async {
  final data = await Isolate.run(
    () => <String, dynamic>{
      for (final e in branches.entries) e.key: _directRow(e.value),
      for (final e in retained.entries)
        'saved-${e.key}': [
          ..._directRow(e.value.direct),
          e.value.stamp.modified,
          e.value.stamp.reported,
          e.value.stamp.files,
          e.value.stamp.folders,
          e.value.at,
        ],
    },
  );
  return base64Encode(await protection.seal(data));
}

List<Object> _directRow(FolderContents v) => [
  v.bytes,
  v.files,
  [
    for (final (name, trash) in v.children) [name, trash],
  ],
];

Future<
  ({Map<String, FolderContents> branches, Map<String, SavedListing> retained})
>
_decodeBranches(ScanJournal protection, String tree) async {
  final data = await protection.unseal(base64Decode(tree));
  return Isolate.run(() {
    final result = <String, FolderContents>{};
    final retained = <String, SavedListing>{};
    for (final e in data.entries) {
      final v = e.value as List;
      final children = <(String, bool)>[];
      for (final child in v[2] as List) {
        final name = child[0] as String;
        if (!validStorageName(name)) throw const FormatException();
        children.add((name, child[1] as bool));
      }
      final direct = (
        bytes: v[0] as int,
        files: v[1] as int,
        children: children,
      );
      if (e.key.startsWith('saved-')) {
        retained[e.key.substring(6)] = (
          at: v.length > 7 ? v[7] as int : 0,
          direct: direct,
          stamp: (
            modified: v[3] as int,
            reported: v[4] as int?,
            files: v[5] as int?,
            folders: v[6] as int?,
          ),
        );
      } else {
        result[e.key] = direct;
      }
    }
    return (branches: result, retained: retained);
  });
}
