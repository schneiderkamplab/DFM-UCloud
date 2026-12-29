part of 'main.dart';

extension _LaunchPresets on _LaunchState {
  Future<Map<String, String>?> mapInputs(Map<String, List<String>> choices) {
    final mapping = <String, String>{};
    return showDialog<Map<String, String>>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: const Text('Match renamed inputs'),
          scrollable: true,
          content: SizedBox(
            width: 420,
            child: Column(
              children: [
                const Text(
                  'These names are missing in this version. Choose a replacement or leave them out.',
                ),
                for (final entry in choices.entries)
                  DropdownButtonFormField<String>(
                    decoration: InputDecoration(labelText: entry.key),
                    isExpanded: true,
                    initialValue: mapping[entry.key] ?? '',
                    items: [
                      const DropdownMenuItem(value: '', child: Text('Skip')),
                      for (final key in entry.value)
                        DropdownMenuItem(
                          value: key,
                          enabled:
                              mapping[entry.key] == key ||
                              !mapping.containsValue(key),
                          child: Text(key),
                        ),
                    ],
                    onChanged: (v) => update(() {
                      if (v == null || v.isEmpty) {
                        mapping.remove(entry.key);
                      } else {
                        mapping[entry.key] = v;
                      }
                    }),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, mapping),
              child: const Text('Review'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> presets(bool save) async {
    if (busy || widget.proposal != null) return;
    final local = _EditorDraft(widget.api, widget.project, 'personal-settings');
    updateEditor(() => busy = true);
    try {
      final entry = await local.read();
      if (!mounted) return;
      final all = Json.from(entry?['data'] ?? {});
      if (save) {
        final key = await _input(
          context,
          'Save on this device',
          'Settings name',
          initial: name,
          action: 'Review',
        );
        if (key == null || key.trim().isEmpty || !mounted) return;
        final data = snapshot()!;
        if (!await confirm(
          context,
          all.containsKey(key) ? 'Replace “$key”?' : 'Save “$key”?',
          '${widget.title} · ${data["app"]} ${data["version"]}\nIncludes parameters, scripts and file paths. Remove any credentials first.',
        )) {
          return;
        }
        all[key] = data;
      } else {
        if (all.isEmpty) {
          notice(
            context,
            'No saved settings in ${widget.title}. Save settings from the job editor.',
          );
          return;
        }
        final choice = await showDialog<(String, bool)>(
          context: context,
          builder: (c) => SimpleDialog(
            title: Text('On this device · ${widget.title}'),
            children: [
              for (final e in all.entries)
                ListTile(
                  title: Text(e.key),
                  subtitle: Text('${e.value["app"]} · ${e.value["version"]}'),
                  onTap: () => Navigator.pop(c, (e.key, false)),
                  trailing: IconButton(
                    tooltip: 'Delete settings',
                    onPressed: () => Navigator.pop(c, (e.key, true)),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ),
            ],
          ),
        );
        if (choice == null || !mounted) return;
        if (!choice.$2) {
          await restoreDraft(all[choice.$1]);
          return;
        }
        if (!await confirm(
          context,
          'Delete “${choice.$1}”?',
          'Remove these saved settings from ${widget.title} on this device.',
        )) {
          return;
        }
        all.remove(choice.$1);
      }
      if (!mounted) return;
      if (jsonEncode(await local.read()) != jsonEncode(entry)) {
        throw Problem('Saved settings changed. Reopen and try again.');
      }
      await local.write(all.isEmpty ? null : all);
      if (mounted) {
        notice(context, save ? 'Settings saved' : 'Settings deleted');
      }
    } catch (e) {
      if (mounted) notice(context, message(e));
    } finally {
      if (mounted) updateEditor(() => busy = false);
    }
  }

  Future<void> exportParameters() async {
    try {
      final text = portableParameters(snapshot()!);
      if (!await confirm(
            context,
            'Export JobParameters.json?',
            '${widget.title} · Review this file before saving. Text values, scripts, private inputs and resource bindings are excluded. Paths and job names may identify your project.\n\n$text',
          ) ||
          !mounted) {
        return;
      }
      await _exportBytes(context, utf8.encode(text), 'JobParameters.json');
    } catch (e) {
      if (mounted) notice(context, message(e));
    }
  }
}
