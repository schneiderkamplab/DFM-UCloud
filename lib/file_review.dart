part of 'main.dart';

extension _ReviewTransfers on _DrivesState {
  Future<void> providerTransfer(List<String> ids) async {
    final original = path;
    final storage = StorageSources(api, scope, home.title, false);
    final folder = await _pickStorageFile(
      context,
      storage,
      folder: true,
      transfer: true,
      sourceProvider: listed
          .where((item) => ids.contains(entryPath(item)))
          .map(_provider)
          .firstOrNull,
      showMembers: m.showMembers ?? true,
    );
    if (!active || path != original || folder == null) return;
    final targetScope = storage.scope(folder);
    await reviewFiles(
      'Transfer to provider',
      ids,
      folder,
      transfer: true,
      to: targetScope.isEmpty ? null : targetScope,
      destinationLabel: storage.label(folder),
    );
  }

  Future<void> reviewFiles(
    String action,
    List<String> ids,
    String destination, {
    bool transfer = false,
    bool paste = false,
    bool exact = false,
    String? to,
    String? destinationLabel,
    VoidCallback? chooseAgain,
  }) async {
    if (ids.isEmpty || !active || home.busy || reviewingFiles != null) return;
    final generation = ++reviewGeneration;
    final from = paste ? clip.project : scope;
    final targetScope = destinationLabel != null ? to : scope;
    final current = path, ticket = rev;
    final move = !transfer && action != 'Copy' && action != 'Copy to folder';
    final sourceLabel = paste ? sourceName : home.title;
    if (sourceLabel == null) return;
    final destLabel = destinationLabel ?? home.title;
    bool valid(String id) =>
        active &&
        generation == reviewGeneration &&
        path == current &&
        rev == ticket &&
        (!paste ||
            clip.project == from &&
                clip.cut == move &&
                clip.paths.contains(id) &&
                sourceName == sourceLabel);
    try {
      final plans = [
        for (final id in ids)
          FilePlan(
            api,
            from: from,
            to: targetScope,
            source: id,
            target: exact ? destination : '$destination/${id.split('/').last}',
            transfer: transfer,
            restore: action == 'Restore',
            move: move,
            active: () => valid(id),
          ),
      ];
      reviewProgress(ids.length);
      final List<FileReview> reviews;
      try {
        reviews = await FilePlan.prepare(plans);
      } catch (e) {
        if (chooseAgain == null) rethrow;
        if (mounted &&
            ids.every(valid) &&
            await checkTransfer(
                  [],
                  {},
                  '$destLabel · $destination',
                  error: message(e),
                ) ==
                false) {
          chooseAgain();
        }
        return;
      } finally {
        if (generation == reviewGeneration) reviewProgress(null);
      }
      if (!active || !ids.every(valid)) return;
      final choices = <String, FileDecision>{};
      for (final r in reviews) {
        if (!r.collision) {
          choices[r.plan.source] = FileDecision.keepBoth;
          continue;
        }
        if (chooseAgain != null) continue;
        if (!mounted) return;
        final choice = await showDialog<FileDecision>(
          context: context,
          builder: (c) => SimpleDialog(
            title: const Text('Name already in use'),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 8,
                ),
                child: Text('$destLabel\n${r.plan.target}'),
              ),
              if (!transfer)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(c, FileDecision.keepBoth),
                  child: const Text('Keep both · rename incoming item'),
                ),
              if (r.canReplace)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(c, FileDecision.replace),
                  child: const Text('Replace existing file'),
                ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c, FileDecision.skip),
                child: const Text('Skip this item'),
              ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c),
                child: const Text('Cancel and choose another destination'),
              ),
            ],
          ),
        );
        if (choice == null || !ids.every(valid)) return;
        choices[r.plan.source] = choice;
      }
      if (chooseAgain != null) {
        final result = await checkTransfer(
          reviews,
          choices,
          '$destLabel · $destination',
        );
        if (result == false) chooseAgain();
        if (result != true || !ids.every(valid)) return;
      }
      final ready = reviews
          .where((r) => choices[r.plan.source] != FileDecision.skip)
          .toList();
      if (!mounted || !active) return;
      if (ready.isEmpty) {
        notice(context, 'All items skipped. No request sent.');
        return;
      }
      await runFileBatch(
        action,
        [
          'From $sourceLabel · ${from ?? "Personal"}',
          'To $destLabel · ${targetScope ?? "Personal"}',
          if (transfer) 'Copies folders in the background. Originals stay in place. Check Background tasks for progress.',
          for (final r in reviews) ...[
            '',
            _describe([r.plan.source, r.sourceProvider]),
            if (choices[r.plan.source] == FileDecision.skip)
              'Skip'
            else
              _describe([
                '→ ${r.plan.target}',
                r.destinationProvider,
                if (r.collision)
                  choices[r.plan.source] == FileDecision.replace
                      ? 'Replace existing file permanently'
                      : 'Keep both',
              ]),
          ],
        ].join('\n'),
        {
          for (final r in reviews)
            r.plan.source: choices[r.plan.source] == FileDecision.skip
                ? null
                : () async {
                    await r.send(choices[r.plan.source]!);
                    if (active && paste) clip.paths.remove(r.plan.source);
                    return 'Request accepted · ${r.plan.target}';
                  },
        },
        transfer: transfer,
      );
    } catch (e) {
      if (mounted && active && generation == reviewGeneration) {
        notice(context, message(e));
      }
    }
  }

  Future<void> runFileBatch(
    String action,
    String summary,
    Map<String, Future<String> Function()?> requests, {
    bool transfer = false,
  }) async {
    if (!active || requests.isEmpty) return;
    final folder = path, ticket = rev;
    final results = <String, Object?>{
      for (final entry in requests.entries)
        entry.key: entry.value == null ? 'Skipped' : 'Not attempted',
    };
    var attempted = false;
    await home.reviewed(action, summary, () async {
      for (final entry in requests.entries) {
        final send = entry.value;
        if (send == null) continue;
        if (!active || folder != path || ticket != rev) return;
        attempted = true;
        try {
          results[entry.key] = await send();
          if (!active) return;
          selected.remove(entry.key);
        } catch (e) {
          results[entry.key] = 'Check before retrying · ${message(e)}';
          break;
        }
      }
    }, showSuccess: false);
    if (!attempted || !mounted || !active) return;
    refresh();
    await _details(
      context,
      transfer ? 'Folder transfer requests' : 'File requests',
      results,
      actions: [
        if (transfer)
          Builder(
            builder: (c) => OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(c);
                if (active) home.accountPage('Background tasks');
              },
              icon: const Icon(Icons.sync),
              label: const Text('Background tasks'),
            ),
          ),
      ],
    );
  }
}
