part of 'main.dart';

class _DropFiles extends StatefulWidget {
  final Widget child;
  final String? label;
  final Future<void> Function(List<XFile>) receive;
  final Future<void> Function(String)? directory;
  const _DropFiles({
    required this.child,
    required this.label,
    required this.receive,
    this.directory,
  });
  @override
  State<_DropFiles> createState() => _DropFilesState();
}

class _DropFilesState extends State<_DropFiles> {
  bool hover = false;
  @override
  Widget build(BuildContext context) {
    if (!_nativePicker) return widget.child;
    return DropTarget(
      enable: widget.label != null,
      onDragEntered: (_) => setState(() => hover = true),
      onDragExited: (_) => setState(() => hover = false),
      onDragDone: (event) async {
        setState(() => hover = false);
        if (widget.label == null ||
            ModalRoute.of(context)?.isCurrent != true ||
            event.files.isEmpty) {
          return;
        }
        if (event.files.any((e) => e is DropItemDirectory)) {
          if (event.files.length == 1 &&
              widget.directory != null &&
              event.files.single.path.isNotEmpty) {
            await widget.directory!(event.files.single.path);
            return;
          }
          notice(
            context,
            'Drop individual files or upload one folder at a time.',
          );
          return;
        }
        await widget.receive(event.files);
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (hover && widget.label != null)
            IgnorePointer(
              child: ColoredBox(
                color: Theme.of(context).colorScheme.surface
                    .withValues(alpha: .92),
                child: Center(child: Text(widget.label!, style: strong)),
              ),
            ),
        ],
      ),
    );
  }
}

Future<void> _exportBytes(
  BuildContext context,
  Uint8List bytes,
  String name,
) async {
  if (!context.mounted) return;
  final mime =
      lookupMimeType(name, headerBytes: bytes) ?? 'application/octet-stream';
  final file = XFile.fromData(
    bytes,
    path: name,
    length: bytes.length,
    name: name,
    mimeType: mime,
  );
  if (_nativePicker) {
    final where = await getSaveLocation(suggestedName: name);
    if (where == null || !context.mounted) return;
    await file.saveTo(where.path);
    if (context.mounted) notice(context, 'Saved $name.');
  } else {
    final box = context.findRenderObject() as RenderBox;
    await SharePlus.instance.share(
      ShareParams(
        files: [file],
        fileNameOverrides: [name],
        sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  }
}

Future<String?> _pickStorageFile(
  BuildContext context,
  StorageSources source, {
  bool folder = false,
  bool transfer = false,
  bool guided = false,
  String? sourceProvider,
  bool showMembers = true,
}) => Navigator.push<String>(
  context,
  MaterialPageRoute(
    builder: (_) => _FolderBrowser(
      Configuration(
        JobOptions(),
        {},
        api: source.api,
        project: source.compute,
        workspace: source.title,
        storage: source,
      ),
      pickFile: !folder,
      transfer: transfer,
      guided: guided,
      sourceProvider: sourceProvider,
      showMembers: showMembers,
      storageOnly: true,
    ),
  ),
);
