/// Merge one contiguous changed range per side. Ambiguous changes require
/// manual review, including competing inserts at the same boundary.
String? mergeDocument(String original, String mine, String theirs) {
  if (mine == theirs || theirs == original) return mine;
  if (mine == original) return theirs;
  final base = original.split('\n');
  (int, int, List<String>) change(String value) {
    final lines = value.split('\n');
    var start = 0, end = base.length, last = lines.length;
    while (start < end && start < last && base[start] == lines[start]) {
      start++;
    }
    while (end > start && last > start && base[end - 1] == lines[last - 1]) {
      end--;
      last--;
    }
    return (start, end, lines.sublist(start, last));
  }

  final edits = [change(mine), change(theirs)]
    ..sort((a, b) => a.$1.compareTo(b.$1));
  final a = edits.first, b = edits.last;
  if (a.$1 == b.$1 || a.$2 > b.$1) return null;
  return [
    ...base.take(a.$1),
    ...a.$3,
    ...base.getRange(a.$2, b.$1),
    ...b.$3,
    ...base.skip(b.$2),
  ].join('\n');
}
