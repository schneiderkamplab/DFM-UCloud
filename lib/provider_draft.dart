part of 'main.dart';

extension _WorkspaceChatDraft on _PlaygroundState {
  Future<void> localDraft({required bool save}) async {
    final account = widget.home.api,
        wallet = widget.wallet,
        thread = current,
        choice = model;
    final draft = _EditorDraft(
      account,
      wallet.project,
      jsonEncode([
        'workspace-ai',
        wallet.provider,
        thread,
        if (thread.isEmpty) choice,
      ]),
    );
    final text = input.text;
    bool valid() =>
        inScope &&
        account == widget.home.api &&
        !account.closed &&
        wallet.project == widget.home.project &&
        current == thread &&
        model == choice &&
        input.text == text &&
        !loading;
    if (!valid()) return;
    try {
      final existing = await draft.read();
      if (!mounted || !valid()) return;
      if (save) {
        if (text.trim().isEmpty) return;
        if (!await confirm(
              context,
              existing == null
                  ? 'Save text on this device?'
                  : 'Replace saved text?',
              _describe([
                wallet.title,
                wallet.provider,
                choice,
                'Only your prompt text is saved in secure storage. Attachments are excluded. It stays here until you delete it.',
              ]),
            ) ||
            !valid()) {
          return;
        }
        if ((await draft.read())?['saved'] != existing?['saved'] || !valid()) {
          if (mounted) notice(context, 'Saved text changed. Review it again.');
          return;
        }
        await draft.write({'text': text});
        if (mounted && valid()) notice(context, 'Prompt saved on this device.');
        return;
      }
      final previous = existing?['data']?['text'];
      if (previous is! String || previous.isEmpty) {
        notice(context, 'No saved text for this conversation.');
        return;
      }
      final action = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          scrollable: true,
          title: const Text('Saved prompt'),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _describe([wallet.title, wallet.provider, choice]),
                style: small,
              ),
              const SizedBox(height: 12),
              SelectableText(previous),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, 'delete'),
              child: const Text('Delete saved text'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, 'restore'),
              child: Text(text.isEmpty ? 'Restore text' : 'Append text'),
            ),
          ],
        ),
      );
      if (!mounted || !valid()) return;
      if (action == 'delete') {
        if (!await confirm(
              context,
              'Delete saved text?',
              'Only this local copy will be removed.',
            ) ||
            !valid()) {
          return;
        }
        if ((await draft.read())?['saved'] != existing?['saved'] || !valid()) {
          return;
        }
        await draft.write(null);
        if (mounted && valid()) notice(context, 'Saved text deleted.');
      } else if (action == 'restore') {
        input.text = [if (text.isNotEmpty) text, previous].join('\n');
      }
    } catch (e) {
      if (mounted) notice(context, message(e));
    }
  }
}

// Only a locator is persisted. Reopening always uses the current server listing.
Future<void> rememberConversation(
  Cloud api,
  AiWallet wallet,
  String thread,
) async {
  if (api.closed || thread.isEmpty) return;
  try {
    await _EditorDraft(
      api,
      wallet.project,
      'last-workspace-chat',
    ).write({'provider': wallet.provider, 'thread': thread});
  } catch (_) {
    /* Optional when secure storage is unavailable. */
  }
}

Future<(String, String)?> lastConversation(Cloud api, String? project) async {
  try {
    final locator = (await _EditorDraft(
      api,
      project,
      'last-workspace-chat',
    ).read())?['data'];
    if (api.closed) return null;
    if (locator case {'provider': String provider, 'thread': String thread}) {
      return (provider, thread);
    }
  } catch (_) {
    /* Continue with the provider's ordering. */
  }
  return null;
}
