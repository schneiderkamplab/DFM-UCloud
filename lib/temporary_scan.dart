import 'dart:math';

import 'package:collection/collection.dart';

import 'allocation.dart';
import 'availability.dart';
import 'cloud.dart';
import 'draft.dart';
import 'job_index.dart';

class ScanLaunch {
  ScanLaunch._(
    this.project,
    this.drive,
    this.label,
    this.product,
    this.app,
    this.parameters,
  );
  final String? project;
  final String drive, label;
  final Json product, app, parameters;
  static const minutes = 60;
  String get impact => launchImpact(product, 1, minutes * 60, null);
  int get cores => product['cpu'] as int;

  static Future<ScanLaunch> prepare(
    Cloud api,
    String? project,
    String drive,
  ) async {
    if (api.demo ||
        api.closed ||
        api.user.isEmpty ||
        !RegExp(r'^/[^/]+$').hasMatch(drive)) {
      throw Problem('Select a drive in a signed-in workspace.');
    }
    final collection = await writableIndexDrive(
      api,
      project,
      drive.substring(1),
    );
    final provider = collection?['specification']?['product']?['provider'];
    if (collection == null || provider is! String || provider.isEmpty) {
      throw Problem(
        'No writable drive on an identified provider. Try scanning on this device.',
      );
    }
    final root = await api.request(
      'files/retrieve',
      project: project,
      query: {
        'id': drive,
        'includePermissions': 'true',
        'includeSupport': 'true',
      },
    );
    if (root['id'] != drive ||
        root['status']?['type'] != 'DIRECTORY' ||
        !canEditFile(root)) {
      throw Problem(
        'The drive root must be accessible and writable to save the index.',
      );
    }
    final machines = await api.list(
      'products/v2/browse',
      project: project,
      query: {'filterProductType': 'COMPUTE', 'filterUsable': 'true'},
    );
    final choices =
        machines
            .where(
              (p) =>
                  p['category']?['provider'] == provider &&
                  p['cpu'] is int &&
                  p['cpu'] > 0 &&
                  (p['gpu'] ?? 0) == 0 &&
                  (p['gpuModel'] ?? '') == '' &&
                  p['name'] is String,
            )
            .toList()
          ..sort((a, b) {
            final order = (a['cpu'] as int).compareTo(b['cpu']);
            return order != 0
                ? order
                : (a['name'] as String).compareTo(b['name']);
          });
    if (choices.isEmpty) {
      throw Problem(
        'No usable CPU-only machine on the drive provider. Try this device.',
      );
    }
    const name = 'terminal-ubuntu';
    final data = await api.request(
      'hpc/apps/byNameAndVersion',
      project: project,
      query: {'appName': name},
    );
    final version = data['metadata']?['version'], inv = data['invocation'];
    final backend = inv?['tool']?['tool']?['description']?['backend'];
    if (data['metadata']?['name'] != name ||
        version is! String ||
        version.isEmpty ||
        inv is! Json ||
        inv['allowAdditionalMounts'] == false ||
        (backend != null && backend != 'DOCKER')) {
      throw Problem('No compatible Terminal Ubuntu application available.');
    }
    final options = JobOptions();
    await options.load(api, project, data);
    if (options.warning.isNotEmpty) {
      throw Problem('Unable to verify application options.');
    }
    final values = options.validated(choices.first);
    return ScanLaunch._(
      project,
      drive,
      collection['specification']['title'],
      choices.first,
      {'name': name, 'version': version},
      values,
    );
  }

  Json request(String name) {
    final (provider, category, id) = machineKey(product);
    return {
      'name': name,
      'application': app,
      'product': {'provider': provider, 'category': category, 'id': id},
      'replicas': 1,
      'sshEnabled': false,
      'parameters': parameters,
      'timeAllocation': {
        'hours': minutes ~/ 60,
        'minutes': minutes % 60,
        'seconds': 0,
      },
      'resources': [
        {'type': 'file', 'path': drive, 'readOnly': false},
      ],
    };
  }

  Future<void> verify(Cloud api) async {
    final fresh = await prepare(api, project, drive);
    if (fresh.label != label ||
        !sameLaunchTerms(product, fresh.product) ||
        !const DeepCollectionEquality().equals(
          request(''),
          fresh.request(''),
        )) {
      throw Problem('Drive or launch settings changed. Review again.');
    }
  }
}

/// A receipt is bound to the exact create response, account and generated name.
/// Never infer permission to terminate a job from its display name alone.
class ScanReceipt {
  ScanReceipt(this.project, this.user, this.name, this.id);
  final String? project;
  final String user, name, id;
  Json encode() => {'project': project, 'user': user, 'name': name, 'id': id};
  factory ScanReceipt.decode(Json data) =>
      ScanReceipt(data['project'], data['user'], data['name'], data['id']);

