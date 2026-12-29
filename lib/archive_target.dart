part of 'main.dart';

class ArchiveTarget {
  final String folder, destination;
  final bool extracting;
  const ArchiveTarget._(this.folder, this.destination, this.extracting);

  static ArchiveTarget? fromSpec(Json spec) {
    final app = spec['application'], path = spec['openedFile'];
    if (app is! Map ||
        path is! String ||
        !_validPath(path) ||
        path.lastIndexOf('/') < 2) {
      return null;
    }
    final folder = path.substring(0, path.lastIndexOf('/'));
    if (app['name'] == 'unarchiver') {
      return ArchiveTarget._(folder, folder, true);
    }
    final params = spec['parameters'];
    if (app['name'] != 'archiver' || params is! Map) return null;
    final format = params['format'];
    final extension = archiveFormats[format is Map ? format['value'] : format];
    return extension == null
        ? null
        : ArchiveTarget._(folder, '$path$extension', false);
  }

  Future<void> checkDestination(
    Cloud api,
    String? project,
    bool Function() active,
  ) async {
    final account = api.user;
    void check() {
      if (!active() || api.closed || account != api.user) {
        throw Problem('Workspace changed during archive review.');
      }
    }

    check();
    final directory = await api.request(
      'files/retrieve',
      project: project,
      query: {
        'id': folder,
        'includePermissions': 'true',
        'includeSupport': 'true',
      },
    );
    check();
    if (directory['id'] != folder ||
        directory['status']?['type'] != 'DIRECTORY' ||
        !canEditFile(directory)) {
      throw Problem('Choose a writable parent folder for the archive.');
    }
    if (extracting) return;
    final existing = await _destinationContents(api, project, folder, {
      destination,
    }, check);
    check();
    if (existing.isNotEmpty) {
      throw Problem(
        '$destination already exists. Move it or rename the source folder before compressing.',
      );
    }
  }

  String get destinationNote => extracting
      ? 'The app extracts into the parent folder. Existing files may be replaced. For an isolated destination, copy the archive into an empty folder first.'
      : 'The archive will be created beside the source folder. The name is checked again before launch.';
  String get expected => extracting ? 'Extract into' : 'Expected archive';

  Widget card(
    BuildContext context,
    Cloud api,
    String? scope,
    String title,
    String state,
  ) {
    final action = switch (state) {
      'SUCCESS' => extracting ? 'Extraction finished' : 'Compression finished',
      'RUNNING' => extracting ? 'Extracting' : 'Compressing',
      'IN_QUEUE' => extracting ? 'Extraction queued' : 'Compression queued',
      _ => 'Archive job · $state',
    };
    return ListTile(
      leading: const Icon(Icons.folder_zip_outlined),
      title: Text(action),
      subtitle: Text('$expected · $destination\nBrowse destination folder'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _browseOutput(
        context,
        api,
        scope,
        title,
        folder,
        () => context.mounted,
      ),
    );
  }
}

Future<void> _browseOutput(
  BuildContext context,
  Cloud api,
  String? scope,
  String title,
  String? folder,
  bool Function() current,
) async {
  if (folder == null || !_validPath(folder) || api.closed) return;
  final source = StorageSources(api, scope, title, true);
  try {
    await source.read(scope ?? '');
    if (!context.mounted || api.closed || !current()) return;
    if (!source.titles(scope ?? '').containsKey(folder.split('/')[1])) {
      throw const FormatException();
    }
    source.lastPath = folder;
    final chosen = await _pickStorageFile(context, source);
    if (!context.mounted || api.closed || !current() || chosen == null) return;
    await _openDocument(
      context,
      api,
      scope,
      title,
      chosen,
      () => context.mounted && !api.closed && current(),
      writable: false,
    );
  } catch (_) {
    if (context.mounted && current()) {
      notice(context, 'This output folder is unavailable in $title.');
    }
  }
}
