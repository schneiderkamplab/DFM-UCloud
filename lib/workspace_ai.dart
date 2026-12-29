part of 'main.dart';

class _NoAiAllowance extends Problem {
  _NoAiAllowance(super.text);
}

extension _WorkspaceAi on _HomeState {
  Widget workspaceAi() {
    final scope = project, label = title, memory = viewMemory;
    final source = api, user = api.user;
    bool active() =>
        mounted &&
        source == api &&
        source.user == user &&
        !source.closed &&
        project == scope;
    return StatefulBuilder(
      builder: (c, change) {
        final chat = memory.threads, provider = memory.aiProvider;
        Future<List<Json>> load() async {
          final catalog = InferenceCatalog(api);
          final wallets = await catalog.wallets({scope ?? personalId: label});
          if (catalog.partial) {
            throw Problem('Unable to verify AI access for $label.');
          }
          if (wallets.isEmpty) {
            throw _NoAiAllowance(
              scope == null || canManageMembers
                  ? 'No available AI allocation in $label. Choose another workspace or apply for resources.'
                  : 'No available AI allocation in $label. Choose another workspace or ask the project manager for access.',
            );
          }
          final results = <Json>[];
          final unavailable = <String>[];
          final seen = <String>{};
          for (final w in wallets) {
            if (!seen.add(w.provider)) continue;
            try {
              if (provider != null && w.provider != provider) continue;
              final reply = await api.request(
                chat
                    ? 'jobs/inference/retrievePlaygroundThreads'
                    : 'jobs/inference/retrieveModels',
                project: scope,
                query: {'providerId': w.provider},
              );
              if ((!chat || reply.containsKey('providerId')) &&
                  reply['providerId'] != w.provider) {
                throw Problem('Unexpected provider.');
              }
              final rowsHere = rows(reply[chat ? 'threads' : 'models']);
              final ids = <String>{};
              for (final row in rowsHere) {
                final key = row[chat ? 'id' : 'name'];
                if (key is! String || key.trim().isEmpty || !ids.add(key)) {
                  throw const FormatException();
                }
              }
              for (final row in rowsHere) {
                results.add({
                  ...row,
                  'wallet': w,
                  'server': reply['server'],
                  if (!chat) ...{'benchmarks': reply['benchmarks']},
                });
              }
            } catch (_) {
              unavailable.add(w.provider);
            }
          }
          if (!chat) {
            final peers = List<Json>.of(results);
            for (var i = 0; i < results.length; i++) {
              results[i] = {...results[i], 'peers': peers};
            }
          }
          if (provider != null && !seen.contains(provider)) {
            unavailable.add(provider);
          }
          for (final id in unavailable) {
            results.add({'unavailable': id});
          }
          if (chat && results.isNotEmpty) {
            final recent = await lastConversation(api, scope);
            final index = results.indexWhere(
              (v) =>
                  v['wallet'] != null &&
                  recent != null &&
                  (v['wallet'] as AiWallet).provider == recent.$1 &&
                  v['id'] == recent.$2,
            );
            if (index >= 0) {
              final latest = results.removeAt(index);
              results.insert(0, {...latest, 'recent': true});
            }
          }
          return results;
        }

        return _Directory(
          chat ? 'Workspace chats' : 'Models',
          load,
          (v) => _describe([
            v['name'],
            v['title'],
            v['unavailable'] ?? (v['wallet'] as AiWallet).provider,
            v['capabilities'],
            v['page']?['shortDescription'],
            v['page']?['datasheet']?['quantization'],
          ]),
          (v, reload) {
            if (v['unavailable'] case String inaccessible) {
              return _entry(
                Icons.cloud_off,
                '$inaccessible unavailable',
                'Open provider connections or retry. Other providers are unaffected.',
                open: () async {
                  if (!active()) return;
                  await _showConnections(context, source, scope, label, active);
                  if (active()) reload();
                },
                trailing: IconButton(
                  tooltip: 'Retry providers',
                  onPressed: reload,
                  icon: const Icon(Icons.refresh),
                ),
              );
            }
            final AiWallet w = v['wallet'];
            final name = v['name'], display = v['title'] ?? name ?? 'Untitled';
            final prices = v['pricePerMillion'];
            final capabilities = v['capabilities'] as List? ?? [];
            void open() {
              if (!active()) return;
              openPlayground(w, model: name, thread: v['id'], refresh: reload);
            }

            if (chat) {
              return _entry(
                Icons.chat_outlined,
                display,
                _describe([
                  w.provider,
                  if (v['recent'] == true) 'Last opened',
                  _dateLabel(v['updatedAt']),
                ]),
                open: open,
              );
            }
            Uri? endpoint;
            try {
              final base = modelBase(v['server']);
              if (base.scheme == 'https') endpoint = base;
            } catch (_) {}
            return _entry(
              Icons.auto_awesome_outlined,
              display,
              _describe([
                w.provider,
                capabilities.join(', '),
                if (v['contextWindow'] != null) '${v['contextWindow']} tokens',
                if (prices != null)
                  '${creditRate(prices['input'])} in / ${creditRate(prices['output'])} out per million',
              ]),
              open: () => _details(
                context,
                display,
                {
                  'Model': name,
                  'Provider': w.provider,
                  'Allowance': w.balance,
                  'Capabilities': capabilities.join(', '),
                  'Context window': v['contextWindow'],
                  'Input / output per million': prices == null
                      ? null
                      : '${creditRate(prices['input'])} / ${creditRate(prices['output'])}',
                  'API server': endpoint,
                  'Description':
                      v['page']?['shortDescription'] ?? v['description'],
                  'About': v['page']?['about']?['description'],
                  'Documentation': v['page']?['documentationUrl'],
                  for (final entry
                      in (v['page']?['datasheet'] as Json? ?? {}).entries)
                    'Model · ${entry.key}': entry.value,
                  for (final entry
                      in (v['page']?['benchmarkScores'] as Json? ?? {}).entries)
                    'Benchmark · ${entry.key}': _describe([
                      entry.value,
                      rows(v['benchmarks'])
                          .where((b) => b['id'] == entry.key)
                          .firstOrNull?['description'],
                    ]),
                  if (capabilities.any(
                    {'TextToImage', 'ImageToImage'}.contains,
                  ))
                    'Price per megapixel': creditRate(v['pricePerMegaPixel']),
                  if (capabilities.contains('SpeechToText'))
                    'Price per audio minute': creditRate(
                      v['pricePerAudioMinute'],
                    ),
                  for (final entry
                      in (v['pricePerVideoSecond'] as Json? ?? {}).entries)
                    'Price per video second · ${entry.key}': creditRate(
                      entry.value,
                    ),

                  'Cached input per million': creditRate(
                    prices?['cachedInput'],
                  ),
                  if (capabilities.contains('TextGeneration'))
                    ...inferenceExamples(endpoint, name),
                },
                actions: [
                  if (rows(v['peers']).length > 1)
                    _action('Compare models', Icons.compare_arrows, () {
                      Navigator.pop(context);
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => _ModelComparison(v)),
                      );
                    }),
                  if (capabilities.contains('TextGeneration'))
                    _action('Start workspace chat', Icons.chat_outlined, () {
                      Navigator.pop(context);
                      open();
                    }),
                ],
              ),
            );
          },
          key: ValueKey((chat, provider)),
          recovery: (error) => error is _NoAiAllowance
              ? OutlinedButton.icon(
                  onPressed: busy || starting
                      ? null
                      : () => switchWorkspace(() {}, keepSection: true),
                  icon: const Icon(Icons.swap_horiz),
                  label: const Text('Choose workspace'),
                )
              : null,
          actions: (_) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Subtabs(
                const ['Models', 'Workspace chat'],
                chat ? 1 : 0,
                (i) => change(() => memory.threads = i == 1),
              ),
              Wrap(
                spacing: 6,
                children: [
                  if (chat)
                    FilledButton.tonalIcon(
                      onPressed: () => change(() => memory.threads = false),
                      icon: const Icon(Icons.add),
                      label: const Text('Choose model for new chat'),
                    ),
                  OutlinedButton.icon(
                    onPressed: () => openChat(),
                    icon: const Icon(Icons.chat_outlined),
                    label: const Text('Personal Assistant'),
                  ),
                  if (provider != null)
                    InputChip(
                      label: Text(provider),
                      onDeleted: () => change(() => memory.aiProvider = null),
                    ),
                  if (scope == null || canManageMembers) grantButton(scope),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  '$label · Workspace chats use UCloud storage and AI allowance. Assistant history stays separate.',
                  style: small,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
