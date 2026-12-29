part of 'main.dart';

extension _WorkspaceAi on _HomeState {
  Widget workspaceAi() {
    final scope = project, label = title, memory = viewMemory;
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
            throw Problem(
              'No available AI allocation in $label. Switch workspace or apply for resources.',
            );
          }
          final results = <Json>[];
          for (final w in wallets) {
            if (provider != null && w.provider != provider) continue;
            final reply = await api.request(
              chat
                  ? 'jobs/inference/retrievePlaygroundThreads'
                  : 'jobs/inference/retrieveModels',
              project: scope,
              query: {'providerId': w.provider},
            );
            if (!chat && reply['providerId'] != w.provider) {
              throw Problem('Unexpected provider.');
            }
            for (final row in rows(reply[chat ? 'threads' : 'models'])) {
              results.add({...row, 'wallet': w, 'server': reply['server']});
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
            (v['wallet'] as AiWallet).provider,
            v['capabilities'],
          ]),
          (v, reload) {
            final AiWallet w = v['wallet'];
            final name = v['name'], display = v['title'] ?? name ?? 'Untitled';
            final prices = v['pricePerMillion'];
            final capabilities = v['capabilities'] as List? ?? [];
            void open() => openPlayground(
              w,
              model: name,
              thread: v['id'],
              refresh: reload,
            );
            if (chat) {
              return _entry(
                Icons.chat_outlined,
                display,
                _describe([w.provider, _dateLabel(v['updatedAt'])]),
                open: open,
              );
            }
            return _entry(
              Icons.auto_awesome_outlined,
              display,
              _describe([
                w.provider,
                capabilities.join(', '),
                if (v['contextWindow'] != null) '${v['contextWindow']} tokens',
                if (prices != null)
                  '${prices['input']} in / ${prices['output']} out per million',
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
                      : '${prices['input']} / ${prices['output']}',
                  'API server': v['server'],
                  'Example request': jsonEncode({
                    'model': name,
                    'messages': [
                      {'role': 'user', 'content': 'Hello'},
                    ],
                  }),
                },
                actions: [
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
