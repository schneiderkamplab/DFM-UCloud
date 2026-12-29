part of 'main.dart';

extension _ProviderTables on _ProviderFormState {
  Widget tableControl(UcxNode node, bool enabled) {
    final props = node.props;
    final key = '${props["stateKey"] ?? props["tableId"] ?? node.path}';
    if (node.kind == 'table_filter') {
      return TextFormField(
        key: ValueKey(key),
        initialValue: filters[key],
        decoration: InputDecoration(
          labelText: props['placeholder'] ?? 'Filter',
          prefixIcon: const Icon(Icons.search),
        ),
        onChanged: (v) => filterTable(key, v),
      );
    }
    final target = node.kind == 'table_count'
        ? session.root?.tree
              .where(
                (n) =>
                    n.kind == 'resource_table' &&
                    (n.props['stateKey'] ?? n.props['tableId']) == key,
              )
              .firstOrNull
        : node;
    final id = target?.props['tableId'];
    final table = session.tables[id];
    final basic = node.kind == 'table';
    final raw = basic ? rows(session.model[node.path]) : <Json>[];
    final columns = <String, String>{
      for (final opt in rows(props['columns']))
        if (opt['key'] is String) opt['key']: '${opt["value"] ?? opt["key"]}',
    };
    if (columns.isEmpty && raw.isNotEmpty) {
      for (final k in raw.first.keys) {
        columns[k] = k;
      }
    }
    final labels = basic
        ? columns.values.toList()
        : table?.labels ?? const <String>[];
    final query = filters[key]?.trim().toLowerCase() ?? '';
    final items =
        (basic
                ? raw.indexed.map(
                    (e) => UcxRow('${e.$1}#', '', [
                      for (final k in columns.keys) '${e.$2[k] ?? ""}',
                    ]),
                  )
                : table?.rows.values ?? <UcxRow>[])
            .where(
              (r) =>
                  query.isEmpty ||
                  [
                    r.group,
                    ...r.cells,
                  ].any((c) => c.toLowerCase().contains(query)),
            )
            .toList();
    if (node.kind == 'table_count') {
      return Text('${props["title"] ?? "Rows"} · ${items.length}');
    }
    final definitions = {
      for (final d in rows(props['actions'])) d['id']: d['label'] ?? d['id'],
    };
    Widget command(Json definition, {String? group}) {
      final name = definition['label'] ?? definition['id'];
      return OutlinedButton(
        onPressed: enabled && definition['id'] is String
            ? () => action(
                node,
                null,
                event: 'action',
                description: group == null ? '$name' : '$name · $group',
                payload: {
                  'actionId': definition['id'],
                  'tableId': id,
                  'stateKey': key,
                  'group': ?group,
                },
              )
            : null,
        child: Text('$name'),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (items.isEmpty) Text(props['emptyMessage'] ?? 'No matching rows'),
        if (items.isNotEmpty)
          SizedBox(
            height: math.min(380.0, items.length * 140.0),
            child: ListView.builder(
              primary: false,
              itemCount: items.length,
              itemBuilder: (_, index) {
                final row = items[index];
                final active = enabled && !row.busy && node.id.isNotEmpty;
                final info = {
                  'tableId': id,
                  'stateKey': key,
                  'rowKey': row.key,
                };
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (row.group.isNotEmpty &&
                            props['showGroupHeaders'] != false &&
                            (index == 0 ||
                                items[index - 1].group != row.group)) ...[
                          Text(row.group, style: strong),
                          if (props['groupAction'] case final Json groupAction)
                            command(groupAction, group: row.group),
                        ],
                        for (final cell in row.cells.indexed)
                          SelectableText(
                            '${labels.elementAtOrNull(cell.$1) ?? "Column ${cell.$1 + 1}"} · ${cell.$2}',
                          ),
                        if (row.busy) const LinearProgressIndicator(),
                        if (!basic)
                          Wrap(
                            spacing: 6,
                            children: [
                              OutlinedButton(
                                onPressed: active
                                    ? () => action(
                                        node,
                                        null,
                                        event: 'click',
                                        description: 'Select ${row.key}',
                                        payload: {
                                          ...info,
                                          'group': row.group,
                                          'cells': row.cells,
                                        },
                                      )
                                    : null,
                                child: const Text('Select row'),
                              ),
                              for (final a in row.actions)
                                if (definitions.containsKey(a.id))
                                  OutlinedButton(
                                    onPressed: active && a.enabled
                                        ? () => action(
                                            node,
                                            null,
                                            event: 'action',
                                            description:
                                                '${definitions[a.id]} · ${row.key}',
                                            payload: {
                                              ...info,
                                              'actionId': a.id,
                                            },
                                          )
                                        : null,
                                    child: Text(
                                      _describe([
                                        a.text.isEmpty
                                            ? definitions[a.id]
                                            : a.text,
                                        if (!a.enabled) a.reason,
                                      ]),
                                    ),
                                  ),
                            ],
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        if (props['trailingAction'] case final Json trailing) command(trailing),
      ],
    );
  }
}
