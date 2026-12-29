import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:llamadart/llamadart.dart';

import 'agent.dart';
import 'cloud.dart';
import 'context_window.dart';

/// Hold one native context across the MCP rounds of a single user message.
class EmbeddedChat {
  final String path;
  final int contextSize;
  final void Function(ContextUsage)? onUsage;
  EmbeddedChat(this.path, {this.contextSize = 0, this.onUsage});
  int _capacity = 0;
  bool _reduced = false;
  Future<LlamaEngine> _load() async {
    final requested = contextSize == 0
        ? ContextWindow.automatic(ContextWindow.mobile)
        : contextSize;
    var size = ContextWindow.target(
      contextSize,
      mobile: ContextWindow.mobile,
      modelBytes: await File(path).length(),
      availableBytes: await ContextWindow.available(),
    );
    while (!_closed) {
      LlamaEngine? engine;
      try {
        engine = await LlamaEngine.load(
          LlamaModel(ModelSource.path(path)),
          params: ModelParams(contextSize: size),
        );
        final trained = ContextWindow.trainedLimit(await engine.getMetadata());
        final actual = await engine.getContextSize();
        _capacity = math.min(size, actual > 0 ? actual : size);
        if (trained != null) _capacity = math.min(_capacity, trained);
        _reduced = _capacity < requested;
        return engine;
      } catch (e) {
        await engine?.dispose();
        if (size <= 4096 ||
            !RegExp(
              'memory|allocat|context|buffer',
              caseSensitive: false,
            ).hasMatch(e.toString())) {
          rethrow;
        }
        size ~/= 2;
      }
    }
    throw Problem('Generation cancelled.');
  }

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

  Future<
    ({List<Json> messages, List<ToolDefinition>? tools, ContextUsage usage})
  >
  prepare(Json payload) async {
    if (_closed) throw Problem('Generation cancelled.');
    final engine = _engine ??= await _load();
    if (_closed) {
      await close();
      throw Problem('Generation cancelled.');
    }
    // The aggregate accepts a single projectIds entry as well. Avoid
    // presenting small models with two competing job list functions.
    final entries = payload['tools'] as List? ?? const [];
    final aggregate = entries.any(
      (e) => e['function']['name'] == AgentProjects.allJobs,
    );
    bool compact(Json entry) =>
        _capacity <= 4096 && entry['function']['name'] != AgentProjects.draft;
    final tools = <ToolDefinition>[
      for (final entry in entries)
        if (!aggregate || entry['function']['name'] != 'ucloud_jobs')
          ToolDefinition(
            name: entry['function']['name'],
            description: compact(entry) ? '' : entry['function']['description'],
            parameters: templateParameters(
              entry['function']['parameters'],
              compact: compact(entry),
            ),
          ),
    ];
    final definitions = tools.isEmpty ? null : tools;
    // LFM's Python-call grammar grows exponentially for wide objects.
    // Its JSON grammar uses the same schemas. Select it only on a render
    // failure, before inference, without replaying any action.
    var jsonTools = false;
    List<Json> input(List<Json> messages) =>
        jsonTools ? lfmJsonToolPrompt(messages) : messages;
    final fit = await fitContext(rows(payload['messages']), _capacity, (
      messages,
    ) async {
      if (_closed) throw Problem('Generation cancelled.');
      render() =>
          engine.chatTemplate(history(input(messages)), tools: definitions);
      late final LlamaChatTemplateResult rendered;
      try {
        rendered = await render();
      } on LlamaException catch (error) {
        if (jsonTools ||
            definitions == null ||
            !error.toString().contains(
              'LFM2 auto Python-call grammar exceeds',
            )) {
          rethrow;
        }
        jsonTools = true;
        rendered = await render();
      }
      return rendered.tokenCount ??
          (await engine.tokenize(rendered.prompt, addSpecial: false)).length;
    }, reduced: _reduced);
    if (_closed) throw Problem('Generation cancelled.');
    onUsage?.call(fit.usage);
    return (
      messages: input(fit.messages),
      tools: definitions,
      usage: fit.usage,
    );
  }

  Future<Json> request(Json payload) async {
    try {
      final prompt = await prepare(payload);
      if (_closed) throw Problem('Generation cancelled.');
      final reply = await _engine!
          .create(
            history(prompt.messages),
            tools: prompt.tools,
            params: GenerationParams(
              maxTokens: prompt.usage.reserved,
              temp: prompt.tools == null ? 0.5 : 0.0,
              penalty: 1.05,
              seed: 42,
              thinkingBudget: const ThinkingBudget(maxTokens: 384),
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
    } catch (error) {
      if (error.toString().toLowerCase().contains('prompt too long')) {
        throw Problem(
          'The conversation and tool results exceed the local model’s context. Increase context in Model settings or narrow the request.',
        );
      }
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

/// llamadart strips this control line before rendering the LFM system prompt.
List<Json> lfmJsonToolPrompt(List<Json> messages) {
  const marker = 'force json schema.\n';
  if (messages.isNotEmpty && messages.first['role'] == 'system') {
    return [
      {...messages.first, 'content': '$marker${messages.first['content']}'},
      ...messages.skip(1),
    ];
  }
  return [
    {'role': 'system', 'content': marker},
    ...messages,
  ];
}

// LFM uses Python-style calls. Map MCP schemas into typed parameters for
// the template only. MCP retains the authoritative schema and validates calls.
List<ToolParam> templateParameters(
  Json schema, {
  bool workspaceItems = false,
  bool compact = false,
}) {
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
          if (!compact && field['description'] != null) field['description'],
          for (final key in [
            'minimum',
            'maximum',
            'exclusiveMinimum',
            'additionalProperties',
          ])
            if (field[key] != null && field[key] != false)
              '$key ${jsonEncode(field[key])}',
        ].join(' ');
        // ChatEngine already supplies the full workspace map once. Repeating
        // UUIDs for every tool can consume the entire local context.
        final workspace =
            workspaceItems || name == 'projectId' || name == 'sourceProjectId';
        if (field['enum'] is List && !(workspace && field['enum'].length > 1)) {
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
            itemType: templateParameters(
              {
                'properties': {'item': field['items']},
              },
              compact: compact,
              workspaceItems: name == 'projectIds',
            ).single,
            description: description,
            required: required,
          );
        }
        if (field['type'] == 'object') {
          return ToolParam.object(
            name,
            properties: templateParameters(field, compact: compact),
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
