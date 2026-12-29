part of 'main.dart';

String productRate(Json p) {
  final cat = p['category'];
  if (cat?['freeToUse'] == true) return 'Free';
  if (cat is! Json) return 'Price unavailable';
  final period = switch (cat['accountingFrequency']) {
    'PERIODIC_SECOND' => (1, 'per second'),
    'PERIODIC_MINUTE' => (60, 'per minute'),
    'PERIODIC_HOUR' => (3600, 'per hour'),
    'PERIODIC_DAY' => (86400, 'per day'),
    'ONCE' => (1, 'once'),
    _ => null,
  };
  if (period == null) return 'Price unavailable';
  final cost = estimatedCost(p, 1, period.$1);
  if (cost == null) return 'Price unavailable';
  final amount = Allocation.format(cost);
  if (cat['accountingModel'] == 'CAPACITY' &&
      cat['accountingFrequency'] == 'ONCE') {
    final unit = cat['accountingUnit'];
    final name = unit is Json ? unit[cost == 1 ? 'name' : 'namePlural'] : null;
    return '$amount ${name ?? AccountingScale.from(cat).label} of capacity';
  }
  return '${cost > 0 && amount == "0" ? cost : amount} ${AccountingScale.from(cat).label} ${period.$2}';
}

class ResourceQuote {
  final Json spec;
  final Json _pair;
  final String type;
  final String? scope;
  final Cloud _api;
  final String _account;
  String? createdId;
  bool _requested = false;
  ResourceQuote(Cloud api, this.scope, this.type, this.spec, Json pair)
    : _api = api,
      _account = api.user,
      _pair = jsonDecode(jsonEncode(pair));
  String get summary => _describe([
    spec['product']['id'],
    spec['product']['provider'],
    for (final e in spec.entries)
      if (e.key == 'firewall')
        'Open ports · ${_portsLabel(rows(e.value["openPorts"])).replaceAll("\n", ", ")}'
      else if (e.key != 'product')
        e.value,
    'Unit rate · ${productRate(_pair["product"])}',
    if (_pair['product']['category']['freeToUse'] != true)
      _pair['product']['category']['accountingModel'] == 'CAPACITY'
          ? 'Reserves capacity while allocated.'
          : 'May consume your allocation.',
  ]);
  Future<void> create(bool Function() valid) async {
    void check() {
      if (_api.closed || !valid() || _api.user != _account) {
        throw Problem('Workspace changed. Review the resource again.');
      }
    }

    check();
    final reply = await _api.request('$type/retrieveProducts', project: scope);
    check();
    final product = spec['product'];
    final fresh = rows(reply['productsByProvider']?[product['provider']])
        .where((p) {
          final v = p['product'];
          return v?['name'] == product['id'] &&
              v?['category']?['name'] == product['category'] &&
              v?['category']?['provider'] == product['provider'];
        })
        .singleOrNull;
    if (fresh == null ||
        !const DeepCollectionEquality().equals(
          _pair['support'],
          fresh['support'],
        ) ||
        !const DeepCollectionEquality().equals(
          _pair['product'],
          fresh['product'],
        )) {
      throw Problem(
        'Product, rate or permissions changed. Review the resource again.',
      );
    }
    final grants = Map.of(_choices);
    if (grants.isNotEmpty) {
      await _verifyGroups(grants);
      check();
    }
    if (_requested) {
      throw Problem(
        'Check the resource list before creating another resource.',
      );
    }
    _requested = true;
    final Json result;
    try {
      result = await _api.bulk(type, scope, spec);
    } catch (_) {
      throw Problem(
        'Creation unconfirmed. Check the resource list before trying again.',
      );
    }
    final id = result['id'];
    if (id is! String || id.trim().isEmpty) {
      throw Problem(
        'Creation unconfirmed. Check the resource list before trying again.',
      );
    }
    createdId = id;
    if (grants.isEmpty) return;
    try {
      check();
      final resource = await _api.request(
        '$type/retrieve',
        project: scope,
        query: {'id': id, 'includeOthers': 'true'},
      );
      check();
      if (resource['id'] != id ||
          resource['owner']?['project'] != scope ||
          !_administers(resource) ||
          !const DeepCollectionEquality().equals(
            resource['specification']?['product'],
            product,
          ) ||
          rows(resource['permissions']?['others'])
              .any((item) => grants.containsKey(item['entity']?['group']))) {
        throw const FormatException();
      }
      await _verifyGroups(grants);
      check();
      await _api.bulk('$type/updateAcl', scope, {
        'id': id,
        'deleted': [],
        'added': [
          for (final entry in grants.entries)
            {
              'entity': {
                'type': 'project_group',
                'projectId': scope,
                'group': entry.key,
              },
              'permissions': ['READ', if (entry.value.write) 'EDIT'],
            },
        ],
      });
    } catch (_) {
      throw Problem(
        'Resource created ($id). Group access could not be confirmed. Refresh and check its permissions before creating anything else.',
      );
    }
  }

