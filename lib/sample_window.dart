import 'dart:collection';

/// Chronological read-only view with constant-time append and expiry.
class SampleWindow extends ListBase<List<double>> {
  SampleWindow(this.limit, this.spanMillis) : assert(limit > 0);
  final int limit, spanMillis;
  final _queue = ListQueue<List<double>>();
  @override
  int get length => _queue.length;
  @override
  set length(int value) => throw UnsupportedError('Use append or clear');
  @override
  List<double> operator [](int index) => _queue.elementAt(index);
  @override
  void operator []=(int index, List<double> value) =>
      throw UnsupportedError('Use append');
  @override
  void clear() => _queue.clear();
  void append(List<double> values) {
    if (_queue.isNotEmpty && values.first <= _queue.last.first) return;
    _queue.addLast(values);
    while (_queue.length > limit ||
        values.first - _queue.first.first > spanMillis) {
      _queue.removeFirst();
    }
  }

  void appendNew(List<List<double>> incoming) {
    if (incoming.isEmpty) return;
    final after = _queue.isEmpty ? -1 : _queue.last.first;
    var start = incoming.length;
    while (start > 0 && incoming[start - 1].first > after) {
      start--;
    }
    for (var i = start; i < incoming.length; i++) {
      append(incoming[i]);
    }
  }
}
