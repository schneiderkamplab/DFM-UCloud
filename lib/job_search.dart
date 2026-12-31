import 'cloud.dart' show Json;
import 'connections.dart';

String jobName(Json j) {
  final spec = j['specification'];
  final name = spec['name']?.toString().trim() ?? '';
  return name.isEmpty ? spec['application']['name'] : name;
}

String machineLabel(Json j) {
  final spec = j['specification'];
  final nodes = spec['replicas'] ?? 1;
  return "${nodes == 1 ? '' : '$nodes × '}${spec['product']?['id'] ?? 'Machine unavailable'}";
}

bool jobMatches(
  Json job,
  String query,
  String workspace, [
  JobConnections? connection,
]) => RegExp(r'^#\d+$').hasMatch(query)
    ? '${job['id']}' == query.substring(1)
    : [
            workspace,
            job['owner']?['createdBy'] ?? '',
            job['specification']?['hostname'] ?? '',
            job['specification']?['application']?['version'] ?? '',
            connection?.ssh ?? '',
            connection?.publicIps ?? '',
            jobName(job),
            machineLabel(job),
            job['specification']['application']['name'],
            job['id'],
            job['status']['state'],
            pastJobStates[job['status']['state']] ?? '',
          ]
          .join(' ')
          .toLowerCase()
          .contains(query.replaceFirst(RegExp(r'^#(?=\d)'), ''));

const pastJobStates = {
  'SUCCESS': 'Completed',
  'FAILURE': 'Failed',
  'EXPIRED': 'Expired',
};
