part of 'main.dart';

bool _outgoingGrant(Json item, String? scope, String user) {
  if (_grantInScope(item, scope, user)) return true;
  final recipient = item['currentRevision']?['document']?['recipient'];
  return scope == null &&
      user.isNotEmpty &&
      item['createdBy'] == user &&
      item['projectId'] == null &&
      recipient?['type'] == 'newProject' &&
      recipient?['title'] is String &&
      (recipient['title'] as String).trim().isNotEmpty;
}

String _grantPeriod(dynamic period) {
  if (period is! Json) return '';
  String date(dynamic value) => value is int
      ? DateTime.fromMillisecondsSinceEpoch(
          value,
          isUtc: true,
        ).toIso8601String().substring(0, 10)
      : 'Unknown';
  return '${date(period["start"])} – ${date(period["end"])} UTC';
}

/// Never use a question title as a map key. Each funder can repeat the
/// same title, including one used for a system field such as Status.
Map<String, String> grantDocumentFields(Json doc) {
  final recipient = doc['recipient'], form = doc['form'];
  final requests = rows(doc['allocationRequests']);
  final result = <String, String>{
    if (recipient != null)
      'Recipient': _describe([
        recipient['title'] ?? recipient['username'] ?? recipient['id'],
      ]),
    if (doc['allocationPeriod'] != null)
      'Allocation period': _grantPeriod(doc['allocationPeriod']),
    if (doc['revisionComment'] != null)
      'Reason for revision': doc['revisionComment'],
    if (doc['parentProjectId'] != null)
      'Parent project': doc['parentProjectId'],
    if (doc['referenceIds'] is List)
      'References': (doc['referenceIds'] as List).join(', '),
    if (form?['text'] != null && form['text'] != '')
      'Application': form['text'],
    if (form?['subAllocator'] == true) 'Purpose': 'Redistribution',
  };
  void add(String key, String text) {
    var unique = key;
    for (var i = 2; result.containsKey(unique); i++) {
      unique = '$key ($i)';
    }
    result[unique] = text;
  }

  for (final r in requests) {
    add(
      _describe([
        'Request',
        r['grantGiverTitle'] ?? r['grantGiver'],
        r['provider'],
        r['category'],
      ]),
      _describe([
        if (r['balanceRequested'] != null)
          '${r['balanceRequested']} accounting units'
        else
          'Amount unavailable',
        if (r['allocationPackage'] == true) 'Package',
        if (!const DeepCollectionEquality().equals(
          r['period'],
          doc['allocationPeriod'],
        ))
          _grantPeriod(r['period']),
      ]),
    );
  }
  for (final f in rows(form?['answerForms'])) {
    final id = f['allocatorId'];
    final name =
        requests
            .where((r) => r['grantGiver'] == id)
            .firstOrNull?['grantGiverTitle'] ??
        id;
    if (f['templateRevisionNumber'] != null) {
      add(_describe(['Form version', name]), '${f['templateRevisionNumber']}');
    }
    for (final a in rows(f['answerFields'])) {
      final title = a['field']?['title'] ?? a['field']?['name'] ?? 'Question';
      add(
        _describe(['Answer', name, title]),
        a['answer'] == null || a['answer'] == '' ? 'Unanswered' : a['answer'],
      );
    }
  }
  return result;
}

Json _grantSummary(Json item) {
  final state = item['status'], current = item['currentRevision'];
  return {
    'Status': state?['overallState'],
    'Revision': current['revisionNumber'],
    'Updated': _describe([
      current['updatedBy'],
      _dateLabel(current['createdAt']),
    ]),
    ...grantDocumentFields(current['document']),
    'Comments': rows(state?['comments'])
        .map(
          (v) => _describe([
            v['username'],
            _dateLabel(v['createdAt']),
            v['comment'],
          ]),
        )
        .join('\n'),
    'Decisions': rows(state?['stateBreakdown'])
        .map(
          (v) => _describe([
            v['projectTitle'] ?? v['projectId'],
            v['state'],
            v['lastUpdatedBy'],
          ]),
        )
        .join('\n'),
  };
}

