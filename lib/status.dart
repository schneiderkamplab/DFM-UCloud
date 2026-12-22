import 'dart:async';

import 'package:flutter/material.dart';
import 'package:html/parser.dart' as html;

import 'apple_transport.dart';
import 'cloud.dart';

const statusUrl = 'https://status.cloud.sdu.dk/';
typedef ServiceEvent = ({
  bool ongoing,
  String title,
  String period,
  String summary,
});

List<ServiceEvent> serviceEvents(String source) {
  final events = html.parse(source).querySelector('#events');
  if (events == null) throw const FormatException();
  final result = <ServiceEvent>[];
  for (final section in events.querySelectorAll('.month')) {
    final label = section.text.trim();
    if (label != 'Ongoing' && label != 'Upcoming') continue;
    final list = section.nextElementSibling;
    if (list == null || !list.classes.contains('hist')) {
      throw const FormatException();
    }
    for (final item in list.children) {
      String field(String selector) =>
          item
              .querySelector(selector)
              ?.text
              .trim()
              .replaceAll(RegExp(r'\s+'), ' ') ??
          '';
      final title = field('h2');
      if (title.isEmpty) continue;
      result.add((
        ongoing: label == 'Ongoing',
        title: title,
        period: field('.period'),
        summary: field('.summary'),
      ));
    }
  }
  return [
    ...result.where((e) => e.ongoing),
    ...result.where((e) => !e.ongoing),
  ];
}

class ServiceStatus extends StatefulWidget {
  final Future<List<ServiceEvent>> Function()? fetch;
  const ServiceStatus({super.key, this.fetch});
  @override
  State<ServiceStatus> createState() => _ServiceStatusState();
}

class _ServiceStatusState extends State<ServiceStatus> {
  Timer? timer;
  List<ServiceEvent>? events;
  bool loading = false;
  RequestClient? client;
  @override
  void initState() {
    super.initState();
    refresh();
    timer = Timer.periodic(const Duration(minutes: 5), (_) => refresh());
  }

  @override
  void dispose() {
    timer?.cancel();
    client?.close();
    super.dispose();
  }

  Future<List<ServiceEvent>> fetch() async {
    client = RequestClient();
    final (code, body) = await client!
        .request(Uri.parse(statusUrl), const {}, null)
        .timeout(const Duration(seconds: 15));
    if (code != 200) throw const FormatException();
    return serviceEvents(body);
  }

  Future<void> refresh() async {
    if (loading) return;
    loading = true;
    try {
      events = await (widget.fetch ?? fetch)();
    } catch (_) {
      events = null;
    } finally {
      client?.close();
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = events;
    final count = list?.where((e) => e.ongoing).length ?? 0;
    final label = list == null
        ? (loading ? 'Checking SDU status…' : 'SDU status unavailable')
        : list.isEmpty
        ? 'No ongoing or upcoming events'
        : '$count ongoing · ${list.length - count} upcoming · ${list.first.title}';
    return SizedBox(
      height: 36,
      child: TextButton(
        onPressed: () => showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('SDU service events'),
            scrollable: true,
            content: SizedBox(
              width: 510,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (list == null || list.isEmpty)
                    Text(label)
                  else
                    for (final event in list) ...[
                      Text(
                        '${event.ongoing ? "Ongoing" : "Upcoming"} · ${event.period}',
                        style: Theme.of(c).textTheme.labelMedium,
                      ),
                      Text(
                        event.title,
                        style: Theme.of(c).textTheme.titleMedium,
                      ),
                      Text(event.summary),
                      const SizedBox(height: 16),
                    ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  try {
                    await openWeb(statusUrl);
                  } catch (_) {
                    if (c.mounted) {
                      ScaffoldMessenger.of(c).showSnackBar(
                        const SnackBar(
                          content: Text('Could not open SDU status.'),
                        ),
                      );
                    }
                  }
                },
                child: const Text('Open SDU status'),
              ),
              TextButton(
                onPressed: () {
                  Navigator.pop(c);
                  refresh();
                },
                child: const Text('Refresh'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
        child: Row(
          children: [
            Icon(
              count > 0 ? Icons.warning_amber : Icons.info_outline,
              size: 17,
              color: count > 0 ? const Color(0xff995300) : null,
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(label, overflow: TextOverflow.ellipsis)),
            const Icon(Icons.chevron_right, size: 17),
          ],
        ),
      ),
    );
  }
}
