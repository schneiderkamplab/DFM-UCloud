import 'dart:async';

import 'package:flutter/material.dart';
import 'package:html/parser.dart' as html;

import 'apple_transport.dart';
import 'cloud.dart';
import 'sections.dart';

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

// Never assign a timezone to a date supplied only as a human-readable label.
String servicePeriod(BuildContext context, String period) {
  final dates = RegExp(
    r'\b\d{4}-\d\d-\d\d[T ]\d\d:\d\d(?::\d\d(?:\.\d+)?)?(?:Z|[+-]\d\d:?\d\d)\b',
  );
  return period.replaceAllMapped(dates, (match) {
    final value = match[0]!;
    final local = DateTime.tryParse(value)?.toLocal();
    if (local == null) return value;
    return '${MaterialLocalizations.of(context).formatShortDate(local)} · ${TimeOfDay.fromDateTime(local).format(context)} local time';
  });
}

Future<List<ServiceEvent>> loadServiceEvents(RequestClient client) async {
  final (code, body) = await client
      .request(Uri.parse(statusUrl), const {}, null)
      .timeout(const Duration(seconds: 15));
  if (code != 200) throw const FormatException();
  return serviceEvents(body);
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
  final revision = ValueNotifier<int>(0);
  DateTime? lastSuccess;
  bool loading = false, failed = false;
  RequestClient? client;
  @override
  void initState() {
    super.initState();
    refresh();
    timer = Timer.periodic(const Duration(minutes: 5), (_) => refresh());
  }

  @override
  void dispose() {
    revision.dispose();
    timer?.cancel();
    client?.close();
    super.dispose();
  }

  Future<List<ServiceEvent>> fetch() async {
    client = RequestClient();
    return loadServiceEvents(client!);
  }

  Future<void> refresh() async {
    if (loading) return;
    if (!mounted) return;
    setState(() => loading = true);
    revision.value++;
    try {
      events = await (widget.fetch ?? fetch)();
      lastSuccess = DateTime.now();
      failed = false;
    } catch (_) {
      failed = true;
    } finally {
      client?.close();
      if (mounted) {
        setState(() => loading = false);
        revision.value++;
      }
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
          builder: (c) => ListenableBuilder(
            listenable: revision,
            builder: (c, _) {
              final local = MaterialLocalizations.of(c);
              return AlertDialog(
                title: const Text('SDU service events'),
                scrollable: true,
                content: SizedBox(
                  width: 510,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (loading) const LinearProgressIndicator(),
                      if (lastSuccess != null)
                        Text(
                          'Last updated ${local.formatShortDate(lastSuccess!)} · ${TimeOfDay.fromDateTime(lastSuccess!).format(c)} local time',
                        ),
                      if (failed)
                        SettingNotice(
                          events == null ? 'SDU status unavailable' : 'Refresh failed. Showing the last known events.',
                          warning: true,
                        ),
                      if (events == null && loading)
                        const Text('Checking SDU status…'),
                      if (events?.isEmpty == true)
                        const Text('No ongoing or upcoming events'),
                      if (events?.isNotEmpty == true) ...[
                        const SizedBox(height: 12),
                        for (final ongoing in [true, false])
                          if (events!.any((e) => e.ongoing == ongoing))
                            SettingsSection(ongoing ? 'Ongoing' : 'Upcoming', [
                              for (final event in events!.where(
                                (e) => e.ongoing == ongoing,
                              )) ...[
                                Text(
                                  event.title,
                                  style: Theme.of(c).textTheme.titleMedium,
                                ),
                                if (event.period.isNotEmpty)
                                  Text(
                                    servicePeriod(c, event.period),
                                    style: Theme.of(c).textTheme.labelMedium,
                                  ),
                                Text(event.summary),
                                const SizedBox(height: 12),
                              ],
                            ]),
                        const Text(
                          'Times without a time zone are shown as published by SDU.',
                        ),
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
                    onPressed: loading ? null : refresh,
                    child: const Text('Refresh'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: const Text('Close'),
                  ),
                ],
              );
            },
          ),
        ),
        child: Row(
          children: [
            Icon(
              count > 0 ? Icons.warning_amber : Icons.info_outline,
              size: 17,
              color: count > 0 ? Theme.of(context).colorScheme.error : null,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                failed && list != null ? 'Last known · $label' : label,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Icon(Icons.chevron_right, size: 17),
          ],
        ),
      ),
    );
  }
}
