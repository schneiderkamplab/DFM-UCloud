part of 'ucx.dart';

typedef TableAction = ({String id, bool enabled, String reason, String text});

class UcxRow {
  final String key, group;
  final List<String> cells;
  final actions = <TableAction>[];
  bool busy = false;
  UcxRow(this.key, this.group, this.cells);
}

class UcxTable {
  final int revision;
  final List<String> labels;
  final Map<String, UcxRow> rows;
  UcxTable(this.revision, this.labels, this.rows);
}

extension _TableFrame on _Reader {
  int bounded(int max) {
    final n = length();
    if (n > max) throw const FormatException();
    return n;
  }

  void applyTable(Map<String, UcxTable> tables) {
    final id = text(), revision = integer(), snapshot = byte() != 0;
    if (id.isEmpty || revision < 0) throw const FormatException();
    final old = tables[id];
    if (old == null && tables.length >= 32) throw const FormatException();
    final columns = <String>[];
    for (var i = bounded(1000); i > 0; i--) {
      final key = text(), label = text();
      text();
      byte();
      byte();
      columns.add(label.isEmpty ? key : label);
    }
    final changes = <UcxRow>[];
    final keys = <String>{};
    var cells = 0;
    for (var i = bounded(100000); i > 0; i--) {
      final key = text(), group = text(), size = bounded(10000);
      cells += size;
      if (key.isEmpty || !keys.add(key) || cells > 1000000) {
        throw const FormatException();
      }
      changes.add(UcxRow(key, group, List.generate(size, (_) => text())));
    }
    final removed = List.generate(bounded(100000), (_) => text());
    if (pos < bytes.length && byte() != 0) {
      final count = bounded(changes.length);
      for (var i = 0; i < count; i++) {
        for (var j = bounded(100); j > 0; j--) {
          changes[i].actions.add((
            id: text(),
            enabled: byte() != 0,
            reason: text(),
            text: text(),
          ));
        }
      }
    }
    if (pos < bytes.length && byte() != 0) {
      final count = bounded(changes.length);
      for (var i = 0; i < count; i++) {
        changes[i].busy = byte() != 0;
      }
    }
    if (pos != bytes.length) throw const FormatException();
    if (old != null && revision > 0 && revision < old.revision) return;
    final rows = <String, UcxRow>{if (!snapshot && old != null) ...old.rows};
    for (final key in removed) {
      rows.remove(key);
    }
    for (final row in changes) {
      rows[row.key] = row;
    }
    if (rows.length > 100000) throw const FormatException();
    final labels = columns.isEmpty && old != null ? old.labels : columns;
    var chars = 0, total = 0;
    for (final table in [
      ...tables.entries.where((e) => e.key != id).map((e) => e.value),
      UcxTable(revision, labels, rows),
    ]) {
      for (final row in table.rows.values) {
        total += row.cells.length + row.actions.length + 1;
        chars += row.key.length + row.group.length;
        for (final cell in row.cells) {
          chars += cell.length;
        }
        for (final a in row.actions) {
          chars += a.id.length + a.text.length + a.reason.length;
        }
        if (total > 1100000 || chars > 32000000) throw const FormatException();
      }
    }
    tables[id] = UcxTable(revision, labels, rows);
  }
}
