import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/ssh/identities.dart';
import 'package:ucloud_app/ssh/key_import.dart';

void main() {
  test('Independent OpenSSH, traditional PEM and PBES2 fixtures', () async {
    final result = await Process.run(
      Platform.environment['FIXTURE_PYTHON'] ?? 'python3',
      ['tool/encrypted_key_fixtures.py'],
    );
    if (result.exitCode != 0) {
      fail('Install Python cryptography and bcrypt in the fixture environment');
    }
    final rows = jsonDecode(result.stdout as String) as List;
    expect(rows.length, 14);
    final failures = <String>[];
    for (final row in rows) {
      var calls = 0;
      final label = '${row[0].split(" ").first} ${row[1]}';
      try {
        final pem = await importIdentity(row[2], () async {
          calls++;
          return row[3];
        });
        if (pem == null ||
            calls != 1 ||
            needsUnlock(pem) ||
            (await DeviceKey.inspect(pem)).public != row[0]) {
          failures.add(label);
        }
      } catch (e) {
        failures.add('$label ${e.runtimeType}');
      }
    }
    expect(failures, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
