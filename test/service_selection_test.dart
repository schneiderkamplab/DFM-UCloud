import 'package:flutter_test/flutter_test.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';

void main() {
  List<Json> options({
    String context = 'project',
    String action = 'View files',
    bool duplicate = false,
  }) {
    Json service(String name) => {
      'name': name,
      'title': name.toUpperCase(),
      'context': context,
      'actions': <String, dynamic>{'read': action},
    };
    return serviceOptions({
      'byProvider': <String, dynamic>{
        'fixture': {
          'availablePermissions': [
            service('data'),
            service('images'),
            if (duplicate) service('images'),
          ],
        },
      },
    });
  }

  final original = options();
  final request = ServiceSelection(
    'alex',
    'p',
    original.first,
    original,
    {('data', 'read'), ('images', 'read')},
    'work',
    '',
    123,
  );
  test(
    'Service review binds both choices to the unchanged provider and scope',
    () {
      expect(serviceLabel(' . . '), isEmpty);
      expect(serviceLabel(' ...work '), 'work');
      expect(request.summary, ['DATA · View files', 'IMAGES · View files']);
      expect(request.available(options()), isTrue);
      expect(request.available(options(context: 'personal')), isFalse);
      expect(request.available(options(action: 'Modify files')), isFalse);
      expect(request.available(options(duplicate: true)), isFalse);
      expect(request.available(original.take(1).toList()), isFalse);
    },
  );
  test('Unverified service receipt cannot reach the copy dialog', () {
    final owner = {'createdBy': 'alex', 'project': 'p'};
    final response = <String, dynamic>{
      'owner': owner,
      'status': {'token': 'fixture'},
      'specification': request.body,
    };
    expect(request.receipt(response).isNotEmpty, isTrue);
    for (final patch in <Json>[
      {
        'owner': {...owner, 'project': 'other'},
      },
      {
        'owner': {...owner, 'createdBy': 'another'},
      },
      {
        'status': {'token': ''},
      },
      for (final change in <Json>[
        {'provider': 'other'},
        {'expiresAt': 124},
        {'title': 'old'},
        {
          'requestedPermissions': List.filled(2, {
            'name': 'images',
            'action': 'read',
          }),
        },
      ])
        {
          'specification': {...request.body, ...change},
        },
    ]) {
      expect(
        () => request.receipt({...response, ...patch}),
        throwsA(isA<Problem>()),
      );
    }
  });
}
