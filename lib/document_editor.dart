part of 'main.dart';

Future<List<int>> _readDocument(Cloud api, String? scope, String path) async {
  if (!_validPath(path)) throw Problem('File unavailable.');
  return api.fileBytes(scope, path);
}

Future<void> _openDocument(
  BuildContext context,
  Cloud api,
  String? scope,
  String title,
  String path,
  bool Function() active, {
  required bool writable,
  VoidCallback? refresh,
}) async {
  try {
    var bytes = await _readDocument(api, scope, path);
    final original = decodeDocument(bytes, limit: 1048576);
    if (!context.mounted || !active()) return;
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => _DocumentEditor(original, title, path, writable, (
          value,
          dest,
        ) async {
          if (!active() || api.closed) throw Problem('Workspace changed.');
          final content = encodeDocument(value, bytes);
          if (content.length > 1048576) {
            throw Problem('File exceeds the 1 MiB editor limit.');
          }
          if (dest == path) {
            final latest = await _readDocument(api, scope, path);
            if (!listEquals(bytes, latest)) {
              String? contents;
              try {
                contents = decodeDocument(latest, limit: 1048576);
              } catch (_) {
                /* No text preview for a changed binary file. */
              }
              throw _DocumentConflict(contents, () => bytes = latest);
            }
          }
          if (!active() || api.closed) throw Problem('Workspace changed.');
          await _uploadInput(
            api,
            scope,
            dest,
            XFile.fromData(content, name: dest.split('/').last),
            replace: dest == path,
          );
        }),
      ),
    );
    if (saved == true && active()) refresh?.call();
  } catch (_) {
    if (context.mounted) {
      notice(
        context,
        'Cannot preview this file. Choose a readable UTF-8 document up to 1 MiB.',
      );
    }
  }
}

class _DocumentConflict implements Exception {
  final String? current;
  final VoidCallback rebase;
  const _DocumentConflict(this.current, this.rebase);
}

class _DocumentEditor extends StatefulWidget {
  final String original, title, path;
  final bool writable;
  final Future<void> Function(String, String) save;
  const _DocumentEditor(
    this.original,
    this.title,
    this.path,
    this.writable,
    this.save,
  );
  @override
  State<_DocumentEditor> createState() => _DocumentEditorState();
}

class _DocumentEditorState extends State<_DocumentEditor> {
  late final text = TextEditingController(text: widget.original);
  final search = TextEditingController();
  final editorFocus = FocusNode(), searchFocus = FocusNode();
  bool busy = false, dirty = false, wrap = true, preview = false;
  String? error, conflict;
  late String baseline = widget.original;
  VoidCallback? rebase;
  void merge() {
    final latest = conflict!;
    final value = mergeDocument(baseline, text.text, latest);
    if (value == null) {
      notice(
        context,
        'The edits overlap. Compare versions and save a copy to keep both.',
      );
      return;
    }
    setState(() {
      rebase!();
      baseline = latest;
      text.text = value;
      dirty = value != baseline;
      conflict = null;
      error = null;
      preview = false;
    });
    notice(
      context,
      dirty
          ? 'Merged locally. Review the text and save when ready.'
          : 'The latest version already includes your changes.',
    );
  }

  void checkSyntax() {
    try {
      if (widget.path.toLowerCase().endsWith('.json')) {
        jsonDecode(text.text);
      } else {
        final doc = loadYaml(text.text);
        if (doc is Map && doc['application'] == 'v2') {
          privateApplication(text.text);
        }
      }
      notice(context, 'Syntax checked');
    } on YamlException catch (e) {
      notice(context, 'Check YAML near line ${(e.span?.start.line ?? 0) + 1}.');
    } on Problem catch (e) {
      notice(context, message(e));
    } on FormatException catch (e) {
      notice(context, 'Check JSON at character ${(e.offset ?? 0) + 1}.');
    } catch (_) {
      notice(context, 'Unable to validate this document.');
    }
  }

