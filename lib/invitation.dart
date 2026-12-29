// Accept only UCloud invitation routes for the configured instance.
({bool project, String code})? invitation(String text, String origin) {
  final uri = Uri.tryParse(text.trim());
  if (uri == null ||
      uri.scheme != 'https' ||
      !uri.hasAuthority ||
      uri.userInfo.isNotEmpty ||
      uri.origin != origin ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  final parts = uri.pathSegments;
  if (parts.length != 4 ||
      parts.first != 'app' ||
      !{'projects', 'shares'}.contains(parts[1]) ||
      parts[2] != 'invite' ||
      !RegExp(r'^[\w=-]{1,512}$').hasMatch(parts.last)) {
    return null;
  }
  return (project: parts[1] == 'projects', code: parts.last);
}
