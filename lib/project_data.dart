import 'agent.dart';
import 'allocation.dart';
import 'observations.dart';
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
    if (tool == AgentJobs.clone && details) {
      final ids = visible.map((j) => j['id']).toSet();
      visible.addAll(
        (_recent[id] ?? const <Json>[]).where((j) => !ids.contains(j['id'])),
      );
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

  final _recent = <String, List<Json>>{};
  Future<Json> inspect(String id, Json args) async {
    final scope = project(id);
    if (!details) throw const FormatException();
    final history = Observations.of(api);
    switch (args['section']) {
      case 'past':
        final page = await api.request(
          'jobs/browse',
          project: scope,
          query: {'itemsPerPage': '50', 'includeProduct': 'true'},
        );
        final entries = rows(page['items'])
            .where(
              (j) =>
                  owned(j, scope) &&
                  j['id'] is String &&
                  const {
                    'SUCCESS',
                    'FAILURE',
                    'EXPIRED',
                  }.contains(j['status']?['state']),
            )
            .toList();
        _recent[id] = entries;
        final view = AgentView(
          allowed[id]!,
          api.demo,
          entries,
          [],
          DateTime.now(),
          viewer: api.user,
        );
        return {
          'jobs': view.read('ucloud_jobs', details: true)['jobs'],
          'partial': (page['next'] ?? '') != '',
          'scope':
              'Recent page only. Job history is not historical accounting.',
        };
      case 'gpu':
        final job = args['jobId'];
        if (!(await jobs(id, 'RUNNING')).any((j) => j['id'] == job)) {
          throw const FormatException();
        }
        return history.gpu(
          scope,
          job,
          DateTime.now(),
          hours: args['hours'] ?? 1,
        );
      case 'balances':
        final view = await read(id, 'ucloud_allocations');
        final values = view.wallets.map(Allocation.from).toList();
        history.record(scope, values, view.updated);
        return {
          'scope': 'Dashboard observations this login, not a per-user ledger. No historical attribution available. Rates require three samples with stable quota.',
          'allocations': [
            for (final a in values)
              {
                'provider': a.provider,
                'category': a.name,
                'unit': a.unit,
                'usage': a.usage,
                'quota': a.quota,
                'free': a.free,
                'nextExpiry': ?a.nextExpiry?.toUtc().toIso8601String(),
                if (!a.unknown && !a.free) ...{
                  'remaining': a.quota! - a.usage!,
                  ...history.trend(scope, a),
                },
              },
          ],
        };
      case 'prices':
        int count = args['nodes'] ?? 1;
        int seconds;
        Json? target;
        int? currentExpiry;
        final jobId = args['jobId'];
        if (jobId != null) {
          final j = (await jobs(
            id,
            'RUNNING',
          )).where((j) => j['id'] == jobId).firstOrNull;
          final expiry = j?['status']?['expiresAt'],
              nodes = j?['specification']?['replicas'];
          target = j?['specification']?['product'];
          if (target == null || expiry is! int || nodes is! int || nodes < 1) {
            return {
              'unavailable': 'Running job, product, nodes or expiry unknown',
            };
          }
          final until = DateTime.parse(args['until']).millisecondsSinceEpoch;
          if (until <= expiry) {
            return {'extensionSeconds': 0, 'expiryMs': expiry};
          }
          currentExpiry = expiry;
          count = nodes;
          seconds = ((until - expiry) / 1000).ceil();
        } else {
          seconds = (args['hours'] * 3600).ceil();
        }
        final copies = args['copies'] ?? 1;
        final paths = args['outputPaths'] as List?;

        final products = await machines(id);
        List<Allocation> wallets = [];
        try {
          wallets = (await read(
            id,
            'ucloud_allocations',
          )).wallets.map(Allocation.from).toList();
        } catch (_) {
          /* Estimates may still be available. */
        }
        final quotes = <Json>[];
        for (final p in products) {
          final key = machineKey(p);
          if (target != null &&
              (target['provider'] != key.$1 ||
                  target['category'] != key.$2 ||
                  target['id'] != key.$3)) {
            continue;
          }
          final cost =
              jobId != null && p['category']['accountingFrequency'] == 'ONCE'
              ? null
              : estimatedCost(p, count, seconds);
          final wallet = wallets
              .where(
                (a) =>
                    a.provider == key.$1 &&
                    a.name == key.$2 &&
                    a.unit == AccountingScale.from(p['category']).label,
              )
              .firstOrNull;
          quotes.add({
            'provider': key.$1,
            'category': key.$2,
            'id': key.$3,
            'gpuCountPerNode': p['gpu'],
            'gpuModel': p['gpuModel'],
            'gpuMemoryGBPerDevice': p['gpuMemoryInGigs'],
            'hostMemoryGB': p['memoryInGigs'],
            'fractional': (p['fraction']?['denominator'] ?? 1) > 1,
            'unit': AccountingScale.from(p['category']).label,
            'estimatedTotal': cost == null ? null : cost * copies,
            'billingFrequency': p['category']['accountingFrequency'],
            if (wallet != null && !wallet.free && !wallet.unknown)
              'remaining': wallet.quota! - wallet.usage!,
          });
        }
        return {
          'nodes': count,
          'seconds': seconds,
          'copies': copies,
          if (jobId != null) ...{
            'jobId': jobId,
            'until': args['until'],
            'expiryMs': currentExpiry,
          },
          if (paths != null) ...{
            'duplicatePaths': [
              for (final path in paths.toSet())
                if (paths.where((p) => p == path).length > 1) path,
            ],
            'existingFilesChecked': false,
          },
          'products': quotes,
          'note': 'No capacity guarantee. Host RAM is not GPU memory. Unknown memory cannot establish eligibility.',
        };
      default:
        throw const FormatException();
    }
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
