/// Group the existing sanitized diagnostics, including restored scan journals.
/// Never classify using the path: filenames can contain error-like text.
enum ScanReason {
  access('Access or expired permission'),
  quota('Storage quota or capacity'),
  provider('Provider or connection unavailable'),
  listing('Incomplete or changed listing'),
  other('Other issues');

  const ScanReason(this.label);
  final String label;
  static ScanReason fromSummary(String summary) {
    final s = summary.toLowerCase();
    if (RegExp(
      r'http (401|403)|access denied|access changed|session expired|permission',
    ).hasMatch(s)) {
      return access;
    }
    if (RegExp(r'http (402|507)|quota|no space|storage full').hasMatch(s)) {
      return quota;
    }
    if (RegExp(
      r'http (408|429|5\d\d)|gateway|connection|connect to server|server name not found|network|offline|timed out|service failure|unavailable provider',
    ).hasMatch(s)) {
      return provider;
    }
    if (RegExp(r'listing|read folder|list drives|http 404|no longer available')
        .hasMatch(s)) {
      return listing;
    }
    return other;
  }
}

typedef IssueGroup = ({String scope, ScanReason reason});
Map<IssueGroup, List<String>> groupScanIssues(Iterable<String> issues) {
  final groups = <IssueGroup, List<String>>{};
  for (final issue in issues) {
    final line = issue.split('\n').first;
    final parts = line.split(' · ');
    final http = parts.indexWhere((v) => v.startsWith('HTTP '));
    final end = http >= 0 ? http : (parts.length > 2 ? 2 : parts.length - 1);
    final scope = parts.take(end).join(' · ');
    final reason = ScanReason.fromSummary(parts.skip(end).join(' · '));
    (groups[(scope: scope, reason: reason)] ??= []).add(issue);
  }
  return groups;
}
