part of 'main.dart';

class TokenLogin extends StatefulWidget {
  final PlatformCloud? current;
  final ValueChanged<PlatformCloud>? onUse;
  final ValueChanged<bool>? onCommit;
  final VoidCallback? onClose;
  final bool switching, scan, add;
  final Future<String?> Function(BuildContext) scanner;
  const TokenLogin({
    super.key,
    this.current,
    this.onUse,
    this.onClose,
    this.onCommit,
    this.switching = false,
    this.scan = false,
    this.add = false,
    this.scanner = scanTokenQr,
  });
  @override
  State<TokenLogin> createState() => _TokenLoginState();
}

class _TokenLoginState extends State<TokenLogin> {
  static const _saveKey = 'saveWorkspaceTokens';
  late final PlatformCloud api;
  bool saveDefault = true;

  bool busy = false, save = false, transferred = false, adding = false;
  int received = 0, done = 0, total = 0;
  String? error, retry;
  WorkspaceToken? replacing;
  Timer? expiry;
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    api = widget.current?.draft() ?? PlatformCloud();
    adding = widget.add || widget.scan;
    initialize();
  }

  Future<void> initialize() async {
    await run(() async {
      if (widget.current == null) {
        await api.restoreTokens(progress: progress);
      }
      if (!mounted) return;
      try {
        final prefs = await SharedPreferences.getInstance();
        saveDefault = prefs.getBool(_saveKey) ?? true;
      } catch (_) {
        // Do not override a possible opt-out when preferences cannot be read.
        saveDefault = api.remembered;
      }
      save = !api.storageUnavailable && (api.remembered || saveDefault);
      adding = adding || api.total == 0;
    });
    if (widget.scan && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) scan();
      });
    }
  }

  void watchExpiry() {
    expiry?.cancel();

    expiry = _watchExpiry(api, () {
      if (mounted) setState(watchExpiry);
    });
  }

  @override
  void dispose() {
    expiry?.cancel();
    scroll.dispose();
    if (!transferred) api.close();
    super.dispose();
  }

  void progress(int i, int n) {
    if (mounted) {
      setState(() {
        total = n;
        done = i;
      });
    }
  }

  void top() {
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    top();
    setState(() {
      busy = true;
      error = null;
      total = done = 0;
    });
    try {
      await task();
    } on PlatformException {
      error =
          'Could not update secure storage. Unlock your device and try again.';
    } catch (e) {
      error = message(e);
    } finally {
      if (mounted) {
        watchExpiry();
        setState(() => busy = false);
      }
    }
  }

  Future<void> scan() async {
    final input = await widget.scanner(context);
    if (!mounted) return;
    if (input != null) {
      receive(input);
    } else if (widget.scan &&
        adding &&
        (widget.onClose != null || api.total == 0)) {
      close();
    }
  }

  void receive(String input) {
    received = WorkspaceTransfer.decode(input)?.length ?? 0;
    adding = false;
    retry = input;
    run(() async {
      await api.importTransfer(input, progress: progress, replace: replacing);
      retry = null;
      replacing = null;
    });
  }

  void reset() {
    received = 0;
    retry = null;
    replacing = null;
    error = null;
  }

  void add([WorkspaceToken? token]) {
    top();
    setState(() {
      reset();
      replacing = token;
      adding = true;
    });
  }

  void review() {
    top();
    setState(() {
      reset();
      adding = false;
    });
  }

  void recheck() {
    reset();
    run(() async {
      if (api.storageUnavailable && api.total == 0) {
        await api.restoreTokens(progress: progress);
        save = !api.storageUnavailable && (api.remembered || saveDefault);
      } else {
        await api.recheck(progress: progress);
      }
    });
  }

  Future<void> finish() async {
    api.excludeExpired();
    if (api.connected.isEmpty) {
      setState(() {});
      return;
    }
    if (widget.switching &&
        !await confirm(
          context,
          'Switch workspace access?',
          'Continuing replaces the current session and stops active agent access.',
        )) {
      return;
    }
    if (!mounted) return;
    api.excludeExpired();
    if (api.connected.isEmpty) {
      setState(() {});
      return;
    }
    committing = true;
    await run(() async {
      if (save) {
        await api.saveTokens();
      } else if (api.remembered) {
        await CredentialStore.workspaces.delete();
      }
      if (!mounted) return;
      if (!api.storageUnavailable && save != saveDefault) {
        bool persisted = false;
        try {
          final prefs = await SharedPreferences.getInstance();
          persisted = await prefs.setBool(_saveKey, save);
        } catch (_) {
          // Credential storage succeeded. Only the device default failed.
        }
        if (!mounted) return;
        if (!persisted) {
          notice(
            context,
            'Could not remember your saving preference. Check it next time.',
          );
        }
      }
      api.remembered = save;
      transferred = true;
      if (widget.onUse != null) {
        widget.onUse!(api);
      } else {
        Navigator.pop(context, api);
      }
    });
    committing = false;
  }

  Future<void> forgetAll() async {
    if (!await confirm(
          context,
          'Forget saved tokens?',
          'Remove all saved API tokens from this device now? This does not revoke them in UCloud.',
        ) ||
        !mounted) {
      return;
    }
    committing = true;
    await run(() async {
      await CredentialStore.workspaces.delete();
      api.remembered = save = false;
      widget.current?.remembered = false;
      if (mounted) close();
    });
    committing = false;
  }

  void close() {
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      Navigator.pop(context);
    }
  }

  bool _committing = false;
  bool get committing => _committing;
  set committing(bool value) {
    _committing = value;
    if (mounted) widget.onCommit?.call(value);
  }

  Future<void> remove(String title, VoidCallback change) async {
    final last = api.total == 1 && api.remembered;
    if (!await confirm(
          context,
          'Remove $title?',
          last
              ? 'Forget the last saved token on this device now? This does not revoke it in UCloud.'
              : 'This removes access when you continue. Revoke the token separately in UCloud.',
        ) ||
        !mounted) {
      return;
    }
    if (last) {
      committing = true;
      await run(() async {
        await CredentialStore.workspaces.delete();
        api.remembered = false;
        save = saveDefault;
        widget.current?.remembered = false;
      });
      committing = false;
      if (!mounted || error != null) return;
    }
    setState(() {
      reset();
      change();
    });
    if (api.total == 0) {
      if (last && !widget.switching) {
        Navigator.pop(context);
        return;
      }
      add();
    }
  }

  Widget tokenRow(WorkspaceToken t) {
    final valid = t.expires.isAfter(DateTime.now());
    return ListTile(
      leading: Icon(
        valid ? Icons.check_circle_outline : Icons.schedule,
        color: valid ? sea : amber,
      ),
      title: Text(t.title),
      subtitle: Text(
        valid
            ? 'Verified · Expires ${MaterialLocalizations.of(context).formatShortDate(t.expires.toLocal())}'
            : 'Expired · Replace this token',
      ),
      trailing: PopupMenuButton<String>(
        tooltip: 'Options for ${t.title}',
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          child: Text(
            'Manage',
            style: TextStyle(color: blue, fontWeight: FontWeight.w600),
          ),
        ),
        onSelected: (value) {
          switch (value) {
            case 'qr':
              showTokenQr(context, t);
            case 'replace':
              add(t);
            case 'remove':
              remove(t.title, () => api.remove(t.project));
          }
        },
        itemBuilder: (_) => [
          if (valid)
            const PopupMenuItem(value: 'qr', child: Text('Show QR code')),
          const PopupMenuItem(value: 'replace', child: Text('Replace token')),
          const PopupMenuItem(
            value: 'remove',
            child: Text('Remove from device'),
          ),
        ],
      ),
    );
  }

  Widget summary() {
    final failed = retry != null && !busy;
    return Semantics(
      liveRegion: true,
      child: _accessPanel([
        if (received > 0) ...[
          Text(
            'Received ${_count(received, "API token")}',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: navy,
            ),
          ),
          const SizedBox(height: 6),
        ],
        if (busy) ...[
          Text(total == 0 ? 'Please wait…' : 'Verifying · $done of $total'),
          const SizedBox(height: 12),
          LinearProgressIndicator(value: total == 0 ? null : done / total),
        ] else ...[
          if (failed)
            Text(
              'Nothing was added. Your existing workspaces are unchanged.',
              style: strong,
            )
          else if (api.total > 0)
            Text(
              _status(api),
              style: TextStyle(
                color: api.issues.isEmpty && !api.expired ? sea : amber,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
          if (widget.onUse != null && api.total > 0 && !api.storageUnavailable)
            Text(
              received > 0
                  ? 'Review the workspaces before switching access.'
                  : api.remembered
                  ? 'Saved on this device'
                  : 'In this session only',
              style: small,
            ),
          if (api.storageUnavailable)
            const Text(
              'Secure storage unavailable. Unlock your device to access saved tokens.',
            ),
          if (error != null) _accessError(error!),
          if (failed)
            OutlinedButton(
              onPressed: () => receive(retry!),
              child: const Text('Retry verification'),
            )
          else if (api.total > 0 || api.storageUnavailable)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                if (api.checkedAt != null)
                  Text(_checked(context, api), style: small),
                TextButton(
                  onPressed: recheck,
                  child: const Text('Check again'),
                ),
              ],
            ),
        ],
      ]),
    );
  }

  Widget content() {
    if (adding && !busy) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.onUse != null &&
              !widget.add &&
              api.total == 0 &&
              !api.storageUnavailable)
            const SettingNotice(
              'No sign-in tokens on this device. Add a workspace below or receive access from another device.',
            ),
          if (api.storageUnavailable)
            _accessError(
              'Secure storage unavailable. You can connect without saving.',
            ),
          _TokenEntry(submit: receive, scan: scan, replacing: replacing),
          if (api.total > 0)
            TextButton(
              onPressed: review,
              child: const Text('Back to workspaces'),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        summary(),
        if (!busy) ...[
          if (api.connected.isEmpty || retry != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: OutlinedButton(
                onPressed: () => add(replacing),
                child: Text(
                  replacing == null
                      ? 'Add a workspace'
                      : 'Try another replacement',
                ),
              ),
            ),
          if (api.issues.isNotEmpty) ...[
            _caption('Needs attention'),
            panel(
              Column(
                children: [
                  for (final (i, issue) in api.issues.indexed)
                    ListTile(
                      leading: Icon(Icons.info_outline, color: amber),
                      title: Text(
                        'Token ${i + 1} · ${switch (issue) {
                          TokenIssue.expired => 'Expired',
                          TokenIssue.offline => 'Could not reach UCloud',
                          TokenIssue.unverified => 'Not verified',
                        }}',
                      ),
                      subtitle: const Text(
                        'Kept for retry. No workspace access.',
                      ),
                      trailing: IconButton(
                        tooltip: 'Remove unverified token ${i + 1}',
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: () => remove(
                          'unverified token ${i + 1}',
                          () => api.removeIssue(i),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (api.connected.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text('Workspaces · ${api.user}', style: strong),
                  ),
                  if (retry == null)
                    TextButton(
                      onPressed: () => add(),
                      child: const Text('Add a workspace'),
                    ),
                ],
              ),
            ),
            panel(
              Column(
                children: [
                  for (final (i, t) in api.connected.indexed) ...[
                    if (i > 0) const Divider(height: 1),
                    tokenRow(t),
                  ],
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget footer() => Material(
    color: surfaceCard,
    shape: Border(top: BorderSide(color: line)),
    child: SafeArea(
      top: false,
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 510),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!api.storageUnavailable)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: save,
                    onChanged: (value) async {
                      if (api.remembered &&
                          save &&
                          !await confirm(
                            context,
                            'Forget saved tokens on Continue?',
                            'All saved tokens will be removed from this device. This does not revoke them in UCloud.',
                          )) {
                        return;
                      }
                      if (mounted) setState(() => save = value!);
                    },
                    title: Text(
                      Platform.isIOS || Platform.isMacOS
                          ? 'Save in Keychain'
                          : 'Save securely on this device',
                    ),
                    subtitle: save
                        ? const Text('Sign out to remove saved tokens.')
                        : null,
                  ),
                FilledButton(
                  onPressed: finish,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(44, 50),
                  ),
                  child: Text(
                    api.issues.contains(TokenIssue.expired)
                        ? 'Continue with ${_count(api.connected.length, "workspace")}'
                        : 'Continue as ${api.user}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final backToReview = adding && api.total > 0;
    return PopScope(
      canPop: !backToReview && !committing,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && backToReview && widget.onUse == null) review();
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: widget.onUse == null,
          title: Text(
            adding
                ? 'Add a workspace'
                : widget.onUse == null
                ? 'Workspace access'
                : 'Sign-in tokens',
          ),
          actions: [
            if (!adding && !busy && api.remembered)
              PopupMenuButton<String>(
                tooltip: 'Storage options',
                onSelected: (_) => forgetAll(),
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'forget',
                    child: Text('Forget saved tokens'),
                  ),
                ],
              ),
          ],
        ),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 510),
              child: SingleChildScrollView(
                controller: scroll,
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                child: content(),
              ),
            ),
          ),
        ),
        bottomNavigationBar:
            !adding && !busy && api.connected.isNotEmpty && !api.expired
            ? footer()
            : null,
      ),
    );
  }
}
