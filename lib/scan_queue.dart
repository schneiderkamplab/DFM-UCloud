import 'package:flutter/material.dart';

import 'storage_rescans.dart';

class ScanQueueDialog extends StatelessWidget {
  const ScanQueueDialog(this.scans, {super.key});
  final StorageRescans scans;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: scans,
    builder: (context, _) {
      final waiting = scans.pending;
      return AlertDialog(
        title: const Text('Scan queue'),
        content: SizedBox(
          width: 440,
          child: ListView(
            shrinkWrap: true,
            children: [
              if (scans.active case final current?)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(current.label),
                  subtitle: Text('Running · ${current.description}'),
                  trailing: IconButton(
                    tooltip: 'Cancel current scan',
                    icon: const Icon(Icons.stop_circle_outlined),
                    onPressed: scans.cancel,
                  ),
                )
              else
                Text(
                  scans.running ? 'Finishing cancelled reads…' : scans.title,
                ),
              const Divider(),
              Text(
                waiting.isEmpty
                    ? 'No scans waiting'
                    : 'Waiting (${waiting.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              for (final (index, request) in waiting.indexed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  key: ObjectKey(request),
                  leading: Text('${index + 1}'),
                  title: Text(request.label),
                  subtitle: Text(request.description),
                  trailing: IconButton(
                    tooltip: 'Remove ${request.label} from queue',
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: () => scans.remove(request),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );
}
