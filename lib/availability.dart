import 'cloud.dart';

typedef MachineKey = (String, String, String);
MachineKey machineKey(Json p) =>
    (p['category']['provider'], p['category']['name'], p['name']);

enum Capacity {
  available('Available'),
  busy('Limited'),
  full('Full'),
  unknown('Unknown'),
  maintenance('Maintenance');

  final String label;
  const Capacity(this.label);
}

class MachineStatus {
  final Capacity capacity;
  final String? disruption;
  const MachineStatus(this.capacity, [this.disruption]);

  String guidance(int? nodes) {
    if (nodes == null || nodes < 1) return 'Enter a positive number of nodes.';
    final text = switch (capacity) {
      Capacity.maintenance => 'Service is unavailable during maintenance.',
      Capacity.unknown =>
        'The provider has no current capacity report for this machine.',
      Capacity.full => 'All machines of this type are busy. Expect to queue.',
      Capacity.busy when nodes > 1 =>
        'Limited capacity. A request for $nodes nodes is likely to queue.',
      Capacity.busy => 'Few machines are free. Your job may queue.',
      Capacity.available when nodes > 2 =>
        'Capacity is available, but the report cannot confirm that $nodes nodes fit together.',
      Capacity.available => 'Capacity reported for this machine type. Start time is not guaranteed.',
    };
    return [?disruption, text].join(' ');
  }

  static Future<Map<MachineKey, MachineStatus>> fetch(
    Cloud api,
    String? project,
    List<Json> products,
  ) async {
    final providers = products.map((p) => machineKey(p).$1).toSet();
    if (providers.isEmpty) return {};
    final result = await api.request(
      'jobs/retrieveProducts',
      project: project,
      query: {'providers': providers.join(',')},
    );
    final statuses = <MachineKey, MachineStatus>{};
    for (final provider in providers) {
      for (final entry in rows(result['productsByProvider']?[provider])) {
        final product = entry['product'], support = entry['support'];
        if (product is! Json ||
            support is! Json ||
            product['category']?['provider'] != provider ||
            product['category']?['name'] is! String ||
            product['name'] is! String) {
          continue;
        }
        final maintenance = support['maintenance']?['availability'];
        final state = maintenance == 'NO_SERVICE'
            ? Capacity.maintenance
            : switch (support['queueStatus']) {
                'AVAILABLE' => Capacity.available,
                'BUSY' => Capacity.busy,
                'FULL' => Capacity.full,
                _ => Capacity.unknown,
              };
        statuses[machineKey(product)] = MachineStatus(
          state,
          switch (maintenance) {
            'MAJOR_DISRUPTION' => 'Major maintenance disruption.',
            'MINOR_DISRUPTION' => 'Minor maintenance disruption.',
            _ => null,
          },
        );
      }
    }
    return statuses;
  }
}

String hardware(Json p, int nodes) {
  final gpu = p['gpu'] ?? 0;
  final slices = (p['fraction']?['denominator'] ?? 1) > 1;
  return [
    if (gpu > 0)
      "${gpu * nodes} ${slices ? 'MIG slice' : 'GPU'}${gpu * nodes == 1 ? '' : 's'}${(p['gpuModel'] ?? '').isEmpty ? '' : ' · ${p['gpuModel']}'}",
    if (p['cpu'] != null) "${p['cpu'] * nodes} vCPUs",
    if (p['memoryInGigs'] != null) "${p['memoryInGigs'] * nodes} GB RAM",
  ].join('   ·   ');
}

MachineKey? queuedMachine(Json job) {
  final ref = job['specification']?['product'];
  if (ref is! Json ||
      ref['provider'] is! String ||
      ref['category'] is! String ||
      ref['id'] is! String) {
    return null;
  }
  return (
    ref['provider'] as String,
    ref['category'] as String,
    ref['id'] as String,
  );
}

class QueueDepth {
  final int sameMachine, sameSize;
  final int? earlier;
  const QueueDepth(this.sameMachine, this.sameSize, this.earlier);

  static QueueDepth? count(
    List<Json> queue,
    MachineKey? machine,
    int? nodes, {
    Json? current,
  }) {
    if (machine == null || nodes == null || nodes < 1) return null;
    final seen = <String>{};
    int matching = 0, exact = 0, older = 0;
    final created = current?['createdAt'];
    var known = created is num;
    for (final job in queue) {
      if (job['status']?['state'] != 'IN_QUEUE') continue;
      final id = job['id'];
      if (id is! String) return null;
      if (id == current?['id'] || !seen.add(id)) continue;
      final key = queuedMachine(job);
      if (key == null) return null;
      if (key != machine) continue;
      matching++;
      final size = job['specification']['replicas'];
      if (size is! int || size < 1) return null;
      if (size != nodes) continue;
      exact++;
      final other = job['createdAt'];
      if (other is! num) {
        known = false;
      } else if (created is num && other < created) {
        older++;
      }
    }
    return QueueDepth(matching, exact, known ? older : null);
  }

  String summary(int nodes, {bool existing = false}) {
    final size = '$nodes node${nodes == 1 ? '' : 's'}';
    return [
      '$sameMachine ${existing ? 'other ' : ''}queued job${sameMachine == 1 ? '' : 's'} on this machine type',
      '$sameSize requesting $size',
      if (existing)
        earlier == null
            ? 'submission order unknown'
            : '$earlier of those submitted earlier',
    ].join(' · ');
  }
}

String queuedHardware(Json job) {
  final nodes = job['specification']?['replicas'];
  final product = job['status']?['resolvedProduct'];
  if (nodes is! int || nodes < 1) return 'Node count unavailable';
  final specs = product is Json ? hardware(product, nodes) : '';
  return [
    "$nodes node${nodes == 1 ? '' : 's'}",
    if (specs.isNotEmpty) specs,
  ].join(' · ');
}
