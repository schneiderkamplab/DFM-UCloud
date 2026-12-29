part of 'main.dart';

extension _ProviderComposer on _PlaygroundState {
  Json? get selectedModel =>
      rows(data['models']).where((v) => v['name'] == model).firstOrNull;
  List get capabilities => selectedModel?['capabilities'] ?? [];
  Uri get provider => Uri.parse(session['connectTo']);
  String attachmentUrl(String id) => Uri.https(
    provider.authority,
    '/api/inference/attachments/download',
    {'id': id},
  ).toString();

  Future<void> cleanUp(String id) async {
    if (id.isEmpty) return;
    if (!ready) {
      if (mounted) update(() => pendingRemoval.add(id));
      return;
    }
    try {
      await ucx.rpc('inferenceAttachmentDelete', {'id': id}, transmit);
      await receipts.release({id});
      if (mounted) update(() => pendingRemoval.remove(id));
    } catch (_) {
      if (mounted) {
        update(() => pendingRemoval.add(id));
        notice(context, 'Could not confirm removal from the provider.');
      }
    }
  }

  Future<void> reviewRemoval() async {
    if (!ready || loading) return;
    final ids = pendingRemoval.toList(), active = ucx;
    if (!await confirm(
          context,
          'Remove unfinished uploads?',
          '${widget.wallet.title} · ${widget.wallet.provider}\nRequest removal of ${ids.length} unused attachments. Sent messages and original files stay unchanged.',
        ) ||
        !mounted ||
        ucx != active ||
        !ready ||
        loading) {
      return;
    }
    update(() => transfer = 'Removing unfinished uploads…');
    try {
      for (final id in ids) {
        if (!mounted || ucx != active || !ready || cancelTransfer) break;
        if (pendingRemoval.contains(id)) await cleanUp(id);
      }
    } finally {
      update(() {
        transfer = null;
        cancelTransfer = false;
      });
    }
  }

