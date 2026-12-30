part of 'main.dart';

bool get _canScan => Platform.isIOS || Platform.isMacOS || Platform.isAndroid;
bool get _ios => defaultTargetPlatform == TargetPlatform.iOS;
String _count(int n, String label) => '$n $label${n == 1 ? '' : 's'}';
Widget _accessPanel(List<Widget> children) => panel(
  Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  ),
);
Widget _caption(String label) => Padding(
  padding: const EdgeInsets.only(top: 20, bottom: 9),
  child: Text(
    label.toUpperCase(),
    style: TextStyle(
      fontSize: 12,
      letterSpacing: 1.2,
      fontWeight: FontWeight.bold,
      color: muted,
    ),
  ),
);
Widget _accessError(String text) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 10),
  child: Semantics(
    liveRegion: true,
    child: Text(text, style: TextStyle(color: danger)),
  ),
);
Widget _option(
  IconData icon,
  String title,
  String? detail,
  VoidCallback? tap,
) => ListTile(
  leading: Icon(icon, color: blue),
  title: Text(title),
  subtitle: detail == null ? null : Text(detail),
  trailing: const Icon(Icons.chevron_right),
  onTap: tap,
  enabled: tap != null,
);

Timer? _watchExpiry(PlatformCloud api, VoidCallback notify) {
  api.excludeExpired();
  if (api.connected.isEmpty) return null;
  final first = api.connected
      .map((t) => t.expires)
      .reduce((a, b) => a.isBefore(b) ? a : b);
  return Timer(first.difference(DateTime.now()), notify);
}

String _status(PlatformCloud api) {
  final n = api.connected.length;
  if (api.storageUnavailable && api.total == 0) {
    return 'Secure storage unavailable';
  }
  if (api.expired) return 'Access needs rechecking';
  if (api.issues.isEmpty) return '${_count(n, "workspace")} verified';
  if (n > 0) return '$n of ${api.total} workspaces verified';
  if (api.issues.every((i) => i == TokenIssue.expired)) {
    return _count(api.total, "expired token");
  }
  if (api.issues.every((i) => i == TokenIssue.offline)) {
    return 'Could not reach UCloud';
  }
  return 'No workspaces verified';
}

String _checked(BuildContext context, PlatformCloud api) {
  final at = api.checkedAt;
  if (at == null) return 'Check again to refresh access.';
  final local = MaterialLocalizations.of(context);
  return 'Checked ${local.formatMediumDate(at)} · ${local.formatTimeOfDay(TimeOfDay.fromDateTime(at))}';
}

class _AccessStart extends StatefulWidget {
  const _AccessStart({
    super.key,
    required this.connect,
    required this.institution,
    required this.canResume,
    required this.onChecked,
  });
  final Future<void> Function({
    PlatformCloud? preview,
    bool scan,
    bool add,
    bool direct,
  })
  connect;
  final Widget? institution;
  final bool canResume;
  final ValueChanged<PlatformCloud> onChecked;
  @override
  State<_AccessStart> createState() => _AccessStartState();
}

class _AccessStartState extends State<_AccessStart> {
  final api = PlatformCloud();
  bool busy = true;
  int total = 0, done = 0;
  Timer? expiry;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    expiry?.cancel();
    setState(() {
      busy = true;
      total = done = 0;
    });
    await api.restoreTokens(
      progress: (i, n) {
        if (mounted) {
          setState(() {
            done = i;
            total = n;
          });
        }
      },
    );
    if (!mounted) return;
    setState(() => busy = false);
    watchExpiry();
    widget.onChecked(api);
  }

  void watchExpiry() {
    expiry = _watchExpiry(api, () {
      if (mounted) setState(watchExpiry);
    });
  }

  @override
  void dispose() {
    expiry?.cancel();
    api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final saved = api.total > 0 || api.storageUnavailable;
    final ready = !busy && api.connected.isNotEmpty && !api.expired;
    final direct = ready && widget.canResume;
    final actions = panel(
      Column(
        children: [
          if (_canScan) ...[
            _option(
              Icons.qr_code_scanner,
              'Scan a transfer code',
              'From another device',
              busy ? null : () => widget.connect(preview: api, scan: true),
            ),
            const Divider(height: 1),
          ],
          _option(
            Icons.key,
            'Connect with API tokens',
            _ios
                ? 'Paste a token or set up in Edge'
                : 'Paste a token or open UCloud setup',
            busy ? null : () => widget.connect(preview: api, add: true),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (saved || busy && total > 0) ...[
          _caption('Workspace API tokens'),
          _accessPanel([
            if (busy) ...[
              Text('Checking saved tokens · $done of $total'),
              const SizedBox(height: 10),
              const LinearProgressIndicator(),
            ] else ...[
              Row(
                children: [
                  Icon(
                    ready && api.issues.isEmpty
                        ? Icons.check_circle_outline
                        : Icons.info_outline,
                    color: ready && api.issues.isEmpty ? sea : amber,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _status(api),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                api.storageUnavailable
                    ? 'Unlock your device and try again.'
                    : api.issues.isNotEmpty
                    ? '${_count(api.issues.length, "token")} still saved for retry.'
                    : _checked(context, api),
                style: small,
              ),
              const SizedBox(height: 12),
              if (direct)
                FilledButton(
                  onPressed: () {
                    if (api.expired) {
                      load();
                      return;
                    }
                    widget.connect(preview: api, direct: true);
                  },
                  child: Text('Continue as ${api.user}'),
                )
              else if (!ready)
                FilledButton(onPressed: load, child: const Text('Check again')),
              if (api.total > 0)
                TextButton(
                  onPressed: () => widget.connect(preview: api),
                  child: const Text('Review workspaces'),
                ),
            ],
          ]),
          const SizedBox(height: 14),
          if (widget.institution != null)
            panel(
              ExpansionTile(
                leading: const Icon(Icons.account_balance),
                title: const Text('Sign in with WAYF'),
                children: [widget.institution!],
              ),
            ),
        ] else if (widget.institution != null)
          widget.institution!,
        _caption('Other ways to connect'),
        actions,
        if (!busy && !saved)
          Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text('No API tokens saved on this device.', style: small),
          ),
      ],
    );
  }
}
