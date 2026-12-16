import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

Future<void> sendLanJson(HttpResponse res, int status, Map<String, Object?> data) async {
  res.statusCode = status;
  res.headers.contentType = ContentType.json;
  res.write(json.encode(data));
  await res.close();
}

Future<void> sendLanHtml(HttpResponse res, int status, String html) async {
  res.statusCode = status;
  res.headers.contentType = ContentType.html;
  res.write(html);
  await res.close();
}

Future<List<int>> readLanBodyBytes(HttpRequest req) async {
  final builder = BytesBuilder(copy: false);
  await for (final chunk in req) {
    builder.add(chunk);
    if (builder.length > 8 * 1024 * 1024) throw const FormatException('Payload too large');
  }
  return builder.takeBytes();
}