Iterable<Widget> _grantHistoryTiles(Json item) sync* {
  final current = item['currentRevision'];
  final revisions = <int, Json>{
    for (final v in [...rows(item['status']?['revisions']), current])
      if (v['revisionNumber'] is int && v['document'] is Json)
        v['revisionNumber']: v,
  };
  final numbers = revisions.keys.toList()..sort();
  for (var i = numbers.length - 1; i >= 0; i--) {
    final number = numbers[i], revision = revisions[number]!;
    final after = grantDocumentFields(revision['document']);
    final prior = i == 0 ? null : numbers[i - 1];
    final before = prior == null
        ? <String, String>{}
        : grantDocumentFields(revisions[prior]!['document']);
    final changes = {
      ...before.keys,
      ...after.keys,
    }.where((key) => before[key] != after[key]);
    yield ExpansionTile(
      title: Text('Revision $number'),
      subtitle: Text(
        _describe([
          revision['updatedBy'],
          _dateLabel(revision['createdAt']),
          if (prior != null) 'Compared with revision $prior',
        ]),
      ),
      children: [
        if (changes.isEmpty)
          const ListTile(title: Text('No changes in the displayed fields')),
        for (final key in changes)
          ListTile(
            title: Text(key),
            subtitle: SelectableText(
              [
                if (prior != null && before.containsKey(key))
                  'Before · ${before[key]}',
                if (after.containsKey(key))
                  '${prior == null ? "" : "After · "}${after[key]}'
                else
                  'Removed',
              ].join('\n'),
            ),
          ),
      ],
    );
  }
}

List<Json> _myComments(Json item, String user) =>
    rows(item['status']?['comments'])
        .where(
          (v) =>
              user.isNotEmpty &&
              v['username'] == user &&
              v['id'] is String &&
              (v['id'] as String).isNotEmpty &&
              v['comment'] is String,
        )
        .toList();

extension _CommentActions on _HomeState {
  Future<void> removeOwnComment(
    Json grant,
    String? scope,
    VoidCallback reload,
  ) async {
    final account = api, user = api.user, id = grant['id'];
    bool current() =>
        mounted &&
        project == scope &&
        account == api &&
        !account.closed &&
        account.user == user;
    if (!current()) return;
    final options = _myComments(grant, user);
    if (options.isEmpty) return;
    final selected = options.length == 1
        ? options.first
        : await showDialog<Json>(
            context: context,
            builder: (c) => SimpleDialog(
              title: const Text('Choose your comment'),
              children: [
                for (final option in options)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(c, option),
                    child: Text(
                      _describe([
                        _dateLabel(option['createdAt']),
                        option['comment'],
                      ]),
                    ),
                  ),
              ],
            ),
          );
    if (!current() || selected == null) return;
    if (await reviewed(
          'Remove comment',
          _describe([
            'Application #$id',
            _dateLabel(selected['createdAt']),
            selected['comment'],
          ]),
          () async {
            final fresh = await account.request(
              'grants/v2/retrieve',
              project: scope,
              query: {'id': id},
            );
            const equal = DeepCollectionEquality();
            if (!current() ||
                fresh['id'] != id ||
                !_outgoingGrant(fresh, scope, user) ||
                !equal.equals(
                  fresh['currentRevision'],
                  grant['currentRevision'],
                ) ||
                !equal.equals(
                  rows(fresh['status']?['comments'])
                      .where((v) => v['id'] == selected['id'])
                      .singleOrNull,
                  selected,
                )) {
              throw Problem('Application or comment changed. Refresh first.');
            }
            await account.request(
              'grants/v2/deleteComment',
              project: scope,
              body: {'applicationId': id, 'commentId': selected['id']},
            );
          },
        ) &&
        current()) {
      reload();
    }
  }
}
