import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/main.dart';

import 'fixture_controls.dart';
import 'journey_fixtures.dart';

class _Terminal extends WorkspaceActions {
  @override
  bool get demo => false;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path == 'jobs/openTerminalInFolder') {
      expectSync(project, 'nlp');
      expectSync(body!['items'].single, {'folder': '/2/item-alpha'});
      sent.add(path);
      throw Problem('Fixture unavailable');
    }
    return super.request(path, project: project, query: query, body: body);
  }
}

class _Providers extends Preview {
  bool connected = true, stale = false;
  int changes = 0;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    expectSync(project, 'lab');
    if (path == 'providers/integration/browse') {
      return {
        'items': <Json>[
          {
            'provider': 'site',
            'providerTitle': 'Campus',
            'connected': connected,
            'unmanagedConnection': stale,
          },
          {'provider': 'second', 'providerTitle': 'aau', 'connected': true},
        ],
      };
    }
    expectSync(path, 'providers/integration/clearConnection');
    expectSync(body, {'provider': 'Campus'});
    changes++;
    connected = false;
    return {};
  }
}

class _Network extends WorkspaceActions {
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path == 'private-network-ips/retrieveProducts') {
      return {
        'productsByProvider': {
          'site': <Json>[
            {
              'product': {
                'name': 'Fixture product',
                'category': {
                  'name': 'network',
                  'provider': 'site',
                  'freeToUse': true,
                },
              },
            },
          ],
        },
      };
    }
    final network = <String, dynamic>{
      'id': '22',
      'permissions': {
        'myself': ['EDIT'],
      },
      'specification': {'name': 'LAN', 'provider': 'site'},
      'status': {
        'cidrBlock': path.endsWith('/retrieve')
            ? '192.0.2.0/25'
            : '192.0.2.0/24',
      },
    };
    if (path == 'private-networks/browse') {
      return {
        'items': <Json>[network],
      };
    }
    if (path == 'private-networks/retrieve') return network;
    return super.request(path, project: project, body: body, query: query);
  }
}

