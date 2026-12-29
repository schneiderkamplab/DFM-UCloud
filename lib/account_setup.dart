part of 'main.dart';

class AccountSetup extends StatefulWidget {
  final Cloud api;
  final VoidCallback ready, cancel;
  const AccountSetup(this.api, this.ready, this.cancel, {super.key});
  @override
  State<AccountSetup> createState() => _AccountSetupState();
}

class _AccountSetupState extends State<AccountSetup> {
  late final user = widget.api.user;
  Cloud get api => widget.api;
  bool busy = false, sent = false;
  String? error;
  (int, String)? terms;
  bool get active => mounted && !api.closed && api.user == user;
  @override
  void initState() {
    super.initState();
    if (api.needsAgreement) check(initial: true);
  }

  Future<(int, String)> readTerms() async {
    final data = await api.request('sla');
    if (data['version'] is! int ||
        data['text'] is! String ||
        (data['text'] as String).trim().isEmpty) {
      throw const FormatException();
    }
    return (data['version'] as int, data['text'] as String);
  }

  Future<void> check({bool initial = false, bool accept = false}) async {
    if (busy || !active) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (accept) {
        final previous = terms;
        if (previous == null ||
            sent ||
            !await confirm(
              context,
              'Accept version ${previous.$1}?',
              'I have read and accept the terms of service as $user.',
            )) {
          return;
        }
        if (!active) return;
        final latest = await readTerms();
        if (!active) return;
        if (latest != previous) {
          terms = latest;
          error = 'The terms changed. Review the new agreement first.';
          return;
        }
        sent = true;
        await api.request('sla/accept', body: {'version': latest.$1});
      }
      if (!active) return;
      if (!initial) await api.checkAccount();
      if (!active) return;
      if (!api.needsAgreement && !api.needsSecurity) {
        widget.ready();
        return;
      }
      if (api.needsAgreement) {
        final current = await readTerms();
        if (sent && current == terms) {
          error = 'Acceptance is not confirmed. Check status again or sign out and reconnect.';
        } else {
          sent = false;
          terms = current;
        }
      } else if (!accept) {
        error = 'Two-factor setup is still required.';
      }
    } catch (_) {
      error = sent
          ? 'Acceptance could not be verified. Check status before continuing.'
          : 'Could not check the account. Retry or sign out and reconnect.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Finish account setup'),
      actions: [
        TextButton(
          onPressed: busy ? null : widget.cancel,
          child: const Text('Sign out'),
        ),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(user),
              if (busy) const LinearProgressIndicator(),
              if (api.needsAgreement) ...[
                Text(
                  'Terms of service',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                if (terms case final value?) ...[
                  Text('Version ${value.$1}'),
                  AssistantReply(value.$2, document: true),
                  if (!sent)
                    FilledButton(
                      onPressed: busy ? null : () => check(accept: true),
                      child: const Text('Review acceptance'),
                    ),
                ],
              ] else ...[
                Text(
                  'Set up two-factor authentication',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const Text(
                  'Complete setup in UCloud, then return here to check your account.',
                ),
                FilledButton(
                  onPressed: busy || api.demo
                      ? null
                      : () async {
                          try {
                            await openWeb('${api.origin}/app/users/settings');
                          } catch (_) {
                            if (mounted) {
                              setState(
                                () => error = 'Open UCloud account settings in your browser.',
                              );
                            }
                          }
                        },
                  child: const Text('Open account security'),
                ),
              ],
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              OutlinedButton(
                onPressed: busy ? null : () => check(),
                child: const Text('Check status'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
