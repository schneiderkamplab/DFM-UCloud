part of 'main.dart';

class TokenLogin extends StatefulWidget {
  final PlatformCloud? current;
  final bool switching, openEdge;
  const TokenLogin({
    super.key,
    this.current,
    this.switching = false,
    this.openEdge = false,
  });
  @override
  State<TokenLogin> createState() => _TokenLoginState();
}

class _TokenLoginState extends State<TokenLogin> {
  final api = PlatformCloud();
  bool get hasKeychain => Platform.isIOS || Platform.isMacOS;
  final field = TextEditingController();
  bool busy = false, save = false, saved = false, transferred = false;
  String? error;

  @override
  void initState() {
    super.initState();
    final current = widget.current;
    if (current != null) {
      saved = save = current.remembered;
      for (final token in current.connected) {
        if (token.expires.isAfter(DateTime.now())) api.add(token);
      }
    } else {
      run(() async {
        await restore();
        if (mounted && widget.openEdge && !saved) await openPortal();
      });
    }
  }

  @override
  void dispose() {
    if (!transferred) api.close();
    field.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await task();
    } on PlatformException {
      error = 'Secure storage unavailable. Unlock your device or continue without saving.';
    } catch (e) {
      error = message(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> restore() async {
    final raw = await CredentialStore.workspaces.read();
    if (raw == null || !mounted) return;
    saved = save = true;
    int failed = 0;
    for (final value in jsonDecode(raw) as List) {
      if (!mounted) return;
      try {
        api.add(await api.check(value as String));
      } catch (_) {
        failed++;
      }
    }
    if (failed > 0) {
      error =
          'Could not verify $failed saved token(s). Check your connection, expiry or revocation. Continuing replaces the saved list with verified workspaces only.';
    }
  }

  Future<void> forget() async {
    await CredentialStore.workspaces.delete();
    saved = save = false;
    widget.current?.remembered = false;
  }

  Future<void> finish() async {
    if (save) {
      await api.saveTokens();
    } else if (saved) {
      await forget();
    }
    if (!mounted) return;
    api.remembered = save;
    transferred = true;
    Navigator.pop(context, api);
  }

  Future<void> openPortal() async {
    final link = Uri.parse('https://cloud.sdu.dk/app/api-tokens/create');
    if (!await launchUrl(
      defaultTargetPlatform == TargetPlatform.iOS
          ? link.replace(scheme: 'microsoft-edge-https')
          : link,
      mode: LaunchMode.externalApplication,
    )) {
      throw Problem(
        defaultTargetPlatform == TargetPlatform.iOS
            ? 'Could not open Microsoft Edge. Check that Edge is installed and allowed by your institution.'
            : 'Open cloud.sdu.dk and select Resources → API tokens.',
      );
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Connect workspaces')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 510),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (api.connected.isNotEmpty) ...[
                  Text(api.user, style: strong),
                  for (final t in api.connected)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(t.title),
                      subtitle: Text(
                        'Expires ${MaterialLocalizations.of(context).formatMediumDate(t.expires.toLocal())}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Show QR for ${t.title}',
                            icon: const Icon(Icons.qr_code),
                            onPressed: busy
                                ? null
                                : () => showTokenQr(context, t),
                          ),
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            tooltip: 'Remove ${t.title}',
                            onPressed: busy
                                ? null
                                : () => setState(() => api.remove(t.project)),
                          ),
                        ],
                      ),
                    ),
                  const Divider(),
                ],
                const Text(
                  'Scan a transfer from Connect another device or enter a workspace API token. For manual setup, choose UCloud as the service provider.',
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: busy ? null : () => run(openPortal),
                  icon: const Icon(Icons.open_in_new),
                  label: Text(
                    defaultTargetPlatform == TargetPlatform.iOS
                        ? 'Open token setup in Edge'
                        : 'Open UCloud token setup',
                  ),
                ),
                if (Platform.isIOS || Platform.isAndroid || Platform.isMacOS)
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () async {
                            final token = await scanTokenQr(context);
                            if (!mounted || token == null) return;
                            setState(() {
                              field.text = token;
                              error = null;
                            });
                          },
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('Scan token QR code'),
                  ),
                const SizedBox(height: 18),
                TextField(
                  controller: field,
                  enabled: !busy,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  enableIMEPersonalizedLearning: false,
                  keyboardType: TextInputType.visiblePassword,
                  decoration: const InputDecoration(
                    labelText: 'UCloud platform API token',
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'This token has your account permissions. Paste it here only. Never share it in chat.',
                  style: small,
                ),
                TextButton.icon(
                  icon: const Icon(Icons.add),
                  label: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: field,
                    builder: (_, value, _) {
                      final count =
                          WorkspaceTransfer.decode(value.text.trim())?.length ??
                          0;
                      return Text(
                        count > 1
                            ? 'Verify and add $count workspaces'
                            : 'Verify and add workspace',
                      );
                    },
                  ),
                  onPressed: busy
                      ? null
                      : () => run(() async {
                          final value = field.text;
                          field.clear();
                          await api.importTransfer(value);
                        }),
                ),
                if (busy) const LinearProgressIndicator(),
                if (error != null)
                  Text(error!, style: const TextStyle(color: Colors.red)),
                if (widget.switching)
                  const Text(
                    'Continuing replaces the current session and stops active agent access. Cancel to leave it unchanged.',
                    style: small,
                  ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: save,
                  onChanged: busy ? null : (v) => setState(() => save = v!),
                  title: Text(
                    hasKeychain ? 'Save in Keychain' : 'Save on this device',
                  ),
                  subtitle: const Text(
                    'Sign out to remove saved tokens. Revoke them separately in UCloud.',
                  ),
                ),
                if (saved)
                  TextButton(
                    onPressed: busy ? null : () => run(forget),
                    child: const Text('Forget saved tokens'),
                  ),
                if (api.connected.isNotEmpty)
                  FilledButton(
                    onPressed: busy ? null : () => run(finish),
                    child: Text('Continue as ${api.user}'),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
