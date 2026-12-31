part of 'main.dart';

extension _Catalog on _HomeState {
  Widget catalog(bool custom) {
    final scope = project, memory = viewMemory;
    const tabs = ['Discover', 'Favorites', 'My apps', 'Repositories'];
    final visible = [0, 1, if (custom) 2, if (workspaceDetail.full) 3];
    return StatefulBuilder(
      builder: (c, change) {
        final tab = visible.contains(memory.catalogTab) ? memory.catalogTab : 0,
            q = memory.catalogQuery;
        final category = tab == 0 ? memory.catalogCategory : null;
        Future<List<Json>> load() async {
          if (category != null) {
            final reply = await api.request(
              'hpc/apps/retrieveCategory',
              project: scope,
              query: {
                ...memory.discovery,
                'id': '${category['metadata']['id']}',
              },
            );
            final groups = rows(reply['status']?['groups']);
            return groups
                .where(
                  (g) => _specName(g).toLowerCase().contains(q.toLowerCase()),
                )
                .toList();
          }
          if (tab == 3) {
            return api.list('containerRepositories/browse', project: scope);
          }
          if (tab == 2) {
            return api.list('hpc/apps/browseCustomGroups', project: scope);
          }
          if (tab == 1) {
            return rows(
              (await api.request(
                'hpc/apps/retrieveStars',
                query: memory.discovery,
                project: scope,
              ))['items'],
            );
          }
          if (tab == 0 && q.isNotEmpty) {
            return catalogMatches(api, scope, q, discovery: memory.discovery);
          }
          final landing = await api.request(
            'hpc/apps/retrieveLandingPage',
            query: memory.discovery,
            project: scope,
          );

          return {
            for (final app in [
              ...rows(landing['newApplications']),
              ...rows(landing['recentlyUpdated']),
            ])
              (app['metadata']?['name']): app,
          }.values.toList();
        }

        return _Directory(
          tabs[tab],
          load,
          (v) => _describe([
            v['metadata']?['title'],
            v['metadata']?['name'],
            _specName(v),
          ]),
          (item, reload) {
            final meta = item['metadata'];
            if (category != null) {
              return _entry(
                Icons.category_outlined,
                _specName(item),
                item['specification']?['description'] ?? '',
                open: () => chooseGroup(c, item, scope),
              );
            }
            if (tab == 3) {
              return _entry(
                Icons.inventory_2_outlined,
                _specName(item),
                _provider(item),
                open: () => images(item),
              );
            }
            if (tab == 2) {
              return _entry(
                Icons.apps,
                _specName(item),
                _describe([
                  _provider(item),
                  item['specification']?['description'],
                  item['status']?['state'],
                ]),
                trailing: _actions(
                  [
                    'New application in group',
                    if (item['owner']?['createdBy'] == api.user) 'Edit group',
                  ],
                  (v) => v == 'Edit group'
                      ? editGroup(reload, group: item)
                      : privateEditor(reload, group: item['id']),
                ),
                open: () => _details(context, _specName(item), {
                  'ID': item['id'],
                  'Provider': _provider(item),
                  'Created': _dateLabel(item['createdAt']),
                  'Description': item['specification']?['description'],
                  'Owner': item['owner']?['createdBy'],
                  'Permissions': item['permissions']?['myself']?.join(', '),
                }),
              );
            }
            final name = meta['name'],
                version = meta['version'],
                star = item['favorite'] == true || tab == 1;
            return _entry(
              Icons.apps,
              meta['title'] ?? name,
              '$name · $version',
              open: () => _details(
                context,
                meta['title'] ?? name,
                {
                  'Application': name,
                  'Description': meta['description'],
                  'Authors': meta['authors']?.join(', '),
                },
                actions: [
                  if (custom &&
                      name is String &&
                      name.startsWith('custom-') &&
                      version is String)
                    _action(
                      'Manage existing version',
                      Icons.settings_outlined,
                      () {
                        Navigator.pop(context);
                        privateEditor(
                          reload,
                          name: name,
                          version: version,
                          manage: true,
                        );
                      },
                    ),
                  if (custom && name is String && version is String)
                    _action(
                      name.startsWith('custom-')
                          ? 'New private version'
                          : 'Fork privately',
                      Icons.fork_right,
                      () {
                        Navigator.pop(context);
                        privateEditor(reload, name: name, version: version);
                      },
                    ),
                  for (final v in {version, ...?item['versions'] as List?})
                    _action('Configure $v', Icons.tune, () {
                      Navigator.pop(context);
                      startApp(application: '$name:$v');
                    }),
                ],
              ),
              trailing: IconButton(
                tooltip: star ? 'Remove favorite' : 'Add favorite',
                icon: Icon(star ? Icons.star : Icons.star_border),
                onPressed: () async {
                  if (await reviewed(
                    star ? 'Remove favorite' : 'Add favorite',
                    name,
                    () async {
                      await api.request(
                        'hpc/apps/toggleStar',
                        project: scope,
                        body: {'name': name},
                      );
                    },
                  )) {
                    reload();
                  }
                },
              ),
            );
          },
          key: ValueKey((
            tab,
            q,
            category,
            memory.discoveryMode,
            memory.discoveryProvider,
          )),
          actions: (reload) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Subtabs(
                [for (final i in visible) tabs[i]],
                visible.indexOf(tab),
                (i) => change(() => memory.catalogTab = visible[i]),
                short: [
                  'Discover',
                  'Favorites',
                  if (custom) 'My apps',
                  if (workspaceDetail.full) 'Repos',
                ],
              ),
              if (tab < 2)
                _action(
                  switch (memory.discoveryMode) {
                    'AVAILABLE' => 'Available to me',
                    'SELECTED' => 'Provider · ${memory.discoveryProvider}',
                    _ => 'All applications',
                  },
                  Icons.filter_alt_outlined,
                  () async {
                    final result = await showDialog<(String, String)>(
                      context: c,
                      builder: (d) => SimpleDialog(
                        title: const Text('Application visibility'),
                        children: [
                          for (final entry in {
                            'ALL': 'All applications',
                            'AVAILABLE': 'Available to me',
                          }.entries)
                            SimpleDialogOption(
                              onPressed: () =>
                                  Navigator.pop(d, (entry.key, '')),
                              child: Text(entry.value),
                            ),
                          FutureBuilder<Json>(
                            future: api.request(
                              'hpc/apps/retrieveLandingPage',
                              project: scope,
                            ),
                            builder: (_, snapshot) {
                              if (snapshot.hasError) {
                                return const ListTile(
                                  title: Text('Could not load providers'),
                                );
                              }
                              if (!snapshot.hasData) {
                                return const LinearProgressIndicator();
                              }
                              return Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (final provider
                                      in (snapshot.data?['availableProviders']
                                                  as List? ??
                                              [])
                                          .whereType<String>())
                                    SimpleDialogOption(
                                      onPressed: () => Navigator.pop(d, (
                                        'SELECTED',
                                        provider,
                                      )),
                                      child: Text('Provider · $provider'),
                                    ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    );
                    if (c.mounted && project == scope && result != null) {
                      change(() {
                        memory.discoveryMode = result.$1;
                        memory.discoveryProvider = result.$2;
                        memory.catalogCategory = null;
                      });
                    }
                  },
                ),
              if (tab == 2)
                Wrap(
                  spacing: 6,
                  children: [
                    _action(
                      'New group',
                      Icons.create_new_folder_outlined,
                      () => editGroup(reload),
                    ),
                    _action(
                      'New category',
                      Icons.category_outlined,
                      () => editGroup(reload, category: true),
                    ),
                  ],
                ),
              if (tab == 2)
                _action(
                  'Create private app',
                  Icons.add,
                  () => privateEditor(reload),
                ),
              if (tab == 3)
                _action(
                  'Create repository',
                  Icons.add,
                  () => createResource('containerRepositories', reload),
                ),
              if (tab == 0)
                Wrap(
                  spacing: 6,
                  children: [
                    _action(
                      category == null ? 'All categories' : _specName(category),
                      Icons.category_outlined,
                      () async {
                        final selected = await showDialog<Json>(
                          context: c,
                          builder: (d) => AlertDialog(
                            title: const Text('Category'),
                            content: SizedBox(
                              width: 460,
                              height: 380,
                              child: _Directory(
                                'categories',
                                () async => rows(
                                  (await api.request(
                                    'hpc/apps/retrieveLandingPage',
                                    query: memory.discovery,
                                    project: scope,
                                  ))['categories'],
                                ),
                                _specName,
                                (item, _) => ListTile(
                                  title: Text(_specName(item)),
                                  onTap: () => Navigator.pop(d, item),
                                ),
                                actions: (_) => ListTile(
                                  title: const Text('All categories'),
                                  onTap: () =>
                                      Navigator.pop(d, <String, dynamic>{}),
                                ),
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(d),
                                child: const Text('Cancel'),
                              ),
                            ],
                          ),
                        );
                        if (selected != null && c.mounted) {
                          change(() {
                            memory.catalogCategory = selected.isEmpty
                                ? null
                                : selected;
                            memory.catalogQuery = '';
                          });
                        }
                      },
                    ),
                    _action(
                      q.isEmpty
                          ? (category == null ? 'Search catalog' : 'Find group')
                          : q,
                      Icons.search,
                      () async {
                        final term = await _input(
                          c,
                          'Search catalog',
                          category == null
                              ? 'App name or name:version'
                              : 'Group name',
                          initial: q,
                          action: 'Search',
                        );
                        if (term != null && c.mounted) {
                          change(() => memory.catalogQuery = term);
                        }
                      },
                    ),
                    if (q.isNotEmpty)
                      IconButton(
                        tooltip: 'Clear search',
                        onPressed: () => change(() => memory.catalogQuery = ''),
                        icon: const Icon(Icons.close),
                      ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }

  Widget stacks() {
    final scope = project;
    return _Directory(
      'Stacks',
      () => api.list('jobs/stacks/browse', project: scope),
      (v) => '${v['type']} ${v['id']}',
      (v, reload) {
        final id = v['id'];
        return _entry(
          Icons.layers_outlined,
          v['type'] ?? 'Stack $id',
          _describe([id, _dateLabel(v['createdAt'])]),
          open: () async {
            try {
              final stack = await api.request(
                'jobs/stacks/retrieve',
                project: scope,
                query: {'id': id},
              );
              final status = stack['status'];
              final activeJobs = rows(status?['jobs'])
                  .where(
                    (job) =>
                        job['id'] is String &&
                        [
                          'IN_QUEUE',
                          'RUNNING',
                          'SUSPENDED',
                        ].contains(job['status']?['state']) &&
                        (job['owner'] is! Json ||
                            job['owner']['project'] == scope),
                  )
                  .toList();
              if (!mounted || scope != project || stack['id'] != id) return;
              await _details(
                context,
                'Stack $id',
                {
                  for (final e in const {
                    'licenses': 'Licenses',
                    'publicIps': 'IP addresses',
                    'publicLinks': 'Public links',
                    'networks': 'Networks',
                  }.entries)
                    e.value: rows(status?[e.key]).map(_specName).join(', '),
                  'Jobs': rows(status?['jobs']).length,
                },
                actions: [
                  if (scope != null && _administers(stack))
                    _action(
                      'Stack permissions',
                      Icons.group_outlined,
                      () async {
                        Navigator.pop(context);
                        if (scope == project) {
                          await resourceAccess('jobs/stacks', stack, reload);
                        }
                      },
                    ),
                  if (stackController(stack, scope) != null)
                    _action('Provider controls', Icons.tune, () async {
                      Navigator.pop(context);
                      await Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ProviderForm(
                            api: api,
                            scope: scope,
                            workspace: title,
                            name: 'Stack $id',
                            version: stack['type'] ?? 'Controller',
                            products: const [],
                            stack: stack,
                            changeAccess: (target) async {
                              if (mounted &&
                                  project == scope &&
                                  target['id'] == id) {
                                await resourceAccess(
                                  'jobs/stacks',
                                  target,
                                  reload,
                                );
                              }
                            },
                          ),
                        ),
                      );
                      if (mounted && project == scope) reload();
                    }),
                  if (activeJobs.isNotEmpty && !api.demo)
                    _action(
                      'Initialization progress',
                      Icons.monitor_heart_outlined,
                      () {
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                StackProgress(api, scope, activeJobs),
                          ),
                        );
                      },
                    ),
                  ...stackActions(stack, scope, reload),
                  for (final job in rows(status?['jobs']))
                    _action(
                      '${jobName(job)} · ${job["status"]?["state"] ?? "Unknown"}',
                      Icons.work_outline,
                      () {
                        Navigator.pop(context);
                        openRun(scope, title, job, connectionsFor(job));
                      },
                    ),
                ],
              );
            } catch (e) {
              if (mounted) notice(context, message(e));
            }
          },
        );
      },
      actions: (reload) => Wrap(
        spacing: 8,
        children: [
          _action('New stack', Icons.add, () => infrastructure(false)),
          _action('Refresh stacks', Icons.refresh, reload),
        ],
      ),
    );
  }
}

extension _CatalogBrowse on _HomeState {
  Future<void> chooseGroup(BuildContext c, Json group, String? scope) async {
    try {
      final resolved = await api.request(
        'hpc/apps/retrieveGroups',
        project: scope,
        query: {...viewMemory.discovery, 'id': '${group['metadata']['id']}'},
      );
      if (!c.mounted) return;
      final apps = rows(resolved['status']?['applications']);
      final chosen = await showDialog<String>(
        context: c,
        builder: (d) => SimpleDialog(
          title: Text(_specName(group)),
          children: [
            if (apps.isEmpty)
              const Padding(
                padding: EdgeInsets.all(14),
                child: Text('No applications available in this workspace.'),
              ),
            for (final app in apps)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(
                  d,
                  "${app['metadata']['name']}:${app['metadata']['version']}",
                ),
                child: Text(
                  _describe([
                    app['metadata']['title'],
                    app['metadata']['version'],
                  ]),
                ),
              ),
          ],
        ),
      );
      if (c.mounted && chosen != null && scope == project) {
        await startApp(application: chosen);
      }
    } catch (e) {
      if (c.mounted) notice(c, message(e));
    }
  }

  Future<void> registryHelp(
    BuildContext c,
    Json item,
    String? scope,
    String? image,
  ) async {
    final product = item['specification']['product'];
    try {
      final support = await api.request(
        'containerRepositories/retrieveProducts',
        project: scope,
      );
      if (!c.mounted || project != scope) return;
      final match = rows(support['productsByProvider']?[product['provider']])
          .where(
            (p) =>
                p['product']?['name'] == product['id'] &&
                p['product']?['category']?['name'] == product['category'],
          )
          .singleOrNull;
      final registry = match?['support']?['containerRepositories'];
      final host = registry?['server'];
      final ref = image ?? '${item["specification"]["name"]}/your-image:latest';
      if (registry?['enabled'] != true ||
          host is! String ||
          !RegExp(r'^[A-Za-z0-9][A-Za-z0-9.-]*(?::[0-9]{1,5})?$')
              .hasMatch(host) ||
          !RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_./:-]*$').hasMatch(ref)) {
        throw Problem('This provider has no usable registry address.');
      }
      await _details(c, 'Connect Docker', {
        'Workspace': title,
        'Provider': product['provider'],
        'Registry': host,
        'Access': 'In Access, create a registry service token with pull or push permissions as needed. Enter it only at the Docker password prompt.',
        'Sign in': 'docker login --username ucloud $host',
        'Pull': 'docker pull $host/$ref',
        if (_edits(item)) 'Push': 'docker push $host/$ref',
      });
    } catch (e) {
      if (c.mounted) notice(c, message(e));
    }
  }

  void images(Json item, {String? repository}) {
    final scope = project;
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (c) => Scaffold(
          appBar: AppBar(
            title: Text(repository ?? _specName(item)),
            actions: [
              IconButton(
                tooltip: 'Connect Docker',
                onPressed: () => registryHelp(
                  c,
                  item,
                  scope,
                  repository == null ? null : '$repository:latest',
                ),
                icon: const Icon(Icons.terminal),
              ),
            ],
          ),
          body: _Directory(
            'Container images',
            () => api.list(
              'containerRepositories/browseImages',
              project: scope,
              query: {'repositoryId': item['id'], 'repository': ?repository},
            ),
            _specName,
            (v, reload) {
              final image = v['kind'] == 'IMAGE';
              return _entry(
                Icons.layers_outlined,
                _specName(v),
                image
                    ? '${v['tagCount']} tags'
                    : _describe([v['tag'], '${v['sizeInBytes']} bytes']),
                open: () => image
                    ? images(item, repository: v['repository'])
                    : _details(
                        c,
                        _specName(v),
                        {
                          'Repository': v['repository'],
                          'Tag': v['tag'],
                          'Digest': v['digest'],
                          'Media type': v['mediaType'],
                          'Layers': rows(v['layers']).length,
                          for (final (i, layer) in rows(v['layers']).indexed)
                            'Layer ${i + 1}': _describe([
                              layer['digest'],
                              layer['mediaType'],
                              layer['sizeInBytes'],
                            ]),
                        },
                        actions: [
                          _action(
                            'Connect Docker',
                            Icons.terminal,
                            () => registryHelp(
                              c,
                              item,
                              scope,
                              '${v["repository"]}:${v["tag"]}',
                            ),
                          ),
                        ],
                      ),
                trailing: !image && _edits(item)
                    ? IconButton(
                        tooltip: 'Delete tag',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          if (scope == project &&
                              await reviewed(
                                'Delete tag',
                                _describe([
                                  _specName(item),
                                  v['repository'],
                                  v['tag'],
                                  v['digest'],
                                ]),
                                () async {
                                  await api.bulk(
                                    'containerRepositories/deleteImage',
                                    scope,
                                    {
                                      'repositoryId': item['id'],
                                      'repository': v['repository'],
                                      'tag': v['tag'],
                                    },
                                  );
                                },
                              )) {
                            reload();
                          }
                        },
                      )
                    : null,
              );
            },
          ),
        ),
      ),
    );
  }
}