class _Sync extends Preview {
  String revision = 'original';
  final changes = <Json>[];
  final device = List.filled(8, 'ABCDEFG').join('-');
  @override
  Future<List<int>> fileBytes(
    String? project,
    String path, {
    int limit = 1048576,
  }) async {
    expectSync(project, isNull);
    expectSync(limit, 512);
    return switch (path) {
      '/9/Syncthing/job_id.txt' => '42'.codeUnits,
      '/9/Syncthing/ucloud_device_id.txt' => device.codeUnits,
      _ => throw StateError('Unexpected fixture file'),
    };
  }

  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (body != null) {
      expectSync(path, 'iapps/syncthing/update');
      expectSync(project, isNull);
      changes.add(body);
      return {};
    }
    switch (path) {
      case 'files/collections/browse':
        return {
          'items': <Json>[
            {
              'id': '9',
              'specification': {
                'title': 'Home',
                'product': {'provider': 'Fixture site'},
              },
            },
          ],
        };
      case 'jobs/retrieveProducts':
        return {
          'productsByProvider': {
            'Fixture site': <Json>[
              {
                'product': {'name': 'syncthing'},
              },
            ],
          },
        };
      case 'jobs/retrieve' when query['id'] == '42':
        return {
          'id': '42',
          'owner': {'createdBy': user},
          'status': {'state': 'RUNNING'},
          'specification': {
            'product': {'provider': 'Fixture site', 'id': 'syncthing'},
          },
        };
      case 'iapps/syncthing/retrieve':
        return {
          'etag': revision,
          'config': {
            'devices': <Json>[
              {'deviceId': device, 'label': 'Laptop'},
            ],
            'folders': <Json>[
              {'ucloudPath': '/9/data'},
            ],
          },
        };
    }
    return super.request(path, project: project, query: query);
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(loginChannel, (_) async => null);
  });

  testWidgets(
    'Folder terminal warns about billing, cancels and safely handles a provider failure',
    (t) async {
      final api = _Terminal();
      await openWorkspace(t, api, 5);
      await t.tapControl(find.text('Beta'));
      for (final action in ['Cancel', 'Confirm']) {
        await t.tapControl(
          find.descendant(
            of: find.widgetWithText(ListTile, 'item-alpha'),
            matching: find.byTooltip('Actions'),
          ),
        );
        await t.tapControl(find.text('Provider terminal'));
        expect(find.textContaining('billable terminal job'), findsOneWidget);
        expect(api.sent, isEmpty);
        await t.tapControl(find.text(action));
      }
      expect(api.sent, ['jobs/openTerminalInFolder']);
      expect(
        find.textContaining('could not open this session'),
        findsOneWidget,
      );
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('item-alpha'), findsOneWidget);
    },
  );
  testWidgets(
    'Sync reviews device changes independently of synchronized folders',
    (t) async {
      final api = _Sync();
      await t.binding.setSurfaceSize(const Size(1150, 860));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(home: Home(api, () {})));
      await t.pumpAndSettle();
      final dynamic state = t.state(find.byType(Home));
      state.goSpace(null, 'My workspace', 5);
      await t.pumpAndSettle();
      Future<void> tap(String label) => t.tapControl(find.text(label).last);
      await tap('Synchronization');
      await tap('Fixture site');
      await t.tapControl(find.byTooltip('Remove device'));
      await tap('Cancel');
      expect(api.changes, isEmpty);
      await tap('Fixture site');
      await tap('Add device');
      final id = List.filled(8, 'BCDEFGH').join('-');
      for (final value in [id, 'Tablet']) {
        await t.enterText(find.byType(TextFormField).last, value);
        await tap('Continue');
      }
      expect(api.changes, isEmpty);
      await tap('Add device');
      final request = api.changes.single;
      expect(request['expectedETag'], 'original');
      expect(request['config']['devices'], [
        {'deviceId': api.device, 'label': 'Laptop'},
        {'deviceId': id, 'label': 'Tablet'},
      ]);
      expect(request['config']['folders'], [
        {'ucloudPath': '/9/data'},
      ]);
    },
  );

  testWidgets(
    'Sync shows verified server, checks revision before reset and preserves devices on folder removal',
    (t) async {
      final api = _Sync();
      await t.binding.setSurfaceSize(const Size(1150, 860));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(MaterialApp(home: Home(api, () {})));
      await t.pumpAndSettle();
      final dynamic state = t.state(find.byType(Home));
      state.goSpace(null, 'My workspace', 5);
      await t.pumpAndSettle();
      Future<void> tap(String label) => t.tapControl(find.text(label).last);
      await tap('Synchronization');
      await tap('Fixture site');
      expect(find.text('Laptop'), findsOneWidget);
      await tap('Server & recovery');
      await tap('Server status and ID');
      expect(find.text('Live sync status'), findsOneWidget);
      expect(find.text('#42'), findsOneWidget);
      await tap('Close');
      await tap('Reset synchronization');
      api.revision = 'updated';
      await tap('Reset synchronization');
      expect(find.textContaining('Configuration changed'), findsOneWidget);
      expect(api.changes, isEmpty);
      await tap('Fixture site');
      await tap('Folders');
      expect(find.text('/9/data'), findsOneWidget);
      await t.tapControl(find.byTooltip('Stop syncing'));
      expect(find.textContaining('Files will not be deleted'), findsOneWidget);
      expect(api.changes, isEmpty);
      await tap('Stop syncing');
      final request = api.changes.single;
      expect(request['expectedETag'], 'updated');
      expect(request['config']['devices'].single['label'], 'Laptop');
      expect(request['config']['folders'], isEmpty);
    },
  );

  testWidgets(
    'Unlink confirms scope, rechecks management and refreshes the provider',
    (t) async {
      final api = _Providers();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProviderConnections(api, 'lab', 'Example lab', () => true),
          ),
        ),
      );
      await t.pumpAndSettle();
      for (final mode in ['cancel', 'stale', 'ok']) {
        expect(find.text('Unlink'), findsOneWidget);
        await t.tapControl(find.text('Unlink'));
        expect(find.textContaining('Example lab'), findsOneWidget);
        expect(api.changes, 0);
        api.stale = mode == 'stale';
        await t.tapControl(find.text(mode == 'cancel' ? 'Cancel' : 'Confirm'));
        if (api.stale) {
          expect(find.textContaining('Could not confirm'), findsOneWidget);
          api.stale = false;
          await t.tapControl(find.text('Refresh connections'));
        }
      }
      expect(api.changes, 1);
      expect(find.text('Connect'), findsOneWidget);
    },
  );

  testWidgets(
    'Workspace token review requires a date, cancellation preserves the form without issuing',
    (t) async {
      final api = FixtureServices();
      await t.binding.setSurfaceSize(const Size(1150, 860));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await openWorkspace(t, api, 1);
      await t.tapControl(find.text('Access').hitTestable().first);
      await t.tapControl(find.widgetWithText(Tab, 'API tokens'));
      await t.tapControl(find.text('Create token'));
      await t.fillControl(
        find.widgetWithText(TextFormField, 'Token name'),
        'Tablet',
      );
      await t.tapControl(find.text('30 days').last);
      await t.tapControl(find.text('Specific date').last);
      final review = find.widgetWithText(FilledButton, 'Review token');
      expect(t.widget<FilledButton>(review).onPressed, isNull);
      await t.tapControl(find.text('Choose expiration'));
      await t.tapControl(find.text('OK'));
      await t.tapControl(review);
      expect(find.textContaining('Full workspace API access'), findsOneWidget);
      await t.tapControl(find.text('Cancel'));
      expect(find.text('Tablet'), findsOneWidget);
      await t.tapControl(find.text('Issued tokens'));
      expect(api.writes, isEmpty);
    },
  );

  testWidgets(
    'Quick find follows checked folder links, Back, Forward and rejects missing drives',
    (t) async {
      final api = SortedStorage();
      await t.binding.setSurfaceSize(const Size(1150, 860));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await openWorkspace(t, api, 1);
      Future<void> jump(String query, String match) async {
        await t.tapControl(find.byTooltip('Quick find').hitTestable().first);
        final dialog = find.byType(Dialog);
        if (query.isNotEmpty) {
          await t.fillControl(
            find.descendant(of: dialog, matching: find.byType(TextField)).first,
            query,
          );
        }
        await t.tapControl(
          find.descendant(of: dialog, matching: find.text(match)).first,
        );
      }

      await jump('${api.origin}/app/files?path=/2', 'Open folder');
      expect(find.text('item-alpha'), findsOneWidget);
      await jump('', 'Back');
      expect(find.text('Filters & sort'), findsOneWidget);
      await jump('', 'Forward');
      expect(find.text('item-alpha'), findsOneWidget);
      await jump('${api.origin}/app/files?path=/3', 'Open folder');
      expect(find.textContaining('No accessible match'), findsOneWidget);
      expect(find.text('item-alpha'), findsOneWidget);
    },
  );

  testWidgets(
    'Reserve address rejects an invalid subnet and a stale network after review',
    (t) async {
      final api = _Network();
      await openWorkspace(t, api, 4);
      Future<void> tap(String label) => t.tapControl(find.text(label).last);
      await tap('Networking');
      await tap(
        find.text('Networks').evaluate().isEmpty
            ? 'Private networks'
            : 'Networks',
      );
      await tap('LAN');
      await tap('Reserved addresses');
      for (final ip in ['203.0.113.1', '192.0.2.22']) {
        await tap('Reserve address');
        await t.tapControl(find.textContaining('Fixture product').last);
        await t.fillControl(find.byType(TextFormField).last, ip);
        await tap('Continue');
        if (ip.startsWith('203')) {
          expect(find.textContaining('in this subnet'), findsOneWidget);
        } else {
          await tap('Reserve address');
          expect(find.textContaining('Network changed'), findsOneWidget);
        }
        expect(api.sent, isEmpty);
      }
    },
  );

  testWidgets(
    'Skip optional setup tasks, dismiss tour and restore without prompting',
    (t) async {
      final api = FixtureProfile();
      Future<void> start() async {
        await t.pumpWidget(
          MaterialApp(home: Home(api, () {}, automaticGuides: true)),
        );
        await t.pumpAndSettle();
      }

      await start();
      expect(find.text('Finish setting up this device'), findsOneWidget);
      await t.tapControl(find.text('Continue'));
      await t.tapControl(find.text('Skip this step'));
      await t.tapControl(find.text('Skip this step'));
      expect(find.text('Take a quick tour?'), findsOneWidget);
      await t.tapControl(find.text("Don't show again"));
      await t.pumpWidget(const SizedBox());
      await start();
      expect(find.text('Finish setting up this device'), findsNothing);
      expect(find.text('Take a quick tour?'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
}
