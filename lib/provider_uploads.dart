part of 'main.dart';

UploadReceipts _uploadReceipts(Cloud api, AiWallet wallet, Uri provider) {
  final store = _EditorDraft(
    api,
    wallet.project,
    jsonEncode([
      'workspace-upload',
      api.origin,
      wallet.provider,
      provider.authority,
    ]),
  );
  return UploadReceipts(store.key, store.read, store.write);
}

extension _RecoverUploads on _PlaygroundState {
  Future<void> recoverUploads() async {
    try {
      final ids = await receipts.recover();
      if (inScope && ids.isNotEmpty) update(() => pendingRemoval.addAll(ids));
    } catch (_) {
      if (mounted && inScope) {
        notice(context, 'Unable to check unfinished uploads on this device.');
      }
    }
  }

  Future<bool> prepareAttachments(List<Json> files, String prompt) async {
    final ids = files
        .map((f) => f['attachmentId'])
        .whereType<String>()
        .where((s) => s.isNotEmpty)
        .toSet();
    if (ids.isEmpty) return true;
    final connection = ucx, thread = current, choice = model;
    update(() => transfer = 'Checking attachments…');
    try {
      // Remove references BEFORE transmission. Even a lost delivery receipt
      // must never offer deletion of potentially delivered attachments.
      await receipts.release(ids, sending: true);
      if (!ready ||
          connection != ucx ||
          thread != current ||
          choice != model ||
          input.text.trim() != prompt ||
          cancelTransfer ||
          !const DeepCollectionEquality().equals(files, attachments) ||
          commandInputError(
                prompt,
                files.map((a) => a['kind'] as String).toList(),
                data,
                capabilities,
              ) !=
              null) {
        if (mounted && inScope) {
          update(() {
            attachments.removeWhere((f) => ids.contains(f['attachmentId']));
            pendingRemoval.addAll(ids);
          });
          notice(
            context,
            'Message not sent. Review unfinished uploads and attach the files again.',
          );
        }
        return false;
      }
      return true;
    } catch (error) {
      if (mounted && inScope) {
        notice(
          context,
          error is Problem ? error.text : 'Could not verify local upload records. No message sent. Check device storage and reattach the files.',
        );
      }
      return false;
    } finally {
      update(() {
        transfer = null;
        cancelTransfer = false;
      });
    }
  }
}
