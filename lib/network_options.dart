part of 'main.dart';

Future<List<Json>> _reservations(Cloud api, String? scope, String id) async =>
    (await api.list(
      'private-network-ips/browse',
      project: scope,
      query: const {'includeOthers': 'true'},
    )).where((e) => e['specification']?['network'] == id).toList();
Future<String?> _reservedChoice(
  BuildContext context,
  Cloud api,
  String? scope,
  String id,
) async {
  try {
    final entries = await _reservations(api, scope, id);
    if (!context.mounted || api.closed) return null;
    final ips = entries
        .where(_edits)
        .map((e) => e['status']?['ipAddress'])
        .whereType<String>()
        .toSet();
    if (ips.isEmpty) return '';
    return await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Network address'),
        children: [
          for (final ip in ['', ...ips])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, ip),
              child: Text(ip.isEmpty ? 'Automatic' : ip),
            ),
        ],
      ),
    );
  } catch (_) {
    if (!context.mounted) return null;
    return await confirm(
          context,
          'Use automatic addressing?',
          'Could not check the reserved addresses.',
        )
        ? ''
        : null;
  }
}

extension _NetworkOptions on _HomeState {
  void manageReservations(Json network) {
    final scope = project, id = network['id'] as String;
    final cidr = network['status']?['cidrBlock'];
    final title = _specName(network);
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (c) => Scaffold(
          appBar: AppBar(title: Text('Reserved addresses · $title')),
          body: SafeArea(
            child: _Directory(
              'addresses',
              () => _reservations(api, scope, id),
              (e) => _describe([e['id'], e['status']?['ipAddress']]),
              (e, reload) {
                final label =
                    e['status']?['ipAddress'] ??
                    e['specification']?['ipAddress'] ??
                    'Pending';
                return _entry(
                  Icons.lan_outlined,
                  label,
                  _describe([e['id'], e['owner']?['createdBy']]),
                  trailing: _actions(
                    [
                      if (scope != null && _administers(e)) 'Group access',
                      if (_edits(e)) 'Release address',
                    ],
                    (action) async {
                      if (project != scope || api.closed) return;
                      if (action == 'Group access') {
                        resourceAccess('private-network-ips', e, reload);
                        return;
                      }
                      if (await reviewed(
                        'Release address',
                        '$label · $title\nJobs using this address may lose connectivity.',
                        () async {
                          final fresh = await api.request(
                            'private-network-ips/retrieve',
                            project: scope,
                            query: {'id': e['id']},
                          );
                          if (!mounted ||
                              scope != project ||
                              fresh['id'] != e['id'] ||
                              fresh['specification']?['network'] != id ||
                              fresh['status']?['ipAddress'] !=
                                  e['status']?['ipAddress'] ||
                              !_edits(fresh)) {
                            throw Problem(
                              'Reservation changed. Refresh first.',
                            );
                          }
                          await api.removeResource(
                            'private-network-ips',
                            scope,
                            e['id'],
                          );
                        },
                      )) {
                        reload();
                      }
                    },
                  ),
                );
              },
              actions: (reload) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (cidr != null) Text(cidr, style: strong),
                  if (_edits(network))
                    _action(
                      'Reserve address',
                      Icons.add_circle_outline,
                      () async {
                        try {
                          if (project != scope) return;
                          final spec = await _resourceSpec(
                            c,
                            api,
                            scope,
                            this.title,
                            'private-network-ips',
                            provider: _provider(network),
                          );
                          if (spec == null || !c.mounted || scope != project) {
                            return;
                          }
                          final ip = await _input(
                            c,
                            'IP reservation',
                            'IPv4 address · blank for automatic',
                            allowEmpty: true,
                          );
                          if (ip == null || !c.mounted || scope != project) {
                            return;
                          }
                          if (ip.isNotEmpty) {
                            final n = Subnet.address(ip);
                            if (n == null ||
                                cidr != null &&
                                    Subnet.parse(cidr)?.contains(n) != true) {
                              throw Problem(
                                'Enter an IPv4 address in this subnet.',
                              );
                            }
                            spec.spec['ipAddress'] = ip;
                          }
                          spec.spec['network'] = id;
                          if (await reviewed(
                            'Reserve address',
                            '$title · ${spec.summary}',
                            () async {
                              final fresh = await api.request(
                                'private-networks/retrieve',
                                project: scope,
                                query: {'id': id},
                              );
                              if (!mounted ||
                                  project != scope ||
                                  fresh['id'] != id ||
                                  !_edits(fresh) ||
                                  fresh['status']?['cidrBlock'] != cidr) {
                                throw Problem(
                                  'Network changed. Refresh first.',
                                );
                              }
                              await spec.create(
                                () =>
                                    mounted &&
                                    scope == project &&
                                    api == spec._api,
                              );
                            },
                          )) {
                            reload();
                          }
                        } catch (e) {
                          if (c.mounted) notice(c, message(e));
                        }
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<String?> _chooseCidr(BuildContext context, Json support) {
  String value = '', error = '';
  return showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, update) => AlertDialog(
        title: const Text('Network range'),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final e in {
              'addressPools': 'Available',
              'excludedRanges': 'Unavailable',
            }.entries)
              if ((support[e.key] ?? []).isNotEmpty) ...[
                Text(e.value, style: strong),
                SelectableText(support[e.key].join('\n')),
              ],
            Text(
              'Prefix length · ${support["minPrefixLength"] ?? 0}–${support["maxPrefixLength"] ?? 32}',
            ),
            TextField(
              decoration: InputDecoration(
                labelText: 'CIDR · blank for automatic',
                errorText: error.isEmpty ? null : error,
                errorMaxLines: 3,
              ),
              onChanged: (v) => update(() {
                value = v.trim();
                error = Subnet.check(value, support) ?? '';
              }),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: error.isEmpty ? () => Navigator.pop(c, value) : null,
            child: const Text('Continue'),
          ),
        ],
      ),
    ),
  );
}
