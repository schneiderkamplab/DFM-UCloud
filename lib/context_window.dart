import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';

import 'cloud.dart';

/// Zero follows the device default. A manual selection is still an upper bound.
abstract final class ContextWindow {
  static const choices = [0, 8192, 16384, 32768, 65536, 131072];
  static bool get mobile => Platform.isAndroid || Platform.isIOS;
  static int automatic(bool mobile) => mobile ? 16384 : 32768;

  static int target(
    int setting, {
    required bool mobile,
    required int modelBytes,
    int? availableBytes,
  }) {
    final requested = setting == 0 ? automatic(mobile) : setting;
    // Allow headroom for the model, native scratch buffers and the UI.
    // KV storage depends on architecture. This is a conservative estimate,
    // with an allocation fallback for engines that require more.
    if (availableBytes == null) {
      return mobile ? math.min(8192, requested) : requested;
    }
    final remaining = availableBytes - modelBytes - 512 * 1024 * 1024;
    var size = requested;
    while (size > 4096 && size * 96 * 1024 > remaining) {
      size ~/= 2;
    }
    return size;
  }

  static Future<int?> available() async {
    try {
      if (Platform.isIOS) {
        final bytes = DynamicLibrary.process()
            .lookupFunction<UintPtr Function(), int Function()>(
              'os_proc_available_memory',
            )();
        return bytes > 0 ? bytes : null;
      }
      if (Platform.isLinux || Platform.isAndroid) {
        final info = await File('/proc/meminfo').readAsString();
        final kb = RegExp(r'MemAvailable:\s+(\d+)').firstMatch(info)?.group(1);
        return kb == null ? null : int.parse(kb) * 1024;
      }
      if (Platform.isWindows) {
        // MEMORYSTATUSEX contains two DWORDs followed by seven DWORDLONGs.
        final status = calloc<Uint64>(8);
        try {
          status.cast<Uint32>().value = 64;
          final ok = DynamicLibrary.open('kernel32.dll')
              .lookupFunction<
                Int32 Function(Pointer<Uint64>),
                int Function(Pointer<Uint64>)
              >('GlobalMemoryStatusEx')(status);
          if (ok != 0) return status[2];
        } finally {
          calloc.free(status);
        }
      }
      if (Platform.isMacOS) {
        final value = calloc<Uint64>();
        final size = calloc<UintPtr>()..value = 8;
        final name = 'hw.memsize'.toNativeUtf8(allocator: calloc);
        try {
          final read = DynamicLibrary.process()
              .lookupFunction<
                Int32 Function(
                  Pointer<Utf8>,
                  Pointer<Uint64>,
                  Pointer<UintPtr>,
                  Pointer<Void>,
                  UintPtr,
                ),
                int Function(
                  Pointer<Utf8>,
                  Pointer<Uint64>,
                  Pointer<UintPtr>,
                  Pointer<Void>,
                  int,
                )
              >('sysctlbyname');
          if (read(name, value, size, nullptr, 0) == 0) return value.value ~/ 2;
        } finally {
          calloc.free(name);
          calloc.free(size);
          calloc.free(value);
        }
      }
    } catch (_) {
      // Some mobile sandboxes restrict memory queries.
    }
    return null;
  }

  static int? trainedLimit(Map<String, String> metadata) {
    for (final key in [
      '${metadata['general.architecture']}.context_length',
      'llm.context_length',
      'model.context_length',
      'n_ctx',
    ]) {
      final value = int.tryParse(metadata[key] ?? '');
      if (value != null && value > 0) return value;
    }
    return null;
  }
}

class ContextUsage {
  final int used, capacity, reserved;
  final bool compacted, reduced;
  const ContextUsage(
    this.used,
    this.capacity,
    this.reserved, {
    this.compacted = false,
    this.reduced = false,
  });
  String get label =>
      'Context ${(100 * used / capacity).ceil()}% · ${capacity % 1024 == 0 ? "${capacity ~/ 1024}K" : capacity}${compacted ? " · Shortened" : ""}${reduced ? " · Reduced" : ""}';
  String get detail =>
      'Last prompt used $used of $capacity tokens. $reserved reserved for the reply.'
      '${compacted ? " Earlier context or tool results were shortened for this request." : ""}'
      '${reduced ? " The model or device limited the context size." : ""}';
}

/// Measure complete, rendered messages. Never split a tool call/result pair,
/// rewrite the latest user request, or replay a tool while fitting the prompt.
Future<({List<Json> messages, ContextUsage usage})> fitContext(
  List<Json> source,
  int capacity,
  Future<int> Function(List<Json>) measure, {
  bool reduced = false,
}) async {
  final messages = List<Json>.of(source);
  final reserve = math.min(2048, capacity ~/ 4);
  final budget = capacity - reserve - 16;
  var used = await measure(messages);
  var compacted = false;
  while (used > budget) {
    final current = messages.lastIndexWhere((m) => m['role'] == 'user');
    if (current < 1) break;
    final first = messages.indexWhere((m) => m['role'] == 'user');
    final next = messages.indexWhere((m) => m['role'] == 'user', first + 1);
    // Keep the selected form and the user's clarification turns together.
    // Trim only examples from this evidence, never answers supplied by the user.
    final grant = messages.indexWhere(
      (m) =>
          m['role'] == 'tool' &&
          (m['content'] as String).contains('"previousApplications"'),
    );
    if (next >= 0 && (grant < 0 || next <= grant)) {
      messages.removeRange(first, next);
    } else {
      final lastTool = messages.lastIndexWhere((m) => m['role'] == 'tool');
      final old = messages.indexWhere(
        (m) =>
            m['role'] == 'tool' &&
            (m['content'] as String).length > 200 &&
            !m['content'].contains('"previousApplications"'),
        current + 1,
      );
      if (old > current && old < lastTool) {
        messages[old] = {
          ...messages[old],
          'content': 'Earlier result omitted for space. Do not repeat changes.',
        };
      } else {
        if (grant < 0) break;
        final shorter = _shortenExamples(messages[grant]['content']);
        if (shorter == null) break;
        messages[grant] = {...messages[grant], 'content': shorter};
      }
    }
    compacted = true;
    used = await measure(messages);
  }
  final room = capacity - used - 16;
  if (room < math.min(512, reserve)) {
    throw Problem(
      'This request needs $used prompt tokens, with $capacity available including the reply. Increase context in Model settings or narrow the request.',
    );
  }
  return (
    messages: messages,
    usage: ContextUsage(
      used,
      capacity,
      math.min(reserve, room),
      compacted: compacted,
      reduced: reduced,
    ),
  );
}

String? _shortenExamples(String text) {
  if (!text.contains('"previousApplications"')) return null;
  dynamic value;
  try {
    value = jsonDecode(text);
  } on FormatException {
    return null;
  }
  if (value is! Json || value['previousApplications'] is! List) return null;
  final examples = rows(value['previousApplications']);
  if (examples.isEmpty) return null;
  examples.removeLast();
  return jsonEncode({...value, 'historyLimited': true});
}
