part of 'main.dart';

double _hitHeight(BuildContext context, double desktop) =>
    switch (Theme.of(context).platform) {
      TargetPlatform.iOS => 44,
      TargetPlatform.android => 48,
      _ => desktop,
    };

class _History {
  final jobs = <String, Json>{};
  final cursors = <String>{};
  String? next;
  bool loaded = false;
  String outcome = 'All outcomes';
}

class _WorkspaceView {
  final expanded = <String>{};
  final search = <int, String>{};
  var history = _History();
  int tab = 0;
  bool visited = false;
  String past = '';
  String? jobs, provider;
  _MemberFilter members = _MemberFilter.all;
  _BalanceFilter balance = _BalanceFilter.all;
}