  final _choices = <String, ({String name, bool write})>{};

  Future<Map<String, String>> _groups() async {
    final result = await _api.request(
      'projects/v2/retrieve',
      project: scope,
      query: {'id': scope!, 'includeGroups': 'true'},
    );
    if (result['id'] != scope || _api.closed || _account != _api.user) {
      throw Problem('Project changed. Review access again.');
    }
    return {
      for (final g in rows(result['status']?['groups']))
        if (g['specification']?['project'] == scope &&
            g['id'] is String &&
            g['id'] != '')
          g['id'] as String: _specName(g),
    };
  }

  Future<void> _verifyGroups(
    Map<String, ({String name, bool write})> grants,
  ) async {
    final groups = await _groups();
    if (grants.entries.any((e) => groups[e.key] != e.value.name)) {
      throw Problem('Groups changed. Review access again.');
    }
  }

  Widget? get accessOptions {
    if (scope == null ||
        !(const {
              'networkips',
              'private-networks',
              'ingresses',
              'licenses',
            }.contains(type) ||
            type == 'files/collections' &&
                _pair['support']?['collection']?['aclModifiable'] == true)) {
      return null;
    }
    return StatefulBuilder(
      builder: (context, change) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final v in _choices.values)
            Text('${v.name} · ${v.write ? "Read and write" : "Read only"}'),
          OutlinedButton.icon(
            icon: const Icon(Icons.group_add_outlined),
            label: Text(
              _choices.isEmpty ? 'Add group access' : 'Edit group access',
            ),
            onPressed: () async {
              final selected = Map.of(_choices);
              final lookup = _groups();
              final done = await showDialog<bool>(
                context: context,
                builder: (c) => StatefulBuilder(
                  builder: (c, update) => AlertDialog(
                    title: const Text('Group access after creation'),
                    scrollable: true,
                    content: SizedBox(
                      width: 360,
                      child: FutureBuilder<Map<String, String>>(
                        future: lookup,
                        builder: (c, s) {
                          if (s.hasError) {
                            return const Text(
                              'Unable to verify project groups. Close and try again.',
                            );
                          }
                          if (!s.hasData) {
                            return const LinearProgressIndicator();
                          }
                          if (s.data!.isEmpty) {
                            return const Text('No project groups available.');
                          }
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final entry in s.data!.entries)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(entry.value),
                                  subtitle: Text(
                                    switch (selected[entry.key]?.write) {
                                      true => 'Read and write',
                                      false => 'Read only',
                                      null => 'No new access',
                                    },
                                  ),
                                  trailing: _actions(
                                    [
                                      'Read only',
                                      'Read and write',
                                      'No new access',
                                    ],
                                    (op) => update(() {
                                      if (op == 'No new access') {
                                        selected.remove(entry.key);
                                      } else {
                                        selected[entry.key] = (
                                          name: entry.value,
                                          write: op == 'Read and write',
                                        );
                                      }
                                    }),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(c),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(c, true),
                        child: const Text('Review'),
                      ),
                    ],
                  ),
                ),
              );
              if (done == true && context.mounted) {
                change(() {
                  _choices
                    ..clear()
                    ..addAll(selected);
                });
              }
            },
          ),
        ],
      ),
    );
  }
}