  Future<void> selectAttachment(String source) async {
    if (source == 'This device' || source == 'Drives') {
      await attach(drive: source == 'Drives');
      return;
    }
    if (!ready || loading || attachments.length >= 8) return;
    final reason = unsupportedInput('image', data, capabilities);
    if (reason != null) {
      notice(context, reason);
      return;
    }
    final thread = current, choice = model, active = ucx;
    bool valid() =>
        mounted &&
        ready &&
        current == thread &&
        model == choice &&
        active == ucx &&
        !cancelTransfer;
    update(() => transfer = 'Choosing image…');
    XFile? image;
    try {
      Uint8List? bytes;
      if (source == 'Paste image') {
        bytes = await Pasteboard.image;
        if (bytes == null) throw const FormatException();
      } else {
        final pick = await ImagePicker().pickImage(
          source: source == 'Take photo'
              ? ImageSource.camera
              : ImageSource.gallery,
          requestFullMetadata: false,
          maxWidth: 4096,
          maxHeight: 4096,
          imageQuality: 92,
        );
        if (pick == null) return;
        if (await pick.length() > 64 * 1024 * 1024) {
          throw const FormatException();
        }
        bytes = await pick.readAsBytes();
      }
      if (!valid() || !mounted) return;
      final name = pickedImageName(bytes);
      if (name == null) throw const FormatException();
      final allowed = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          scrollable: true,
          title: Text('$source · ${widget.wallet.provider}'),
          content: Image.memory(
            bytes!,
            cacheWidth: 600,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const Text('Preview unavailable'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Review upload'),
            ),
          ],
        ),
      );
      if (allowed == true && valid()) image = XFile.fromData(bytes, name: name);
    } catch (_) {
      if (mounted) {
        notice(
          context,
          'Choose an accessible PNG, JPEG, GIF or WebP image up to 64 MiB.',
        );
      }
    } finally {
      if (cancelTransfer) image = null;
      update(() {
        transfer = null;
        cancelTransfer = false;
      });
    }
    if (image != null && valid()) await attach(file: image);
  }

  Future<XFile?> driveInput() async {
    final store = StorageSources(
      widget.home.api,
      widget.wallet.project,
      widget.wallet.title,
      false,
    );
    final path = await _pickStorageFile(context, store);
    if (!mounted || !ready || path == null || cancelTransfer) return null;
    final key = store.scope(path);
    if (!await confirm(
          context,
          'Copy into chat draft?',
          'From ${store.label(path)}\n$path\n\nTo ${widget.wallet.title} · ${widget.wallet.provider}\nText is sent when you press Send. Media and documents require a separate upload. The original stays in Drives. Maximum 8 MiB.',
        ) ||
        !ready ||
        !mounted ||
        cancelTransfer) {
      return null;
    }
    final bytes = await store.api.fileBytes(
      key.isEmpty ? null : key,
      path,
      limit: 8388608,
    );
    return XFile.fromData(
      Uint8List.fromList(bytes),
      path: path.split('/').last,
      length: bytes.length,
    );
  }

  Future<void> addFiles(List<XFile> files) async {
    if (files.length + attachments.length > 8) {
      notice(context, 'Attach up to eight files per message.');
      return;
    }
    final id = current, chosen = model;
    for (final file in files) {
      if (!mounted || !ready || loading || current != id || model != chosen) {
        return;
      }
      final before = attachments.length;
      await attach(file: file);
      if (attachments.length == before) return;
    }
  }

  Future<void> attach({
    XFile? file,
    bool drive = false,
    bool Function()? sourceValid,
  }) async {
    if (!ready || loading || attachments.length >= 8) return;
    final thread = current, chosen = model, connection = ucx;
    final editing = data['imageEditModel'];
    bool valid() =>
        mounted &&
        ready &&
        current == thread &&
        model == chosen &&
        connection == ucx &&
        (sourceValid?.call() ?? true) &&
        (file == null ||
            attachmentKind(file.name) != 'image' ||
            editing == data['imageEditModel']) &&
        !cancelTransfer;
    update(() => transfer = 'Choosing file…');
    String id = '';
    try {
      file ??= drive ? await driveInput() : (await openFiles()).firstOrNull;
      if (file == null || !valid() || !mounted) return;
      final filename = file.name;
      if (!_validName(filename)) throw const FormatException();
      final kind = attachmentKind(file.name);
      final reason = unsupportedInput(kind, data, capabilities);
      if (reason != null) {
        notice(context, reason);
        return;
      }
      final size = await file.length();
      if (!mounted || !ready) return;
      if (size == 0 || size > (kind == 'text' ? 131072 : 64 * 1024 * 1024)) {
        notice(
          context,
          'Choose a nonempty file up to ${kind == "text" ? "128 KiB" : "64 MiB"}.',
        );
        return;
      }
      final header = await file
          .openRead(0, math.min(512, size))
          .expand((b) => b)
          .toList();
      if (!mounted || !valid()) return;
      if (!validAttachmentHeader(filename, header)) {
        notice(
          context,
          'The file contents do not match its format. Choose another file.',
        );
        return;
      }
      String text = '', url = '';
      if (kind == 'text') {
        text = decodeDocument(await file.readAsBytes());
      } else {
        if (!await confirm(
              context,
              'Upload to ${widget.wallet.provider}?',
              '${file.name} · $size bytes\n${widget.wallet.title}\nThis device keeps a secure reference for cleanup until you send or remove the file.${kind == "convertible" ? "\nConvert this document to Markdown." : ""}',
            ) ||
            !valid()) {
          return;
        }
        await receipts.prepare();
        if (!valid()) return;
        final created = await ucx.rpc('inferenceAttachmentCreate', {
          'filename': file.name,
        }, transmit);
        final reference = created['id'];
        if (reference is! String ||
            reference.isEmpty ||
            reference.length > 512) {
          throw const FormatException();
        }
        try {
          await receipts.register(reference);
        } on StateError {
          throw Problem(
            'Unexpected upload reference. Review unfinished uploads before retrying.',
          );
        } catch (_) {
          id = reference;
          throw Problem(
            'Could not save an upload reference. No file data was sent. Check device storage.',
          );
        }
        id = reference;
        for (int start = 0; start < size; start += 524288) {
          if (!valid()) return;
          update(() => transfer = 'Uploading ${100 * start ~/ size}%');
          final end = math.min(size, start + 524288);
          final chunk = await file
              .openRead(start, end)
              .expand((c) => c)
              .toList();
          if (chunk.length != end - start) throw const FormatException();
          if (!valid()) return;
          await ucx.rpc('inferenceAttachmentAppend', {
            'id': id,
            'data': Uint8List.fromList(chunk),
          }, transmit);
        }
        if (!valid()) return;
        if (kind == 'convertible') {
          update(() => transfer = 'Converting…');
          final result = await ucx.rpc('inferenceAttachmentConvertToMarkdown', {
            'id': id,
          }, transmit);
          final String converted = result['id'] ?? '';
          if (converted.isEmpty) throw const FormatException();
          if (!valid()) return;
          text = decodeDocument(
            await widget.home.api.providerBytes(
              provider,
              Uri.parse(attachmentUrl(converted)),
            ),
          );
          // The upstream delete operation removes the converted copy together
          // with its source. Send the extracted text without either reference.
          await cleanUp(id);
          id = '';
        } else {
          url = attachmentUrl(id);
        }
      }
      if (!valid()) return;
      update(
        () => attachments.add({
          'kind': kind == 'convertible' ? 'text' : kind,
          'fileName': filename,
          'text': text,
          'attachmentId': id,
          'url': url,
        }),
      );
      id = '';
    } catch (error) {
      if (mounted) {
        notice(
          context,
          error is Problem ? error.text : 'Could not attach the file. Check its format and size, then try again.',
        );
      }
    } finally {
      await cleanUp(id);
      if (mounted) {
        update(() {
          transfer = null;
          cancelTransfer = false;
        });
      }
    }
  }

  Future<void> inspect(String name) async {
    if (name == 'Usage') {
      final cost = conversationCost(data);
      String credits(double? amount) => amount == null
          ? 'Unavailable'
          : '${amount.toStringAsPrecision(6)} credits';
      await _details(context, 'Token usage', {
        'Last reply model': cost.lastModel ?? 'Unavailable',
        'Last query · estimated text cost': credits(cost.last),
        'Session · estimated text cost': cost.mixed
            ? 'Unavailable · no per-model breakdown'
            : credits(cost.session),
        'Provider': widget.wallet.provider,
        'Scope': 'Estimates use provider token counts and the listed rates for the replies shown. Media charges, earlier retries and pricing changes can affect the final bill.',
        'Workspace': widget.wallet.title,
        'Balance': widget.wallet.balance,
        'Model': model,
        'Context': selectedModel?['contextWindow'],
        'Estimated room before the next prompt': availableOutput(
          data,
          selectedModel?['contextWindow'],
        ),
        'Accounting': 'Provider-reported usage may differ from the context size. Missing values are unavailable.',
        for (final key in ['session', 'lastQuery'])
          for (final field in ['input', 'cachedInput', 'output', 'reported'])
            '${key == "session" ? "Session" : "Last query"} · ${field == "cachedInput" ? "cached input" : field}':
                data['chat.usage.$key.$field'] ?? 'Unavailable',
      });
      return;
    }
    final active = ucx, initialThread = current, initialModel = model;
    await _details(
      context,
      'Choose model',
      {'Provider': widget.wallet.provider},
      actions: [
        for (final item in rows(data['models']))
          if ((item['capabilities'] as List? ?? []).contains('TextGeneration'))
            _entry(
              item['name'] == model ? Icons.check : Icons.smart_toy_outlined,
              item['title'] ?? item['name'],
              _describe([
                item['name'],
                item['contextWindow'],
                item['capabilities'].join(' · '),
              ]),
              open: () {
                Navigator.pop(context);
                final choice = item['name'];
                final latest = rows(data['models'])
                    .where((v) => v['name'] == choice)
                    .singleOrNull;
                if (!ready ||
                    loading ||
                    ucx != active ||
                    current != initialThread ||
                    model != initialModel ||
                    attachments.isNotEmpty ||
                    choice is! String ||
                    choice.isEmpty ||
                    !const DeepCollectionEquality().equals(item, latest)) {
                  notice(
                    context,
                    'Model choices changed. Reopen Choose model.',
                  );
                  return;
                }
                if (choice == model) return;
                update(() => expectedModel = choice);
                timeout = Timer(const Duration(seconds: 25), fail);
                transmit(ucx.input('chat.modelId', item['name']));
              },
            ),
      ],
    );
  }

  List get speechFeatures =>
      rows(data['models'])
          .where((v) => v['name'] == data['transcriptionModel'])
          .firstOrNull?['capabilities'] ??
      [];
  Uri? mediaUri(dynamic url) {
    if (url is! String) return null;
    final value = Uri.tryParse(url);
    if (value == null ||
        value.scheme != 'https' ||
        value.userInfo.isNotEmpty ||
        value.authority != provider.authority ||
        !value.path.startsWith('/api/inference/')) {
      return null;
    }
    return value;
  }

  Future<Uint8List> loadImage(Json part) async {
    if (!ready) throw const FormatException();
    final direct = mediaUri(part['url']);
    final path = part['imagePath'];
    if (direct == null && (path is! String || path.isEmpty)) {
      throw const FormatException();
    }
    final url =
        direct ??
        provider.replace(
          scheme: 'https',
          path: '${provider.path}/images',
          queryParameters: {'path': path},
        );
    final bytes = await widget.home.api.providerBytes(
      provider,
      url,
      limit: 8388608,
      imageTicket: direct == null ? session['sessionToken'] : null,
    );
    if (bytes.isEmpty || bytes.length > 8388608) throw const FormatException();
    return Uint8List.fromList(bytes);
  }

  Future<void> saveToDrive(BuildContext c, Uint8List bytes, String name) async {
    final api = widget.home.api, connection = ucx, thread = current;
    bool valid() =>
        mounted && c.mounted && ready && connection == ucx && thread == current;
    final store = StorageSources(
      api,
      widget.wallet.project,
      widget.wallet.title,
      false,
    );
    final folder = await _pickStorageFile(c, store, folder: true);
    if (folder == null || !valid() || !c.mounted || !_validPath(folder)) return;
    final key = store.scope(folder);
    final file = await _input(c, 'Save to Drives', 'File name', initial: name);
    if (file == null || !valid() || !c.mounted) return;
    if (!_validName(file) ||
        file.trim() != file ||
        file.contains(RegExp(r'[\r\n\\]'))) {
      notice(c, 'Choose a valid file name.');
      return;
    }
    final target = '$folder/$file';
    if (!await confirm(
          c,
          'Save a copy?',
          'From ${widget.wallet.title} · ${widget.wallet.provider}\nTo ${store.label(folder)} · $target\n${bytes.length} bytes. Existing files will not be overwritten.',
        ) ||
        !valid()) {
      return;
    }
    try {
      final scope = key.isEmpty ? null : key;
      final fresh = await api.request(
        'files/retrieve',
        project: scope,
        query: {'id': folder, 'includePermissions': 'true'},
      );
      if (!valid()) return;
      if (fresh['id'] != folder ||
          !_edits(fresh) ||
          fresh['status']?['type'] != 'DIRECTORY') {
        throw const FormatException();
      }
      await _uploadInput(api, scope, target, XFile.fromData(bytes, name: file));
      if (c.mounted && valid()) {
        notice(c, 'Saved $file to ${store.label(folder)}.');
      }
    } catch (_) {
      if (c.mounted && valid()) {
        notice(c, 'Save not confirmed. Check the destination before retrying.');
      }
    }
  }

  void gallery(Json initial) {
    final images = [
      for (final m in ucx.messages)
        for (final p in rows(m['parts']))
          if (p['kind'] == 'image') p,
    ];
    final index = images.indexOf(initial);
    if (index < 0) return;
    final pages = PageController(initialPage: index);
    final thread = current, connection = ucx, account = widget.home.api;
    final cache = <int, Future<Uint8List>>{};
    bool valid(int i) =>
        mounted &&
        ready &&
        current == thread &&
        ucx == connection &&
        widget.home.api == account &&
        containsPart(images[i]) &&
        images[i]['status'] != 'missing';
    Future<Uint8List> display(int i) async {
      if (!valid(i)) throw const FormatException();
      final bytes = await cache.putIfAbsent(i, () => loadImage(images[i]));
      if (!valid(i)) throw const FormatException();
      return bytes;
    }

    showDialog<void>(
      context: context,
      builder: (c) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(title: Text('Images · ${images.length}')),
          body: PageView.builder(
            controller: pages,
            itemCount: images.length,
            onPageChanged: (page) =>
                cache.removeWhere((i, _) => (i - page).abs() > 1),
            itemBuilder: (_, i) => FutureBuilder<Uint8List>(
              future: display(i),
              builder: (_, snapshot) => snapshot.hasError
                  ? const Center(
                      child: Text('Image unavailable or larger than 8 MiB.'),
                    )
                  : !snapshot.hasData
                  ? const Center(child: CircularProgressIndicator())
                  : InteractiveViewer(
                      maxScale: 8,
                      child: Center(
                        child: Image.memory(
                          snapshot.data!,
                          cacheWidth: 1600,
                          errorBuilder: (_, _, _) =>
                              const Text('Unsupported image.'),
                        ),
                      ),
                    ),
            ),
          ),
          bottomNavigationBar: SafeArea(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                IconButton(
                  tooltip: 'Previous',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => pages.previousPage(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOut,
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Use image',
                  icon: const Icon(Icons.more_horiz),
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'export',
                      child: Text('Save or share image'),
                    ),
                    const PopupMenuItem(
                      value: 'drive',
                      child: Text('Save to Drives'),
                    ),
                    if (!loading &&
                        attachments.isEmpty &&
                        (data['imageEditModel'] ?? '') != '')
                      const PopupMenuItem(
                        value: 'edit',
                        child: Text('Edit in a new prompt'),
                      ),
                  ],
                  onSelected: (choice) async {
                    final i = pages.page?.round() ?? index;
                    final editModel = data['imageEditModel'];
                    try {
                      if (!valid(i)) throw const FormatException();
                      final bytes = await display(i);
                      final ext = switch (lookupMimeType(
                        '',
                        headerBytes: bytes,
                      )) {
                        'image/png' => 'png',
                        'image/jpeg' => 'jpg',
                        'image/gif' => 'gif',
                        'image/webp' => 'webp',
                        _ => throw const FormatException(),
                      };
                      if (!c.mounted || !valid(i) || pages.page?.round() != i) {
                        return;
                      }
                      final name = 'image.$ext';
                      if (choice == 'drive') {
                        await saveToDrive(c, bytes, name);
                      } else if (choice == 'edit') {
                        if (loading ||
                            attachments.isNotEmpty ||
                            (editModel ?? '') == '' ||
                            editModel != data['imageEditModel']) {
                          notice(
                            c,
                            'Review the model and attachments before editing.',
                          );
                          return;
                        }
                        Navigator.pop(c);
                        await attach(
                          sourceValid: () => valid(i),
                          file: XFile.fromData(
                            bytes,
                            path: name,
                            length: bytes.length,
                          ),
                        );
                        if (mounted &&
                            ready &&
                            thread == current &&
                            connection == ucx &&
                            attachments.isNotEmpty) {
                          await action('Image prompt');
                        }
                      } else {
                        await _exportBytes(c, bytes, name);
                      }
                    } catch (_) {
                      if (c.mounted) {
                        notice(
                          c,
                          'Image expired, changed or unavailable. Reopen the gallery.',
                        );
                      }
                    }
                  },
                ),
                IconButton(
                  tooltip: 'Next',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () => pages.nextPage(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOut,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(pages.dispose);
  }

  Widget partCard(Json part) {
    if (part['kind'] == 'unavailable') {
      return const ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.info_outline),
        title: Text('Part of this reply cannot be displayed'),
        subtitle: Text(
          'The provider returned an incomplete or unsupported item.',
        ),
      );
    }
    final tool = (part['toolName'] ?? '') != '' || part['kind'] == 'tool';
    final uri = mediaUri(part['url']);
    final transcript = part['transcriptionFormat'] == 'text'
        ? null
        : mediaUri(part['transcriptUrl']);
    return ExpansionTile(
      key: ObjectKey(part),
      tilePadding: EdgeInsets.zero,
      title: Text(
        _describe([
          if ((part['fileName'] ?? '') != '')
            part['fileName']
          else if ((part['toolName'] ?? '') != '')
            part['toolName']
          else
            part['kind'],
          part['status'],
        ]),
      ),
      children: [
        if (tool) ...[
          Text(
            '${widget.wallet.provider} · Provider tool · No MCP access',
            style: small,
          ),
          for (final e in providerTrace(part).entries) ...[
            Text(e.key, style: strong),
            SelectableText(
              sensitiveSetting.hasMatch(e.value)
                  ? 'Private content hidden'
                  : e.value,
            ),
          ],
        ] else
          for (final key in [
            'summary',
            'prompt',
            'revisedPrompt',
            'filePath',
            'command',
            'body',
            'text',
            'output',
            'error',
            'modelName',
            'audioMilliseconds',
          ])
            if ((part[key] ?? '') != '') ...[
              Text(key, style: strong),
              SelectableText(
                '${part[key]}'.length <= 8192
                    ? '${part[key]}'
                    : '${'${part[key]}'.substring(0, 8192)}… (preview truncated)',
              ),
            ],
        if (ready && part['kind'] == 'image')
          OutlinedButton.icon(
            onPressed: () => gallery(part),
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('View images'),
          ),
        if (ready && part['kind'] == 'transcript') ...[
          if (uri == null)
            const Text('Transcript unavailable. Reconnect to check the file.')
          else ...[
            OutlinedButton.icon(
              onPressed: () => handleTranscript(part, uri, preview: true),
              icon: const Icon(Icons.article_outlined),
              label: const Text('View transcript'),
            ),
            OutlinedButton.icon(
              onPressed: () => handleTranscript(part, uri),
              icon: const Icon(Icons.download),
              label: const Text('Save transcript text'),
            ),
            OutlinedButton.icon(
              onPressed: () => handleTranscript(part, uri, drive: true),
              icon: const Icon(Icons.drive_file_move_outlined),
              label: const Text('Save text to Drives'),
            ),
          ],
          if (transcript != null) ...[
            OutlinedButton.icon(
              onPressed: () =>
                  handleTranscript(part, transcript, structured: true),
              icon: const Icon(Icons.download),
              label: const Text('Save transcript JSON'),
            ),
            OutlinedButton.icon(
              onPressed: () => handleTranscript(
                part,
                transcript,
                drive: true,
                structured: true,
              ),
              icon: const Icon(Icons.drive_file_move_outlined),
              label: const Text('Save JSON to Drives'),
            ),
          ],
        ] else if (ready && uri != null)
          OutlinedButton.icon(
            onPressed: () => openWeb(uri.toString()),
            icon: const Icon(Icons.download),
            label: const Text('Open file'),
          ),
        if (ready && !loading && canTranscribe(part))
          Wrap(
            spacing: 6,
            children: [
              for (final e in formatsFor(part).entries)
                OutlinedButton(
                  onPressed: () => requestTranscript(part, e.key, e.value),
                  child: Text(e.value),
                ),
            ],
          ),
      ],
    );
  }
}
