import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'catalog.dart';

/// No workspace names, key material, credentials or form contents are retained.
class GuideBook {
  GuideBook(String? owner)
    : prefix =
          'guides.${owner == null ? 'device' : sha256.convert(utf8.encode(owner))}.';
  final String prefix;
  SharedPreferences? _prefs;
  Future<void> load() async {
    try {
      _prefs = await SharedPreferences.getInstance();
    } catch (_) {
      /* Manual guides remain available. */
    }
  }

  String state(Guide g) => _prefs?.getString('$prefix${g.name}') ?? '';
  bool due(Guide g, {DateTime? now}) {
    if (_prefs == null) return false;
    final value = state(g);
    if (value.isEmpty) return true;
    final date = int.tryParse(value.split('/').first);
    return date != null &&
        date <= (now ?? DateTime.now()).millisecondsSinceEpoch;
  }

  int step(Guide g) => int.tryParse(state(g).split('/').last) ?? 0;
  Future<void> save(Guide g, String value) async {
    try {
      await _prefs?.setString('$prefix${g.name}', value);
    } catch (_) {}
  }

  Future<void> later(Guide g, int index) => save(
    g,
    '${DateTime.now().add(const Duration(days: 7)).millisecondsSinceEpoch}/$index',
  );
  Guide? get reminder {
    for (final g in Guide.values) {
      if (g != Guide.setup &&
          g != Guide.discover &&
          state(g).contains('/') &&
          due(g)) {
        return g;
      }
    }
    return null;
  }

  List<Guide> setupTasks({
    required bool reviewTokens,
    required bool matchingKey,
    required bool notifications,
    required bool manual,
  }) {
    final missing = [
      if (reviewTokens) Guide.login,
      if (!matchingKey) Guide.ssh,
      if (!notifications) Guide.notifications,
    ];
    if (!manual) {
      missing.removeWhere(
        (g) =>
            ['dismissed', 'skipped'].contains(state(g)) ||
            (state(g).contains('/') && !due(g)),
      );
    }
    return missing;
  }

  Future<void> markExperienced(Guide guide) async {
    await load();
    if (state(guide).isEmpty) await save(guide, 'experienced');
  }

  Future<void> reset() async {
    final prefs = _prefs;
    if (prefs == null) return;
    for (final key in prefs.getKeys().where((k) => k.startsWith(prefix))) {
      await prefs.remove(key);
    }
  }
}

class GuideTip extends StatefulWidget {
  const GuideTip(this.book, this.guide, this.start, {super.key});
  final GuideBook book;
  final Guide guide;
  final VoidCallback start;
  @override
  State<GuideTip> createState() => _GuideTipState();
}

class _GuideTipState extends State<GuideTip> {
  bool visible = false;
  @override
  void initState() {
    super.initState();
    check();
  }

  Future<void> check() async {
    final book = widget.book, g = widget.guide;
    await book.load();
    if (!mounted || !book.due(g) || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    setState(() => visible = true);
    await book.save(
      g,
      book.step(g) > 0 ? 'progress/${book.step(g)}' : 'offered',
    );
  }

  @override
  Widget build(BuildContext context) => !visible
      ? const SizedBox.shrink()
      : Card(
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: ListTile(
            leading: const Icon(Icons.lightbulb_outline),
            title: Text(widget.guide.title),
            subtitle: const Text('Start wizard'),
            onTap: () {
              setState(() => visible = false);
              widget.start();
            },
            trailing: IconButton(
              tooltip: 'Dismiss suggestion',
              icon: const Icon(Icons.close),
              onPressed: () {
                widget.book.save(widget.guide, 'dismissed');
                setState(() => visible = false);
              },
            ),
          ),
        );
}
