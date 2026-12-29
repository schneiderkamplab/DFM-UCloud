import 'dart:convert';

import 'package:mime/mime.dart';

import 'dart:typed_data';

String attachmentKind(String name) =>
    switch (name.split('.').last.toLowerCase()) {
      'png' || 'jpg' || 'jpeg' || 'webp' || 'gif' => 'image',
      'wav' || 'aac' || 'mp3' || 'flac' || 'ogg' || 'm4a' => 'audio',
      'mp4' || 'mov' || 'webm' => 'video',
      'pdf' || 'docx' || 'pptx' || 'xlsx' || 'odt' => 'convertible',
      _ => 'text',
    };

String decodeDocument(List<int> bytes, {int limit = 131072}) {
  if (bytes.length > limit || bytes.contains(0)) {
    throw const FormatException('Choose a smaller UTF-8 text file.');
  }
  return utf8.decode(bytes);
}

Uint8List encodeDocument(String text, List<int> original) {
  final bom =
      original.length >= 3 &&
      original[0] == 239 &&
      original[1] == 187 &&
      original[2] == 191;
  return utf8.encode('${bom ? "\ufeff" : ""}$text');
}

String? unsupportedInput(
  String kind,
  Map<String, dynamic> model,
  Iterable capabilities,
) {
  bool has(String key) => (model[key] ?? '') != '';
  return switch (kind) {
    'image' when !capabilities.contains('Vision') && !has('imageEditModel') =>
      'Select a vision or image editing model.',
    'video' when !capabilities.contains('VideoVision') =>
      'Select a model with video support.',
    'audio'
        when !capabilities.contains('Audio') && !has('transcriptionModel') =>
      'Select a model with audio or transcription support.',
    _ => null,
  };
}

String? validateCommand(
  String prompt,
  Iterable<String> kinds,
  Map<String, dynamic> data,
) {
  final command = prompt.trim().split(RegExp(r'\s+')).first;
  if (command == '/image') {
    if (kinds.length > 1 || kinds.any((k) => k != 'image')) {
      return 'Attach at most one image.';
    }
    if ((data[kinds.isEmpty ? 'imageGenerationModel' : 'imageEditModel'] ??
            '') ==
        '') {
      return 'Image generation or editing unavailable.';
    }
  }
  if (command == '/transcribe') {
    if ((data['transcriptionModel'] ?? '') == '') {
      return 'Transcription unavailable.';
    }
    if (kinds.length != 1 || kinds.first != 'audio') {
      return 'Attach one audio file.';
    }
  }
  return null;
}

Object? providerSetting(String key, String text) {
  if (key == 'systemPrompt') return text;
  final num? value = switch (key) {
    'maxCompletionTokens' || 'topLogprobs' => int.tryParse(text),
    _ => double.tryParse(text),
  };
  if (value == null || !value.isFinite) return null;
  final bounds = switch (key) {
    'maxCompletionTokens' => (1, 262144),
    'topLogprobs' => (0, 20),
    'topP' => (0, 1),
    'temperature' => (0, 2),
    'frequencyPenalty' || 'presencePenalty' => (-2, 2),
    _ => null,
  };
  return bounds != null && value >= bounds.$1 && value <= bounds.$2
      ? value
      : null;
}

bool validAttachmentHeader(String name, List<int> bytes) {
  if (bytes.isEmpty) return false;
  final suffix = name.split('.').last.toLowerCase();
  final detected = lookupMimeType('', headerBytes: bytes);
  final expected = lookupMimeType(name);
  final head = latin1.decode(bytes.take(40).toList());
  switch (suffix) {
    case 'pdf':
      return head.startsWith('%PDF-');
    case 'docx':
    case 'xlsx':
    case 'pptx':
    case 'odt':
      return head.startsWith('PK\x03\x04');
    case 'webp':
      return head.length >= 12 &&
          head.startsWith('RIFF') &&
          head.startsWith('WEBP', 8);
    case 'mp4':
    case 'mov':
    case 'm4a':
      return head.length >= 12 && head.startsWith('ftyp', 4);
    case 'wav':
      return head.length >= 12 &&
          head.startsWith('RIFF') &&
          head.startsWith('WAVE', 8);
    case 'flac':
      return head.startsWith('fLaC');
    case 'ogg':
      return head.startsWith('OggS');
    case 'aac':
      return bytes.length > 1 && bytes.first == 255 && (bytes[1] & 246) == 240;
    case 'mp3':
      return head.startsWith('ID3') ||
          bytes.length > 1 && bytes.first == 255 && (bytes[1] & 224) == 224;
    case 'webm':
      return head.startsWith('\x1a\x45\xdf\xa3') && head.contains('webm');
  }
  if (attachmentKind(name) == 'text') {
    return detected == null ||
        detected.startsWith('text/') ||
        detected == 'application/json';
  }
  return detected != null && detected == expected;
}

