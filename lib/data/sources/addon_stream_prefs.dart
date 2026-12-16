import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../app_settings.dart';
import 'addon_stream.dart';
import 'addon_target.dart';

@immutable
class AutoplayStep {
  const AutoplayStep({this.quality, this.audio, this.channels});
  final String? quality;
  final String? audio;
  final String? channels;

  static const qualities = ['4K', '1080p', '720p', 'SD'];
  static const audios = ['Atmos', 'TrueHD', 'DTS-HD', 'Dolby Digital+', 'Dolby Digital', 'DTS', 'AAC'];
  static const layouts = ['7.1', '5.1', '2.0'];

  /// A family takes its better members too: Dolby Digital also takes Dolby Digital+, and DTS
  /// takes DTS-HD.
  bool matches(AddonStream s) =>
      (quality == null || s.bucket == quality) && (audio == null || (s.audio ?? '').contains(audio!)) && (channels == null || s.channels == channels);

  String get label => quality == null && audio == null && channels == null ? 'Anything' : [?quality, ?audio, ?channels].join(' · ');

  Map<String, String> toJson() => {'q': ?quality, 'a': ?audio, 'c': ?channels};

  static AutoplayStep? fromJson(Object? j) {
    if (j is! Map) return null;
    String? one(String key, List<String> of) => of.contains(j[key]) ? j[key] as String : null;
    return AutoplayStep(quality: one('q', qualities), audio: one('a', audios), channels: one('c', layouts));
  }
}

class AutoplayOrder {
  static List<AutoplayStep> get steps {
    try {
      return [for (final j in json.decode(AppSettings.autoplayOrder.value) as List) ?AutoplayStep.fromJson(j)];
    } catch (_) {
      return const [];
    }
  }

  static void save(List<AutoplayStep> steps) => AppSettings.autoplayOrder.set(steps.isEmpty ? '' : json.encode([for (final s in steps) s.toJson()]));
}

class AddonPick {
  const AddonPick(this.stream, this.target, {this.rest = const []});
  final AddonStream stream;
  final AddonTarget target;
  final List<AddonStream> rest;
}

class ReportedBadStreams {
  static String? _rawLoaded;
  static List<String> _keys = const [];

  static List<String> _load() {
    final raw = AppSettings.reportedBadStreams.value;
    if (_rawLoaded == raw) return _keys;
    _rawLoaded = raw;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return _keys = [for (final x in decoded) if (x is String && x.isNotEmpty) x];
      }
    } catch (_) {}
    return _keys = const [];
  }

  static void _save(List<String> next) {
    final capped = next.length > 100 ? next.sublist(next.length - 100) : next;
    _keys = capped;
    final raw = jsonEncode(capped);
    _rawLoaded = raw;
    AppSettings.reportedBadStreams.set(raw);
  }

  static String keyOf(AddonStream s) =>
      '${s.addon.manifestUrl}|${s.infoHash ?? ''}|${s.fileIdx ?? ''}|${s.url}|${s.name}|${s.description}';

  static bool isBad(AddonStream s) => _load().contains(keyOf(s));

  static void report(AddonStream s) {
    final k = keyOf(s);
    final cur = _load();
    if (cur.contains(k)) return;
    _save([...cur, k]);
  }

  static void clear(AddonStream s) {
    final k = keyOf(s);
    final cur = _load();
    if (!cur.contains(k)) return;
    _save([for (final x in cur) if (x != k) x]);
  }

  static bool toggle(AddonStream s) {
    if (isBad(s)) {
      clear(s);
      return false;
    }
    report(s);
    return true;
  }

  static void clearAll() => _save(const []);
}
