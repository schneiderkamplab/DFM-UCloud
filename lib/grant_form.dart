part of 'main.dart';

class _GrantGiver {
  final String id, title, description;
  final List<Json> categories, fields;
  final int revision;
  bool selected = false;
  final Map<int, String> amounts = {}, answers = {};

  _GrantGiver._(
    this.id,
    this.title,
    this.description,
    this.categories,
    this.fields,
    this.revision,
  );
  factory _GrantGiver.from(
    Json source,
    bool personal, {
    bool newProject = false,
  }) {
    final template = source['templates']?['structured'];
    if (template is! Json || template['revisionNumber'] is! int) {
      throw const FormatException();
    }
    final categories = rows(source['categories'])
        .where((c) => c['freeToUse'] != true)
        .toList();
    for (final c in categories) {
      if (c['provider'] is! String ||
          c['name'] is! String ||
          c['accountingUnit'] is! Json) {
        throw const FormatException();
      }
    }
    return _GrantGiver._(
      source['id'],
      _giverLabel(source),
      source['description'] ?? '',
      categories,
      rows(
        template[newProject
            ? 'newProject'
            : personal
            ? 'personalProject'
            : 'existingProject'],
      ),
      template['revisionNumber'],
    );
  }

  String resourceKey(Json c) => '${c["provider"]}/${c["name"]}';
  Json get schema => {
    'giverId': id,
    'title': title,
    'revision': revision,
    'questions': [
      for (final (i, f) in fields.indexed)
        {
          'index': i,
          for (final k in ['title', 'description', 'optional', 'maxLength'])
            k: ?f[k],
        },
    ],
    'resources': [
      for (final c in categories)
        {
          'resourceKey': resourceKey(c),
          'category': c['name'],
          'provider': c['provider'],
          'unit': AccountingScale.from(c).label,
        },
    ],
  };
  void apply(Json args) {
    for (final e in (args['answers'] as Json).entries) {
      final i = int.parse(e.key);
      final limit = fields[i]['maxLength'] ?? 0;
      if (limit > 0 && e.value.length > limit) throw const FormatException();
      answers[i] = e.value;
    }
    for (final e in (args['amounts'] as Json).entries) {
      final i = categories.indexed
          .singleWhere((entry) => resourceKey(entry.$2) == e.key)
          .$1;
      amounts[i] = e.value.toString();
    }
    selected = true;
  }

  Json get form => {
    'allocatorId': id,
    'templateRevisionNumber': revision,
    'answerFields': [
      for (final (i, field) in fields.indexed)
        {'field': field, 'answer': answers[i] ?? ''},
    ],
  };

  final amountKeys = <int, GlobalKey>{};
  GlobalKey amountKey(int i) => amountKeys.putIfAbsent(i, () => GlobalKey());
  int? invalidAmount;
  List<Json> requests(Json period) {
    invalidAmount = null;
    final items = <Json>[];
    for (final (i, c) in categories.indexed) {
      final input = amounts[i]?.trim() ?? '';
      if (input.isEmpty) continue;
      final scale = AccountingScale.from(c);
      try {
        final raw = scale.toRaw(double.parse(input.replaceAll(',', '.')));
        items.add({
          'category': c['name'],
          'provider': c['provider'],
          'grantGiver': id,
          'balanceRequested': raw,
          'period': period,
        });
      } on FormatException {
        invalidAmount = i;
        throw Problem(
          "Enter a positive amount in ${scale.label} for ${c['name']} at ${c['provider']} or leave it blank.",
        );
      }
    }
    if (items.isEmpty) {
      if (categories.isNotEmpty) invalidAmount = 0;
      throw Problem('Request at least one resource from $title.');
    }
    return items;
  }
}

typedef _ResourceLine = ({_GrantGiver giver, int index, Json category});

class _GrantInputs extends StatelessWidget {
  final List<_GrantGiver> givers;
  final Set<String> collapsed;
  final StateSetter changed;
  final List<GlobalKey> anchors;
  final int? step;
  const _GrantInputs(
    this.givers,
    this.collapsed,
    this.changed,
    this.anchors, {
    this.step,
  });

