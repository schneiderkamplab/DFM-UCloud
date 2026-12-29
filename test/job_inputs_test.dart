import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/draft.dart';
import 'package:ucloud_app/job_inputs.dart';

void main() {
  const product = <String, dynamic>{
    'category': {'provider': 'demo'},
  };
  final problem = throwsA(isA<Problem>());
  test('module dependency alternatives order and deduplicate, fail closed on cycles', () {
    const modules = <Json>[
      {
        'name': 'app',
        'dependsOn': [
          ['lib'],
          ['other'],
        ],
      },
      {'name': 'lib'},
      {'name': 'other'},
      {
        'name': 'loop',
        'dependsOn': [
          ['loop'],
        ],
      },
    ];
    expect(moduleOrder(modules, ['app', 'other', 'other']), ['other', 'app']);
    for (final invalid in ['app', 'loop', 'removed']) {
      expect(() => moduleOrder(modules, [invalid]), problem);
    }
    final options = JobOptions()
      ..common = [
        {'type': 'modules', 'name': 'm', 'supportedModules': modules},
      ];
    options.values['m'] = {
      'type': 'modules',
      'modules': ['app', 'lib'],
    };
    expect(options.validated(product)['m']['modules'], ['lib', 'app']);
  });
  test(
    'workflow fields use app limits and reject scripts for another application',
    () {
      final options = JobOptions()
        ..applicationName = 'example'
        ..common = [
          {'type': 'workflow', 'name': 'run'},
          {'name': 'count', 'type': 'integer', 'max': 4},
        ];
      final spec = <String, dynamic>{
        'applicationName': 'example',
        'language': 'JINJA2',
        'job': 'echo ready',
        'inputs': [
          {'name': 'count', 'type': 'integer', 'max': 100},
          {'name': 'title', 'type': 'text'},
        ],
      };
      options.values['run'] = {'type': 'workflow', 'specification': spec};
      expect(options.fields(product).keys, contains('title'));
      options.values['count'] = {'type': 'integer', 'value': '5'};
      options.values['title'] = {'type': 'text', 'value': 'Fixture'};
      expect(() => options.validated(product), problem);
      options.values['count']['value'] = '4';
      expect(options.validated(product)['count']['value'], 4);
      spec['applicationName'] = 'other';
      expect(() => options.validated(product), problem);
    },
  );
  test('network pools, excluded subnets, prefix limits and boundaries', () {
    const support = <String, dynamic>{
      'minPrefixLength': 16,
      'maxPrefixLength': 28,
      'addressPools': ['10.0.0.0/8'],
      'excludedRanges': ['10.2.1.0/24'],
    };
    for (final valid in [
      '',
      '10.2.0.0/24',
      '10.2.2.0/24',
      '10.255.255.240/28',
    ]) {
      expect(Subnet.check(valid, support), isNull, reason: valid);
    }
    for (final invalid in [
      '10.2.0.0/16',
      '10.2.1.16/28',
      '11.0.0.0/24',
      '10.0.0.1/24',
      '10.0.0.0/29',
      '10.02.0.0/24',
    ]) {
      expect(Subnet.check(invalid, support), isNotNull, reason: invalid);
    }
  });
}
