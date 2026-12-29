part of 'main.dart';

List<List<String>> previewRows(String source, String delimiter) {
  final records = <List<String>>[];
  var row = <String>[], field = StringBuffer(), quoted = false, closed = false;
  void finish() {
    if (row.length < 24) row.add(field.toString());
    field = StringBuffer();
    closed = false;
  }

  for (var i = 0; i < source.length && records.length < 101; i++) {
    final char = source[i];
    if (quoted) {
      if (char != '"') {
        field.write(char);
        continue;
      }
      if (i + 1 < source.length && source[i + 1] == '"') {
        field.write('"');
        i++;
        continue;
      }
      quoted = false;
      closed = true;
      continue;
    }
    if (char == delimiter) {
      finish();
      continue;
    }
    if (char == '\n' || char == '\r') {
      if (char == '\r' && i + 1 < source.length && source[i + 1] == '\n') i++;
      finish();
      records.add(row);
      row = [];
      continue;
    }
    if (closed) throw const FormatException();
    if (char == '"' && field.isEmpty) {
      quoted = true;
      continue;
    }
    field.write(char);
  }
  if (quoted) throw const FormatException();
  if (row.isNotEmpty || field.isNotEmpty || closed) {
    finish();
    records.add(row);
  }
  return records;
}

class _TablePreview extends StatelessWidget {
  final String data, separator;
  const _TablePreview(this.data, this.separator);
  @override
  Widget build(BuildContext context) {
    try {
      final lines = previewRows(data, separator);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Preview · first 100 rows and 24 columns · formulas shown as text',
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final entry in lines.take(100).indexed)
                  ColoredBox(
                    color: entry.$1.isEven
                        ? Theme.of(context).colorScheme.surfaceContainerHighest
                        : Colors.transparent,
                    child: Row(
                      children: [
                        SizedBox(
                          width: 44,
                          child: Text(
                            '${entry.$1 + 1}',
                            textAlign: TextAlign.center,
                          ),
                        ),
                        for (final cell in entry.$2)
                          SizedBox(
                            width: 166,
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: SelectableText(cell, maxLines: 3),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    } on FormatException {
      return const Text('Check the quoted fields in Source.');
    }
  }
}
