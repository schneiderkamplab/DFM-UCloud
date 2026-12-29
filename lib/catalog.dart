part of 'main.dart';

extension _Catalog on _HomeState {
  Widget catalog() {
    final scope = project, memory = viewMemory;
    const tabs = ['Discover', 'Favorites', 'My apps', 'Repositories'];
    return StatefulBuilder(
      builder: (c, change) {
        final tab = memory.catalogTab, q = memory.catalogQuery;
        final category = tab == 0 ? memory.catalogCategory : null;
        Future<List<Json>> load() async {
          if (category != null) {
            final reply = await api.request(
              'hpc/apps/retrieveCategory',
              project: scope,
              query: {'id': '${category['metadata']['id']}'},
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
                project: scope,
              ))['items'],
            );
          }
          if (tab == 0 && q.isNotEmpty) return catalogMatches(api, scope, q);
          final landing = await api.request(
            'hpc/apps/retrieveLandingPage',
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
          key: ValueKey((tab, q, category)),
          actions: (reload) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Subtabs(
                tabs,
                tab,
                (i) => change(() => memory.catalogTab = i),
                short: const ['Discover', 'Favorites', 'My apps', 'Repos'],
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
              final status = (await api.request(
                'jobs/stacks/retrieve',
                project: scope,
                query: {'id': id},
              ))['status'];
              if (!mounted || scope != project) return;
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
                  for (final job in rows(status?['jobs']))
                    _action(_specName(job), Icons.work_outline, () {
                      Navigator.pop(context);
                      openRun(scope, title, job, connectionsFor(job));
                    }),
                ],
              );
            } catch (e) {
              if (mounted) notice(context, message(e));
            }
          },
        );
      },
    );
  }
}

extension _CatalogBrowse on _HomeState {
  Future<void> chooseGroup(BuildContext c, Json group, String? scope) async {
    try {
      final resolved = await api.request(
        'hpc/apps/retrieveGroups',
        project: scope,
        query: {'id': '${group['metadata']['id']}'},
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

  void images(Json item, {String? repository}) {
    final scope = project;
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (c) => Scaffold(
          appBar: AppBar(title: Text(repository ?? _specName(item))),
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
                    : _details(c, _specName(v), {
                        'Repository': v['repository'],
                        'Tag': v['tag'],
                        'Digest': v['digest'],
                        'Media type': v['mediaType'],
                        'Layers': rows(v['layers']).length,
                      }),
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
