import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'apple_transport.dart';
import 'cloud.dart';
import 'embedded_chat.dart';

const systemModels = {
  'apple': 'Apple Intelligence · On device',
  'pcc': 'Apple Private Cloud Compute',
};

// The native asset loads on demand. Older systems can still use hosted chat.
bool get supportsGguf {
  if (sizeOf<IntPtr>() != 8) return false;
  if (!appleTransport) return true;
  final parts = RegExp(r'(\d+)\.(\d+)')
      .firstMatch(Platform.operatingSystemVersion);
  if (parts == null) return false;
  final major = int.parse(parts[1]!);
  return Platform.isMacOS
      ? major >= 14
      : major > 16 || major == 16 && int.parse(parts[2]!) >= 4;
}

class SystemChat {
  AppleCall? _active;
  void cancel() => _active?.close();

  static Future<List<String>> available() async {
    if (!appleTransport) return [];
    final call = AppleCall();
    try {
      return List<String>.from(await call.send('appleModels', {}))
          .where(systemModels.containsKey)
          .toList();
    } catch (_) {
      return [];
    } finally {
      call.close(cancel: false);
    }
  }

  Future<Json> request(String provider, Json payload) async {
    if (!appleTransport || !systemModels.containsKey(provider)) {
      throw Problem('Apple Intelligence is unavailable on this device.');
    }
    final call = _active = AppleCall();
    final messages = payload['messages'] as List;
    final tools = payload['tools'] as List?;
    try {
      final reply = await call.send('appleChat', {
        'model': provider,
        'instructions': [
          messages.first['content'],
          'The prompt is a JSON conversation. Answer the last user using any following tool results.',
          if (tools != null)
            'Request one function at a time using these schemas. After receiving results, answer with an empty function name. ${jsonEncode(tools)}',
        ].join('\n'),
        'prompt': jsonEncode(messages.skip(1).toList()),
        'tools': tools != null,
      });
      if (reply is! Map) {
        throw Problem(
          'Apple model unavailable or request declined. Check Apple Intelligence settings or try a shorter chat.',
        );
      }
      final name = reply['function'] as String? ?? '';
      return embeddedCompletion(reply['answer'] as String, [
        if (name.isNotEmpty)
          (name: name, args: jsonDecode(reply['arguments']) as Json),
      ]);
    } finally {
      call.close(cancel: false);
      _active = null;
    }
  }
}
