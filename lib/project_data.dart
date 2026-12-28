import 'agent.dart';
import 'cloud.dart';
import 'availability.dart';
import 'connections.dart';

class ProjectData {
  final Cloud api;
  final Map<String, String> allowed;
  final bool details;
  ProjectData(this.api, Map<String, String> selected, this.details)
    : allowed = Map.unmodifiable(selected);
  String? project(String id) {
    if (!allowed.containsKey(id)) throw const FormatException();
    return projectScope(id);
  }

  bool owned(Json resource, String? scope) {
    final owner = resource['owner'];
    if (owner is Map && owner.containsKey('project')) {
      return owner['project'] == scope;
    }
    return api.demo;
  }

  Future<List<Json>> jobs(String id, String state, {bool extra = false}) async {
    final scope = project(id);
    final items = await api.list(
      'jobs/browse',
      project: scope,
      query: {
        'filterState': state,
        if (extra) ...{
          'includeApplication': 'true',
          'includeProduct': 'true',
          'includeUpdates': 'true',
        },
      },
    );
    return items
        .where((j) => owned(j, scope) && j['status']?['state'] == state)
        .toList();
  }

  Future<AgentView> read(String id, String tool) async {
    final scope = project(id);
    final List<Json> visible = [], wallets = [];
    final connections = <String, Json>{};
    if (tool == 'ucloud_allocations') {
      wallets.addAll(
        await api.list('accounting/v2/browseWallets', project: scope),
      );
    }
    final extra = details && tool == AgentJobs.detail;
    if (tool == 'ucloud_jobs' ||
        extra ||
        tool == AgentJobs.clone ||
        tool == AgentJobs.stop ||
        AgentJobs.isRuntime(tool)) {
      final pages = await Future.wait([
        for (final state in ['RUNNING', 'IN_QUEUE'])
          jobs(id, state, extra: extra),
      ]);
      visible.addAll(pages.expand((p) => p));
    }
    if (extra) {
      List<Json> ips = [];
      String? unavailable;
      try {
        ips = (await api.list(
          'networkips/browse',
          project: scope,
        )).where((ip) => owned(ip, scope)).toList();
      } catch (_) {
        unavailable = 'Lookup failed';
      }
      for (final j in visible) {
        connections[j['id']] = JobConnections(
          j,
          ips,
          unavailable: unavailable,
        ).agentData;
      }
    }
    return AgentView(
      allowed[id]!,
      api.demo,
      visible,
      wallets,
      DateTime.now(),
      connections: connections,
      viewer: api.user,
    );
  }

  Future<List<Json>> machines(String id) => api.list(
    'products/v2/browse',
    project: project(id),
    query: {'filterProductType': 'COMPUTE', 'filterUsable': 'true'},
  );
  Future<Json> availability(String id, Json args) async {
    final scope = project(id);
    final nodes = args['nodes'] as int;
    final count = args['gpusPerNode'] as int;
    final slices = args['mig'] == true;
    String norm(String text) =>
        text.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
    final gpu = norm(args['gpuType']);
    if (gpu.isEmpty) throw const FormatException();
    final selected = (await machines(id)).where((p) {
      final key = machineKey(p);
      if (args['provider'] != null && args['provider'] != key.$1) return false;
      if (p['gpu'] != count ||
          ((p['fraction']?['denominator'] ?? 1) > 1) != slices) {
        return false;
      }
      // A10 must not match A100. Avoid merging the product's trailing
      // count into the model when using a catalog name as fallback.
      final model = p['gpuModel'];
      final names = [
        if (model is String) model,
        key.$2,
        key.$3.replaceFirst(RegExp(r'[-_]\d+(-gpu)?$'), ''),
      ];
      return names.any(
        (s) => RegExp('${RegExp.escape(gpu)}(?![0-9])').hasMatch(norm(s)),
      );
    }).toList();
    Map<MachineKey, MachineStatus> status = {};
    List<Json>? queue;
    if (selected.isNotEmpty) {
      await Future.wait([
        () async {
          try {
            status = await MachineStatus.fetch(api, scope, selected);
          } catch (_) {
            /* Unknown */
          }
        }(),
        () async {
          try {
            queue = await jobs(id, 'IN_QUEUE');
          } catch (_) {
            /* Unavailable */
          }
        }(),
      ]);
    }
    final matches = <Json>[];
    for (final p in selected) {
      final key = machineKey(p);
      final report = status[key] ?? const MachineStatus(Capacity.unknown);
      final depth = queue == null ? null : QueueDepth.count(queue!, key, nodes);
      matches.add({
        'product': {'provider': key.$1, 'category': key.$2, 'id': key.$3},
        'gpuModel': p['gpuModel'] is String ? p['gpuModel'] : null,
        'totalHardware': hardware(p, nodes),
        'availability': report.capacity.label,
        'guidance': report.guidance(nodes),
        'queuedSameProduct': depth?.sameMachine,
        'queuedSameProductAndNodes': depth?.sameSize,
      });
    }
    return {
      'demo': api.demo,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
      'nodes': nodes,
      'gpusPerNode': count,
      'mig': slices,
      if (slices) 'totalSlices': count * nodes else 'totalGpus': count * nodes,
      'queueScope': 'Visible jobs in this workspace only. Counts do not establish scheduler rank. Null means unavailable.',
      'matches': matches,
    };
  }
}
