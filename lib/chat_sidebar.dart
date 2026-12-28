part of 'main.dart';

enum _ChatAction { rename, delete }

extension _ChatNavigation on _AssistantChatState {
  Widget newChatButton({VoidCallback? close}) => FilledButton.icon(
    onPressed: busy || loading
        ? null
        : () {
            close?.call();
            selectChat(null);
          },
    icon: const Icon(Icons.add, size: 19),
    label: const Text('New chat'),
  );

  Widget chatList({VoidCallback? close}) {
    final local = MaterialLocalizations.of(context);
    return Material(
      color: surfaceCard,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: newChatButton(close: close),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 12, 8),
              child: Text('Recent chats', style: strong),
            ),
            Expanded(
              child: history.chats.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text('Your chats will appear here.', style: small),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      itemCount: history.chats.length,
                      itemBuilder: (c, index) {
                        final chat = history.chats[index];
                        final date = chat.updated.toLocal();
                        final stamp = DateUtils.isSameDay(date, DateTime.now())
                            ? TimeOfDay.fromDateTime(date).format(c)
                            : local.formatShortDate(date);
                        final selected = chat == history.current;
                        return Padding(
                          key: ObjectKey(chat),
                          padding: const EdgeInsets.only(bottom: 4),
                          child: ListTile(
                            contentPadding: const EdgeInsets.only(
                              left: 12,
                              right: 2,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            selected: selected,
                            selectedTileColor: selectionTint,
                            title: Text(
                              chat.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              !selected && chat.draft.isNotEmpty
                                  ? 'Draft · $stamp'
                                  : stamp,
                              style: small,
                            ),
                            onTap: busy
                                ? null
                                : () {
                                    close?.call();
                                    selectChat(chat);
                                  },
                            trailing: PopupMenuButton<_ChatAction>(
                              tooltip: 'Chat options',
                              enabled: !busy,
                              onSelected: (value) => editChat(chat, value),
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: _ChatAction.rename,
                                  child: Text('Rename'),
                                ),
                                PopupMenuItem(
                                  value: _ChatAction.delete,
                                  child: Text('Delete'),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            const Divider(height: 1),
            if (!widget.api.demo)
              ListTile(
                enabled: !loading && !busy,
                leading: Icon(
                  history.enabled ? Icons.history : Icons.history_toggle_off,
                ),
                title: Text(
                  history.enabled ? 'Saved on this device' : 'Session only',
                ),
                subtitle: Text(
                  history.enabled ? 'Manage history' : 'Turn on local history',
                  style: small,
                ),
                onTap: privacy,
              ),
          ],
        ),
      ),
    );
  }
}
