/// Dean Edwards' packer (`eval(function(p,a,c,k,e,d)…)`), unpacked. Null when there's none.
String? unpackJs(String html) {
  final m = RegExp(r"\}\('((?:\\'|[^'])*)',\s*(\d+),\s*(\d+),\s*'((?:\\'|[^'])*)'\.split\('\|'\)").firstMatch(html);
  if (m == null) return null;
  final payload = m[1]!;
  final radix = int.parse(m[2]!);
  var count = int.parse(m[3]!);
  final words = m[4]!.split('|');
  String enc(int n) {
    final r = n % radix;
    return (n < radix ? '' : enc(n ~/ radix)) + (r > 35 ? String.fromCharCode(r + 29) : r.toRadixString(36));
  }

  final dict = <String, String>{};
  while (count-- > 0) {
    final k = enc(count);
    dict[k] = count < words.length && words[count].isNotEmpty ? words[count] : k;
  }
  return payload.replaceAll(r"\'", "'").replaceAllMapped(RegExp(r'\b\w+\b'), (w) => dict[w[0]] ?? w[0]!);
}
