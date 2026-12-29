import 'dart:convert';

import 'workspace_fixture.dart';

class ProviderMediaFixture extends WorkspaceFixture {
  final downloads = <String>[];
  @override
  Future<List<int>> providerBytes(
    Uri provider,
    Uri url, {
    int limit = 131072,
    String? imageTicket,
  }) async {
    if (url.host != 'example.invalid') {
      throw StateError('Unexpected fixture host');
    }
    downloads.add(url.path);
    if (url.path.endsWith('fixture.png')) {
      return base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVQYV2NgAAIAAAUAAarVyFEAAAAASUVORK5CYII=',
      );
    }
    return utf8.encode(
      url.path.endsWith('json')
          ? 'invalid'
          : 'Synthetic speaker · Test sentence',
    );
  }

  void photo({bool missing = false}) {
    patch({
      'imageEditModel': 'paint',
      'chat.messages': [
        {
          'role': 'assistant',
          'parts': [
            {
              'kind': 'image',
              'fileName': 'Sample photo',
              'url': 'https://example.invalid/api/inference/fixture.png',
              if (missing) 'status': 'missing',
            },
          ],
        },
      ],
    });
  }

  void speech({
    String source = 'example.invalid',
    String format = 'timestamps',
    String model = 'speech',
  }) {
    patch({
      'transcriptionModel': model,
      'models': [
        {
          'name': model,
          'capabilities': [
            'SpeechToTextTimestamps',
            'SpeechToTextSpeakerLabels',
          ],
        },
      ],
      'chat.messages': [
        {
          'role': 'assistant',
          'parts': [
            {
              'kind': 'transcript',
              'fileName': 'Speech sample',
              'fileId': 'demo',
              'transcriptionFormat': format,
              'url': 'https://$source/api/inference/speech',
              'transcriptUrl': 'https://$source/api/inference/speech.json',
            },
          ],
        },
      ],
    });
  }
}
