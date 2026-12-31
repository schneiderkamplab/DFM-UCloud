import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/observations.dart';

void main() {
  test(
    'Eight GPUs retain peaks and monotonic samples through a busy log stream',
    () {
      final metrics = Metrics(), history = Observations();
      final watch = Stopwatch()..start();
      for (int i = 1; i <= 6000; i++) {
        final row = [
          i * 100,
          14,
          1000,
          for (int gpu = 0; gpu < 8; gpu++) ...[
            i == 5990 ? 100 : 23,
            2048,
            4096,
          ],
        ].join(',');
        metrics.receive({
          'log': <Json>[
            {'channel': 'utilization-data', 'stdout': row},
            {'stdout': 'fixture $i'},
          ],
        }, 0);
        history.capture('nlp', 'job', 0, metrics.samples);
      }
      watch.stop();
      debugPrint('6000 updates in ${watch.elapsedMilliseconds} ms');
      expect(metrics.samples.length, 3600);
      expect(metrics.samples.first.first, 240100);
      expect(metrics.samples.last.first, 600000);
      expect(metrics.logs.length, 80);
      expect(metrics.logs.last, 'fixture 6000');
      expect(history.history('nlp', 'job', 0), hasLength(4000));
      expect(
        history.history('nlp', 'job', 0).where((row) => row[3] == 100),
        hasLength(1),
      );
      metrics.receive({
        'log': <Json>[
          {'channel': 'utilization-data-reset'},
        ],
      }, 0);
      expect(metrics.samples, isEmpty);
    },
  );
}
