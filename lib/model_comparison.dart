part of 'main.dart';

class _ModelComparison extends StatefulWidget {
  final Json model;
  const _ModelComparison(this.model);
  @override
  State<_ModelComparison> createState() => _ModelComparisonState();
}

class _ModelComparisonState extends State<_ModelComparison> {
  late final choices = rows(widget.model['peers'])
      .where(
        (v) =>
            v['name'] != widget.model['name'] ||
            v['wallet'] != widget.model['wallet'],
      )
      .toList();
  late Json other = choices.first;
  Map<String, String> facts(Json v) {
    final prices = v['pricePerMillion'];
    return {
      'Provider': (v['wallet'] as AiWallet).provider,
      'Allowance': (v['wallet'] as AiWallet).balance,
      'Context window': v['contextWindow'] == null
          ? 'Unavailable'
          : '${v["contextWindow"]} tokens',
      'Capabilities': (v['capabilities'] as List?)?.join(', ') ?? 'Unavailable',
      for (final rate in {
        'input': 'Input',
        'cachedInput': 'Cached input',
        'output': 'Output',
      }.entries)
        '${rate.value} per million': creditRate(prices?[rate.key]),
      if (v['pricePerMegaPixel'] != null)
        'Per megapixel': creditRate(v['pricePerMegaPixel']),
      if (v['pricePerAudioMinute'] != null)
        'Per audio minute': creditRate(v['pricePerAudioMinute']),
      for (final e in (v['pricePerVideoSecond'] as Json? ?? {}).entries)
        'Video per second · ${e.key}': creditRate(e.value),
      for (final e in (v['page']?['datasheet'] as Json? ?? {}).entries)
        if (e.value != null) 'Model · ${e.key}': e.value.toString(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.model, w = base['wallet'] as AiWallet;
    final a = facts(base), b = facts(other);
    final scoresA = base['page']?['benchmarkScores'] as Json? ?? {},
        scoresB = other['page']?['benchmarkScores'] as Json? ?? {};
    final benchmarks = {
      for (final d in [
        ...rows(other['benchmarks']),
        ...rows(base['benchmarks']),
      ])
        d['id']: d,
    };
    Widget pair(
      String label,
      Object? left,
      Object? right, {
      String? description,
    }) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: strong),
          if (description != null && description.isNotEmpty)
            Text(description, style: small),
          const SizedBox(height: 5),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final v in [left, right])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: SelectableText(
                      v == null || v == '' ? 'Unavailable' : v.toString(),
                    ),
                  ),
                ),
            ],
          ),
          const Divider(),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Compare models')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('${w.title} · ${w.provider}', style: small),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          base['title'] ?? base['name'],
                          style: strong,
                        ),
                      ),
                      Expanded(
                        child: DropdownButton<Json>(
                          isExpanded: true,
                          value: other,
                          items: [
                            for (final v in choices)
                              DropdownMenuItem(
                                value: v,
                                child: Text(
                                  '${v['title'] ?? v['name']} · ${(v['wallet'] as AiWallet).provider}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => other = v);
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                children: [
                  for (final key in {...scoresA.keys, ...scoresB.keys})
                    pair(
                      benchmarks[key]?['title'] ?? key,
                      scoresA[key],
                      scoresB[key],
                      description: benchmarks[key]?['description'],
                    ),
                  for (final key in {...a.keys, ...b.keys})
                    pair(key, a[key], b[key]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
