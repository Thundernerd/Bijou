const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// Facts on one line (year, kind, rating), set apart by space rather than a separator character.
String facts(Iterable<String?> parts) => [for (final p in parts) if (p != null && p.isNotEmpty) p].join('\u2003');

String fmtDate(DateTime d) => '${_months[d.month - 1]} ${d.day}, ${d.year}';

String fmtRuntime(int minutes, {bool perEpisode = false}) {
  final h = minutes ~/ 60, m = minutes % 60;
  final s = h == 0 ? '${m}m' : (m == 0 ? '${h}h' : '${h}h ${m}m');
  return perEpisode ? '$s / ep' : s;
}

String fmtCompact(int n) => n >= 1000000
    ? '${(n / 1000000).toStringAsFixed(1)}M'
    : n >= 1000
        ? '${(n / 1000).toStringAsFixed(n >= 10000 ? 0 : 1)}K'
        : '$n';

String fmtClock(Duration d) {
  final s = d.inSeconds;
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  final ss = sec.toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$ss' : '$m:$ss';
}

String fmtMoney(int n) => '\$${fmtCompact(n)}';

String fmtThousands(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}
