import 'dart:async';
import 'dart:convert';

import 'package:ucloud_app/apple_transport.dart';
import 'package:ucloud_app/cloud.dart';

mixin TaskFeed on Preview {
  final streams = <StreamController<String>>[];

  @override
  Future<JobFeed> notifications() async {
    final stream = StreamController<String>();
    streams.add(stream);
    return (messages: stream.stream, close: stream.close);
  }

  void event(
    int revision, {
    String state = 'RUNNING',
    bool allowed = true,
    String scope = 'nlp',
  }) {
    streams.last.add(
      jsonEncode({
        'messages': [
          {
            'type': 'TASK',
            'task': {
              'taskId': 2,
              'createdBy': user,
              'modifiedAt': revision,
              'provider': 'fixture',
              'meta': {'workspaceProject': scope, 'jobId': '42'},
              'status': {
                'title': 'Copying folder',
                'state': state,
                'progressPercentage': revision,
              },
              'specification': {'canPause': allowed, 'canCancel': allowed},
            },
          },
        ],
      }),
    );
  }
}