  @override
  Widget build(BuildContext context) {
    final chosen = givers.where((g) => g.selected).toList();
    final providers = <String, List<_ResourceLine>>{};
    for (final g in chosen) {
      for (final (index, c) in g.categories.indexed) {
        (providers[c['provider']] ??= []).add((
          giver: g,
          index: index,
          category: c,
        ));
      }
    }
    final names = providers.keys.toList()..sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (step == null || step == 1) ...[
          KeyedSubtree(key: anchors[0], child: heading('Grant givers')),
          for (final giver in givers)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: panel(
                CheckboxListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                  value: giver.selected,
                  title: Text(giver.title, style: strong),
                  subtitle: Text(
                    [
                      if (giver.description.isNotEmpty &&
                          giver.description != giver.title)
                        giver.description,
                      giver.categories
                          .map((c) => c['provider'])
                          .toSet()
                          .join(' · '),
                    ].join('\n'),
                    style: small,
                  ),
                  onChanged: (v) => changed(() => giver.selected = v!),
                ),
              ),
            ),
        ],
        if (chosen.isNotEmpty) ...[
          if (step == null || step == 2) ...[
            KeyedSubtree(
              key: anchors[1],
              child: heading('Resources by provider'),
            ),
            Text(
              'Enter totals for the whole period. Request at least one resource per grant giver. Leave other amounts blank.',
              style: small,
            ),
            const SizedBox(height: 10),
            for (final name in names)
              provider(name, providers[name]!, chosen.length > 1),
          ],
          if (step == null || step == 3) ...[
            if (step == 3 && chosen.every((g) => g.fields.isEmpty))
              const SettingNotice(
                'No provider questions. Review your application when ready.',
              ),
            if (chosen.any((g) => g.fields.isNotEmpty))
              KeyedSubtree(
                key: anchors[2],
                child: heading('Application questions'),
              ),
            for (final giver in chosen)
              if (giver.fields.isNotEmpty)
                Padding(
                  key: ValueKey(giver.id),
                  padding: const EdgeInsets.only(bottom: 10),
                  child: panel(
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            giver.title,
                            style: strong.copyWith(color: blue),
                          ),
                          for (final (i, f) in giver.fields.indexed) ...[
                            const SizedBox(height: 12),
                            Text(
                              "${f['title']}${f['optional'] == true ? ' (optional)' : ''}",
                              style: strong,
                            ),
                            if ((f['description'] ?? '') != '')
                              Text(f['description'], style: small),
                            const SizedBox(height: 6),
                            TextFormField(
                              key: ValueKey(('answer', giver.id, i)),
                              initialValue: giver.answers[i],
                              minLines: ((f['rows'] as int?) ?? 2).clamp(1, 5),
                              maxLines: 10,
                              maxLength: (f['maxLength'] ?? 0) > 0
                                  ? f['maxLength']
                                  : null,
                              decoration: const InputDecoration(
                                border: OutlineInputBorder(),
                              ),
                              autovalidateMode:
                                  AutovalidateMode.onUserInteraction,
                              validator: (s) =>
                                  f['optional'] != true &&
                                      (s ?? '').trim().isEmpty
                                  ? 'Required'
                                  : null,
                              onChanged: (v) =>
                                  changed(() => giver.answers[i] = v),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
          ],
        ],
      ],
    );
  }

  Widget provider(String name, List<_ResourceLine> lines, bool multiple) {
    final open = !collapsed.contains(name);
    final amounts = <String>[];
    for (final line in lines) {
      final input = line.giver.amounts[line.index]?.trim() ?? '';
      if (input.isNotEmpty) {
        amounts.add(
          "${line.category['name']} · $input ${AccountingScale.from(line.category).label}",
        );
      }
    }
    return Padding(
      key: ValueKey(('provider', name)),
      padding: const EdgeInsets.only(bottom: 8),
      child: panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14),
              title: Text(name, style: strong),
              subtitle: Text(
                amounts.isEmpty
                    ? (lines.length == 1
                          ? '1 resource option'
                          : '${lines.length} resource options')
                    : amounts.join('  •  '),
                style: small,
              ),
              trailing: Icon(open ? Icons.expand_less : Icons.expand_more),
              onTap: () => changed(() {
                if (open) {
                  collapsed.add(name);
                } else {
                  collapsed.remove(name);
                }
              }),
            ),
            if (open)
              for (final line in lines)
                Padding(
                  key: line.giver.amountKey(line.index),
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                  child: TextFormField(
                    key: ValueKey(('amount', line.giver.id, line.index)),
                    initialValue: line.giver.amounts[line.index],
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: multiple
                          ? "${line.category['name']} · ${line.giver.title}"
                          : line.category['name'],
                      suffixText: AccountingScale.from(line.category).label,
                      border: const OutlineInputBorder(),
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                    ),
                    onChanged: (v) =>
                        changed(() => line.giver.amounts[line.index] = v),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
