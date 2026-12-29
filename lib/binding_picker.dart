part of 'main.dart';

bool _availableBinding(Json resource, String type, String provider) {
  if (_provider(resource) != provider || resource['id'] is! String) {
    return false;
  }
  final status = resource['status'];
  if (networkParameter(type)) {
    return status is Json &&
        status['reclaimState'] != 'reclaiming' &&
        _edits(resource);
  }
  if (type == 'peer') return status?['state'] == 'RUNNING';
  return status?['state'] == 'READY' &&
      (type == 'license_server' ||
          status?['boundTo'] is List && _bindings(resource).isEmpty);
}

extension _BindingPicker on _ConfigurationState {
  Future<void> chooseBinding(Json item, String type, String label) async {
    final api = widget.api, scope = widget.project;
    final String provider = widget.product['category']['provider'];
    final endpoint = JobOptions.bindings[type]!;
    final draft = data;
    final account = api.user;
    bool valid() =>
        mounted &&
        widget.api == api &&
        widget.project == scope &&
        !api.closed &&
        account == api.user &&
        data == draft &&
        widget.product['category']['provider'] == provider;
    final peer = type == 'peer';
    final selected = await Navigator.push<Json>(
      context,
      MaterialPageRoute(
        builder: (page) => Scaffold(
          appBar: AppBar(title: Text(label)),
          body: SafeArea(
            child: _Directory(
              label,
              () async {
                final resources = await api.list(
                  '$endpoint/browse',
                  project: scope,
                  query: {
                    if (!networkParameter(type))
                      'filterState': peer ? 'RUNNING' : 'READY',
                    'includeOthers': 'true',
                    'includeProduct': 'true',
                  },
                );
                return resources
                    .where((r) => _availableBinding(r, type, provider))
                    .toList();
              },
              (r) => _describe([
                r['id'],
                _specName(r),
                r['status']?['ipAddress'],
                r['specification']?['domain'],
              ]),
              (r, _) => _entry(
                peer ? Icons.terminal : Icons.link,
                r['status']?['ipAddress'] ??
                    r['specification']?['domain'] ??
                    _specName(r),
                _describe([
                  provider,
                  r['id'],
                  r['specification']?['product']?['id'],
                ]),
                open: () => Navigator.pop(page, r),
              ),
              actions: (reload) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${widget.workspace} · $provider', style: strong),
                  if (draft.creationNotice.isNotEmpty)
                    SettingNotice(draft.creationNotice),
                  Wrap(
                    spacing: 6,
                    children: [
                      _action('Refresh', Icons.refresh, reload),
                      if (!peer && widget.storage?.agent != true)
                        _action('Create resource', Icons.add, () async {
                          try {
                            final spec = await _resourceSpec(
                              page,
                              api,
                              scope,
                              widget.workspace,
                              endpoint,
                              provider: provider,
                            );
                            if (!page.mounted || spec == null || api.closed) {
                              return;
                            }
                            if (!await confirm(
                                  page,
                                  'Create resource in ${widget.workspace}?',
                                  '${spec.summary}\nThis resource will remain even if you discard the job.',
                                  options: spec.accessOptions,
                                ) ||
                                !page.mounted ||
                                api.closed) {
                              return;
                            }
                            try {
                              await spec.create(() => page.mounted && valid());
                            } finally {
                              if (valid() && spec.createdId != null) {
                                updateBinding(
                                  () => draft.createdResources.add(
                                    '$label #${spec.createdId} ($provider)',
                                  ),
                                );
                              }
                              if (page.mounted && valid()) reload();
                            }
                          } catch (e) {
                            if (page.mounted) notice(page, message(e));
                          }
                        }),
                    ],
                  ),
                ],
              ),
              empty:
                  'No compatible resources ready. Refresh after provisioning.',
            ),
          ),
        ),
      ),
    );
    if (!mounted || !valid() || selected == null) return;
    if (networkParameter(type)) {
      final choice = selected['specification']?['type'] == 'infiniband'
          ? ''
          : await _reservedChoice(context, api, scope, selected['id']);
      if (!mounted || choice == null) return;
      item.remove('ips');
      if (choice.isNotEmpty) item['ips'] = [choice];
    }
    if (peer) {
      final hostname = await _input(
        context,
        'Peer job',
        'Hostname',
        initial: item['hostname'] ?? '',
      );
      if (!mounted || hostname == null) return;
      item['hostname'] = hostname;
    }
    if (!valid()) return;
    updateBinding(() => item[peer ? 'jobId' : 'id'] = selected['id']);
  }
}

Future<void> _validateBindings(
  Cloud api,
  String? scope,
  JobOptions options,
  Json product,
  Json values,
) async {
  final defs = options.fields(product);
  for (final entry in values.entries) {
    final type = defs[entry.key]?['type'], endpoint = JobOptions.bindings[type];
    if (endpoint == null) continue;
    final id = entry.value[type == 'peer' ? 'jobId' : 'id'];
    final fresh = await api.request(
      '$endpoint/retrieve',
      project: scope,
      query: {'id': id, 'includeProduct': 'true'},
    );
    if (networkParameter(type) && entry.value['ips'] != null) {
      final selected = List<String>.from(entry.value['ips']);
      final assigned = await _reservations(api, scope, id);
      if (selected.length != 1 ||
          !assigned.any(
            (v) => _edits(v) && v['status']?['ipAddress'] == selected.single,
          )) {
        throw Problem('Reserved address unavailable. Select it again.');
      }
    }
    if (fresh['id'] != id ||
        !_availableBinding(fresh, type, product['category']['provider'])) {
      throw Problem(
        '${JobOptions.label(defs[entry.key]!)} unavailable on this provider. Select a different resource.',
      );
    }
  }
}