String? commandInputError(
  String prompt,
  List<String> kinds,
  Map<String, dynamic> data,
  Iterable capabilities,
) {
  final issue = validateCommand(prompt, kinds, data);
  if (issue != null) return issue;
  final first = prompt.trim().split(RegExp(r'\s+')).first;
  for (final kind in kinds) {
    if (kind == 'image' &&
        first != '/image' &&
        !capabilities.contains('Vision')) {
      return 'Choose a vision model or use /image.';
    }
    if (kind == 'audio' &&
        first != '/transcribe' &&
        !capabilities.contains('Audio')) {
      return 'Choose an audio model or use /transcribe.';
    }
    final unsupported = unsupportedInput(kind, data, capabilities);
    if (unsupported != null) return unsupported;
  }
  return null;
}

int? availableOutput(Map<String, dynamic> data, Object? contextWindow) {
  if (contextWindow is! num || contextWindow <= 0 || !contextWindow.isFinite) {
    return null;
  }
  var left = contextWindow.toInt();
  for (final field in ['input', 'cachedInput', 'output']) {
    final value = data['chat.usage.lastQuery.$field'];
    if (value is num && value.isFinite && value >= 0) left -= value.ceil();
  }
  return left < 0 ? 0 : left;
}

/// Traces are inert provider data. Never forward a command or URL to a tool.
Map<String, String> providerTrace(Map<String, dynamic> part) {
  final body = (part['body'] ?? '').toString().replaceAll('\r\n', '\n');
  final sections = <String, String>{};
  final markers = RegExp(
    r'^(Arguments|Result|Error):\n',
    multiLine: true,
  ).allMatches(body).take(4).toList();
  for (final (i, m) in markers.indexed) {
    sections[m[1]!] = body
        .substring(
          m.end,
          i + 1 < markers.length ? markers[i + 1].start : body.length,
        )
        .trim();
  }
  Map<String, dynamic> object(Object? text) {
    if (text is! String || text.length > 262144) return {};
    try {
      final data = jsonDecode(text);
      if (data is Map<String, dynamic>) return data;
    } catch (_) {}
    return {};
  }

  final args = object(part['text']);
  final params = args.isEmpty ? object(sections['Arguments']) : args;
  final result =
      sections['Result'] ?? part['output'] ?? (markers.isEmpty ? body : null);
  final envelope = object(result);
  final inner = object(envelope['stdout']);
  final outputs = <String, String>{};
  void field(String label, dynamic value) {
    if (value == null || '$value'.isEmpty) return;
    final text = '$value';
    outputs[label] = text.length > 8192
        ? '${text.substring(0, 8192)}… (preview truncated)'
        : text;
  }

  if (params['command'] != null || part['command'] != null) {
    field('Command', params['command'] ?? part['command']);
  } else if (params['url'] != null) {
    final url = Uri.tryParse('${params['url']}');
    field(
      'Requested site',
      url != null && url.hasAuthority ? url.host : 'Unknown site',
    );
  } else {
    field('Arguments', sections['Arguments'] ?? part['text']);
  }
  if (envelope['timed_out'] == true) {
    field('Timeout', 'Provider time limit reached');
  }
  field('Exit status', envelope['exit_code']);
  field('HTTP status', inner['status'] ?? envelope['status']);
  field('Output', inner['content'] ?? envelope['stdout'] ?? result);
  field('Standard error', envelope['stderr']);
  field(
    'Error',
    envelope['error'] ?? inner['error'] ?? sections['Error'] ?? part['error'],
  );
  return outputs;
}

/// Only plain provider identifiers and credential-free HTTPS URLs are safe
/// to interpolate into all of the shell, JSON and TOML templates.
Map<String, String> inferenceExamples(
  Uri? endpoint,
  Object? name, {
  Map<String, dynamic> settings = const {},
}) {
  if (name is! String || name.isEmpty) return {};
  final example = jsonEncode({
    'model': name,
    ...exampleSettings(settings),
    'messages': [
      {'role': 'user', 'content': 'Hello'},
    ],
  });
  final plain = RegExp(r'^[a-zA-Z0-9._:/-]+$');
  return {
    if (endpoint != null &&
        endpoint.scheme == 'https' &&
        endpoint.host.isNotEmpty &&
        endpoint.userInfo.isEmpty &&
        !endpoint.hasQuery &&
        !endpoint.hasFragment &&
        plain.hasMatch(name) &&
        plain.hasMatch(endpoint.toString())) ...{
      'VS Code · compatible model provider':
          'Choose an OpenAI-compatible provider. Set the base URL to $endpoint and model ID to $name. Use a separate inference key in the client’s secure prompt.',
      'Codex CLI · configuration with an environment key':
          'model = "$name"\nmodel_provider = "ucloud"\n\n[model_providers.ucloud]\nname = "UCloud"\nbase_url = "$endpoint"\nenv_key = "INFERENCE_KEY"',
      'OpenCode · add to configuration, then use /connect':
          const JsonEncoder.withIndent('  ').convert({
            'provider': {
              'ucloud': {
                'name': 'UCloud',
                'package': '@opencode/ai/providers/openai-compatible',
                'settings': {'baseURL': '$endpoint'},
                'models': {
                  name: {'name': name},
                },
              },
            },
          }),
      'Compatible clients · supply a separate inference key in your environment':
          '''curl '$endpoint/chat/completions' -H "Authorization: Bearer \$INFERENCE_KEY" -H 'Content-Type: application/json' -d '$example' ''',
    },
    'Example request': example,
  };
}

