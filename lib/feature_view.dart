part of 'main.dart';

Future<bool> _enabledFor(Cloud api, String? project, String feature) async {
  final flags = (await api.request(
    'features/retrieveEnabled',
    project: project,
  ))['items'];
  if (flags is! List || flags.any((v) => v is! String)) {
    throw Problem('Could not read the available features.');
  }
  return flags.contains(feature);
}

Future<void> _requirePrivateApps(Cloud api, String? scope) async {
  if (!await _enabledFor(api, scope, 'custom-applications')) {
    throw Problem(
      'Private applications are no longer enabled. Your changes were not sent.',
    );
  }
}

// Resolve capabilities once per visit. Never inherit another workspace's result.
class _FeatureView extends StatefulWidget {
  final Cloud api;
  final String? scope;
  final String feature;
  final Widget Function(bool) content;
  _FeatureView(this.api, this.scope, this.feature, this.content)
    : super(key: ValueKey((api, api.user, scope, feature)));

  @override
  State<_FeatureView> createState() => _FeatureViewState();
}

class _FeatureViewState extends State<_FeatureView> {
  Future<bool> load() => _enabledFor(widget.api, widget.scope, widget.feature);
  late Future<bool> result = load();

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: result,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (!snapshot.hasError) return widget.content(snapshot.data == true);
      return Column(
        children: [
          TextButton.icon(
            icon: const Icon(Icons.refresh),
            label: Text(
              widget.feature == 'usage-v2'
                  ? 'Showing legacy reports · Retry feature check'
                  : 'Private tools unavailable · Retry feature check',
            ),
            onPressed: () => setState(() {
              result = load();
            }),
          ),
          Expanded(child: widget.content(false)),
        ],
      );
    },
  );
}
