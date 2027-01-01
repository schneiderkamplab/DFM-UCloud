import 'package:flutter/material.dart';

import 'storage_map.dart';

/// The map can aggregate small entries. Its list always exposes every path.
class StorageEntries extends StatefulWidget {
  const StorageEntries({
    super.key,
    required this.entries,
    required this.unknown,
    required this.describe,
    required this.open,
  });
  final List<StorageTile> entries;
  final Map<String, bool> unknown;
  final String Function(StorageTile) describe;
  final ValueChanged<String> open;
  @override
  State<StorageEntries> createState() => _StorageEntriesState();
}

class _StorageEntriesState extends State<StorageEntries> {
  static const page = 50;
  int limit = page;
  String query = '';
  @override
  Widget build(BuildContext context) {
    final count = widget.entries.length + widget.unknown.length;
    bool matches(String path) =>
        query.isEmpty || path.split('/').last.toLowerCase().contains(query);
    final rows = <({String path, bool folder, StorageTile? tile})>[
      for (final entry in widget.entries)
        if (matches(entry.path))
          (path: entry.path, folder: entry.directory, tile: entry),
      for (final entry in widget.unknown.entries)
        if (matches(entry.key))
          (path: entry.key, folder: entry.value, tile: null),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (count > 0 || query.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: TextField(
              decoration: const InputDecoration(
                labelText: 'Search this level',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() {
                query = v.trim().toLowerCase();
                limit = page;
              }),
            ),
          ),
        if (query.isNotEmpty) Text('${rows.length} of $count entries'),
        for (final entry in rows.take(limit))
          ListTile(
            key: ValueKey(entry.path),
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              entry.folder
                  ? Icons.folder_outlined
                  : Icons.insert_drive_file_outlined,
            ),
            title: Text(
              entry.path.split('/').last,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              entry.tile == null
                  ? 'Size unknown'
                  : widget.describe(entry.tile!),
            ),
            trailing: entry.folder ? const Icon(Icons.chevron_right) : null,
            onTap: entry.folder ? () => widget.open(entry.path) : null,
          ),
        if (rows.length > limit)
          OutlinedButton(
            onPressed: () => setState(() => limit += page),
            child: Text('Show more · ${rows.length - limit} remaining'),
          ),
      ],
    );
  }
}
