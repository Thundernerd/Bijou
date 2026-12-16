import 'dart:io';

import '../../support/app_logger.dart';
import '../../support/subtitle_cues.dart';

class TvSubtitleFile {
  const TvSubtitleFile({required this.id, required this.uri, required this.title, required this.language, required this.codec, required this.cues});
  final String id;
  final String uri;
  final String title;
  final String language;
  final String codec;
  final SubtitleCues cues;
}

Future<TvSubtitleFile?> readTvSubtitleFile(List<TvSubtitleFile> files, String uri, {String? title, String? language, void Function(String id)? select, required String tag}) async {
  final already = files.where((f) => f.uri == uri).firstOrNull;
  if (already != null) {
    select?.call(already.id);
    return already;
  }
  try {
    final parsed = Uri.tryParse(uri);
    final path = parsed != null && parsed.isScheme('file') ? parsed.toFilePath() : uri;
    final content = await File(path).readAsString();
    final cues = SubtitleCues.parse(content);
    final lower = path.toLowerCase();
    final file = TvSubtitleFile(
      id: 'file:${files.length}',
      uri: uri,
      title: title ?? '',
      language: language ?? '',
      codec: lower.endsWith('.ass') || lower.endsWith('.ssa') ? 'ass' : (lower.endsWith('.vtt') ? 'webvtt' : 'subrip'),
      cues: cues,
    );
    files.add(file);
    select?.call(file.id);
    return file;
  } catch (e) {
    appLogger.w('$tag subtitle file not read: $e');
    return null;
  }
}

double? tvAspectOf(String value) {
  final parts = value.split(':');
  if (parts.length == 2) {
    final a = double.tryParse(parts[0]), b = double.tryParse(parts[1]);
    return a != null && b != null && a > 0 && b > 0 ? a / b : null;
  }
  final n = double.tryParse(value);
  return n != null && n > 0 ? n : null;
}
