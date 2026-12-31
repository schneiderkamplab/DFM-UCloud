import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/delivery_journal.dart';

void main() {
  for (final kind in ['job', 'application']) {
    test(
      'Unconfirmed $kind survives reopening and requires review before any retry',
      () async {
        Json? stored;
        DeliveryJournal reopen() =>
            DeliveryJournal(kind, () async => stored, (data) async {
              stored = data;
            });
        var attempts = 0;
        Future<Json> send(DeliveryJournal journal) => journal.send(
          () async {
            if (++attempts == 1) throw TimeoutException('No receipt');
            return {'id': '42'};
          },
          valid: () => true,
          rejected: (_) => false,
        );
        await expectLater(send(reopen()), throwsA(isA<TimeoutException>()));
        final journal = reopen();
        await expectLater(send(journal), throwsA(isA<DeliveryBlocked>()));
        expect(attempts, 1);
        await expectLater(
          journal.acknowledge('old'),
          throwsA(isA<DeliveryBlocked>()),
        );
        await journal.acknowledge(stored!['attempt']);
        expect(attempts, 1);
        expect((await send(journal))['id'], '42');
        expect(stored, isNull);
      },
    );
  }
  test('Definite rejection clears marker and a failed local write prevents dispatch', () async {
    Json? data;
    bool offline = false;
    final journal = DeliveryJournal('job', () async => data, (record) async {
      if (offline) throw StateError('unavailable');
      data = record;
    });
    int calls = 0;
    Future<Json> send() => journal.send(
      () async {
        calls++;
        throw RejectedJob('No credits');
      },
      valid: () => true,
      rejected: (e) => e is RejectedJob,
    );
    await expectLater(send(), throwsA(isA<RejectedJob>()));
    expect(data, isNull);
    offline = true;
    await expectLater(send(), throwsA(isA<DeliveryBlocked>()));
    expect(calls, 1);
  });
}
