part of 'main.dart';

class ModelLibrary extends StatefulWidget {
  final bool showCustom;
  final String? selected;
  final ValueChanged<ModelFile?> onChanged;
  final ValueChanged<bool> onBusy;
  const ModelLibrary(
    this.selected,
    this.onChanged,
    this.onBusy, {
    this.showCustom = true,
    super.key,
  });
  @override
  State<ModelLibrary> createState() => _ModelLibraryState();
}

class _ModelLibraryState extends State<ModelLibrary> {
  final repo = TextEditingController();
  Iterable<ModelPreset> get options => ModelPreset.values.where(
    (v) => widget.showCustom || v != ModelPreset.custom || preset == v,
  );
  ModelPreset preset = ModelPreset.gemma;
  List<ModelFile> files = [], choices = [];
  String? error;
  bool working = false;
  ModelDownload? transfer;
  double progress = 0;
  int? free;
  Future<int?> availableBytes() async {
    if (appleTransport) {
      final call = AppleCall();
      try {
        return await call.send('freeSpace', {}) as int?;
      } finally {
        call.close(cancel: false);
      }
    }
    if (Platform.environment.containsKey('FLUTTER_TEST')) return null;
    try {
      final dir = await ModelFile.directory();
      if (Platform.isWindows) {
        final drive = dir.path.substring(0, 1);
        if (!RegExp(r'^[A-Za-z]$').hasMatch(drive)) return null;
        final result = await Process.run('powershell.exe', [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          '(Get-PSDrive -Name $drive).Free',
        ]);
        return int.tryParse(result.stdout.toString().trim());
      }
      final result = await Process.run(
        Platform.isAndroid ? '/system/bin/df' : '/bin/df',
        ['-kP', dir.path],
      );
      final cols = result.stdout
          .toString()
          .trim()
          .split('\n')
          .last
          .split(RegExp(r'\s+'));
      return int.parse(cols[3]) * 1024;
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) run(() => refresh(widget.selected));
    });
  }

  @override
  void dispose() {
    transfer?.cancel();
    repo.dispose();
    super.dispose();
  }

  Future<void> refresh(String? selected) async {
    files = await ModelFile.installed();
    free = await availableBytes();
    if (!mounted) return;
    final match =
        files
            .where((f) => f.digest == (selected ?? defaultFile.digest))
            .firstOrNull ??
        (selected == null ? files.firstOrNull : null);
    if (match != null) {
      chooseInstalled(match);
    } else {
      widget.onChanged(null);
    }
  }

  void chooseInstalled(ModelFile file) {
    final source = ModelPreset.forFile(file);
    if (source == ModelPreset.custom) repo.text = file.repo;
    setState(() {
      preset = source;
      choices = [file];
      error = null;
    });
    widget.onChanged(file);
  }

  void chooseSource(ModelPreset source) {
    final item = source.file;
    final installed = files.where((f) => f.digest == item?.digest).firstOrNull;
    setState(() {
      preset = source;
      choices = [?item];
      error = null;
    });
    widget.onChanged(installed);
  }

  Future<void> run(Future<void> Function() work) async {
    if (working) return;
    widget.onBusy(true);
    setState(() {
      working = true;
      error = null;
      progress = 0;
    });
    try {
      await work();
    } catch (e) {
      error = e is Problem
          ? e.text
          : 'Cannot access the model. Check storage and network access.';
    } finally {
      if (mounted) {
        widget.onBusy(false);
        setState(() {
          working = false;
          transfer = null;
        });
      }
    }
  }

  Future<void> install(ModelFile item) async {
    if (!await confirm(
      context,
      'Download model?',
      '${item.repo}\n${item.label}\n\nOnly download models you trust and are licensed to use. Larger models may exceed device memory. Keep the app open.',
    )) {
      return;
    }
    if (!mounted) return;
    final task = ModelDownload();
    setState(() => transfer = task);
    await task.install(item, (value) {
      if (mounted && (value - progress >= 0.005 || value == 1)) {
        setState(() => progress = value);
      }
    });
    await refresh(item.digest);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (files.isNotEmpty)
        SettingsSection('On this device', [
          for (final f in files)
            ListTile(
              contentPadding: EdgeInsets.zero,
              selected: widget.selected == f.digest,
              leading: Icon(
                widget.selected == f.digest
                    ? Icons.check_circle
                    : Icons.circle_outlined,
              ),
              title: Text(
                ModelPreset.forFile(f) == ModelPreset.custom
                    ? f.name
                    : ModelPreset.forFile(f).title,
              ),
              subtitle: Text('${f.repo} · ${f.sizeLabel}'),
              onTap: working ? null : () => chooseInstalled(f),
              trailing: IconButton(
                tooltip: 'Remove download',
                icon: const Icon(Icons.delete_outline),
                onPressed: working
                    ? null
                    : () => run(() async {
                        if (await confirm(
                          context,
                          'Remove download?',
                          'Remove ${f.name} for all accounts on this device?',
                        )) {
                          await f.remove();
                          await refresh(widget.selected);
                        }
                      }),
              ),
            ),
        ]),
      SettingsSection('Download from Hugging Face', [
        DropdownButtonFormField<ModelPreset>(
          key: ValueKey(preset),
          initialValue: preset,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Embedded model'),
          itemHeight: null,
          items: [
            for (final option in options)
              DropdownMenuItem(
                value: option,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(option.title),
                      if (option.file case final ModelFile file)
                        Text(
                          '${option.description} · ${file.sizeLabel}',
                          style: small,
                        ),
                    ],
                  ),
                ),
              ),
          ],
          selectedItemBuilder: (context) => [
            for (final option in options)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(option.title, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: working ? null : (v) => chooseSource(v!),
        ),
        const SizedBox(height: 10),
        if (preset.file case final ModelFile file) ...[
          Text(
            '${preset.description} · Q4_K_M · ${file.sizeLabel}',
            style: strong,
          ),
          Text(file.repo, style: small),
          if (preset != ModelPreset.gemma)
            const Text(
              'Smaller models can miss details or choose the wrong workspace. Check tool results before approving changes.',
            ),
        ] else ...[
          const Text(
            'Enter a public repository containing a single-file chat GGUF. Tool support varies.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: repo,
            enabled: !working,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Hugging Face model ID',
              hintText: 'owner/model-GGUF',
            ),
            onChanged: (_) {
              setState(() {
                choices = [];
                error = null;
              });
              widget.onChanged(null);
            },
          ),
          OutlinedButton(
            onPressed: working
                ? null
                : () => run(() async {
                    choices = await ModelFile.lookup(repo.text.trim());
                  }),
            child: const Text('List files'),
          ),
        ],
        if (free != null)
          Text(
            '${(free! / 1000000000).toStringAsFixed(1)} GB available on this device',
            style: small,
          ),
        const SizedBox(height: 8),
        if (transfer != null) ...[
          LinearProgressIndicator(value: progress == 1 ? null : progress),
          Text(
            progress == 1
                ? 'Verifying download…'
                : '${(100 * progress).floor()}% downloaded',
          ),
          TextButton(
            onPressed: transfer!.cancel,
            child: const Text('Cancel download'),
          ),
        ] else if (preset.file case final ModelFile item)
          if (files.any((f) => f.digest == item.digest))
            const Text('Installed and selected')
          else if (free != null && free! < item.size)
            const SettingNotice(
              'Not enough storage. Free up space or choose a smaller model.',
              warning: true,
            )
          else
            FilledButton.tonalIcon(
              onPressed: working ? null : () => run(() => install(item)),
              icon: const Icon(Icons.download),
              label: Text('Download ${item.sizeLabel}'),
            )
        else
          for (final item in choices)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(item.label),
              trailing: files.any((f) => f.digest == item.digest)
                  ? IconButton(
                      tooltip: 'Select installed model',
                      icon: const Icon(Icons.check_circle_outline),
                      onPressed: working ? null : () => chooseInstalled(item),
                    )
                  : IconButton(
                      tooltip: 'Download',
                      icon: const Icon(Icons.download),
                      onPressed: working
                          ? null
                          : () => run(() => install(item)),
                    ),
            ),
        if (error != null) SettingNotice(error!, warning: true),
      ]),
    ],
  );
}
