import 'agent.dart' show personalId;
import 'cloud.dart' show Json;

/// Selection belongs to the account, independent of the currently visible page.
/// Call [replace] only for authoritative reads, never on a directory timeout.
class WorkspaceDirectory {
  WorkspaceDirectory(
    List<Json> projects, {
    required bool personal,
    String? initial,
  }) : _selected = initial {
    replace(projects, personal: personal);
  }

  late List<Json> _projects;
  late Map<String?, String> _names;
  String? _selected;
  String _fallback = 'My workspace';

  List<Json> get projects => _projects;
  Map<String?, String> get names => _names;
  String? get selected => _selected;
  String get title => _names[_selected] ?? _fallback;
  Map<String, String> get accountSpaces => {
    for (final entry in _names.entries) entry.key ?? personalId: entry.value,
  };

  void select(String? id, String label) {
    _selected = id;
    _fallback = label;
  }

  /// Returns true if the previous selection is no longer available.
  bool replace(List<Json> rows, {required bool personal}) {
    final names = _workspaceNames(rows, personal);
    _projects = List.unmodifiable(rows);
    _names = Map.unmodifiable(names);
    if (names.containsKey(_selected)) return false;
    final next = names.entries.firstOrNull;
    select(next?.key, next?.value ?? 'My workspace');
    return true;
  }
}

Map<String?, String> _workspaceNames(List<Json> projects, bool personal) {
  final names = <String?, String>{if (personal) null: 'My workspace'};
  final prefixes = <String, int>{};
  for (final project in projects) {
    final id = project['id'], spec = project['specification'];
    if (id is! String ||
        id.isEmpty ||
        spec is! Json ||
        spec['title'] is! String) {
      throw const FormatException('Invalid workspace directory');
    }
    names[id] = spec['title'];
  }
  final counts = <String, int>{};
  for (final entry in names.entries) {
    counts[entry.value] = (counts[entry.value] ?? 0) + 1;
    final id = entry.key;
    if (id == null) continue;
    final prefix = id.length <= 8 ? id : id.substring(0, 8);
    prefixes[prefix] = (prefixes[prefix] ?? 0) + 1;
  }
  return names.map((id, name) {
    if (id == null || counts[name] == 1) return MapEntry(id, name);
    final short = id.length <= 8 ? id : id.substring(0, 8);
    final unique = prefixes[short] == 1;
    return MapEntry(id, '$name · ${unique ? short : id}');
  });
}
