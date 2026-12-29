part of 'main.dart';

Future<void> _showConnections(
  BuildContext context,
  Cloud source,
  String? scope,
  String title,
  bool Function() active,
) => Navigator.push<void>(
  context,
  MaterialPageRoute(
    builder: (_) => Scaffold(
      appBar: AppBar(title: Text('Providers · $title')),
      body: SafeArea(child: ProviderConnections(source, scope, title, active)),
    ),
  ),
);

class ProviderConnections extends StatefulWidget {
  final Cloud api;
  final String? scope;
  final String workspace;
  final bool Function() active;
  const ProviderConnections(
    this.api,
    this.scope,
    this.workspace,
    this.active, {
    super.key,
  });
  @override
  State<ProviderConnections> createState() => _ProviderConnectionsState();
}

class _ProviderConnectionsState extends State<ProviderConnections> {
  late final source = widget.api;
  late final user = source.user;
  bool busy = false;
  String? feedback;
  bool get active =>
      mounted && widget.active() && !source.closed && source.user == user;
  Future<List<Json>> read() =>
      source.list('providers/integration/browse', project: widget.scope);
  Future<Json> current(Json shown) async {
    final item = (await read())
        .where((v) => v['provider'] == shown['provider'])
        .singleOrNull;
    if (!active ||
        item == null ||
        item['providerTitle'] != shown['providerTitle']) {
      throw const FormatException();
    }
    return item;
  }

  Future<void> change(
    Json p,
    VoidCallback reload, {
    required bool unlink,
  }) async {
    if (busy ||
        !active ||
        p['provider'] is! String ||
        p['providerTitle'] is! String) {
      return;
    }
    final name = p['providerTitle'], sign = p['requiresMessageSigning'] == true;
    if (!await confirm(
          context,
          unlink ? 'Unlink $name?' : 'Connect to $name?',
          _describe([
            widget.workspace,
            user,
            unlink
                ? 'You may lose access to resources at this provider.'
                : sign
                ? 'Complete signing in UCloud in the browser, then return to check status.'
                : 'Continue to the provider in your browser.',
          ]),
        ) ||
        !active ||
        busy) {
      return;
    }
    setState(() {
      busy = true;
      feedback = null;
    });
    try {
      final before = await current(p);
      if (before['connected'] != unlink ||
          before['unmanagedConnection'] == true ||
          before['requiresMessageSigning'] != p['requiresMessageSigning']) {
        throw const FormatException();
      }
      if (unlink) {
        if ({'ucloud', 'aau'}.contains(name)) throw const FormatException();
        await source.request(
          'providers/integration/clearConnection',
          project: widget.scope,
          body: {'provider': name},
        );
      } else {
        if (source.demo) throw const FormatException();
        final url = sign
            ? Uri.parse('${source.origin}/app/providers/connect')
            : Uri.parse(
                (await source.request(
                  'providers/integration/connect',
                  project: widget.scope,
                  body: {'provider': p['provider']},
                ))['redirectTo'],
              );
        if (!active ||
            url.scheme != 'https' ||
            url.userInfo.isNotEmpty ||
            url.host.isEmpty) {
          throw const FormatException();
        }
        await openWeb(url.toString());
        if (!mounted || !active) return;
        if (!await confirm(
              context,
              'Check $name connection?',
              'Finish connecting in the browser first. Return here to check status without sending another request.',
            ) ||
            !active) {
          return;
        }
      }
      final after = await current(p);
      feedback = after['connected'] == !unlink
          ? '$name · ${unlink ? "Disconnected" : "Connected"}'
          : '$name · Change not confirmed. Refresh before trying again.';
    } catch (_) {
      feedback = 'Could not confirm the provider change. Refresh connections before retrying.';
    } finally {
      if (active) {
        setState(() => busy = false);
        reload();
      }
    }
  }

  @override
  Widget build(BuildContext context) => _Directory(
    'Providers',
    read,
    (p) => _describe([p['provider'], p['providerTitle']]),
    (p, reload) {
      final managed = p['unmanagedConnection'] != true,
          connected = p['connected'] == true,
          sign = p['requiresMessageSigning'] == true;
      return _entry(
        connected ? Icons.check_circle_outline : Icons.cloud_outlined,
        p['providerTitle'] ?? p['provider'],
        _describe([
          connected
              ? 'Connected'
              : managed
              ? 'Not connected'
              : 'Managed externally',
          if (sign) 'Browser signing required',
        ]),
        trailing:
            !managed ||
                connected && {'ucloud', 'aau'}.contains(p['providerTitle'])
            ? null
            : OutlinedButton(
                onPressed: busy
                    ? null
                    : () => change(p, reload, unlink: connected),
                child: Text(
                  connected
                      ? 'Unlink'
                      : sign
                      ? 'Open web'
                      : 'Connect',
                ),
              ),
      );
    },
    actions: (refresh) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (feedback != null) SettingNotice(feedback!),
        if (busy)
          const LinearProgressIndicator()
        else
          _action('Refresh connections', Icons.refresh, () {
            setState(() => feedback = null);
            refresh();
          }),
        const Text(
          'A connection gives access to the provider. Available products also depend on this workspace’s allocations and permissions.',
        ),
      ],
    ),
  );
}
