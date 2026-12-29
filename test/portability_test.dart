import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/allocation.dart';
import 'package:ucloud_app/report_export.dart';
import 'package:ucloud_app/parameter_import.dart';

void main() {
  test('balance export preserves units, filters, zeros, missing values and literal text', () {
    final rows = [
      for (final name in ['core', 'credit', 'other'])
        Allocation.from({
          'paysFor': {
            'name': name,
            'provider': 'fixture',
            'accountingUnit': {'name': name, 'floatingPoint': name == 'credit'},
          },
          'activeUsage': 1000000,
          'activeQuota': 2000000,
          'localUsage': 0,
          'maxUsable': 3000000,
        }),
    ];
    final csv = utf8.decode(
      allocationCsv('=Lab', rows.take(2), DateTime.utc(2026)),
    );
    expect(csv, contains("'=Lab"));
    expect(csv, contains('"core","false","1000000"'));
    expect(csv, contains('"credit","false","1.0","2.0","0.0","","3.0"'));
    expect(csv, isNot(contains('other')));
  });

  test('portable settings map obsolete inputs, exclude text, bindings and private fields', () {
    final text = portableParameters({
      'app': 'test',
      'version': '1',
      'machine': ['provider', 'category', 'product'],
      'nodes': '1',
      'hours': '2',
      'minutes': '0',
      'seconds': '0',
      'name': 'Example',
      'host': 'demo',
      'ssh': true,
      'values': {
        'old': {'type': 'integer', 'value': 3},
        'description': {'type': 'text', 'value': 'private content'},
        'password': {'type': 'integer', 'value': 5},
        'debug': {'type': 'boolean', 'value': false},
      },
      'resources': [
        {'type': 'license_server', 'id': 'restricted'},
        {'type': 'file', 'path': '/drive/dir', 'readOnly': true},
      ],
    });
    for (final s in ['private content', 'password', 'restricted']) {
      expect(text, isNot(contains(s)));
    }
    final file = ParameterImport.parse(text);
    const defs = <String, Json>{
      'count': {'type': 'integer'},
      'debug': {'type': 'boolean'},
      'other': {'type': 'text'},
    };
    expect(file.alternatives(defs), {
      'old': ['count'],
    });
    expect(
      () => file.prepare(defs, mapping: {'old': 'other'}),
      throwsA(isA<Problem>()),
    );
    final d = file.prepare(defs, mapping: {'old': 'count'});
    expect(d.parameters['count']['value'], 3);
    expect(d.parameters['debug']['value'], false);
    expect(d.resources.single['readOnly'], true);
    expect(d.sshEnabled, isTrue);
  });
  test('Report carries products, daily deltas, machine slices and priced modalities', () {
    final csv = utf8.decode(
      usageCsv(
        'Lab',
        {'key': 'gpu'},
        1,
        9,
        {
          'productsCovered': [
            {'name': 'GPU', 'provider': 'east'},
          ],
          'kpis': {
            'nextQuotaDrop': {
              'timestamp': 30,
              'quotaBefore': 800,
              'quotaAfter': 0,
            },
          },
          'dailyActivity': [
            {'timestamp': 2, 'usageChange': 0},
          ],
          'children': [
            {'child': 'West', 'activeQuotaKnown': false, 'activeQuota': 42},
          ],
          'jobBreakdown': {
            'available': true,
            'timeline': [
              {
                'timestamp': 2,
                'bySlice': [
                  {
                    'productKey': 'cpu',
                    'application': 'Trainer',
                    'requestedHours': 4,
                  },
                ],
              },
            ],
          },
          'inferenceBreakdown': {
            'available': true,
            'models': [
              {
                'model': 'a',
                'priced': true,
                'videoSeconds': 1.5,
                'imagePixels': 129,
              },
              {'model': 'b', 'priced': false},
            ],
            'timeline': [
              {
                'timestamp': 2,
                'byModel': [
                  {
                    'model': 'a',
                    'estimatedCost': {'video': 2, 'audio': 0},
                  },
                  {
                    'model': 'b',
                    'estimatedCost': {'video': 991},
                    'tokens': {'input': 3},
                  },
                ],
              },
            ],
          },
        },
      ),
    );
    for (final value in [
      'east',
      'GPU',
      '"quotaAfter","0"',
      '"usageChange","0"',
      'Trainer · cpu',
      '"requestedHours","4"',
      '"videoSeconds","1.5"',
      '"imagePixels","129"',
      '"video","2"',
      '"audio","0"',
      '"input","3"',
    ]) {
      expect(csv, contains(value));
    }
    expect(csv, isNot(contains('991')));
    expect(csv, isNot(contains('"42"')));
  });
  test(
    'downloadable usage preserves missing prices and formula-safe scope',
    () {
      final text = utf8.decode(
        usageCsv(
          ' =x',
          {
            'key': 'ai',
            'unitAndFrequency': {'frequency': 'ONCE'},
          },
          1,
          2,
          {
            'events': [
              {'timestamp': 2, 'type': 'expire', 'quotaDelta': -3},
            ],
            'inferenceBreakdown': {
              'available': true,
              'models': [
                {
                  'model': 'a,"b',
                  'priced': false,
                  'estimatedCost': 0,
                  'tokens': {'input': 3, 'cachedInput': 2},
                },
              ],
            },
          },
        ),
      );
      expect(text, contains("' =x"));
      expect(text, contains('"a,""b"'));
      expect(text, contains('"quotaDelta","-3"'));
      expect(text, contains('"cachedInput","2"'));
      expect(text, isNot(contains('estimatedCost')));
    },
  );
}
