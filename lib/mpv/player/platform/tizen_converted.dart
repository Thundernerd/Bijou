import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../core/platform/tv_converter.dart';
import '../../support/subtitle_cues.dart';
import '../vyse_extras.dart';
import 'tizen_film_plan.dart';

class TizenConverted {
  TizenConverted({
    required this.converter,
    required this.film,
    required this.probe,
    required this.plan,
    required this.forUri,
    required this.readFrom,
    required this.name,
    required this.patience,
    this.pictureSubtitle,
    Map<int, ConvLines>? lines,
  }) : lines = lines ?? {};

  final TvConverter converter;
  final ConvertedFilm film;
  final ProbedFilm probe;
  final FilmPlan plan;
  final String forUri;
  final String readFrom; // what the converter reads: http on this device
  final String name;
  final Duration patience;
  final int? pictureSubtitle;
  final Map<int, ConvLines> lines;

  ConvLines linesOf(int stream) => lines[stream] ??= ConvLines(bitmap: probe.stream(stream)?.bitmap == true, codec: probe.stream(stream)?.codec ?? '');

  TizenConverted copyWith({required ConvertedFilm film, required FilmPlan plan, int? pictureSubtitle}) {
    for (final l in lines.values) {
      l.restart();
    }
    return TizenConverted(
      converter: converter,
      film: film,
      probe: probe,
      plan: plan,
      forUri: forUri,
      readFrom: readFrom,
      name: name,
      patience: patience,
      pictureSubtitle: pictureSubtitle,
      lines: lines,
    );
  }

  String get describe {
    final parts = [...plan.notes, ...plan.warnings];
    return parts.isEmpty ? "The film's own picture and sound, repackaged for the TV" : parts.join(' · ');
  }
}

class ConvLines {
  ConvLines({required this.bitmap, required this.codec});

  final bool bitmap;
  final String codec;
  final _text = <(int, String), (int, int)>{}; // (start ms, text) → (start, end)
  SubtitleCues cues = SubtitleCues.empty;
  final pictures = <ConvPicture>[]; // by start
  int? _anchor; // the next ask is for lines still showing at this time of the film (ms)

  void restart() => _anchor = null;

  int askFrom(int nowMs) {
    final a = _anchor;
    if (a == null || a < nowMs - 30000 || a > nowMs + 600000) return _anchor = nowMs > 3000 ? nowMs - 3000 : 0;
    return a;
  }

  /// Takes a vtc_subtitles answer. True when what shows may have changed.
  bool take(Map<String, Object?> j, {required int now}) {
    final rows = j['lines'];
    if (rows is! List || rows.isEmpty) return false;
    var changed = false;
    var reached = _anchor ?? 0;
    for (final r in rows) {
      if (r is! Map) continue;
      final start = (((r['start'] as num?)?.toDouble() ?? -1) * 1000).round();
      final end = (((r['end'] as num?)?.toDouble() ?? -1) * 1000).round();
      if (start < 0 || end <= start) continue;
      // (asked again from the last line's start: a line still being read comes again, its end
      // known by then)
      if (start > reached) reached = start;
      if (bitmap) {
        final at = pictures.indexWhere((p) => p.start == start);
        if (at >= 0) {
          if (pictures[at].end != end) {
            pictures[at] = pictures[at].endingAt(end);
            changed = true;
          }
          continue;
        }
        final png = r['png'];
        if (png is! String || png.isEmpty) continue;
        try {
          pictures.add(ConvPicture(
            start: start,
            end: end,
            bytes: base64Decode(png),
            width: (r['w'] as num?)?.toInt() ?? 0,
            height: (r['h'] as num?)?.toInt() ?? 0,
            frameH: (r['frame_h'] as num?)?.toInt() ?? 0,
          ));
          changed = true;
        } catch (_) {}
      } else {
        final text = FilmPlans.lineText(codec, r['text'] as String? ?? '');
        if (text.isEmpty) continue;
        final had = _text[(start, text)];
        if (had == null || had.$2 != end) {
          _text[(start, text)] = (start, end);
          changed = true;
        }
      }
    }
    _anchor = reached;
    if (!changed) return false;
    if (bitmap) {
      pictures.sort((a, b) => a.start.compareTo(b.start));
      // (pictures are big: those long past go, and never more than 60 are kept)
      pictures.removeWhere((p) => p.end < now - 60000);
      while (pictures.length > 60) {
        pictures.removeAt(0);
      }
    } else {
      cues = SubtitleCues([for (final e in _text.entries) SubtitleCue(e.value.$1 / 1000, e.value.$2 / 1000, e.key.$2)]);
    }
    return true;
  }

  SubPicture? pictureAt(int ms, int videoH) {
    ConvPicture? on;
    for (final p in pictures) {
      if (p.start > ms) break;
      if (ms < p.end) on = p;
    }
    return on?.shown(videoH);
  }

  String textAt(int ms) => cues.textAt(ms / 1000);

  int? nextChangeAfter(int ms) {
    if (!bitmap) {
      final t = cues.nextChangeAfter(ms / 1000);
      return t == null ? null : (t * 1000).ceil();
    }
    int? next;
    for (final p in pictures) {
      for (final t in [p.start, p.end]) {
        if (t > ms && (next == null || t < next)) next = t;
      }
    }
    return next;
  }
}

class ConvPicture {
  ConvPicture({required this.start, required this.end, required this.bytes, required this.width, required this.height, required this.frameH});

  final int start, end; // ms of the film
  final Uint8List bytes;
  final int width, height;
  final int frameH; // the frame it was drawn for (1080 for a Blu-ray's)

  ConvPicture endingAt(int newEnd) => ConvPicture(start: start, end: newEnd, bytes: bytes, width: width, height: height, frameH: frameH)
    .._shown = _shown
    .._shownFor = _shownFor;

  SubPicture? _shown;
  int? _shownFor;

  /// The same object each time, so the page isn't told again.
  SubPicture shown(int videoH) {
    if (_shown != null && _shownFor == videoH) return _shown!;
    final scale = videoH > 0 && frameH > 0 ? videoH / frameH : 1.0;
    _shownFor = videoH;
    return _shown = SubPicture(bytes, width: width * scale, height: height * scale);
  }
}
