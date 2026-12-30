part of 'main.dart';

/// Demo drafts stay with the fixture. Never persist an agent's pending action.
class _EditorDraft {
  final Cloud api;
  final String key;
  static final _memory = Expando<Map<String, String>>();
  _EditorDraft(this.api, String? project, String kind)
    : key =
          'editor.v1.${sha256.convert(utf8.encode(jsonEncode([api.user, project, kind])))}';
  Map<String, String> get memory => _memory[api] ??= {};
  Future<Json?> read() async {
    final raw = api.demo
        ? memory[key]
        : await ChatProfile.storage.read(key: key);
    return raw == null ? null : jsonDecode(raw) as Json;
  }

  Future<void> write(Json? data) async {
    if (data == null) {
      if (api.demo) {
        memory.remove(key);
      } else {
        await ChatProfile.storage.delete(key: key);
      }
      return;
    }
    final encoded = jsonEncode(data);
    if (sensitiveSetting.hasMatch(encoded)) {
      throw Problem('Remove credentials before saving this draft.');
    }
    final raw = jsonEncode({
      'saved': DateTime.now().toIso8601String(),
      'data': data,
    });
    if (api.demo) {
      memory[key] = raw;
    } else {
      await ChatProfile.storage.write(key: key, value: raw);
    }
  }
}

mixin _DraftEditor<T extends StatefulWidget> on State<T> {
  _EditorDraft? store;
  String? baseline;
  bool deciding = false;
  bool saved = false;
  String? draftError;
  DateTime? savedAt;
  bool savingDraft = false;
  int writeVersion = 0;

  Widget draftStatus({required bool busy, bool automatic = true}) {
    if (draftError case final String reason) {
      return Semantics(
        liveRegion: true,
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text(
              'Draft not saved · $reason',
              style: small.copyWith(color: Theme.of(context).colorScheme.error),
            ),
            TextButton.icon(
              onPressed: busy || savingDraft ? null : () => persist(snapshot()),
              icon: const Icon(Icons.refresh),
              label: const Text('Retry save'),
            ),
          ],
        ),
      );
    }
    if (!automatic) return const SizedBox.shrink();
    return Wrap(
      spacing: 6,
      children: [
        Text(
          savingDraft
              ? 'Saving draft…'
              : saved
              ? 'Draft saved locally'
              : changed
              ? 'Editing · not yet saved'
              : 'Drafts save automatically on this device',
          style: small,
        ),
        if (saved && savedAt != null)
          Text(TimeOfDay.fromDateTime(savedAt!).format(context), style: small),
      ],
    );
  }

  Timer? debounce;
  Future<void> writes = Future.value();
  Json? snapshot();
  Future<void> restoreDraft(Json data);

  bool get changed => store != null && jsonEncode(snapshot()) != baseline;
  Future<void> offer(
    Cloud api,
    String? project,
    String workspace,
    String kind,
  ) async {
    store = _EditorDraft(api, project, kind);
    baseline = jsonEncode(snapshot());
    try {
      final entry = await store!.read();
      if (!mounted || entry == null || changed) return;
      final date = DateTime.parse(entry['saved']).toLocal();
      final data = entry['data'] as Json;
      final result = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
          title: const Text('Resume draft?'),
          scrollable: true,
          content: Text(
            '${data["unconfirmed"] == true ? "Submission unconfirmed. Check Jobs before retrying.\n" : ""}$workspace · ${data["name"] ?? kind}\n${MaterialLocalizations.of(c).formatMediumDate(date)} · ${TimeOfDay.fromDateTime(date).format(c)}\nReview settings before submitting.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Delete saved draft'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Resume draft'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (result == false) {
        await store!.write(null);
        return;
      }
      if (result != true) return;
      await restoreDraft(data);
      if (mounted) {
        setState(() {
          saved = true;
          savedAt = date;
          baseline = jsonEncode(snapshot());
        });
      }
    } catch (_) {
      if (mounted) {
        notice(
          context,
          'Cannot restore draft. Check secure storage and current workspace options.',
        );
      }
    }
  }

  bool autoSaveEnabled = false;
  void autosave() {
    autoSaveEnabled = true;
    if (store == null) return;
    saved = false;
    debounce?.cancel();
    debounce = Timer(
      const Duration(milliseconds: 600),
      () => persist(snapshot()),
    );
  }

  Future<bool> persist(Json? data) async {
    debounce?.cancel();
    if (store == null) return true;
    final version = ++writeVersion;
    final encoded = jsonEncode(data);
    // Snapshot mutable launch options before joining the per-editor queue.
    final frozen = data == null ? null : jsonDecode(encoded) as Json;
    if (mounted && data != null) setState(() => savingDraft = true);
    var ok = true;
    writes = writes.then((_) async {
      try {
        await store!.write(frozen);
        if (mounted && version == writeVersion) {
          setState(() {
            draftError = null;
            baseline = encoded;
            saved = data != null && encoded == jsonEncode(snapshot());
            savedAt = saved ? DateTime.now() : null;
          });
        }
      } catch (e) {
        ok = false;
        if (!mounted || version != writeVersion) return;
        if (data == null) {
          notice(
            context,
            'Could not remove the saved draft. Check secure storage.',
          );
        } else {
          setState(() {
            saved = false;
            draftError = e is Problem
                ? e.text
                : 'Check secure storage on this device.';
          });
        }
      } finally {
        if (mounted && version == writeVersion) {
          setState(() => savingDraft = false);
        }
      }
    });
    await writes;
    return ok;
  }

  Future<void> leaveEditor() async {
    if (deciding || !mounted) return;
    if (!changed) {
      Navigator.pop(context);
      return;
    }
    deciding = true;
    debounce?.cancel();
    final choice = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Leave this draft?'),
        scrollable: true,
        content: const Text(
          'Saved drafts stay on this device for your account after sign-out. Resume or discard them when reopening this editor.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Discard unsaved changes'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Save draft'),
          ),
        ],
      ),
    );
    if (mounted &&
        choice != null &&
        (!choice || await persist(snapshot())) &&
        mounted) {
      Navigator.pop(context);
    }
    deciding = false;
    if (mounted && choice == null && autoSaveEnabled && changed) autosave();
  }

  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }
}
