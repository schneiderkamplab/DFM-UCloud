part of 'main.dart';

double _hitHeight(BuildContext context, double desktop) =>
    switch (Theme.of(context).platform) {
      TargetPlatform.iOS => 44,
      TargetPlatform.android => 48,
      _ => desktop,
    };

class _History {
  final jobs = <String, Json>{};
  final cursors = <String>{};
  String? next;
  bool loaded = false;
  String outcome = 'All outcomes';
}

class _WorkspaceView extends ViewMemory {
  final drives = _DriveMemory();
  String network = 'ingresses';
  bool threads = false;
  DateTimeRange? reportPeriod;
  int usageDays = 7;
  bool legacyUsage = false;
  String? aiProvider;
  int catalogTab = 0;
  String discoveryMode = 'ALL', discoveryProvider = '';
  Map<String, String> get discovery => {
    if (discoveryMode != 'ALL') 'discovery': discoveryMode,
    if (discoveryMode == 'SELECTED') 'selected': discoveryProvider,
  };
  Json? catalogCategory;
  String catalogQuery = "";
  final expanded = <String>{};

  var history = _History();
  String group = 'Usage';

  bool pendingMembers = false;
  String? jobs, provider;
  _MemberFilter members = _MemberFilter.all;
  _BalanceFilter balance = _BalanceFilter.all;
}

extension _Location on _HomeState {
  String get locationKey => 'lastView.${sha256.convert(utf8.encode(api.user))}';
  String scopeDigest(String? id) =>
      sha256.convert(utf8.encode(jsonEncode(id))).toString();
  Future<void> rememberLocation() async {
    if (api.demo) return;
    locationChecked = true;
    final value = '${scopeDigest(project)}:${viewMemory.encode(tab)}';
    try {
      await (await SharedPreferences.getInstance()).setString(
        locationKey,
        value,
      );
    } catch (_) {}
  }

  Future<bool> resumeLocation(
    Map<String?, String> directory,
    int ticket,
  ) async {
    if (locationChecked || api.demo) return false;
    locationChecked = true;
    try {
      final value = (await SharedPreferences.getInstance())
          .getString(locationKey)
          ?.split(':');
      if (value == null ||
          value.length != 2 ||
          !mounted ||
          ticket != generation ||
          tab != 3) {
        return false;
      }
      final restored = ViewMemory();
      if (!restored.restore(value.last)) return false;
      final dest = restored.tab;
      final entries = directory.entries.where(
        (e) => scopeDigest(e.key) == value.first,
      );
      if (entries.isEmpty) return false;
      final entry = entries.first;
      if (dest == 3) {
        updateHome(() {
          project = entry.key;
          title = entry.value;
        });
        if (value.last != WorkspacePage.dashboard.name) {
          await rememberLocation();
        }
        return false;
      }
      if (dest == 2 && entry.key == null) return false;
      _views
          .putIfAbsent(entry.key, _WorkspaceView.new)
          .sections
          .addAll(restored.sections);
      updateHome(() => loading = false);
      goSpace(entry.key, entry.value, dest);
      return true;
    } catch (_) {
      return false;
    }
  }
}