  Future<Json> _read(Cloud api, {bool mounts = false}) async {
    if (api.closed ||
        api.demo ||
        api.user != user ||
        user.isEmpty ||
        !name.startsWith(temporaryScanPrefix) ||
        id.isEmpty) {
      throw StateError('Session changed');
    }
    final job = await api.request(
      'jobs/retrieve',
      project: project,
      query: {'id': id, if (mounts) 'includeParameters': 'true'},
    );
    final owner = job['owner'];
    if (api.user != user ||
        api.closed ||
        job['id'] != id ||
        owner is! Json ||
        !owner.containsKey('project') ||
        owner['project'] != project ||
        owner['createdBy'] != user ||
        job['specification']?['name'] != name) {
      throw StateError('Job identity changed');
    }
    return job;
  }

  Future<IndexMount?> ready(Cloud api, ScanLaunch plan) async {
    final job = await _read(api, mounts: true);
    final state = job['status']?['state'];
    if (state == 'IN_QUEUE') return null;
    if (state != 'RUNNING') throw Problem('Temporary job did not start.');
    final mounts = indexMounts([job], plan.drive, plan.label);
    if (mounts.length != 1 || mounts.single.readOnly) {
      throw Problem('The temporary job has no verified writable drive mount.');
    }
    return mounts.single;
  }

  Future<bool> stop(
    Cloud api, {
    Duration delay = const Duration(seconds: 2),
  }) async {
    var sent = false;
    for (var i = 0; i < 6; i++) {
      if (i > 0) await Future<void>.delayed(delay);
      try {
        final state = (await _read(api))['status']?['state'];
        if (const ['SUCCESS', 'FAILURE', 'EXPIRED'].contains(state)) {
          return true;
        }
        if (!sent &&
            const ['IN_QUEUE', 'RUNNING', 'SUSPENDED'].contains(state)) {
          sent = true;
          await api.request(
            'jobs/terminate',
            project: project,
            body: {
              'items': [
                {'id': id},
              ],
            },
          );
        }
      } on StateError {
        return false;
      } catch (_) {
        /* Confirm actual state even after a lost response. */
      }
    }
    return false;
  }
}

Future<String> runTemporaryScan(
  Cloud api,
  ScanLaunch plan, {
  required bool Function() current,
  required bool Function() cancelled,
  required Future<void> Function(ScanReceipt?) persist,
  required void Function(String) report,
  required Future<bool> Function(IndexMount) scan,
  Duration delay = const Duration(seconds: 3),
}) async {
  final account = api.user;
  final random = Random.secure();
  final name =
      temporaryScanPrefix +
      List.generate(12, (_) => random.nextInt(16).toRadixString(16)).join();
  bool active() =>
      current() && !cancelled() && !api.closed && api.user == account;
  if (!active()) return 'Cancelled before launch.';
  await plan.verify(api);
  if (!active()) return 'Cancelled before launch.';
  late final ScanReceipt receipt;
  try {
    final reply = await api.bulk('jobs', plan.project, plan.request(name));
    final id = reply['id'];
    if (id is! String || id.isEmpty) throw const FormatException();
    receipt = ScanReceipt(plan.project, account, name, id);
  } catch (_) {
    return 'Launch not confirmed. Check Jobs for $name before retrying. No automatic retry.';
  }
  var result = 'Scan interrupted.';
  var stopped = false;
  try {
    await persist(receipt);
    report('Waiting for temporary job #${receipt.id}…');
    for (var i = 0; active() && i < 100; i++) {
      final mount = await receipt.ready(api, plan);
      if (!active()) break;
      if (mount != null) {
        report('Scanning with temporary job #${receipt.id}');
        result = await scan(mount) ? 'Scan complete.' : 'Scan incomplete.';
        break;
      }
      result = 'Queue wait expired.';
      await Future<void>.delayed(delay);
    }
    if (cancelled()) result = 'Scan cancelled.';
  } catch (_) {
    result =
        'Temporary scan interrupted. Check job access and drive permissions.';
  } finally {
    report('Stopping temporary job #${receipt.id}…');
    stopped = await receipt.stop(api);
    if (stopped) {
      try {
        await persist(null);
      } catch (_) {
        /* Terminal state will be rechecked. */
      }
    }
  }
  return '$result ${stopped ? "Temporary job #${receipt.id} ended." : "Stop unconfirmed. Check job #${receipt.id} in Jobs now."}';
}