String creditRate(Object? micro) {
  if (micro is! int || micro < 0) return 'Unavailable';
  final fraction = (micro % 1000000)
      .toString()
      .padLeft(6, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return '${micro ~/ 1000000}${fraction.isEmpty ? "" : ".$fraction"} credits';
}

/// Session counters are aggregated by thread. A change to the model picker
/// does not change which model produced the existing assistant turns.
({String? lastModel, double? last, double? session, bool mixed})
conversationCost(Map<String, dynamic> data) {
  final history = data['chat.messages'];
  final models = data['models'];
  final speakers = <String?>[];
  if (history is List) {
    for (final m in history.whereType<Map>()) {
      if (m['role'] != 'assistant' || m['synthetic'] == true) continue;
      final name = m['modelName'];
      speakers.add(
        name is String &&
                name.isNotEmpty &&
                m['directImage'] != true &&
                m['directTranscription'] != true
            ? name
            : null,
      );
    }
  }
  final last = speakers.lastOrNull;
  final mixed = speakers.toSet().length > 1;
  final rate = last == null || models is! List
      ? null
      : models
            .whereType<Map>()
            .where((m) => m['name'] == last)
            .singleOrNull?['pricePerMillion'];
  return (
    lastModel: last,
    last: textCost(data, rate),
    session: mixed ? null : textCost(data, rate, session: true),
    mixed: mixed,
  );
}

/// Text only. A missing count or rate cannot be interpreted as free usage.
double? textCost(
  Map<String, dynamic> data,
  Object? prices, {
  bool session = false,
}) {
  if (prices is! Map) return null;
  var total = 0.0;
  for (final key in ['input', 'cachedInput', 'output']) {
    final tokens = data['chat.usage.${session ? 'session' : 'lastQuery'}.$key'];
    if (tokens is! int || tokens < 0) return null;
    if (tokens == 0) continue;
    final rate = prices[key];
    if (rate is! int || rate < 0) return null;
    total += tokens / 1000000 * rate / 1000000;
  }
  return total.isFinite ? total : null;
}

/// Keep account data, provider IDs, prompts and arbitrary settings out of examples.
Map<String, Object> exampleSettings(Map<String, dynamic> data) {
  final result = <String, Object>{};
  const keys = {
    'topP': 'top_p',
    'temperature': 'temperature',
    'maxCompletionTokens': 'max_completion_tokens',
    'topLogprobs': 'top_logprobs',
    'frequencyPenalty': 'frequency_penalty',
    'presencePenalty': 'presence_penalty',
  };
  for (final e in keys.entries) {
    final value = data['chat.${e.key}'];
    if (e.key == 'topLogprobs' && data['chat.logprobs'] != true) continue;
    if (value is num && providerSetting(e.key, '$value') != null) {
      result[e.value] = value;
    }
  }
  for (final e in {'streaming': 'stream', 'logprobs': 'logprobs'}.entries) {
    final value = data['chat.${e.key}'];
    if (value is bool) result[e.value] = value;
  }
  final effort = data['chat.reasoningEffort'];
  if (const [
    'minimal',
    'low',
    'medium',
    'high',
    'none',
    'xhigh',
  ].contains(effort)) {
    result['reasoning_effort'] = effort;
  }
  return result;
}

String? pickedImageName(Uint8List bytes) {
  if (bytes.isEmpty || bytes.length > 64 * 1024 * 1024) return null;
  for (final suffix in ['png', 'jpg', 'gif', 'webp']) {
    final name = 'image.$suffix';
    if (validAttachmentHeader(name, bytes.take(512).toList())) return name;
  }
  return null;
}

String permissionKey(Map<String, dynamic> permission) => jsonEncode([
  permission['threadId'],
  permission['id'] ?? permission['requestId'],
  permission['url'],
]);

bool canApproveInternet(Map<String, dynamic> p, DateTime now) {
  if (p['active'] != true ||
      p['url'] is! String ||
      p['threadId'] is! String ||
      p['threadId'] == '') {
    return false;
  }
  final uri = Uri.tryParse(p['url']);
  if (uri == null ||
      !['https', 'http'].contains(uri.scheme) ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return false;
  }
  final expiry = p['expiresAt'];
  return expiry == null || expiry is int && expiry > now.millisecondsSinceEpoch;
}
