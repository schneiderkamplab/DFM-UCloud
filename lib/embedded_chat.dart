import 'dart:convert';

import 'package:llamadart/llamadart.dart';

import 'cloud.dart';

/// Hold one native context across the MCP rounds of a single user message.
class EmbeddedChat {
  final String path;
  EmbeddedChat(this.path);
  LlamaEngine? _engine;
  bool _closed = false;

  Future<void> close() async {
    _closed = true;
    final engine = _engine;
    _engine = null;
    engine?.cancelGeneration();
    await engine?.dispose();
  }

  static List<LlamaChatMessage> history(List messages) {
    final names = <String, String>{};
    return messages.map((m) {
      final role = LlamaChatRole.values.byName(m['role']);
      final id = m['tool_call_id'];
      final parts = <LlamaContentPart>[];
      if (role == LlamaChatRole.tool) {
        parts.add(
          LlamaToolResultContent(
            name: names[id]!,
            id: id,
            result: m['content'],
          ),
        );
      } else if ((m['content'] as String).isNotEmpty) {
        parts.add(LlamaTextContent(m['content']));
      }
      for (final call in m['tool_calls'] ?? []) {
        final f = call['function'];
        names[call['id']] = f['name'];
        parts.add(
          LlamaToolCallContent(
            id: call['id'],
            name: f['name'],
            arguments: jsonDecode(f['arguments']),
            rawJson: f['arguments'],
          ),
        );
      }
      return LlamaChatMessage.withContent(role: role, content: parts);
    }).toList();
  }

  Future<Json> request(Json payload) async {
    if (_closed) throw Problem('Generation cancelled.');
    try {
      final engine = _engine ??= await LlamaEngine.load(
        LlamaModel(ModelSource.path(path)),
        params: const ModelParams(contextSize: 8192),
      );
      if (_closed) {
        await close();
        throw Problem('Generation cancelled.');
      }
      final tools = <ToolDefinition>[
        for (final entry in payload['tools'] ?? [])
          ToolDefinition(
            name: entry['function']['name'],
            description: entry['function']['description'],
            parameters: templateParameters(entry['function']['parameters']),
          ),
      ];
      final reply = await engine
          .create(
            history(payload['messages']),
            tools: tools.isEmpty ? null : tools,
            params: const GenerationParams(
              maxTokens: 2048,
              temp: 0.5,
              penalty: 1.05,
              seed: 42,
              thinkingBudget: ThinkingBudget(maxTokens: 384),
            ),
          )
          .collect();
      if (_closed || reply.partialToolCalls.isNotEmpty) {
        throw Problem('Incomplete local response. Try a shorter request.');
      }
      final calls = reply.message.parts
          .whereType<LlamaToolCallContent>()
          .toList();
      return embeddedCompletion(calls.isEmpty ? reply.message.content : "", [
        for (final c in calls) (name: c.name, args: c.arguments),
      ], finish: reply.finishReason?.wireValue);
    } on Problem {
      rethrow;
    } catch (_) {
      throw Problem(
        'Could not run this GGUF. Check the download, available memory and tool support, or start a shorter chat.',
      );
    }
  }
}

// Some GGUF templates leave reasoning delimiters in the final text.
String _visibleReply(String text) {
  final end = text.lastIndexOf('</think>');
  final answer = end < 0 ? text : text.substring(end + '</think>'.length);
  return answer.split('<think>').first.trim();
}

Json embeddedCompletion(
  String text,
  List<({String name, Json args})> calls, {
  String? finish,
}) => {
  'choices': [
    {
      'finish_reason': finish ?? 'stop',
      'message': {
        'content': _visibleReply(text),
        if (calls.isNotEmpty)
          'tool_calls': [
            for (final (i, c) in calls.indexed)
              {
                'id': 'local_${i + 1}',
                'type': 'function',
                'function': {'name': c.name, 'arguments': jsonEncode(c.args)},
              },
          ],
      },
    },
  ],
};

// LFM uses Python-style calls. Map MCP schemas into typed parameters for
// the template only. MCP retains the authoritative schema and validates calls.
List<ToolParam> templateParameters(Json schema) {
  final properties = schema['properties'] as Map? ?? {};
  return properties.entries
      .where(
        (e) =>
            !(e.key == 'projectId' &&
                e.value['enum']?.length == 1 &&
                !(schema['required'] as List? ?? []).contains(e.key)),
      )
      .map((entry) {
        final String name = entry.key;
        final Json field = entry.value;
        final required = (schema['required'] as List? ?? []).contains(name);
        final description = [
          if (field['description'] != null) field['description'],
          for (final key in [
            'minimum',
            'maximum',
            'exclusiveMinimum',
            'additionalProperties',
          ])
            if (field[key] != null && field[key] != false)
              '$key ${jsonEncode(field[key])}',
        ].join(' ');
        if (field['enum'] is List) {
          return ToolParam.enumType(
            name,
            values: List<String>.from(field['enum']),
            description: description,
            required: required,
          );
        }
        if (field['type'] == 'array' && field['items'] is Json) {
          return ToolParam.array(
            name,
            itemType: templateParameters({
              'properties': {'item': field['items']},
            }).single,
            description: description,
            required: required,
          );
        }
        if (field['type'] == 'object') {
          return ToolParam.object(
            name,
            properties: templateParameters(field),
            description: description,
            required: required,
          );
        }
        final create = switch (field['type']) {
          'integer' => ToolParam.integer,
          'number' => ToolParam.number,
          'boolean' => ToolParam.boolean,
          _ => ToolParam.string,
        };
        return create(name, description: description, required: required);
      })
      .toList();
}
