// Plugin repository files in the shapes VyseTV reads (lib/data/sources/plugins/js_plugins.dart):
// a "plugins" list written as a scraper list (entries with a `filename`, no `url`), as
// WizardOfXerox's VyseTV-Extensions writes its All Scrapers bundle, is read as a scraper list.
// With VYSE_EXT_DIR set to a folder holding that repository's four bundle files, they are read too.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/sources/plugins/js_plugins.dart';
import 'package:vyse_tv/data/sources/plugins/plugin_index.dart';

const _base = 'https://raw.githubusercontent.com/WizardOfXerox/VyseTV-Extensions/main/';

void main() {
  test('the index keeps video catalogs in mixed repositories', () {
    PluginListing? listing(List<String> types) => PluginListing.fromJson({'url': _base, 'types': types});
    expect(listing(['comic']), isNull);
    expect(listing(['movie', 'comic'])!.types, ['movie']);
    expect(listing([])!.types, ['movie', 'tv']);
  });

  test('a "plugins" list of filename entries is read as a scraper list', () {
    const text = '''
{"name": "Bundle", "plugins": [
  {"id": "kissasian", "name": "KissAsian", "filename": "kissasian/kissasian.js", "enabled": true,
   "supportedTypes": ["series", "movie"], "resources": ["catalog", "meta", "stream"],
   "catalogs": [{"id": "k", "name": "Korean Drama", "type": "series", "extra": [{"name": "search"}]}]},
  {"id": "xoxocomic", "name": "XoxoComic", "filename": "xoxocomic/xoxocomic.js", "supportedTypes": ["manga"]},
  {"id": "off", "name": "Off", "filename": "off/off.js", "enabled": false}
]}''';
    final r = parseRepoFile(text, '${_base}manifest.json');
    expect(r.name, 'Bundle');
    expect([for (final p in r.plugins) p.id], ['kissasian'], reason: 'only enabled video plugins are listed');
    expect(r.plugins.first.url, '${_base}kissasian/kissasian.js');
    expect(r.plugins.first.scraper, isTrue);
    expect(r.plugins.first.catalogs, isNotEmpty);
  });

  test('a "plugins" list with urls is still a repo.json', () {
    final r = parseRepoFile('{"name": "Films", "plugins": [{"id": "fb", "name": "FilmBox", "url": "fb/fb.js"}]}', '${_base}films.json');
    expect(r.plugins.single.url, '${_base}fb/fb.js');
    expect(r.plugins.single.scraper, isFalse);
  });

  test('a reading plugin in a repo.json is left out', () {
    final r = parseRepoFile(
      '{"name": "Mixed", "plugins": [{"id": "fb", "name": "FilmBox", "url": "fb/fb.js"}, {"id": "nb", "name": "NovelBuddy", "url": "nb/nb.js", "novel": true}, {"id": "ln", "name": "LN", "url": "ln/ln.js", "types": ["lightnovel"]}]}',
      '${_base}mixed.json',
    );
    expect([for (final p in r.plugins) p.id], ['fb']);
  });

  final dir = Platform.environment['VYSE_EXT_DIR'];
  test('VyseTV-Extensions: every bundle reads', () {
    for (final (file, want) in const [('manifest.json', 8), ('sfw.json', 5), ('shorts.json', 2)]) {
      final r = parseRepoFile(File('$dir${Platform.pathSeparator}$file').readAsStringSync(), '$_base$file');
      // ignore: avoid_print
      print('$file: "${r.name}" ${r.plugins.length} plugins: ${[for (final p in r.plugins) '${p.name} ${p.catalogs.length} catalogs'].join(', ')}');
      expect(r.plugins.length, want, reason: file);
    }
  }, skip: dir == null ? 'set VYSE_EXT_DIR to read the live files' : false);
}
