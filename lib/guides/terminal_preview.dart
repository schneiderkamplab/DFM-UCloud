import 'package:flutter/material.dart';

import 'catalog.dart';
import 'progress.dart';
import 'spotlight.dart';

/// Inert practice surface. It never creates an SSH client or accesses keys.
class TerminalPreview extends StatefulWidget {
  const TerminalPreview(this.book, this.start, {super.key});
  final GuideBook book;
  final int? start;
  @override
  State<TerminalPreview> createState() => _TerminalPreviewState();
}

class _TerminalPreviewState extends State<TerminalPreview> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await spotlight(context, widget.book, Guide.terminal, from: widget.start);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Terminal · Offline example')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: Icon(Icons.history),
                        title: Text('Browse existing tmux sessions'),
                        subtitle: Text('analysis · 2 windows'),
                      ),
                      ListTile(
                        leading: Icon(Icons.key),
                        title: Text('Private key'),
                        subtitle: Text('Example device key'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Material(
                  color: const Color(0xff162236),
                  borderRadius: BorderRadius.circular(14),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 14,
                          runSpacing: 12,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            for (final pair in const [
                              ('Reset zoom', Icons.zoom_out_map),
                              (
                                'tmux windows and panes',
                                Icons.view_week_outlined,
                              ),
                              ('New tmux window', Icons.add_box_outlined),
                              ('Detach tmux', Icons.logout),
                            ])
                              GuideAnchor(
                                pair.$1,
                                Icon(pair.$2, color: Colors.white, size: 28),
                              ),
                          ],
                        ),
                        const Divider(height: 32),
                        const Text(
                          '  1  shell      2  analysis',
                          style: TextStyle(
                            color: Color(0xff73e4d7),
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 24),
                        const Text(
                          'example  ~  ▋',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 72),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
