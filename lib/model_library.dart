part of 'main.dart';

class ModelLibrary extends StatefulWidget {
  final String? selected;
  final ValueChanged<ModelFile?> onChanged;
  final ValueChanged<bool> onBusy;
  const ModelLibrary(this.selected, this.onChanged, this.onBusy, {super.key});
  @override
  State<ModelLibrary> createState() => _ModelLibraryState();
}

class _ModelLibraryState extends State<ModelLibrary> {
  final repo = TextEditingController(text: defaultRepo);
  List<ModelFile> files = [], choices = [defaultFile];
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
    widget.onChanged(
      files.where((f) => f.digest == selected).firstOrNull ??
          (selected == null ? files.firstOrNull : null),
    );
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
      Text(
        free == null
            ? 'Available storage unknown'
            : '${(free! / 1000000000).toStringAsFixed(1)} GB available on this device',
        style: small,
      ),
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
              title: Text(f.label),
              subtitle: Text(f.repo),
              onTap: working ? null : () => widget.onChanged(f),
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
        const Text(
          'Recommended · LFM2.5 1.2B Thinking, Q4_K_M. For other models, enter a public repository with a single-file chat GGUF. Tool support varies.',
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
          onChanged: (v) => setState(() {
            choices = v.trim() == defaultRepo ? [defaultFile] : [];
            error = null;
          }),
        ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton(
              onPressed: working
                  ? null
                  : () => run(() async {
                      choices = await ModelFile.lookup(repo.text.trim());
                    }),
              child: const Text('List files'),
            ),
            TextButton(
              onPressed: working
                  ? null
                  : () => setState(() {
                      repo.text = defaultRepo;
                      choices = [defaultFile];
                      error = null;
                    }),
              child: const Text('Recommended'),
            ),
          ],
        ),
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
        ] else
          for (final item in choices)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(item.label),
              trailing: files.any((f) => f.digest == item.digest)
                  ? const Icon(Icons.check)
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
