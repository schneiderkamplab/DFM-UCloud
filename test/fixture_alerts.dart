import 'package:ucloud_app/alerts.dart';
import 'package:ucloud_app/cloud.dart';
import 'package:ucloud_app/thresholds.dart';

class FixtureAlerts extends DeviceAlerts {
  FixtureAlerts() : super(Preview()) {
    ready = true;
    busy = false;
  }
  String saved = '';
  @override
  AlertRules get rules => _local;
  late final _local = AlertRules((s) async {
    saved = s;
  });
}
