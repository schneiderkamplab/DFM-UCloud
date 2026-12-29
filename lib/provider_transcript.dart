part of 'main.dart';

extension _ProviderTranscript on _PlaygroundState {
  bool canTranscribe(Json part) =>
      part['fileId'] is String &&
      (part['fileId'] as String).isNotEmpty &&
      (data['transcriptionModel'] ?? '') != '' &&
      part['status'] != 'missing' &&
      ['audio', 'transcript'].contains(part['kind']);

  Map<String, String> formatsFor(Json part) {
    final previous = part['transcriptionFormat'];
    return {
      if (part['kind'] == 'audio') 'text': 'Transcribe audio',
      if (speechFeatures.contains('SpeechToTextTimestamps') &&
          previous != 'timestamps' &&
          previous != 'speakers')
        'timestamps': 'Add timestamps',
      if (speechFeatures.contains('SpeechToTextSpeakerLabels') &&
          previous != 'speakers')
        'speakers': 'Add speaker labels',
    };
  }

  bool containsPart(Json part) =>
      ucx.messages.any((m) => rows(m['parts']).any((v) => identical(v, part)));

  Future<void> requestTranscript(
    Json part,
    String format,
    String action,
  ) async {
    final thread = current,
        connection = ucx,
        choice = data['transcriptionModel'],
        file = part['fileId'];
    if (!await confirm(
      context,
      action,
      '${widget.wallet.title} · ${widget.wallet.provider} · $choice\nThis request may use your AI allocation.',
    )) {
      return;
    }
    if (!mounted) return;
    if (!ready ||
        loading ||
        connection != ucx ||
        thread != current ||
        !containsPart(part) ||
        !canTranscribe(part) ||
        choice != data['transcriptionModel'] ||
        file != part['fileId'] ||
        !formatsFor(part).containsKey(format)) {
      notice(context, 'The recording or model changed. Review it again.');
      return;
    }
    update(() => markPending());
    transmit(
      ucx.click('transcribeAttachment', {'fileId': file, 'format': format}),
    );
  }

  Future<void> handleTranscript(
    Json part,
    Uri uri, {
    bool drive = false,
    bool preview = false,
    bool structured = false,
  }) async {
    final thread = current, connection = ucx, account = widget.home.api;
    bool valid() =>
        mounted &&
        ready &&
        connection == ucx &&
        current == thread &&
        widget.home.api == account &&
        containsPart(part) &&
        mediaUri(part[structured ? 'transcriptUrl' : 'url']) == uri;
    if (!valid()) return;
    try {
      const limit = 8 * 1024 * 1024;
      final data = await account.providerBytes(provider, uri, limit: limit);
      if (!mounted || !valid()) return;
      if (data.length > limit) throw const FormatException();
      final text = utf8.decode(data);
      if (structured) {
        final doc = jsonDecode(text);
        if (doc is! Map && doc is! List) throw const FormatException();
      }
      if (preview) {
        const maxPreview = 64000;
        await _details(context, 'Transcript', {
          'Recording': part['fileName'],
          'Format': part['transcriptionFormat'],
          'Text': text.isEmpty
              ? 'No transcript text returned.'
              : text.length > maxPreview
              ? '${text.substring(0, maxPreview)}…\nPreview limited. Save the text for the full transcript.'
              : text,
        });
        return;
      }
      final bytes = Uint8List.fromList(data);
      final name = structured ? 'transcript.json' : 'transcript.txt';
      if (drive) {
        await saveToDrive(context, bytes, name);
      } else {
        await _exportBytes(context, bytes, name);
      }
    } catch (_) {
      if (mounted && valid()) {
        notice(
          context,
          'Transcript unavailable, expired, malformed or over 8 MiB.',
        );
      }
    }
  }
}
