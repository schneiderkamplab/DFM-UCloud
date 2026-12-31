import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/agent.dart';
import 'package:ucloud_app/sharing_controller.dart';

class _Local extends Fake implements AgentServer {
  @override
  bool active = true;
  @override
  int get port => 12345;
  @override
  String get token => 'fixture';
  @override
  void stop() => active = false;
}

class _Memory implements SharingStore {
  SavedSharing? value;
  bool unavailable = false;
  void check() {
    if (unavailable) throw StateError('offline');
  }

  @override
  Future<void> forget() async {
    check();
    value = null;
  }

  @override
  Future<void> remember(SavedSharing grant) async {
    check();
    value = grant;
  }

  @override
  Future<SavedSharing?> restore() async {
    check();
    return value;
  }
}

SharingChoice _choice({Duration? lifetime}) => (
  lifetime: lifetime,
  notifications: false,
  details: true,
  launches: false,
  stops: false,
  grants: true,
  runtime: true,
  waived: const {'fixture'},
  workspaces: const {personalId: 'Personal', 'a': 'Alpha'},
);

void main() {
  late _Memory store;
  late SharingController controller;
  late List<_Local> opened;
  late List<void Function()> expired;
  late List<SharingChoice> options;
  late int updates;
  setUp(() {
    store = _Memory();
    opened = [];
    options = [];
    expired = [];
    updates = 0;
    controller = SharingController(
      store: store,
      changed: () {
        updates++;
      },
      open: (choice, grant, end) async {
        options.add(choice);
        expired.add(end);
        final server = _Local();
        opened.add(server);
        return server;
      },
    );
  });
  tearDown(() => controller.dispose());

  test(
    'resume intersects available scopes and preserves permissions',
    () async {
      await controller.start(_choice());
      final grant = store.value!;
      controller.revoke();
      expect(opened.single.active, isFalse);
      await controller.restore();
      await controller.resume({'b': 'Other'});
      expect(controller.paused, isTrue);
      expect(opened, hasLength(1));
      await controller.resume({'a': 'Renamed', 'b': 'Other'});
      expect(options.last.workspaces, {'a': 'Renamed'});
      expect(options.last.waived, grant.waived);
      expect(options.last.stops, isFalse);
      expect(options.last.grants, isTrue);
      expect(options.last.runtime, isTrue);
      expect(store.value, same(grant));
      await controller.stop();
      expect(store.value, isNull);
      expect(controller.server, isNull);
      expect(opened.last.active, isFalse);
    },
  );

  test(
    'storage failure closes candidate and failed removal can be retried',
    () async {
      store.unavailable = true;
      expect(await controller.start(_choice()), SharingFailure.remember);
      expect(opened.single.active, isFalse);
      expect(controller.server, isNull);
      await controller.restore();
      expect(controller.restoreFailed, isTrue);
      expect(controller.paused, isTrue);
      expect(await controller.stop(), SharingFailure.forget);
      store.unavailable = false;
      await controller.stop();
      expect(controller.paused, isFalse);
    },
  );

  test('expiring sessions skip storage and stale callbacks cannot end a newer session', () async {
    final choice = _choice(lifetime: const Duration(hours: 1));
    await Future.wait([controller.start(choice), controller.start(choice)]);
    expect(store.value, isNull);
    expect(opened, hasLength(1));
    opened.single.stop();
    expired.single();
    expect(controller.server, isNull);
    await controller.start(choice);
    expired.first();
    expect(controller.server, same(opened.last));
    expect(updates, 3);
  });

  test(
    'dispose during start closes a late server without touching the widget',
    () async {
      final start = controller.start(_choice());
      controller.dispose();
      await start;
      expect(updates, 0);
      expect(opened.single.active, isFalse);
      expect(store.value, isNull);
      expect(controller.server, isNull);
    },
  );

  test('failed bind keeps the original saved configuration paused', () async {
    await controller.start(_choice());
    controller.dispose();
    final other = SharingController(
      store: store,
      changed: () {},
      open: (_, _, _) async => throw StateError('offline'),
    );
    await other.restore();
    expect(await other.resume({'a': 'Alpha'}), SharingFailure.resume);
    expect(other.paused, isTrue);
    expect(other.busy, isFalse);
    await other.stop();
    expect(await other.start(_choice()), SharingFailure.start);
    other.dispose();
  });
}
