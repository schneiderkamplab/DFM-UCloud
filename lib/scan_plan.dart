import 'job_index.dart' show IndexMount;

enum ScanIntent { read, refresh, full }

/// Local choices for one drive-size dialog. Mounts are already CPU-ranked.
/// The provider connection must still validate the mount before executing.
class ScanPlan {
  ScanPlan({
    required List<IndexMount> mounts,
    required this.root,
    required this.incompatible,
    required this.preferDevice,
    required this.busy,
    required this.lookupFailed,
  }) : mounts = List.unmodifiable(mounts) {
    if (!preferDevice && !busy && !lookupFailed) {
      _choice = mounts.indexWhere((m) => !m.readOnly);
    }
  }

  List<IndexMount> mounts;
  final bool preferDevice;
  bool loading = false;
  bool _edited = false;

  void resolve(List<IndexMount> values) {
    final before = selected;
    mounts = List.unmodifiable(values);
    if (!_edited && !preferDevice) {
      _choice = mounts.indexWhere((m) => !m.readOnly);
    } else if (before != null) {
      _choice = mounts.indexOf(before);
      if (_choice < 0) _requestedFull = false;
    }
  }

  final bool root;
  bool incompatible;
  final bool busy;
  bool lookupFailed;
  int _choice = -1;
  bool _requestedFull = false;

  bool get awaitingChoice => loading && !_edited && !preferDevice;
  int get choice => _choice;
  IndexMount? get selected => choice < 0 ? null : mounts[choice];
  bool get readOnly => selected?.readOnly ?? false;
  bool get hasWriter => mounts.any((m) => !m.readOnly);
  bool get canOfferTemporary =>
      root &&
      !loading &&
      !busy &&
      !lookupFailed &&
      !hasWriter &&
      selected == null;
  bool get canManageIndex => selected != null && !readOnly && !incompatible;
  bool get requiresFull => selected != null && !readOnly && incompatible;
  bool get full => !readOnly && (requiresFull || _requestedFull);
  bool get mayScanWholeDrive => selected != null && !readOnly;
  ScanIntent? get intent {
    if (readOnly) return incompatible ? null : ScanIntent.read;
    return full ? ScanIntent.full : ScanIntent.refresh;
  }

  void select(int value) {
    RangeError.checkValueInInterval(value, -1, mounts.length - 1);
    _edited = true;
    if (_choice == value) return;
    _choice = value;
    // A destructive full rescan is specific to its original target.
    _requestedFull = false;
  }

  void requestFull(bool value) {
    _edited = true;
    if (!readOnly && !requiresFull) _requestedFull = value;
  }
}
