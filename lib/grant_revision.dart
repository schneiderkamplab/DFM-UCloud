part of 'main.dart';

bool _canRevise(Json item, String? scope, String user) {
  final revision = item['currentRevision'], doc = revision?['document'];
  return item['id'] is String &&
      revision?['revisionNumber'] is int &&
      item['createdBy'] == user &&
      item['status']?['overallState'] == 'IN_PROGRESS' &&
      _outgoingGrant(item, scope, user) &&
      (doc['recipient']?['type'] != 'newProject' ||
          scope == null && item['projectId'] == null) &&
      doc['form']?['type'] == 'structured' &&
      doc['form']?['subAllocator'] != true;
}

extension _GrantRevision on _GrantApplicationState {
  Future<void> checkRevision() async {
    final original = widget.revision!;
    final fresh = await widget.api.request(
      'grants/v2/retrieve',
      project: widget.project,
      query: {'id': original['id']},
    );
    if (!mounted ||
        !allowed ||
        fresh['id'] != original['id'] ||
        !_canRevise(fresh, widget.project, account) ||
        fresh['currentRevision']['revisionNumber'] !=
            original['currentRevision']['revisionNumber'] ||
        !const DeepCollectionEquality().equals(
          fresh['currentRevision']['document'],
          original['currentRevision']['document'],
        )) {
      throw Problem(
        'Application or access changed. Reopen this application before editing.',
      );
    }
  }

  void importRevision(List<_GrantGiver> options) {
    final doc = widget.revision!['currentRevision']['document'];
    final period = doc['allocationPeriod'];
    DateTime day(int ms) {
      final t = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
      return DateTime.utc(t.year, t.month, t.day);
    }

    start = day(period['start']);
    end = day(period['end']);
    months = null;
    if (start.millisecondsSinceEpoch != period['start'] ||
        end.add(const Duration(days: 1)).millisecondsSinceEpoch - 1 !=
            period['end']) {
      throw Problem(
        'The application uses a custom period. Review it in the portal.',
      );
    }
    for (final f in rows(doc['form']['answerForms'])) {
      final g = options.singleWhere((g) => g.id == f['allocatorId']);
      final answers = rows(f['answerFields']);
      if (g.selected ||
          g.revision != f['templateRevisionNumber'] ||
          g.fields.length != answers.length) {
        throw Problem(
          'The provider changed the form. Reopen the application in UCloud.',
        );
      }
      for (final (i, a) in answers.indexed) {
        final field = g.fields[i];
        if ((field['name'] ?? field['title']) !=
            (a['field']?['name'] ?? a['field']?['title'])) {
          throw Problem(
            'The provider changed a question. Check the latest form.',
          );
        }
        g.answers[i] = a['answer'] ?? '';
      }
      g.selected = true;
    }
    for (final r in rows(doc['allocationRequests'])) {
      final g = options.singleWhere(
        (v) => v.selected && v.id == r['grantGiver'],
      );
      final i = g.categories.indexWhere(
        (c) => c['provider'] == r['provider'] && c['name'] == r['category'],
      );
      if (i < 0 ||
          g.amounts.containsKey(i) ||
          r['period'] != null &&
              !const DeepCollectionEquality().equals(r['period'], period)) {
        throw Problem(
          'This application needs separate allocation periods or a different product. Review it in UCloud.',
        );
      }
      final scale = AccountingScale.from(g.categories[i]);
      final raw = r['balanceRequested'], display = raw * scale.factor;
      if (scale.toRaw(display) != raw) {
        throw Problem('Cannot represent this amount exactly.');
      }
      g.amounts[i] = display.toString();
    }
  }
}
