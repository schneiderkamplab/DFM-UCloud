import 'cloud.dart';

/// Accumulate invalidations, never copy private event text into view state.
class LiveChanges {
  bool directory = false, wallets = false, allJobs = false;
  final jobIds = <String>{};
  final transfers = <String?>{};
  bool get activity => allJobs || jobIds.isNotEmpty;

  bool notification(Json event) {
    final meta = event['meta'];
    switch (event['type']) {
      case 'JOB_STARTED' || 'JOB_COMPLETED' || 'JOB_FAILED' || 'JOB_EXPIRED':
        final ids = meta is Json ? meta['jobIds'] : null;
        if (ids is! List || ids.isEmpty || ids.any((i) => i is! String)) {
          allJobs = true;
        } else {
          jobIds.addAll(ids.cast<String>());
        }
      case 'LOW_FUNDS' ||
          'GRANT_APPLICATION_RESPONSE' ||
          'GRANT_APPLICATION_STATUS_CHANGE':
        wallets = true;
      case 'PROJECT_INVITE' ||
          'PROJECT_USER_REMOVED' ||
          'PROJECT_USER_LEFT' ||
          'PROJECT_ROLE_CHANGE':
        directory = true;
      default:
        return false;
    }
    return true;
  }
}
