import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/job_index_source.dart';
import 'package:ucloud_app/cloud.dart' show Json, Preview;
import 'package:ucloud_app/index_cache.dart';
import 'package:ucloud_app/index_manifest.dart';

class _Files extends Preview {
  final blobs = <String, List<int>>{};
  final reads = <String>[];
  String? corrupt;
  Completer<void>? block;
  @override
  bool get demo => false;
  @override
  Future<List<int>> fileBytes(
    String? project,
    String path, {
    int limit = 1048576,
  }) async {
    expect(project, 'lab');
    expect(path, startsWith('/d/.ucloud_index/tree-'));
    final name = path.split('/').last;
    reads.add(name);
    await block?.future;
    final bytes = blobs[name]!;
    expect(bytes.length, limit);
    return corrupt == name ? [0, ...bytes.skip(1)] : bytes;
  }

  List page(String path, int size, int folders, List children) {
    final raw = utf8.encode(
      '${jsonEncode([path, size, 1, folders, children])}\n',
    );
    final bytes = gzip.encode(raw);
    final hash = sha256.convert(bytes).toString();
    blobs['tree-$hash.gz'] = bytes;
    return [path, path, hash, bytes.length, raw.length];
  }

  Json manifest(int stamp, {String leaf = 'private-leaf'}) => {
    'pageVersion': 1,
    'format': 'dfm-ucloud-folders-2',
    'at': stamp,
    'indexBytes': 30,
    'reused': 0,
    'pages': [
      page('', 17, 3, [
        ['team', 17, 1, 2],
      ]),
      page('team', 17, 2, [
        [leaf, 17, 1, 1],
      ]),
    ],
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late _Files api;
  late List<DriveCache> queue;
  DriveCache cache({bool desktop = true, String project = 'lab'}) {
    final d = DriveCache(
      api,
      project,
      '/d',
      valid: () => true,
      enqueue: queue.add,
      directory: dir,
      desktop: desktop,
    );
    addTearDown(d.dispose);
    return d;
  }

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('index-device');
    api = _Files();
    queue = [];
  });
  tearDown(() async => dir.delete(recursive: true));
  test('Desktop stages changes, keeps previous generation after corruption, retries and reopens encrypted cache', () async {
    final d = cache();
    await d.observe(api.manifest(100));
    await queue.removeAt(0).transfer();
    expect(d.warning, isEmpty);
    expect(d.complete, isTrue);
    expect(api.reads, hasLength(2));
    expect((await d.query('/d'))!.totals['/d']!.bytes, 47);
    final initial = await d.query('/d/team');
    expect(initial!.totals['/d/team/private-leaf']!.bytes, 17);
    final next = api.manifest(101, leaf: 'new');
    api.corrupt = api.blobs.keys.last;
    await d.observe(next);
    await queue.removeAt(0).transfer();
    expect(d.warning, isNotEmpty);
    expect(d.current!.at, 100);
    expect(
      (await d.query('/d/team', online: false))!.totals,
      contains('/d/team/private-leaf'),
    );
    api.corrupt = null;
    await d.configure(download: true);
    await queue.removeAt(0).transfer();
    expect(api.reads, hasLength(4));
    expect(d.current!.at, 101);
    final offline = cache();
    expect(
      (await offline.query('/d/team', online: false))!.totals,
      contains('/d/team/new'),
    );
    expect(api.reads, hasLength(4));
    expect(await cache(project: 'other').query('/d'), isNull);
    for (final f in dir.listSync(recursive: true).whereType<File>()) {
      expect(latin1.decode(f.readAsBytesSync()), isNot(contains('team')));
    }
    await offline.configure(remove: true);
    expect(await cache().query('/d'), isNull);
  });
  test('Mobile fetches root, then only visited subtrees. Manual update does not trigger automatic transfers.', () async {
    final d = cache(desktop: false);
    await d.observe(api.manifest(1));
    await queue.removeAt(0).transfer();
    expect(d.remaining, greaterThan(0));
    expect(d.offlineComplete, isFalse);
    expect(api.reads, hasLength(1));
    expect(await d.query('/d/team', online: false), isNull);
    expect((await d.query('/d/team'))!.totals.length, 2);
    expect(api.reads, hasLength(2));
    await d.configure(update: false);
    await d.observe(api.manifest(2, leaf: 'changed'));
    expect(queue, isEmpty);
    await d.configure(download: true);
    await queue.removeAt(0).transfer();
    expect(api.reads, hasLength(3));
    expect(d.complete, isTrue);
    expect(d.full, isFalse);
    expect(d.remaining, 0);
    expect(d.offlineComplete, isTrue);
  });
  test('Missing remote part resumes a one-time download after restart without changing preferences', () async {
    final d = cache(desktop: false);
    await d.configure(update: false);
    await d.observe(api.manifest(1));
    final key = api.blobs.keys.last;
    final part = api.blobs.remove(key)!;
    await d.configure(download: true);
    await queue.removeAt(0).transfer();
    expect(d.warning, isNotEmpty);
    expect(d.remaining, part.length);
    api.blobs[key] = part;
    final recovered = cache(desktop: false);
    await recovered.open();
    expect(recovered.oneTime, isTrue);
    await queue.removeAt(0).transfer();
    expect(api.reads, hasLength(3));
    expect(recovered.offlineComplete, isTrue);
    expect(recovered.oneTime, isFalse);
    expect(recovered.full, isFalse);
    expect(recovered.automatic, isFalse);
    await recovered.observe(api.manifest(2, leaf: 'next'));
    expect(queue, isEmpty);
  });
  test('Pause and restart resume from a verified part, cancel in flight prevents late publication', () async {
    final d = cache();
    await d.observe(api.manifest(1));
    Future<void>? paused;
    d.addListener(() {
      if (d.received > 0 && !d.paused) {
        paused ??= d.configure(pause: true);
      }
    });
    await queue.removeAt(0).transfer();
    await paused;
    final recovered = cache();
    await recovered.open();
    expect(recovered.paused, isTrue);
    expect(queue, isEmpty);
    await recovered.configure(pause: false);
    await queue.removeAt(0).transfer();
    expect(api.reads, hasLength(2));
    expect(recovered.complete, isTrue);
    await recovered.observe(api.manifest(2, leaf: 'interrupted'));
    api.block = Completer<void>();
    final task = queue.removeAt(0).transfer();
    while (api.reads.length < 3) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await recovered.cancel();
    api.block!.complete();
    await task;
    expect(recovered.current!.at, 1);
    expect(recovered.automatic, isFalse);
  });
  test('Rejects traversal, oversized expansion and unordered manifests', () {
    for (final entry in [(0, '../a' as Object), (4, 16777217), (2, 'bad')]) {
      final data = api.manifest(1);
      data['pages'][1][entry.$1] = entry.$2;
      expect(() => IndexManifest(data), throwsFormatException);
    }
  });
  test('Scanner to cache across generations, split directory and Unicode boundaries', () async {
    final root = Directory('${dir.path}/drive');
    final script = File('${dir.path}/run.py');
    await script.writeAsString('''$jobIndexSource
PAGE_TARGET=190
root=Path(os.environ['FIXTURE']).resolve()
for name in ['a','a!','a/æ','a/æ/🦆','other','z','z/deep','zz']:
    leaf=root/name/'leaf'
    leaf.mkdir(parents=True,exist_ok=True)
    (leaf/'f').write_bytes(b'abc')
for i in range(1030):
    (root/'wide'/str(i)).mkdir(parents=True)
publish(root,'full',3)
first=previous(root/INDEX)
assert len(first['pages'])>1
publish(root,'full',1)
assert first['pages']==previous(root/INDEX)['pages']
(root/'a'/'leaf'/'f').write_bytes(b'abcdef')
from unittest.mock import patch
replace=os.replace
def interrupt(src,dst):
    if dst.name==SUMMARY:
        raise OSError('fixture: manifest swap interrupted')
    replace(src,dst)
before=previous(root/INDEX)
try:
    with patch('os.replace',interrupt):
        publish(root,'full',2)
    raise AssertionError('Expected a failed manifest swap')
except OSError:
    pass
assert previous(root/INDEX)==before and query(root,'a/leaf')['bytes']==3
for page in before['pages']:
    assert hashlib.sha256((root/INDEX/page_name(page[2])).read_bytes()).hexdigest()==page[2]
publish(root,'full',2)
last=previous(root/INDEX)
assert 0<len(set(p[2] for p in first['pages']) & set(p[2] for p in last['pages']))<len(last['pages'])
assert sum(p.stat().st_size for p in (root/INDEX).iterdir())==last['indexBytes']
assert len(list((root/INDEX).iterdir()))==2+len(last['pages'])
''');
    final proc = await Process.run(
      'python3',
      ['-IB', script.path],
      environment: {'FIXTURE': root.path},
    );
    expect(proc.exitCode, 0, reason: proc.stderr.toString());
    final index = Directory('${root.path}/.ucloud_index');
    final summary = jsonDecode(
      await File('${index.path}/summary.json').readAsString(),
    ) as Json;
    for (final f in index.listSync().whereType<File>().where(
      (f) => f.path.endsWith('.gz'),
    )) {
      api.blobs[f.uri.pathSegments.last] = await f.readAsBytes();
    }
    final d = cache();
    await d.observe(summary);
    await queue.removeAt(0).transfer();
    expect(d.warning, isEmpty);
    expect((await d.query('/d'))!.totals['/d']!.bytes, summary['bytes']);
    expect((await d.query('/d/wide'))!.totals, hasLength(1031));
    expect((await d.query('/d/a/æ'))!.totals['/d/a/æ/🦆']!.bytes, 3);
    expect((await d.query('/d/a'))!.totals['/d/a/leaf']!.bytes, 6);
  }, skip: !Platform.isMacOS && !Platform.isLinux);
}
