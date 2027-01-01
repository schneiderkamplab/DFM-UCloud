import 'package:flutter/material.dart';

typedef StorageActivity = ({String name, String summary, Widget controls});

/// Keep one quick control surface, even when several independent tasks overlap.
class StorageActivityBar extends StatelessWidget {
  const StorageActivityBar({
    super.key,
    required this.changes,
    required this.items,
  });
  final Listenable changes;
  final List<StorageActivity> Function() items;

  void _open(BuildContext context) {
    FocusManager.instance.primaryFocus?.unfocus();
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListenableBuilder(
          listenable: changes,
          builder: (_, _) {
            final entries = items();
            return ListView(
              shrinkWrap: true,
              padding: EdgeInsets.fromLTRB(
                12,
                0,
                12,
                16 + MediaQuery.viewInsetsOf(sheet).bottom,
              ),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Storage activity',
                        style: Theme.of(sheet).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close activity',
                      onPressed: () => Navigator.pop(sheet),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                if (entries.isEmpty) const Text('No storage activity'),
                for (final entry in entries) ...[
                  const Divider(height: 24),
                  Text(
                    entry.name,
                    style: Theme.of(sheet).textTheme.titleMedium,
                  ),
                  entry.controls,
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: changes,
    builder: (context, _) {
      final entries = items();
      if (entries.isEmpty) return const SizedBox.shrink();
      final media = MediaQuery.of(context);
      if (entries.length == 1 &&
          media.viewInsets.bottom == 0 &&
          media.textScaler.scale(14) < 19 &&
          media.size.height >= 540) {
        return entries.single.controls;
      }
      final summary = entries.map((e) => e.summary).join(' · ');
      return Material(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        child: InkWell(
          onTap: () => _open(context),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Row(
                children: [
                  const Icon(Icons.storage_outlined),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Storage activity (${entries.length}) · $summary',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const Icon(Icons.expand_less),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
