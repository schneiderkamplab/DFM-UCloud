import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import 'chat_engine.dart';

/// Render model output as untrusted text. Never fetch images or launch links.
class AssistantReply extends StatelessWidget {
  const AssistantReply(this.text, {super.key, this.document = false});
  final bool document;

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final styles = MarkdownStyleSheet.fromTheme(theme);
    return SelectionArea(
      child: MarkdownBody(
        data: document ? text : assistantText(text),
        styleSheet: styles.copyWith(
          code: styles.code?.copyWith(fontSize: 13),
          codeblockDecoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
          ),
        ),
        imageBuilder: (_, _, alt) =>
            Text(alt == null || alt.isEmpty ? '[Image]' : '[Image: $alt]'),
        onTapLink: (_, href, _) {
          if (href == null) return;
          showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Link address'),
              content: SingleChildScrollView(child: SelectableText(href)),
              actions: [
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