  void compare() {
    final current = conflict!.split('\n'), mine = text.text.split('\n');
    final changed = [
      for (int i = 0; i < math.max(current.length, mine.length); i++)
        if (i >= current.length || i >= mine.length || mine[i] != current[i]) i,
    ];
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('${changed.length} differing lines'),
        content: SizedBox(
          width: 660,
          height: 430,
          child: ListView.builder(
            itemCount: changed.length,
            itemBuilder: (c, n) {
              final i = changed[n];
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Line ${i + 1} · On drive', style: strong),
                      SelectableText(i < current.length ? current[i] : '—'),
                      Text('Your version', style: strong),
                      SelectableText(i < mine.length ? mine[i] : '—'),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Back to editor'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    text.dispose();
    editorFocus.dispose();
    searchFocus.dispose();
    search.dispose();
    super.dispose();
  }

  Future<void> save(bool copy) async {
    if (busy) return;
    String dest = widget.path;
    if (copy) {
      final name = await _input(context, 'Save a copy', 'New filename');
      if (!mounted || name == null) return;
      if (!_validName(name) || name == dest.split('/').last) {
        notice(context, 'Choose a different valid filename.');
        return;
      }
      dest = dest.substring(0, dest.lastIndexOf('/') + 1) + name;
    }
    if (!await confirm(
          context,
          copy ? 'Create file' : 'Replace file',
          '${widget.title}\n$dest',
        ) ||
        !mounted) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.save(text.text, dest);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          if (e is _DocumentConflict) {
            conflict = e.current;
            rebase = e.rebase;
          }
          error = e is _DocumentConflict
              ? 'This file changed. Save a copy to keep both versions.'
              : e is Problem
              ? message(e)
              : 'Save could not be verified. Your changes are still here.';
        });
      }
    }
  }

  void startSearch() {
    if (preview) setState(() => preview = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || preview) return;
      searchFocus.requestFocus();
      search.selection = TextSelection(
        baseOffset: 0,
        extentOffset: search.text.length,
      );
    });
  }

  void find({bool previous = false}) {
    final term = search.text, source = text.text;
    if (term.isEmpty) {
      startSearch();
      return;
    }
    int start;
    if (previous) {
      final end = text.selection.start - term.length;
      start = end < 0 ? -1 : source.lastIndexOf(term, end);
      if (start < 0) start = source.lastIndexOf(term);
    } else {
      start = source.indexOf(term, math.max(0, text.selection.end));
      if (start < 0) start = source.indexOf(term);
    }
    if (start < 0) {
      notice(context, 'No matches.');
      return;
    }
    text.selection = TextSelection(
      baseOffset: start,
      extentOffset: start + term.length,
    );
    editorFocus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || preview || !text.selection.isValid) return;
      editorFocus.context
          ?.findAncestorStateOfType<EditableTextState>()
          ?.bringIntoView(text.selection.base);
    });
  }

  @override
  Widget build(BuildContext context) {
    final suffix = widget.path.split('.').last.toLowerCase();
    final tabular = ['csv', 'tsv'].contains(suffix);
    final field = TextField(
      controller: text,
      focusNode: editorFocus,
      readOnly: busy || !widget.writable,
      onChanged: (s) {
        if (dirty != (s != baseline)) setState(() => dirty = !dirty);
      },
      maxLines: null,
      autocorrect: false,
      enableSuggestions: false,
      smartQuotesType: SmartQuotesType.disabled,
      smartDashesType: SmartDashesType.disabled,
      style: const TextStyle(fontFamily: 'monospace'),
      decoration: const InputDecoration(border: InputBorder.none),
    );
    final meta =
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.iOS;
    SingleActivator shortcut(LogicalKeyboardKey key, {bool shift = false}) =>
        SingleActivator(
          key,
          meta: meta,
          control: !meta,
          shift: shift,
          includeRepeats: false,
        );
    return CallbackShortcuts(
      bindings: {
        shortcut(LogicalKeyboardKey.keyF): startSearch,
        if (!preview) ...{
          const SingleActivator(LogicalKeyboardKey.f3): find,
          const SingleActivator(LogicalKeyboardKey.f3, shift: true): () =>
              find(previous: true),
          shortcut(LogicalKeyboardKey.keyG): find,
          shortcut(LogicalKeyboardKey.keyG, shift: true): () =>
              find(previous: true),
        },
        if (widget.writable && !busy) ...{
          if (dirty) shortcut(LogicalKeyboardKey.keyS): () => save(false),
          shortcut(LogicalKeyboardKey.keyS, shift: true): () => save(true),
        },
      },
      child: PopScope(
        canPop: !busy && !dirty,
        onPopInvokedWithResult: (didPop, _) async {
          if (!didPop &&
              !busy &&
              await confirm(context, 'Discard changes?', widget.path) &&
              context.mounted) {
            Navigator.pop(context);
          }
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(widget.path.split('/').last),
            actions: [
              IconButton(
                tooltip: 'Wrap lines',
                onPressed: () => setState(() => wrap = !wrap),
                icon: Icon(wrap ? Icons.wrap_text : Icons.notes),
              ),
              if (tabular || ['md', 'markdown'].contains(suffix))
                IconButton(
                  tooltip: preview
                      ? 'Source'
                      : tabular
                      ? 'Table preview'
                      : 'Markdown preview',
                  onPressed: () => setState(() => preview = !preview),
                  icon: Icon(preview ? Icons.code : Icons.preview_outlined),
                ),
              if ([
                'yaml',
                'yml',
                'json',
              ].contains(widget.path.split('.').last.toLowerCase()))
                IconButton(
                  tooltip: 'Check syntax',
                  onPressed: busy ? null : checkSyntax,
                  icon: const Icon(Icons.rule),
                ),
              if (widget.writable)
                _actions(['Save a copy'], busy ? (_) {} : (_) => save(true)),
            ],
          ),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('${widget.title} · ${widget.path}', style: small),
                  if (!preview)
                    TextField(
                      controller: search,
                      focusNode: searchFocus,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => find(),
                      decoration: InputDecoration(
                        hintText: 'Find in file',
                        suffixIcon: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Previous match',
                              onPressed: () => find(previous: true),
                              icon: const Icon(Icons.arrow_upward),
                            ),
                            IconButton(
                              tooltip: 'Next match',
                              onPressed: find,
                              icon: const Icon(Icons.arrow_downward),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Expanded(
                    child: SingleChildScrollView(
                      child: preview
                          ? tabular
                                ? _TablePreview(
                                    text.text,
                                    suffix == 'tsv' ? '\t' : ',',
                                  )
                                : AssistantReply(text.text, document: true)
                          : wrap
                          ? field
                          : SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minWidth: 800,
                                ),
                                child: IntrinsicWidth(child: field),
                              ),
                            ),
                    ),
                  ),
                  if (error != null) SettingNotice(error!),
                  if (conflict != null)
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: busy ? null : merge,
                          child: const Text('Merge edits locally'),
                        ),
                        OutlinedButton(
                          onPressed: busy ? null : compare,
                          child: const Text('Compare versions'),
                        ),
                      ],
                    ),
                  if (busy)
                    const LinearProgressIndicator()
                  else if (widget.writable)
                    FilledButton(
                      onPressed: dirty ? () => save(false) : null,
                      child: const Text('Save changes'),
                    )
                  else
                    const Text('Read only'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
