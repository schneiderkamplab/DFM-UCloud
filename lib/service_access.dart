part of 'main.dart';

extension _ServiceAccess on _HomeState {
  Future<void> serviceAccess(VoidCallback refresh) async {
    final scope = project, account = api.user;
    final client = api;
    bool active() =>
        mounted &&
        api == client &&
        api.canProvision &&
        api.user == account &&
        project == scope;
    if (!mounted || !active()) return;
    try {
      final reply = await api.request('tokens/retrieveOptions', project: scope);
      if (!mounted || !active()) return;
      final services = serviceOptions(reply);
      if (services.isEmpty) {
        notice(context, 'No provider services are available.');
        return;
      }
      final selected = await showDialog<Json>(
        context: context,
        builder: (c) => SimpleDialog(
          title: const Text('Choose a primary service'),
          children: [
            for (final s in services)
              ListTile(
                title: Text(_describe([s['provider'], s['title']])),
                subtitle: Text(
                  _describe([
                    s['description'],
                    s['context'] == 'personal'
                        ? 'Personal · all projects'
                        : title,
                  ]),
                ),
                onTap: () => Navigator.pop(c, s),
              ),
          ],
        ),
      );
      if (!mounted || !active() || selected == null) return;
      final who = selected['context'] == 'personal' ? null : scope;
      String note = '', label = '';
      final compatible = [
        selected,
        ...services.where(
          (s) =>
              s['provider'] == selected['provider'] &&
              s['context'] == selected['context'] &&
              s['name'] != selected['name'],
        ),
      ];
      final actions = <(String, String)>{};
      final until = await showDialog<DateTime>(
        context: context,
        builder: (c) => StatefulBuilder(
          builder: (c, update) => AlertDialog(
            title: Text(selected['title']),
            scrollable: true,
            content: SizedBox(
              width: 430,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    selected['context'] == 'personal'
                        ? 'Personal access across projects'
                        : title,
                  ),
                  TextField(
                    onChanged: (value) =>
                        update(() => label = serviceLabel(value)),
                    decoration: const InputDecoration(labelText: 'Token name'),
                  ),
                  TextField(
                    onChanged: (value) => note = value.trim(),
                    decoration: const InputDecoration(labelText: 'Description'),
                  ),
                  for (final service in compatible) ...[
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(service['title'], style: strong),
                    ),
                    for (final action in (service['actions'] as Json).entries)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(action.value),
                        value: actions.contains((service['name'], action.key)),
                        onChanged: (v) => update(() {
                          if (v == true) {
                            actions.add((service['name'], action.key));
                          } else {
                            actions.remove((service['name'], action.key));
                          }
                        }),
                      ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed:
                    !actions.any((a) => a.$1 == selected['name']) ||
                        label.isEmpty
                    ? null
                    : () async {
                        final now = DateTime.now();
                        final date = await showDatePicker(
                          context: c,
                          initialDate: DateUtils.addDaysToDate(now, 30),
                          firstDate: DateUtils.addDaysToDate(now, 1),
                          lastDate: DateTime(9999, 12, 31),
                        );
                        if (c.mounted && date != null) Navigator.pop(c, date);
                      },
                child: const Text('Choose expiration'),
              ),
            ],
          ),
        ),
      );

      if (!mounted || !active() || until == null) {
        return;
      }
      final expiry = until.millisecondsSinceEpoch;
      final request = ServiceSelection(
        account,
        who,
        selected,
        compatible,
        actions,
        label,
        note,
        expiry,
      );
      String? secret;
      final ok = await reviewed(
        'Create service token',
        _describe([
          label,
          selected['provider'],
          selected['title'],
          ...request.summary,
          'Expires ${_dateLabel(expiry)}',
        ]),
        () async {
          final fresh = serviceOptions(
            await api.request('tokens/retrieveOptions', project: scope),
          );
          if (!mounted ||
              !active() ||
              expiry <= DateTime.now().millisecondsSinceEpoch ||
              !request.available(fresh)) {
            throw Problem(
              'Service permissions, expiration or workspace changed. Review access again.',
            );
          }
          final response = await api.request(
            'tokens',
            project: who,
            body: request.body,
          );
          secret = request.receipt(response);
        },
        scopeLabel: selected['context'] == 'personal'
            ? '$account · All projects'
            : title,
      );
      if (!mounted || !ok || secret == null || !active()) {
        return;
      }
      refresh();
      final issued = secret!;
      secret = null;
      await showDialog<void>(
        context: context,
        builder: (c) => _ServiceSecret(issued),
      );
    } catch (e) {
      if (mounted) notice(context, message(e));
    }
  }
}

class _ServiceSecret extends StatefulWidget {
  final String value;
  const _ServiceSecret(this.value);
  @override
  State<_ServiceSecret> createState() => _ServiceSecretState();
}

class _ServiceSecretState extends State<_ServiceSecret> {
  late final AppLifecycleListener listener;
  late final Timer timer;
  bool closed = false;
  void hide() {
    if (mounted && !closed) {
      closed = true;
      Navigator.pop(context);
    }
  }

  @override
  void initState() {
    super.initState();
    timer = Timer(const Duration(seconds: 60), hide);
    listener = AppLifecycleListener(onInactive: hide, onHide: hide);
  }

  @override
  void dispose() {
    timer.cancel();
    listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Service token created'),
    content: const Text(
      'Copy once for use with this service. The clipboard may sync to other devices. This dialog closes after one minute.',
    ),
    actions: [
      TextButton(onPressed: hide, child: const Text('Close')),
      FilledButton(
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: widget.value));
          hide();
        },
        child: const Text('Copy and close'),
      ),
    ],
  );
}
