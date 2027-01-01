import 'job_index.dart' show IndexMount;

enum ScanIntent { read, refresh, full }

/// Local choices for one drive-size dialog. Mounts are already CPU-ranked.
/// The provider connection must still validate the mount before executing.
class ScanPlan {
  ScanPlan({
    required List<IndexMount> mounts,
    required this.root,
    required this.incompatible,
    required bool preferDevice,
    required this.busy,
    required this.lookupFailed,
  }) : mounts = List.unmodifiable(mounts) {
    if (!preferDevice && !busy && !lookupFailed) {
      _choice = mounts.indexWhere((m) => !m.readOnly);
    }
  }

  final List<IndexMount> mounts;
  final bool root;
  final bool incompatible;
  final bool busy;
  final bool lookupFailed;
  int _choice = -1;
  bool _requestedFull = false;

  int get choice => _choice;
  IndexMount? get selected => choice < 0 ? null : mounts[choice];
  bool get readOnly => selected?.readOnly ?? false;
  bool get hasWriter => mounts.any((m) => !m.readOnly);
  bool get canOfferTemporary =>
      root && !busy && !lookupFailed && !hasWriter && selected == null;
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
    if (_choice == value) return;
    _choice = value;
    // A destructive full rescan is specific to its original target.
    _requestedFull = false;
  }

  void requestFull(bool value) {
    if (!readOnly && !requiresFull) _requestedFull = value;
  }
}
