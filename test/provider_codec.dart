import 'dart:convert';
import 'dart:typed_data';

List<int> count(int n) => (ByteData(4)..setUint32(0, n)).buffer.asUint8List();
List<int> text(String v) {
  final bytes = utf8.encode(v);
  final n = bytes.length;
  return [
    for (int i = 0; n >> (i + 7) != 0; i += 7) 128 | ((n >> i) & 127),
    n >> (n == 0 ? 0 : (n.bitLength - 1) ~/ 7 * 7),
    ...bytes,
  ];
}

List<int> encodeFixture(dynamic value) => switch (value) {
  String v => [4, ...text(v)],
  double v => [3, ...(ByteData(8)..setFloat64(0, v)).buffer.asUint8List()],
  int v => [2, ...(ByteData(8)..setInt64(0, v)).buffer.asUint8List()],
  bool v => [1, v ? 1 : 0],
  List list => [
    5,
    ...count(list.length),
    for (final e in list) ...encodeFixture(e),
  ],
  Map map => [
    6,
    ...count(map.length),
    for (final e in map.entries) ...[...text(e.key), ...encodeFixture(e.value)],
  ],
  _ => throw ArgumentError(),
};

List<int> fixtureMap(Map values) => encodeFixture(values).skip(1).toList();
List<int> fixtureNode(
  String id,
  String kind, {
  Map props = const {},
  String path = '',
  List<List<int>> children = const [],
}) => [
  ...text(id),
  ...text(kind),
  ...fixtureMap(props),
  ...text(path),
  0,
  ...count(children.length),
  for (final child in children) ...child,
];
List<int> header(int op) => [op, ...List.filled(16, 0)];
List<int> mount({String input = 'input_text'}) => [
  ...header(18),
  ...text('form'),
  ...text('launch'),
  ...text('form'),
  ...count(0),
  ...text(''),
  0,
  ...count(2),
  ...text('field'),
  ...text(input),
  ...count(1),
  ...text('label'),
  4,
  ...text('Job name'),
  ...text('name'),
  1,
  ...count(0),
  ...text('send'),
  ...text('button'),
  ...count(2),
  ...text('label'),
  4,
  ...text('Start cluster'),
  ...text('submit'),
  1,
  1,
  ...text(''),
  0,
  ...count(0),
  ...count(1),
  ...text('name'),
  4,
  ...text('Original'),
];
