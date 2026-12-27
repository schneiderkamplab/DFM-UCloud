import 'dart:convert';

String bundle(List<int> ids) =>
    'DFMU1:${base64Url.encode([
      ids.length,
      for (final id in ids) ...[...List.filled(7, 0), id, ...List.filled(32, 0)],
    ])}';
