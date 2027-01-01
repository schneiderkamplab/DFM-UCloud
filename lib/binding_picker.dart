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

Future<bool> _publicBindingFree(
  Cloud api,
  String? scope,
  String provider,
  Json item,
) async {
  final type = publicBinding(item['type']);
  final id = item['id'];
  if (type == null || id is! String || id.trim().isEmpty || provider.isEmpty) {
    return false;
  }
  final resource = await api.request(
    '${JobOptions.bindings[type]}/retrieve',
    project: scope,
    query: {'id': id, 'includeProduct': 'true'},
  );
  final owner = resource['owner'];
  return resource['id'] == id &&
      !(owner is Map &&
          owner.containsKey('project') &&
          owner['project'] != scope) &&
      _availableBinding(resource, type, provider);
}

Future<CloneDraft> _cloneWithBindings(
  Cloud api,
  String? scope,
  Json source,
) async {
  final draft = CloneDraft.from(source, checkNetworkLater: true);
  final provider = draft.spec['product']?['provider'] as String? ?? '';
  Future<bool> keep(Json value, String label) async {
    if (publicBinding(value['type']) == null) return true;
    try {
      if (await _publicBindingFree(api, scope, provider, value)) return true;
      draft.omitted.add('$label (unavailable)');
    } catch (_) {
      draft.omitted.add('$label (could not verify availability)');
    }
    return false;
  }

  for (final entry in draft.parameters.entries.toList()) {
    if (entry.value is! Json) continue;
    if (!await keep(entry.value, entry.key)) {
      draft.parameters.remove(entry.key);
    } else if (entry.value['type'] == 'network_ip') {
      draft.parameters[entry.key] = {...entry.value as Json, 'type': 'network'};
    }
  }
  for (final item in draft.resources.toList()) {
    if (!await keep(
      item,
      item['type'] == 'ingress' ? 'Public link' : 'Public IP',
    )) {
      draft.resources.remove(item);
    }
  }
  return draft;
}

Future<void> _validateBindings(
  Cloud api,
  String? scope,
  JobOptions options,
  Json product,
  Json values,
) async {
  for (final item in options.resources) {
    final type = publicBinding(item['type']);
    if (type != null &&
        !await _publicBindingFree(
          api,
          scope,
          product['category']['provider'],
          item,
        )) {
      throw Problem(
        '${type == "ingress" ? "Public link" : "Public IP"} no longer available. Remove it or choose another resource.',
      );
    }
  }
  final defs = options.fields(product);
  for (final entry in values.entries) {
    final type = defs[entry.key]?['type'], endpoint = JobOptions.bindings[type];
    if (endpoint == null) continue;
    if (publicBinding(entry.value['type']) != null) {
      if (!await _publicBindingFree(
        api,
        scope,
        product['category']['provider'],
        entry.value,
      )) {
        throw Problem(
          '${JobOptions.label(defs[entry.key]!)} unavailable on this provider. Select a different resource.',
        );
      }
      continue;
    }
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
