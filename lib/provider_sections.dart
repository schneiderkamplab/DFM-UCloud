part of 'main.dart';

extension _ProviderSections on _ProviderFormState {
  bool validateInputs() {
    final current = form.currentState;
    if (current == null) return false;
    final errors = current.validateGranularly();
    if (errors.isEmpty) return true;
    final field = errors.first;
    field.context.visitAncestorElements((element) {
      if (element.widget case Expansible(:final controller)) {
        controller.expand();
      }
      return element.widget is! Form;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (field.mounted) Scrollable.ensureVisible(field.context, alignment: .3);
    });
    return false;
  }

  Widget keyboardSection(UcxNode n, String? parent, bool enabled) {
    final body = FocusTraversalGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (final child in n.children) control(child, parent)],
      ),
    );
    final id = n.props['submitNodeId'];
    if (!enabled ||
        n.props['submitDisabled'] == true ||
        id is! String ||
        id.isEmpty ||
        (n.props['submitEvent'] ?? 'click') != 'click') {
      return body;
    }
    final target = n.tree.where((v) => v.id == id).singleOrNull;
    if (target == null ||
        target.kind != 'button' ||
        target.props['holdToConfirm'] == true ||
        target.props['submit'] == true) {
      return body;
    }
    final apple = {
      TargetPlatform.macOS,
      TargetPlatform.iOS,
    }.contains(Theme.of(context).platform);
    return Builder(
      builder: (host) => CallbackShortcuts(
        bindings: {
          SingleActivator(
            LogicalKeyboardKey.enter,
            alt: true,
            meta: apple,
            control: !apple,
            includeRepeats: false,
          ): () {
            // Only invoke a unique, mounted button. Never dispatch directly to a hidden tab or a repeated row.
            final found = <OutlinedButton>[];
            void visit(Element e) {
              final widget = e.widget;
              if (widget is Offstage && widget.offstage) return;
              if (widget is OutlinedButton && widget.key == ValueKey(target)) {
                found.add(widget);
              }
              e.visitChildElements(visit);
            }

            host.visitChildElements(visit);
            found.singleOrNull?.onPressed?.call();
          },
        },
        child: body,
      ),
    );
  }

  static const rowKinds = {
    'accordion',
    'settings_action',
    'copy_button',
    'box',
    'flex',
    'surface',
    'toolbar',
    'field_row',
    'field_group',
    'text',
    'heading',
    'markdown',
    'code',
    'warning',
    'icon',
    'divider',
    'button',
    'list',
    'container_logs',
    'job_logs',
  };
  dynamic bound(String path, Json? row) {
    if (path.isEmpty) return null;
    final local = path.startsWith('./');
    if (!local && session.model.containsKey(path)) return session.model[path];
    dynamic value = local ? row : session.model;
    if (path == './') return value;
    for (final key in (local ? path.substring(2) : path).split('.')) {
      if (value is! Map) return null;
      value = value[key];
    }
    return value;
  }

  Widget listSection(UcxNode n, String? parent, dynamic items) {
    if (items is! List || items.isEmpty) {
      return Text('${n.props['emptyText'] ?? 'No items yet.'}');
    }
    const size = 25;
    final page = (listPages[items] ?? 0).clamp(0, (items.length - 1) ~/ size);
    void move(int delta) => changeListPage(items, page + delta);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, item) in items.skip(page * size).take(size).indexed)
          Card(
            key: ValueKey((n.id, index)),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final child in n.children)
                    control(
                      child,
                      parent,
                      item is Json ? item : {'value': item},
                    ),
                ],
              ),
            ),
          ),
        if (items.length > size)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              IconButton(
                tooltip: 'Previous items',
                onPressed: page > 0 ? () => move(-1) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Text(
                '${page * size + 1}–${math.min((page + 1) * size, items.length)} of ${items.length}',
              ),
              IconButton(
                tooltip: 'Next items',
                onPressed: (page + 1) * size < items.length
                    ? () => move(1)
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
      ],
    );
  }

  Future<void> rowAction(UcxNode n, String? parent, Json? row) async {
    final path = n.props['eventValuePath'];
    final payload = path is String && path.isNotEmpty ? bound(path, row) : null;
    if (path is String && path.isNotEmpty && payload == null) {
      notice(context, 'The selected item changed. Review the list again.');
      return;
    }
    final item = row?['title'] ?? row?['name'] ?? row?['id'] ?? row?['value'];
    await action(
      n,
      parent,
      payload: payload,
      row: row,
      description: row == null
          ? null
          : '${label(n)} · ${item is String || item is num ? item : "Selected row"}',
    );
  }

  Widget steps(UcxNode n, String? parent, bool enabled) {
    final props = n.props;
    final total = props['stepCount'] is num
        ? math.max(1, (props['stepCount'] as num).toInt())
        : 1;
    final step = props['step'] is num
        ? (props['step'] as num).toInt().clamp(0, total - 1)
        : 0;
    Widget button(bool next) {
      final direction = next ? 'next' : 'previous';
      final caption =
          props['${direction}Label'] ?? (next ? 'Next step' : 'Previous step');
      final eventNode = UcxNode(
        '${n.id}-$direction',
        'button',
        {
          'label': caption,
          if (next) ...{
            'busyPath': props['nextBusyPath'],
            'disabledPath': props['nextDisabledPath'],
          },
        },
        '',
        false,
        [],
      );
      final allowed = enabled && !disabled(eventNode);
      return OutlinedButton(
        onPressed: allowed
            ? () => action(eventNode, parent, event: next ? null : 'click')
            : null,
        child: Text('$caption'),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Step ${step + 1} of $total', style: strong),
        for (final child in n.children)
          if (child.kind != 'tutorial_wizard_action') control(child, parent),
        Wrap(
          spacing: 8,
          children: [
            if (props['showPrevious'] == true) button(false),
            if (props['showNext'] != false) button(true),
          ],
        ),
      ],
    );
  }

  Widget initializationButton(dynamic id, bool enabled) {
    final job = rows(currentStack?['status']?['jobs'])
        .where(
          (j) =>
              j['id'] == id &&
              j['owner'] is Json &&
              j['owner']['project'] == widget.scope,
        )
        .singleOrNull;
    if (job == null || id is! String || id.isEmpty) {
      return const Text('Job unavailable in this stack.');
    }
    return OutlinedButton.icon(
      onPressed: enabled
          ? () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => _StackProgress(widget.api, widget.scope, [job]),
              ),
            )
          : null,
      label: Text('Initialization · $id'),
      icon: const Icon(Icons.article_outlined),
    );
  }
}
