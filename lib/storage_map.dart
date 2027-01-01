import 'package:flutter/material.dart';

import 'cloud.dart';

typedef StorageTile = ({String path, int bytes, bool directory});

// A response can contain the directory and its descendants. Count each
// immediate child once, preferring the provider's reported directory size.
List<StorageTile> storageChildren(String path, List<Json> entries) {
  final prefix = path.endsWith('/') ? path : '$path/';
  final totals = <String, StorageTile>{};
  for (final entry in entries) {
    final id = entry['path'], bytes = entry['sizeInBytes'];
    if (id is! String || !id.startsWith(prefix) || bytes is! int || bytes < 0) {
      continue;
    }
    final name = id.substring(prefix.length).split('/').first;
    if (name.isEmpty || name == '.' || name == '..') continue;
    if (id == '$prefix$name') {
      totals[id] = (
        path: id,
        bytes: bytes,
        directory: entry['type'] == 'DIRECTORY',
      );
    }
  }
  return totals.values.toList()..sort((a, b) => b.bytes.compareTo(a.bytes));
}

class StorageMap extends StatelessWidget {
  const StorageMap(
    this.entries,
    this.open,
    this.format, {
    this.names = const {},
    this.height = 184,
    super.key,
  });
  final double height;
  final List<StorageTile> entries;
  final Map<String, String> names;
  final ValueChanged<String> open;
  final String Function(int) format;
  @override
  Widget build(BuildContext context) {
    final tiles = entries.where((e) => e.bytes > 0).toList();
    if (tiles.isEmpty) return const SizedBox.shrink();
    final palette = Theme.of(context).colorScheme;
    final colors = [
      (palette.primaryContainer, palette.onPrimaryContainer),
      (palette.secondaryContainer, palette.onSecondaryContainer),
      (palette.tertiaryContainer, palette.onTertiaryContainer),
    ];
    int sum(List<StorageTile> group) => group.fold(0, (n, e) => n + e.bytes);
    const rest = '';
    if (tiles.length > 12) {
      final other = sum(tiles.sublist(11));
      tiles.replaceRange(11, tiles.length, [
        (path: rest, bytes: other, directory: false),
      ]);
    }
    Widget draw(
      List<StorageTile> group,
      double width,
      double height,
      int index,
    ) {
      if (group.length == 1) {
        final e = group.single;
        final name = e.path == rest
            ? 'Other'
            : names[e.path] ?? e.path.split('/').last;
        final label = '$name · ${format(e.bytes)}';
        final color = colors[index % colors.length];
        return Tooltip(
          message: label,
          child: Material(
            color: color.$1,
            child: InkWell(
              onTap: e.directory ? () => open(e.path) : null,
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  border: Border.all(color: palette.surface),
                ),
                child: width > 44 && height > 30
                    ? Text(
                        label,
                        maxLines: height > 60 ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: color.$2, fontSize: 12),
                      )
                    : null,
              ),
            ),
          ),
        );
      }
      final total = sum(group);
      var left = group.first.bytes, split = 1;
      while (split < group.length - 1 &&
          left + group[split].bytes / 2 < total / 2) {
        left += group[split++].bytes;
      }
      final fraction = left / total;
      final horizontal = width >= height;
      Widget side(List<StorageTile> items, double part, int offset) => Expanded(
        flex: (part * 100000).round().clamp(1, 100000),
        child: draw(
          items,
          horizontal ? width * part : width,
          horizontal ? height : height * part,
          offset,
        ),
      );
      return Flex(
        direction: horizontal ? Axis.horizontal : Axis.vertical,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          side(group.take(split).toList(), fraction, index),
          side(group.sublist(split), 1 - fraction, index + split),
        ],
      );
    }

    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (_, c) => draw(tiles, c.maxWidth, c.maxHeight, 0),
      ),
    );
  }
}
