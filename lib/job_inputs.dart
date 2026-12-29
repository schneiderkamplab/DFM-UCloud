import 'cloud.dart';

bool networkParameter(String? type) =>
    type == 'private_network' || type == 'ucloud_network';

List<String> moduleOrder(List<Json> available, Iterable<String> chosen) {
  final index = {for (final m in available) m['name']: m};
  final desired = chosen.toSet();
  final result = <String>[], visiting = <String>{};
  void add(String name) {
    if (result.contains(name)) return;
    if (visiting.length >= 128 || !visiting.add(name)) {
      throw Problem('Check circular dependencies for $name.');
    }
    final module = index[name];
    if (module == null) {
      throw Problem('The application no longer supports $name.');
    }
    final choices = [
      for (final c in (module['dependsOn'] as List? ?? []))
        List<String>.from(c),
    ];
    if (choices.isNotEmpty) {
      final chain = choices
          .where(
            (c) => c.every((d) => desired.contains(d) || result.contains(d)),
          )
          .firstOrNull;
      if (chain == null) {
        throw Problem(
          '$name requires ${choices.map((c) => c.join(" + ")).join(" or ")}.',
        );
      }
      for (final dependency in chain) {
        add(dependency);
      }
    }
    visiting.remove(name);
    result.add(name);
  }

  for (final name in desired) {
    add(name);
  }
  return result;
}

class Subnet {
  final int start, prefix;
  int get end => start + (1 << (32 - prefix)) - 1;
  Subnet._(this.start, this.prefix);
  static int? address(String text) {
    final octets = text.split('.');
    if (octets.length != 4) return null;
    var n = 0;
    for (final part in octets) {
      final v = int.tryParse(part);
      if (v == null || v < 0 || v > 255 || part != v.toString()) return null;
      n = n * 256 + v;
    }
    return n;
  }

  static Subnet? parse(String value) {
    final parts = value.split('/');
    if (parts.length != 2) return null;
    final ip = address(parts[0]), bits = int.tryParse(parts[1]);
    if (ip == null ||
        bits == null ||
        bits < 0 ||
        bits > 32 ||
        bits.toString() != parts[1] ||
        ip % (1 << (32 - bits)) != 0) {
      return null;
    }
    return Subnet._(ip, bits);
  }

  bool contains(int ip) => ip >= start && ip <= end;
  bool overlaps(Subnet other) => start <= other.end && end >= other.start;
  static String? check(String value, Json support) {
    if (value.isEmpty) return null;
    final block = parse(value);
    if (block == null) return 'Enter a network boundary such as 10.1.0.0/24.';
    if (block.prefix < (support['minPrefixLength'] ?? 0) ||
        block.prefix > (support['maxPrefixLength'] ?? 32)) {
      return 'Check the permitted prefix length.';
    }
    final pools = List<String>.from(support['addressPools'] ?? []);
    if (pools.isNotEmpty &&
        !pools.any((s) {
          final range = parse(s);
          return range != null &&
              range.contains(block.start) &&
              range.contains(block.end);
        })) {
      return 'Choose a subnet within one available range.';
    }
    for (final s in List<String>.from(support['excludedRanges'] ?? [])) {
      final excluded = parse(s);
      if (excluded == null || block.overlaps(excluded)) {
        return 'Unavailable range · $s';
      }
    }
    return null;
  }
}
