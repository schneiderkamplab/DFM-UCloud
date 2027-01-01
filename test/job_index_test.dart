import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ucloud_app/cloud.dart' show Json, Preview;
import 'package:ucloud_app/job_index.dart';
import 'package:ucloud_app/scan_estimates.dart';
import 'package:ucloud_app/scan_settings.dart';

class _Shell extends Preview {
  @override
  bool get demo => false;
  @override
  Future<Json> bulk(String path, String? project, Json item) async {
    expect(path, 'jobs/interactiveSession');
    expect(project, 'lab');
    expect(item, {'id': '123', 'rank': 0, 'sessionType': 'SHELL'});
    return {
      'providerDomain': 'https://example.invalid',
      'providerId': 'demo',
      'session': {
        'type': 'shell',
        'jobId': '123',
        'rank': 0,
        'sessionIdentifier': 'fixture',
      },
    };
  }
}

Json _summary() => {
  'format': 'dfm-ucloud-folders-2',
  'pageVersion': 1,
  'pages': [
    ['', '', 'a' * 64, 100, 200],
  ],
  'at': 1700000000000,
  'bytes': 112,
  'indexBytes': 12,
  'files': 4,
  'folders': 3,
  'reused': 1,
  'children': [
    ['data', 100, 1, 1],
  ],
};
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Only partitioned version 2 summaries are accepted', () {
    for (final data in [
      _summary()..remove('pages'),
      _summary()..['pages'] = [],
      _summary()..['format'] = 'dfm-ucloud-folders-1',
      _summary()..remove('pageVersion'),
    ]) {
      expect(() => JobIndex.fromData('/d', data), throwsFormatException);
    }
  });
  test('Only mounted drive roots in running jobs are candidates', () {
    final running = Preview.job('123', 'Compute', 'demo', 'RUNNING');
    running['specification']['resources'] = [
      {'type': 'file', 'path': '/d/part'},
      {'type': 'file', 'path': '/d', 'mountPath': '/work/../bad'},
      {'type': 'file', 'path': '/d', 'readOnly': true},
    ];
    expect(indexMounts([running], '/d', 'Data'), [
      (job: '123', name: 'Compute', path: '/work/Data', readOnly: true),
    ]);
    running['status']['state'] = 'SUCCESS';
    expect(indexMounts([running], '/d', 'Data'), isEmpty);
  });
  test(
    'Empty default mount paths and exported drive roots are recognised once',
    () {
      final job = Preview.job('123', 'Compute', 'demo', 'RUNNING');
      final root = {'type': 'file', 'path': '/d/', 'mountPath': ''};
      job['specification']['resources'] = [root];
      job['status']['jobParametersJson'] = {
        'request': {
          'resources': [root],
        },
      };
      final match = (
        job: '123',
        name: 'Compute',
        path: '/work/Data',
        readOnly: false,
      );
      expect(indexMounts([job], '/d', 'Data'), [match]);
      job['specification']['resources'] = [];
      expect(indexMounts([job], '/d', 'Data'), [match]);
    },
  );
  test('Separate job thread setting persists and cannot exceed 256', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = ScanSettings(demo: false);
    await settings.ready;
    expect(settings[ScanSetting.jobWorkers], 16);
    expect(await settings.save(ScanSetting.jobWorkers, 257), isFalse);
    expect(await settings.save(ScanSetting.jobWorkers, 256), isTrue);
    final restored = ScanSettings(demo: false);
    await restored.ready;
    expect(restored[ScanSetting.jobWorkers], 256);
    expect(restored[ScanSetting.concurrency], 4);
  });
  test(
    'A fragmented provider response imports the index itself exactly once',
    () async {
      final task = JobIndexer(), store = ScanEstimates();
      final channel = StreamController<String>();
      final mount = (
        job: '123',
        name: 'Demo',
        path: '/work/Drive with spaces',
        readOnly: false,
      );
      await task.run(
        _Shell(),
        'lab',
        mount,
        '/d',
        'refresh',
        16,
        store,
        () => true,
        connect: (uri) async => (
          events: channel.stream,
          close: () {
            unawaited(channel.close());
          },
          send: (frame) async {
            final data = jsonDecode(frame as String)['payload'];
            void respond(String value) => channel.add(
              jsonEncode({
                'type': 'message',
                'streamId': '0',
                'payload': {'data': value},
              }),
            );
            if (data['type'] == 'initialize') {
              respond('login banner\r\n');
              respond(r'user@host $ ');
              return;
            }
            expect(data['data'], isNot(contains(mount.path)));
            if ((data['data'] as String).contains('python3 -IB')) {
              respond('echo\r\nUCINDEX RE');
              respond('ADY\r\n');
              return;
            }
            expect(data['data'], matches(RegExp(r'^[A-Za-z0-9+/=\n]+$')));
            final result = base64Encode(utf8.encode(jsonEncode(_summary())));
            for (final text in [
              'noise\r\nUCIN',
              'DEX {"chunk":"$result"}\r\nUCINDEX {"complete":true}\n',
            ]) {
              channel.add(
                jsonEncode({
                  'type': 'message',
                  'streamId': '0',
                  'payload': {'data': text},
                }),
              );
            }
          },
        ),
      );
      expect(task.status, contains('Index loaded'));
      expect(store['/d']!.bytes, 112);
      expect(store['/d/data']!.bytes, 100);
      expect(store['/d/.ucloud_index']!.bytes, 12);
      expect(store['/d']!.jobIndex, isTrue);
      expect(store['/d']!.estimated, isTrue);
      task.dispose();
    },
  );
  test('A same-generation nested lookup adds children and keeps newer measurements', () async {
    final store = ScanEstimates();
    JobIndex decode(String path, Json data) =>
        JobIndex.decode(path, utf8.encode(jsonEncode(data)));
    await decode('/d', {
      ..._summary(),
      'folders': 5,
      'files': 5,
      'children': [
        ['data', 100, 2, 3],
      ],
    }).apply('/d', store);
    expect(store['/d/data/child'], isNull);
    await decode('/d/data', {
      ..._summary(),
      'bytes': 100,
      'files': 2,
      'children': [
        ['child', 90, 1, 1],
        ['other', 10, 1, 1],
      ],
    }).apply('/d/data', store);
    expect(store['/d/data/child']!.bytes, 90);
    expect(store['/d/data/child']!.jobIndex, isTrue);
    expect(store['/d/data/.ucloud_index'], isNull);
    expect(store['/d']!.bytes, 112);
    await decode('/d/data', {
      ..._summary(),
      'at': 1699999999000,
      'children': [
        ['child', 10, 1, 1],
      ],
    }).apply('/d/data', store);
    expect(store['/d/data/child']!.bytes, 90);
  });
  test('Dedicated Python shell waits for the encoded read request', () async {
    final packet = indexCommand(
      """
import json
def run_request(opts):
    print(opts['mode'], opts['relative'])
""",
      {'mode': 'read', 'relative': "a b/'quoted'"},
    );
    expect(packet.command, isNot(contains('quoted')));
    final proc = await Process.start('bash', [
      '--noprofile',
      '--norc',
      '-c',
      packet.command.trim(),
    ]);
    final out = StreamIterator(
      proc.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    expect(await out.moveNext().timeout(const Duration(seconds: 5)), isTrue);
    expect(await out.moveNext(), isTrue);
    expect(out.current, 'UCINDEX READY');
    proc.stdin.write(packet.payload);
    await proc.stdin.close();
    expect(await out.moveNext(), isTrue);
    expect(out.current, "read a b/'quoted'");
    await out.cancel();
    expect(await proc.exitCode, 0);
  }, skip: Platform.isWindows);
  test('Invalid, duplicate or unbalanced children are rejected', () {
    for (final name in ['../bad', '.', indexDirectory, 'other']) {
      final raw = _summary();
      raw['children'].add([name, 20, 1, 1]);
      expect(
        () => JobIndex.decode('/d', utf8.encode(jsonEncode(raw))),
        throwsFormatException,
      );
    }
  });
  test('Python database round trip with multiple chunks, in-place changes and failed publication', () async {
    final work = await Directory.systemTemp.createTemp('index-fixture');
    addTearDown(() => work.delete(recursive: true));
    final source = await File('assets/drive_index.py.txt').readAsString();
    final script = File('${work.path}/fixture.py');
    await script.writeAsString('''$source
root=Path(os.environ['FIXTURE']).resolve() / 'drive'
root.mkdir()
# A job can change between the metadata lookup and the provider shell.
from unittest.mock import patch
args=dict(mount=str(root),mode='full',workers=1,minutes=60,relative='')
for mountinfo in [f'1 2 3 / {root} ro,nosuid', f'1 2 3 / {root}/sub rw', f'1 2 3 / {root} rw'+chr(10)+f'2 3 4 / {root}/sub rw']:
    with patch.object(Path,'read_text',return_value=mountinfo), patch('__main__.report') as output:
        run_request(args)
        assert output.call_args.kwargs.get('error')
        assert not (root/INDEX).exists()
for i in range(2050):
    (root / str(i)).mkdir()
(root/'1'/'test').write_bytes(b'abc')
(root/'link').symlink_to(root)
folder=root/INDEX
folder.mkdir(mode=0o700)
obsolete=folder/('folders-'+'0'*32+'.sqlite')
obsolete.write_bytes(b'old')
(folder/SUMMARY).write_text(json.dumps(dict(format='dfm-ucloud-folders-1',database=obsolete.name,at=now_ms())))
for operation in [lambda:query(root,''),lambda:publish(root,'refresh',4)]:
    try:
        operation()
        raise AssertionError('obsolete index accepted')
    except IncompatibleIndex:
        pass
    assert obsolete.exists()
publish(root,'full',4)
assert not obsolete.exists()
first=previous(folder)
publish(root,'refresh',16)
assert previous(folder)==first
(root/'1'/'test').write_bytes(b'abcdef')
(root/'2'/'more').write_bytes(b'ab')
publish(root,'refresh',4)
assert query(root,'1')['bytes']==3
real_time=now_ms
now_ms=lambda: first['at']+3600001
publish(root,'refresh',4)
assert query(root,'2')['bytes']==2
assert query(root,'1')['bytes']==6
now_ms=real_time
before=previous(folder)
original=Checkpoint.save
def pause(self,node,names):
    original(self,node,names)
    if self.pending==100:
        raise KeyboardInterrupt()
Checkpoint.save=pause
def interrupted():
    try:
        publish(root,'full',1)
        raise AssertionError()
    except KeyboardInterrupt:
        pass
    assert previous(folder)==before and (folder/PROGRESS).exists()
interrupted()
Checkpoint.save=original
import subprocess,sys
module=Path(__file__).read_text().split("root=Path(os.environ",1)[0]
subprocess.run([sys.executable,'-IB','-c',module+"publish(Path(os.environ['FIXTURE']).resolve() / 'drive','refresh',4)"],check=True)
assert previous(folder)['reused']>=100
before=previous(folder)
Checkpoint.save=pause
interrupted()
Checkpoint.save=original
now_ms=lambda: real_time()+3600001
publish(root,'refresh',4)
assert previous(folder)['reused']==0
now_ms=real_time
before=previous(folder)
Checkpoint.save=pause
interrupted()
Checkpoint.save=original
publish(root,'discard',4)
assert previous(folder)==before and len(list(folder.iterdir()))==2+len(before['pages'])
publish(root,'full',4)
assert previous(folder)['reused']==0
before=previous(folder)
def fail(*args):
    raise OSError()
os.replace=fail
try:
    publish(root,'full',4)
    raise AssertionError()
except OSError:
    pass
assert previous(folder)==before
publish(root,'discard',4)
assert len(list(folder.iterdir()))==2+len(before['pages'])
''');
    final proc = await Process.run(
      'python3',
      ['-IB', script.path],
      environment: {'FIXTURE': work.path},
    );
    expect(proc.exitCode, 0, reason: proc.stderr.toString());
    final dir = Directory('${work.path}/drive/$indexDirectory');
    final summary = JobIndex.decode(
      '/d',
      await File('${dir.path}/summary.json').readAsBytes(),
    );
    expect(
      summary.overhead,
      dir.listSync().fold<int>(0, (n, f) => n + f.statSync().size),
    );
    expect(summary.totals['/d']!.bytes, 8 + summary.overhead);
    expect(summary.totals['/d']!.folders, 2052);
  }, skip: !Platform.isMacOS && !Platform.isLinux);
}
