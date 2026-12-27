part of 'main.dart';

class _TokenEntry extends StatefulWidget {
  const _TokenEntry({
    required this.submit,
    required this.scan,
    required this.replacing,
  });
  final ValueChanged<String> submit;
  final VoidCallback scan;
  final WorkspaceToken? replacing;
  @override
  State<_TokenEntry> createState() => _TokenEntryState();
}

class _TokenEntryState extends State<_TokenEntry> {
  final field = TextEditingController();
  bool visible = false;
  String? error, portalError;
  late final AppLifecycleListener life;
  @override
  void initState() {
    super.initState();
    life = AppLifecycleListener(onInactive: hide, onHide: hide);
  }

  void hide() {
    if (visible && mounted) setState(() => visible = false);
  }

  @override
  void dispose() {
    life.dispose();
    field.dispose();
    super.dispose();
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

  Future<void> setup() async {
    hide();
    setState(() => portalError = null);
    if (_ios) {
      final open = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (c) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Use Microsoft Edge',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Edge signs you into the website. It cannot share your browser session with this app.',
                ),
                const SizedBox(height: 16),
                const Text(
                  '1. Sign in through WAYF in Edge.\n\n2. Select your workspace and choose UCloud as the service provider. Create and copy the token.\n\n3. Return here and paste the workspace API token.',
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(c, true),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Open token setup in Edge'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('I already have a token'),
                ),
              ],
            ),
          ),
        ),
      );
      if (!mounted || open != true) return;
    }
    try {
      await openPortal();
    } catch (e) {
      if (mounted) setState(() => portalError = message(e));
    }
  }

  void submit() {
    final text = field.text.trim();
    if (text.isEmpty) return;
    hide();
    field.clear();
    if (WorkspaceTransfer.decode(text) == null) {
      setState(() => error = 'Enter a UCloud platform API token.');
      return;
    }
    FocusScope.of(context).unfocus();
    widget.submit(text);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.replacing case final old?)
        Text(
          'Replace the token for ${old.title}. The current token stays in use until verification succeeds.',
        ),
      if (_canScan) ...[
        _caption('From another device'),
        panel(
          _option(
            Icons.qr_code_scanner,
            'Scan a transfer code',
            'Automatically verify the received tokens',
            () {
              hide();
              widget.scan();
            },
          ),
        ),
      ],
      _caption('Manual entry'),
      _accessPanel([
        TextField(
          controller: field,
          obscureText: !visible,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          keyboardType: TextInputType.visiblePassword,
          onChanged: (_) {
            if (error != null) setState(() => error = null);
          },
          onSubmitted: (_) => submit(),
          decoration: InputDecoration(
            labelText: 'Workspace API token',
            suffixIcon: IconButton(
              tooltip: visible ? 'Hide token' : 'Show token',
              onPressed: () => setState(() => visible = !visible),
              icon: Icon(visible ? Icons.visibility_off : Icons.visibility),
            ),
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'This token grants your account permissions. Keep it private.',
          style: small,
        ),
        if (error != null) _accessError(error!),
        const SizedBox(height: 14),
        ValueListenableBuilder(
          valueListenable: field,
          builder: (_, v, child) {
            final count = WorkspaceTransfer.decode(v.text.trim())?.length ?? 0;
            return FilledButton(
              onPressed: v.text.trim().isEmpty ? null : submit,
              child: Text(
                widget.replacing != null
                    ? 'Verify replacement'
                    : count > 1
                    ? 'Verify $count tokens'
                    : 'Verify and add workspace',
              ),
            );
          },
        ),
      ]),
      _caption('Need a token?'),
      panel(
        _option(
          Icons.open_in_new,
          _ios ? 'Set up with Microsoft Edge' : 'Open UCloud token setup',
          _ios
              ? 'See how to create a token'
              : 'Choose UCloud as the service provider',
          setup,
        ),
      ),
      if (portalError != null) _accessError(portalError!),
    ],
  );
}
