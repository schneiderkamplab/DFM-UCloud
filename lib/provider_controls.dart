part of 'main.dart';

List<String> providerCosts(Json props, Json model, List<Json> products) {
  final result = <String>[];
  final totals = <String, num>{};
  var incomplete = false;
  for (final item in rows(props['entries'])) {
    final ref = model[item['machineBindPath']];
    final count = model[item['countBindPath']];
    final title = model[item['titleBindPath']];
    final name = title is String && title.isNotEmpty
        ? title
        : item['title'] ?? 'Machine';
    final machine = ref is Json
        ? products
              .where(
                (v) =>
                    machineKey(v) ==
                    (ref['provider'], ref['category'], ref['id']),
              )
              .singleOrNull
        : null;
    if (count == 0) continue;
    final cost =
        machine != null &&
            count is num &&
            count.isFinite &&
            count > 0 &&
            count <= 1000000 &&
            count.round() == count
        ? estimatedCost(
            machine,
            count.toInt(),
            const Duration(days: 30).inSeconds,
          )
        : null;
    if (cost == null || machine == null) {
      incomplete = true;
      result.add('$name · Cost unavailable');
      continue;
    }
    final unit = AccountingScale.from(machine['category']).label;
    result.add('$name × $count · ${Allocation.format(cost)} $unit');
    totals[unit] = (totals[unit] ?? 0) + cost;
  }
  if (result.isEmpty) return ['Choose machines to estimate costs.'];
  return [
    ...result,
    if (incomplete)
      'Total unavailable'
    else
      for (final e in totals.entries)
        'Total · ${Allocation.format(e.value)} ${e.key}',
  ];
}

extension _ProviderControls on _ProviderFormState {
  Widget navigationTree(UcxNode n, bool enabled) {
    final selected = session.model[n.path] ?? n.props['selectedId'];
    Widget render(Json item) {
      final key = item['id'];
      final children = rows(item['children']);
      final title = '${item["label"] ?? key}';
      final tile = ListTile(
        title: Text(title),
        selected: selected == key,
        enabled: enabled,
        onTap: enabled && key is String && key.isNotEmpty
            ? () => action(
                n,
                null,
                event: 'activate',
                payload: key,
                description: title,
              )
            : null,
      );
      return Column(
        children: [
          if (item['separatorBefore'] == true) const Divider(),
          if (children.isEmpty)
            tile
          else
            ExpansionTile(
              initiallyExpanded:
                  (n.props['initialExpandedIds'] as List?)?.contains(key) ==
                  true,
              title: tile,
              childrenPadding: const EdgeInsets.only(left: 14),
              children: children.map(render).toList(),
            ),
        ],
      );
    }

    return Column(children: rows(n.props['items']).map(render).toList());
  }

  Widget providerExternalLink(UcxNode n, bool enabled) {
    final href = n.props['href'];
    final url = href is String ? Uri.tryParse(href) : null;
    final allowed =
        url != null &&
        url.scheme == 'https' &&
        url.host.isNotEmpty &&
        url.userInfo.isEmpty;
    return OutlinedButton.icon(
      onPressed: !enabled || !allowed || widget.api.demo
          ? null
          : () async {
              final current = generation, revision = session.revision;
              if (!await confirm(
                    context,
                    'Open external website?',
                    url.origin,
                  ) ||
                  !active ||
                  current != generation ||
                  revision != session.revision) {
                return;
              }
              try {
                await openWeb(url.toString());
              } catch (_) {
                if (mounted && active) {
                  notice(context, 'Could not open website.');
                }
              }
            },
      icon: const Icon(Icons.open_in_new),
      label: Text(allowed ? label(n) : 'Website unavailable'),
    );
  }
}

class _ProviderSecret extends StatefulWidget {
  final String label, value;
  const _ProviderSecret(this.label, this.value);
  @override
  State<_ProviderSecret> createState() => _ProviderSecretState();
}

class _ProviderSecretState extends State<_ProviderSecret> {
  bool visible = false;
  @override
  void didUpdateWidget(_ProviderSecret old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value || widget.label != old.label) visible = false;
  }

  @override
  Widget build(BuildContext context) => InputDecorator(
    decoration: InputDecoration(
      labelText: widget.label,
      suffixIcon: IconButton(
        tooltip: visible ? 'Hide value' : 'Show value',
        onPressed: () => setState(() => visible = !visible),
        icon: Icon(visible ? Icons.visibility_off : Icons.visibility),
      ),
    ),
    child: visible ? SelectableText(widget.value) : const Text('••••••••'),
  );
}
