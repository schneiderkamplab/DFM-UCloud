import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:ucloud_app/main.dart';
import 'package:ucloud_app/cloud.dart';

import 'past_jobs_test.dart' show History;

class _Journey extends History {
  final seen = <String?>{};
  final sources = <String?>[];
  final checks = <String?>[];
  _Journey() {
    past['specification']['name'] = 'Training';
    past['status']['state'] = 'FAILURE';
    past['owner']['project'] = 'compute';
  }
  @override
  Future<Json> request(
    String path, {
    String? project,
    Json? body,
    Map<String, String> query = const {},
  }) async {
    if (path == 'projects/v2/browse') {
      return {
        'items': [
          for (final key in [
            'compute',
            'storage',
            for (var i = 1; i <= 15; i++) 'lab$i',
          ])
            {
              'id': key,
              'specification': {'title': 'Project $key'},
            },
        ],
      };
    }
    if (path == 'jobs/browse' && !query.containsKey('filterState')) {
      seen.add(project);
      return {
        'items': [
          if (project == 'compute')
            past
          else
            Preview.job('51', 'Other run', 'Shell', 'SUCCESS'),
        ],
      };
    }
    final drive = <String, dynamic>{
      'id': '32',
      'specification': {
        'title': 'Corpus',
        'product': {'provider': 'ucloud'},
      },
      'permissions': {
        'myself': ['READ', 'EDIT'],
      },
    };
    if (path == 'files/collections/browse' && project == 'storage') {
      sources.add(project);
      return {
        'items': [drive],
      };
    }
    if (path == 'files/collections/retrieve' && query['id'] == '32') {
      checks.add(project);
      return drive;
    }
    if (path == 'files/browse' && query['path'] == '/32') {
      expect(project, 'storage');
      return {
        'items': [
          {
            'id': '/32/Large',
            'status': {
              'type': 'DIRECTORY',
              'sizeIncludingChildrenInBytes': 512,
            },
          },
        ],
      };
    }
    if (path == 'jobs') fail('Review must not submit');
    return super.request(path, project: project, body: body, query: query);
  }
}

void main() {
  for (final platform in TargetPlatform.values.where(
    (p) => p != TargetPlatform.fuchsia,
  )) {
    final mobile = {
      TargetPlatform.iOS,
      TargetPlatform.android,
    }.contains(platform);
    testWidgets(
      'Find a failed run in 18 workspaces and review a cross-project mount',
      (t) async {
        FlutterSecureStorage.setMockInitialValues({});
        await t.binding.setSurfaceSize(
          mobile ? const Size(375, 812) : const Size(1024, 810),
        );
        addTearDown(() => t.binding.setSurfaceSize(null));
        final api = _Journey();
        await t.pumpWidget(MaterialApp(home: Home(api, () {})));
        await t.pumpAndSettle();
        Future<void> tap(String label) async {
          final f = find.text(label).first;
          expect(f, findsOneWidget, reason: label);
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
        }

        for (final l in [
          'Jobs',
          'Past',
          'Switch workspace',
          'All workspaces',
        ]) {
          await tap(l);
        }
        expect(api.seen, hasLength(18));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        await t.enterText(find.byType(TextField).first, 'Train');
        await t.pumpAndSettle();
        await tap('Training');
        expect(api.retrieved, ['compute']);
        expect(find.text('./start.sh'), findsOneWidget);
        for (final l in [
          'Add folder',
          'Browse folders',
          'Browse folders in · Project compute',
          'Project storage',
          'Corpus',
          'Large',
          'Use folder',
          'Save folder',
          'Review launch',
        ]) {
          await tap(l);
        }
        expect(api.sources, everyElement('storage'));
        expect(api.checks, ['compute']);
        expect(find.text('Start job'), findsOneWidget);
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        expect(find.textContaining('/1/data (read only)'), findsOneWidget);
        expect(find.textContaining('/32/Large'), findsWidgets);
        await tap('Cancel');
        expect(api.submitted, isNull);
        await t.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(platform),
    );
  }
}
