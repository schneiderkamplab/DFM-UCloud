import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/live_changes.dart';
import 'package:ucloud_app/transcript_store.dart';
import 'package:ucloud_app/workspace_snapshot.dart';

class _Directory extends Preview {
  int calls = 0, inFlightCount = 0, peak = 0;
  bool added = false;
  @override
  Future<Json> request(
    String path, {
    String? project,
    Map<String, String> query = const {},
    Json? body,
  }) async {
    if (body != null || !{'jobs/browse', 'networkips/browse'}.contains(path)) {
      fail('Unexpected fixture request');
    }
    calls++;
    inFlightCount++;
    if (inFlightCount > peak) peak = inFlightCount;
    await Future<void>.delayed(Duration.zero);
    inFlightCount--;
    return {
      'items': <Json>[
        if (query['filterState'] == 'RUNNING')
          for (final id in ['$project', if (added && project == '0') 'new'])
            Preview.job(id, 'Example', 'Ubuntu', 'RUNNING')
              ..['owner']['project'] = project,
      ],
    };
  }
}

void main() {
  for (final size in [1, 18, 100]) {
    test('Discovery coalesces bursts in $size workspaces', () async {
      final api = _Directory(), snapshot = DashboardSnapshot();
      await snapshot.refresh(
        api,
        {for (int i = 0; i < size; i++) '$i': 'Lab $i'},
        snapshot.begin(api),
        (_) {},
        wallets: false,
      );
      expect(api.calls, 3 * size);
      Future<int> patch(String id) async {
        api.calls = 0;
        await snapshot.patch(
          api,
          LiveChanges()..jobIds.add(id),
          wallets: false,
          updated: () {},
        );
        return api.calls;
      }

      api.added = true;
      expect(await patch('new'), 2 * size + 1);
      expect(snapshot.spaces['0']!.running, hasLength(2));
      expect(await patch('unknown'), 0);
      expect(snapshot.takeDeferred(), isTrue);
      expect(snapshot.takeDeferred(), isFalse);
      expect(await patch('new'), 2);
      expect(api.peak, lessThanOrEqualTo(6));
      expect(
        snapshot.mayAffect(LiveChanges()..jobIds.add('new'), 'other'),
        isFalse,
      );
    });
  }
  test(
    '100 saved chats survive editing one transcript and clearing history',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      const storage = FlutterSecureStorage();
      final store = TranscriptStore(storage, 'fixture');
      Json chat(int i) => TranscriptStore.record({
        'name': 'Chat $i',
        'updated': '2026-12-30',
        'lines': [
          for (int k = 0; k < 100; k++)
            {'role': 'You', 'text': 'fixture $i $k'},
        ],
      });
      final records = List.generate(100, chat);
      await store.save(records, 0);
      final before = Map.of(await storage.readAll());
      records[0] = chat(101);
      await store.save(records, 0);
      final after = await storage.readAll();
      expect(after.length, 101);
      expect(before.keys.toSet().difference(after.keys.toSet()), hasLength(1));
      final reopened = TranscriptStore(storage, 'fixture');
      final data = (await reopened.load())!;
      expect(data['chats'][0]['lines'][99]['text'], 'fixture 101 99');
      expect(data['chats'][99]['name'], 'Chat 99');
      await reopened.save(null, null);
      expect(await storage.readAll(), isEmpty);
    },
  );
}
