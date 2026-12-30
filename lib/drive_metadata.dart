part of 'main.dart';

extension _DriveMetadata on _DrivesState {
  Future<void> sensitivity(String path) async {
    try {
      final templates = await api.list(
        'files/metadataTemplates/browse',
        project: scope,
        query: const {'filterName': 'sensitivity'},
      );
      final id = templates.singleWhere(
        (t) =>
            t['specification']?['name']?.toString().toLowerCase() ==
            'sensitivity',
      )['id'];
      if (id is! String || id.isEmpty) throw const FormatException();
      Future<Json?> read() async {
        final file = await api.request(
          'files/retrieve',
          project: scope,
          query: {
            'id': path,
            'includeMetadata': 'true',
            'includePermissions': 'true',
          },
        );
        if (file['id'] != path ||
            file['specification']?['product']?['provider'] != 'ucloud' ||
            !_edits(file) ||
            !active) {
          throw Problem('Permission or provider changed.');
        }
        final data = file['status']?['metadata']?['metadata'];
        if (data is! Json) throw Problem('Cannot verify metadata.');
        final entries = rows(data[id]);
        if (entries.any(
          (e) => e['status']?['approval']?['type'] == 'pending',
        )) {
          throw Problem('A change is already pending.');
        }
        return entries
            .where(
              (e) => [
                'approved',
                'not_required',
              ].contains(e['status']?['approval']?['type']),
            )
            .firstOrNull;
      }

      final current = await read();
      if (!mounted || !active) return;
      final previous =
          current?['specification']?['document']?['sensitivity'] ?? 'INHERIT';
      final next = await showDialog<String>(
        context: context,
        builder: (c) => SimpleDialog(
          title: const Text('File sensitivity'),
          children: [
            for (final e in const {
              'INHERIT': 'Inherit from parent',
              'PRIVATE': 'Private',
              'CONFIDENTIAL': 'Confidential',
              'SENSITIVE': 'Sensitive',
            }.entries)
              ListTile(
                title: Text(e.value),
                selected: previous == e.key,
                trailing: previous == e.key ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(c, e.key),
              ),
          ],
        ),
      );
      if (next == null || next == previous || !mounted || !active) return;
      final reason = await _input(
        context,
        'Change sensitivity',
        'Reason for change',
        lines: 3,
      );
      if (reason == null || !active) return;
      await run(
        'Change sensitivity',
        '$path\n$previous → $next\n$reason',
        () async {
          final fresh = await read();
          if (!const DeepCollectionEquality().equals(current, fresh) ||
              !active) {
            throw Problem('Metadata changed. Reload the folder.');
          }
          if (next == 'INHERIT') {
            await api.removeMetadata(scope, current!['id'], reason);
          } else {
            await api.bulk('files/metadata', scope, {
              'fileId': path,
              'metadata': {
                'document': {'sensitivity': next},
                'version': '1.0.0',
                'changeLog': reason,
                'templateId': id,
              },
            });
          }
        },
      );
    } catch (e) {
      if (mounted) notice(context, message(e));
    }
  }

  Future<void> syncStatus(String provider) async {
    try {
      final storage = StorageSources(api, null, home.title, true);
      await storage.read('', details: true);
      final drives = (storage.listings[''] ?? {}).values.where(
        (d) => storage.provider(d) == provider,
      );
      final drive =
          drives
              .where((d) => d['status']?['preferredDrive'] == true)
              .firstOrNull ??
          drives
              .where(
                (d) => [
                  'Home',
                  'Member files: ${api.user}',
                ].contains(d['specification']?['title']),
              )
              .firstOrNull;
      if (drive == null || !active) throw const FormatException();
      Future<String> read(String file) async => decodeDocument(
        await api.fileBytes(
          null,
          '/${drive["id"]}/Syncthing/$file.txt',
          limit: 512,
        ),
      ).trim();
      final id = await read('job_id');
      if (!RegExp(r'^\d+$').hasMatch(id)) throw const FormatException();
      Future<Json> verifiedJob() async {
        if (!active || scope != null || await read('job_id') != id) {
          throw Problem('Synchronization server changed.');
        }
        final job = await api.request('jobs/retrieve', query: {'id': id});
        final spec = job['specification'];
        if (job['id'] != id ||
            job['owner']?['createdBy'] != api.user ||
            job['owner']?['project'] != null ||
            spec?['product']?['provider'] != provider ||
            spec?['product']?['id'] != 'syncthing') {
          throw const FormatException();
        }
        return job;
      }

      final job = await verifiedJob();
      final device = await read('ucloud_device_id');
      if (!RegExp(r'^[A-Z2-7]{7}(-[A-Z2-7]{7}){7}$').hasMatch(device)) {
        throw const FormatException();
      }
      if (!mounted || !active) return;
      await _details(
        context,
        'Syncthing · $provider',
        {
          'Job': '#$id',
          'Status': job['status']?['state'],
          'Server device ID': device,
          'Connect': 'Add this server ID in Syncthing on your device, then register your device ID here and accept the folder invitations.',
        },
        actions: [
          if (job['status']?['state'] == 'RUNNING')
            _action('Live sync status', Icons.sync, () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => SyncMonitor(
                    api: api,
                    jobId: id,
                    provider: provider,
                    valid: () => mounted && active && scope == null,
                    verify: verifiedJob,
                  ),
                ),
              );
            }),
          if (home.workspaceDetail.full)
            _action('Restart server', Icons.restart_alt, () async {
              await run(
                'Restart synchronization',
                'My workspace · $provider · #$id\nSync will pause during restart. Running the service may incur charges.',
                () async {
                  final latest = await verifiedJob();
                  if (!active ||
                      latest['status']?['state'] != job['status']?['state']) {
                    throw Problem('Server state changed. Reopen status.');
                  }
                  await api.request(
                    'iapps/syncthing/restart',
                    body: {'provider': provider, 'productId': 'syncthing'},
                  );
                },
              );
            }),
        ],
      );
    } catch (_) {
      if (mounted) {
        notice(
          context,
          'No verified server ID. Check that Syncthing is configured and the home drive is available.',
        );
      }
    }
  }
}
