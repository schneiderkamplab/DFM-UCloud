import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/agent.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/project_data.dart';

class ReadOnlyCloud extends Preview {
  final queries = <String?>[];
  bool fail = false;
  @override
  bool get demo => false;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    expect(body, isNull);
    queries.add(project);
    final category = {'name': 'gpu', 'provider': 'sdu'};
    Json gpu(int n) => {
      'category': category,
      'name': 'b200-$n',
      'gpuModel': 'NVIDIA B200',
      'gpu': n,
      'cpu': 48 * n,
      'memoryInGigs': 288 * n,
    };
    Json job(String id, String? owner, int nodes) => {
      'id': id,
      'owner': {'project': owner},
      'status': {'state': 'IN_QUEUE'},
      'specification': {
        'application': {'name': 'app'},
        'replicas': nodes,
        'product': {'provider': 'sdu', 'category': 'gpu', 'id': 'b200-2'},
      },
    };
    switch (path) {
      case 'products/v2/browse':
        return {
          'items': [
            gpu(1),
            gpu(2),
            {
              ...gpu(2),
              'name': 'mig',
              'fraction': {'denominator': 7, 'numerator': 1},
            },
          ],
        };
      case 'jobs/retrieveProducts':
        return {
          'productsByProvider': {
            'sdu': [
              {
                'product': gpu(2),
                'support': {'queueStatus': 'BUSY'},
              },
            ],
          },
        };
      case 'jobs/browse':
        if (fail) throw Problem('connection failed');
        return {
          'items': [
            job('visible', project, 2),
            job('otherSize', project, 1),
            job('private', 'blocked', 2),
          ],
        };
      case 'networkips/browse':
        return {'items': []};
      default:
        throw StateError('Unexpected endpoint');
    }
  }
}

void main() {
  testWidgets('Only current workspace checked, can replace and add projects', (
    t,
  ) async {
    SharingChoice? choice;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () async {
                choice = await showDialog<SharingChoice>(
                  context: c,
                  builder: (_) => const SharingOptions(
                    'Lab',
                    true,
                    current: 'lab',
                    choices: {
                      'lab': 'Lab',
                      'other': 'Other',
                      'personal': 'Mine',
                    },
                  ),
                );
              },
              child: const Text('Choose'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Choose'));
    await t.pumpAndSettle();
    Finder box(String id) => find.byKey(ValueKey('share-$id'));
    expect(t.widget<CheckboxListTile>(box('lab')).value, true);
    expect(t.widget<CheckboxListTile>(box('other')).value, false);
    await t.tap(box('lab'));
    await t.pumpAndSettle();
    expect(
      t
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Enable access'),
          )
          .onPressed,
      isNull,
    );
    for (final id in ['other', 'personal']) {
      await t.ensureVisible(box(id));
      await t.pumpAndSettle();
      await t.tap(box(id));
      await t.pumpAndSettle();
    }
    await t.tap(find.text('Enable access'));
    await t.pumpAndSettle();
    expect(choice!.workspaces.keys, unorderedEquals(['other', 'personal']));
  });
  test(
    'Saved grant preserves exact workspaces and old grants cannot widen',
    () {
      final key = base64Url.encode(List.filled(32, 1));
      final grant = SavedSharing(
        'lab',
        'Lab',
        50000,
        key,
        true,
        false,
        workspaces: {'lab': 'Lab', 'other': 'Other'},
      );
      expect(SavedSharing.decode(grant.encode()).selection, grant.selection);
      final old = jsonDecode(grant.encode()) as Json;
      old.remove('workspaces');
      expect(SavedSharing.decode(jsonEncode(old)).selection, {'lab': 'Lab'});
    },
  );
  test('Session selection, allowlist, ownership, queue depth and failure isolation', () async {
    final api = ReadOnlyCloud();
    const shared = {'lab': 'Lab', 'other': 'Other'};
    final data = ProjectData(api, shared, true);
    final router = AgentProjects(
      shared,
      read: data.read,
      availability: data.availability,
      machines: data.machines,
      create: (_) => AgentJobs(
        details: true,
        catalogVisible: true,
        open: (_) => throw StateError('No proposals expected'),
      ),
    );
    final session = router.initialize(), other = router.initialize();
    Future<Json> rpc(String name, Json args, {String? client}) async {
      final reply = await router.handle(
        {
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'tools/call',
          'params': {'name': name, 'arguments': args},
        },
        client ?? session,
        () => true,
      );
      final result = reply!['result'];
      if (result == null || result['isError'] == true) return {'denied': true};
      return jsonDecode(result['content'].single['text']) as Json;
    }

    final advertised = await router.handle(
      {'jsonrpc': '2.0', 'id': 1, 'method': 'tools/list'},
      session,
      () => true,
    );
    expect(advertised!['result']['tools'], hasLength(13));
    for (final tool in advertised['result']['tools']) {
      expect(
        (await rpc(tool['name'], {'projectId': 'blocked'}))['denied'],
        true,
      );
    }
    expect(api.queries, isEmpty);
    final listed = await rpc(AgentProjects.list, {});
    expect(listed['selectedProjectId'], 'lab');
    expect(listed['projects'], hasLength(2));
    expect(
      (await rpc(AgentProjects.select, {'projectId': 'other'}))['projectId'],
      'other',
    );
    expect(
      (await rpc('ucloud_workspace', {}, client: other))['projectId'],
      'lab',
    );
    expect((await rpc('ucloud_workspace', {}))['projectId'], 'other');
    expect((await rpc('ucloud_jobs', {}))['jobs'], hasLength(2));
    expect((await rpc(AgentJobs.detail, {'jobId': 'private'}))['denied'], true);
    final query = <String, dynamic>{
      'gpuType': 'B200',
      'gpusPerNode': 2,
      'nodes': 2,
    };
    final result = await rpc(AgentProjects.capacity, query);
    expect(result['totalGpus'], 4);
    final match = result['matches'].single;
    expect(match['availability'], 'Limited');
    expect(match['queuedSameProduct'], 2);
    expect(match['queuedSameProductAndNodes'], 1);
    expect(api.queries, everyElement('other'));
    expect(
      (await rpc(AgentProjects.capacity, {...query, 'nodes': 0}))['denied'],
      true,
    );
    expect(
      (await rpc(AgentProjects.capacity, {
        ...query,
        'gpuType': 'A100',
      }))['matches'],
      isEmpty,
    );
    expect(
      (await rpc(AgentProjects.capacity, {
        ...query,
        'mig': true,
      }))['totalSlices'],
      4,
    );
    api.fail = true;
    expect(
      (await rpc(
        AgentProjects.capacity,
        query,
      ))['matches'].single['queuedSameProduct'],
      isNull,
    );
  });
}
