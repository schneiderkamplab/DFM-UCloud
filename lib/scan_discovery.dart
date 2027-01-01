import 'dart:async';

import 'package:flutter/foundation.dart';

import 'cloud.dart' show Json;
import 'job_index.dart';
import 'scan_plan.dart';

enum SizeAction {
  map,
  forget,
  read,
  temporary,
  schedule,
  unschedule,
  discard,
  full,
  refresh,
}

/// A single dialog owns this lookup. Superseded calls cannot publish results.
class ScanDiscovery extends ChangeNotifier {
  ScanDiscovery({
    required this.drive,
    required this.name,
    required this.plan,
    required this.load,
    required this.current,
    this.timeout = const Duration(seconds: 12),
  });

  final String drive, name;
  final ScanPlan plan;
  final Future<List<Json>> Function() load;
  final bool Function() current;
  final Duration timeout;
  Map<String, int> cpus = const {};
  int _generation = 0;
  bool _closed = false;
  bool get valid => !_closed && current();

  Future<void> lookup() async {
    if (!valid || plan.busy) return;
    final generation = ++_generation;
    plan.loading = true;
    plan.lookupFailed = false;
    notifyListeners();
    try {
      final jobs = await load().timeout(timeout);
      if (!valid || generation != _generation) return;
      final mounts = indexMounts(jobs, drive, name);
      cpus = {for (final job in jobs) '${job['id']}': jobCPUs(job)};
      plan.resolve(mounts);
    } catch (_) {
      if (!valid || generation != _generation) return;
      plan.lookupFailed = true;
    } finally {
      if (valid && generation == _generation) {
        plan.loading = false;
        notifyListeners();
      }
    }
  }

  void manifestChanged(bool incompatible) {
    if (!valid) return;
    plan.incompatible = incompatible;
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
