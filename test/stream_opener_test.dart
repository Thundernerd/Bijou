// Opening a stream, seeking in it and opening it again (lib/screens/player/stream_opener.dart),
// through the app's relay (StreamProxy) against a made-up video host on this machine:
//  - an fMP4 stream resumed mid-way opens a playlist trimmed at that point, and the engine is
//    told where it begins in the film (timelineOffset), so what the page sees is film time;
//  - a far seek in it reopens a trimmed playlist (one, for a run of them); a seek into what mpv
//    has cached goes to the engine as it is, in film time;
//  - an MPEG-TS stream is seeked by the engine, never reopened;
//  - Media3 is given the whole master and nothing is trimmed;
//  - a quality picked, a picture brought back, and Media3 handing a master to mpv;
//  - an open overtaken by a newer one loads nothing.
// The player is a stand-in that keeps what it was asked.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/playback/stream_proxy.dart';
import 'package:vyse_tv/data/sources/sources.dart';
import 'package:vyse_tv/mpv/mpv.dart' as pz;
import 'package:vyse_tv/screens/player/stream_opener.dart';

/// Keeps the seeks and properties it is sent; answers mpv's properties from [answers].
class _Player implements pz.Player {
  final seeks = <Duration>[];
  final props = <String, String>{};
  final answers = <String, String>{};

  @override
  Future<void> seek(Duration position) async => seeks.add(position);
  @override
  Future<void> setProperty(String name, String value) async => props[name] = value;
  @override
  Future<String?> getProperty(String name) async => answers[name];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

typedef _Load = ({pz.Media media, bool play, Duration offset, bool reopening});

/// The screen, as the opener meets it.
class _Host implements StreamHost {
  late StreamOpener opener;
  final loads = <_Load>[];
  final held = <Duration>[];
  final veils = <bool>[];
  var prepared = 0;
  @override
  var position = Duration.zero;
  StreamSource? current;

  @override
  bool get alive => true;
  @override
  int get loadId => 1;
  @override
  bool isCurrent(StreamSource src) => current == null || current == src;
  @override
  bool get playing => true;
  @override
  void hold(Duration at) => held.add(at);
  @override
  void changed() {}
  @override
  void veil(bool on) => veils.add(on);
  @override
  Future<void> prepare() async => prepared++;
  @override
  Future<void> load(pz.Media media, {bool play = true, Duration timelineOffset = Duration.zero}) async =>
      loads.add((media: media, play: play, offset: timelineOffset, reopening: opener.reopening));
}

const _segments = 20; // of 6 s: a two-minute film

String _media({required bool fmp4}) => [
  '#EXTM3U',
  '#EXT-X-TARGETDURATION:6',
  if (fmp4) '#EXT-X-MAP:URI="init.mp4"',
  for (var i = 0; i < _segments; i++) ...['#EXTINF:6.0,', 'seg$i.${fmp4 ? 'm4s' : 'ts'}'],
  '#EXT-X-ENDLIST',
  '',
].join('\n');

void main() {
  late HttpServer server;
  late String base;
  late _Player player;
  late _Host host;
  var engine = OpenEngine.mpv;
  var want = 'auto';

  setUp(() async {
    engine = OpenEngine.mpv;
    want = 'auto';
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((req) async {
      final res = req.response;
      switch (req.uri.path) {
        case '/film/master.m3u8':
          res.write('#EXTM3U\n'
              '#EXT-X-STREAM-INF:BANDWIDTH=16000000,RESOLUTION=3840x2160\nv2160.m3u8\n'
              '#EXT-X-STREAM-INF:BANDWIDTH=6000000,RESOLUTION=1920x1080\nv1080.m3u8\n'
              '#EXT-X-STREAM-INF:BANDWIDTH=3000000,RESOLUTION=1280x720\nv720.m3u8\n');
        case '/film/v2160.m3u8' || '/film/v1080.m3u8' || '/film/v720.m3u8':
          res.write(_media(fmp4: true));
        case '/dash/film.mpd': // (an fMP4 playlist, as the relay makes of a DASH manifest)
          res.write(_media(fmp4: true));
        case '/ts/film.m3u8':
          res.write(_media(fmp4: false));
        default:
          res.statusCode = HttpStatus.notFound;
      }
      await res.close();
    });
    player = _Player();
    host = _Host();
    host.opener = StreamOpener(player, engine: () => engine, want: () => want)..host = host;
  });

  tearDown(() async {
    host.opener.dispose();
    await server.close(force: true);
    await StreamProxy.instance.close();
  });

  StreamSource hls(String path) => StreamSource(url: '$base$path', server: 'test', quality: '', referrer: '', userAgent: '');

  /// Waits (a few seconds at most) for the opener to have loaded [n] things.
  Future<void> loaded(int n) async {
    for (var i = 0; i < 100 && host.loads.length < n; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(host.loads, hasLength(n));
  }

  group('opening', () {
    test('mpv, fMP4 from the start: 1080p, through the relay, nothing trimmed', () async {
      await host.opener.open(hls('/film/master.m3u8'));
      expect(host.opener.variants.map((v) => v.label), ['4K', '1080p', '720p']);
      expect(host.opener.variant, 1);
      expect(host.opener.playUrl, '$base/film/v1080.m3u8');
      expect(host.opener.seeksByReopening, isTrue);
      final l = host.loads.single;
      expect(l.media.uri, startsWith('http://127.0.0.1:'));
      expect(l.media.uri, isNot(contains('from=')));
      expect(l.media.start, isNull);
      expect(l.offset, Duration.zero);
      expect(host.opener.fileStart, 0);
      expect(host.prepared, 1, reason: 'the subtitles go in before the video');
    });

    test('mpv, fMP4 resumed at 40 s: a playlist trimmed at its segment (36 s), the engine told where it begins', () async {
      await host.opener.open(hls('/film/master.m3u8'), at: const Duration(seconds: 40));
      final l = host.loads.single;
      expect(l.media.uri, contains('from=40.000'));
      expect(l.media.start, const Duration(seconds: 40), reason: 'film time: the engine takes off the offset');
      expect(l.offset, const Duration(seconds: 36));
      expect(l.reopening, isTrue, reason: 'what the engine reports meanwhile is of the file being replaced');
      expect(host.opener.reopening, isFalse);
      expect(host.veils, [true]);
      expect(host.opener.fileStart, 36, reason: "what is read straight from mpv is in the file's time");
      expect(host.opener.filmDuration(const Duration(seconds: 84)), const Duration(seconds: 120), reason: 'the trimmed file is the rest of the film');
    });

    test('MPEG-TS: opened where asked, nothing trimmed', () async {
      await host.opener.open(hls('/ts/film.m3u8'), at: const Duration(seconds: 40));
      final l = host.loads.single;
      expect(l.media.uri, isNot(contains('from=')));
      expect(l.media.start, const Duration(seconds: 40));
      expect(l.offset, Duration.zero);
      expect(host.opener.seeksByReopening, isFalse);
      expect(host.opener.variants, isEmpty);
    });

    test('Media3, "Best there is": the whole master, its fMP4 never looked into', () async {
      engine = OpenEngine.media3;
      want = 'best';
      await host.opener.open(hls('/film/master.m3u8'), at: const Duration(seconds: 40));
      expect(host.opener.variant, isNull);
      expect(host.opener.playUrl, '$base/film/master.m3u8');
      expect(host.opener.seeksByReopening, isFalse);
      final l = host.loads.single;
      expect(l.media.uri, isNot(contains('from=')));
      expect(l.media.start, const Duration(seconds: 40));
      expect(l.offset, Duration.zero);
    });

    test('a plain file: handed over as it is, waiting longer on a torrent', () async {
      final src = StreamSource(url: 'http://files.test/film.mp4', server: 'test', quality: '', referrer: '', userAgent: '', hls: false);
      await host.opener.open(src, at: const Duration(seconds: 40), patient: true);
      expect(host.loads.single.media.uri, 'http://files.test/film.mp4');
      expect(host.loads.single.media.start, const Duration(seconds: 40));
      expect(player.props['network-timeout'], '120');
    });

    test('an open overtaken by a newer one loads nothing', () async {
      final first = host.opener.open(hls('/film/master.m3u8'));
      final second = host.opener.open(hls('/ts/film.m3u8'));
      await Future.wait([first, second]);
      expect(host.loads.single.media.uri, isNot(contains('from=')));
      expect(host.opener.playUrl, '$base/ts/film.m3u8');
    });
  });

  group('seeking', () {
    test('fMP4, out of what is cached: one reopen, trimmed at the target', () async {
      await host.opener.open(hls('/film/master.m3u8'));
      final seq = host.opener.openSeq;
      // a run of skips settles into one reopen, where it ended
      host.opener.seek(const Duration(seconds: 50));
      host.opener.seek(const Duration(seconds: 70));
      await loaded(2);
      final l = host.loads.last;
      expect(l.media.uri, contains('from=70.000'));
      expect(l.media.start, const Duration(seconds: 70));
      expect(l.offset, const Duration(seconds: 66));
      expect(l.reopening, isTrue);
      expect(host.opener.fileStart, 66);
      expect(host.opener.openSeq, seq + 1);
      expect(player.seeks, isEmpty);
    });

    test('fMP4, a seek just past a segment start: the trimmed playlist plays from its start', () async {
      await host.opener.open(hls('/film/master.m3u8'));
      host.opener.seek(const Duration(milliseconds: 66100));
      await loaded(2);
      expect(host.loads.last.media.start, isNull);
      expect(host.loads.last.offset, const Duration(seconds: 66));
    });

    test('fMP4, into what mpv has cached: the engine seeks, in film time', () async {
      await host.opener.open(hls('/film/master.m3u8'), at: const Duration(seconds: 40));
      // mpv's own properties are in the file's time: the file begins 36 s in
      player.answers['demuxer-cache-state'] = jsonEncode({
        'seekable-ranges': [
          {'start': 0, 'end': 30},
        ],
      });
      player.answers['time-pos'] = '4';
      host.opener.seek(const Duration(seconds: 50));
      for (var i = 0; i < 40 && player.seeks.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(player.seeks, [const Duration(seconds: 50)]);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(host.loads, hasLength(1), reason: 'no reopen');
    });

    test('MPEG-TS: the engine seeks, at once', () async {
      await host.opener.open(hls('/ts/film.m3u8'));
      host.opener.seek(const Duration(seconds: 70));
      expect(player.seeks, [const Duration(seconds: 70)]);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(host.loads, hasLength(1));
    });
  });

  group('opening again', () {
    test('a quality picked: opened where the bar is, trimmed there', () async {
      await host.opener.open(hls('/film/master.m3u8'));
      host.position = const Duration(seconds: 30);
      await host.opener.pickQuality(2);
      expect(host.opener.variant, 2);
      expect(host.opener.playUrl, '$base/film/v720.m3u8');
      expect(host.held, [const Duration(seconds: 30)]);
      final l = host.loads.last;
      expect(l.media.uri, contains('from=30.000'));
      expect(l.media.start, isNull, reason: 'the trimmed playlist begins right there');
      expect(l.offset, const Duration(seconds: 30));
    });

    test('a plain file picked after a trimmed fMP4 one: opened whole, from the film\'s start', () async {
      final src = StreamSource(
        url: '$base/dash/film.mpd',
        server: 'test',
        quality: '',
        referrer: '',
        userAgent: '',
        hls: false,
        qualities: [(label: '1080p', url: '$base/dash/film.mpd'), (label: '720p', url: 'http://files.test/film-720.mp4')],
      );
      await host.opener.open(src, at: const Duration(seconds: 40));
      expect(host.loads.last.offset, const Duration(seconds: 36));
      host.position = const Duration(seconds: 40);
      await host.opener.pickQuality(1);
      final l = host.loads.last;
      expect(l.media.uri, 'http://files.test/film-720.mp4');
      expect(l.media.start, const Duration(seconds: 40));
      expect(l.offset, Duration.zero, reason: 'the bar would run 36 s ahead');
      expect(host.opener.fileStart, 0);
    });

    test('a picture brought back: MPEG-TS opened again where it is; fMP4 trimmed there', () async {
      await host.opener.open(hls('/ts/film.m3u8'));
      await host.opener.reopenHere(const Duration(seconds: 20));
      expect(host.loads.last.media.start, const Duration(seconds: 20));
      expect(host.loads.last.reopening, isTrue);
      expect(host.loads.last.media.uri, host.loads.first.media.uri);

      await host.opener.open(hls('/film/master.m3u8'));
      await host.opener.reopenHere(const Duration(seconds: 20));
      expect(host.loads.last.media.uri, contains('from=20.000'));
      expect(host.loads.last.offset, const Duration(seconds: 18));
    });

    test('Media3 hands its whole master to mpv: narrowed to one quality, reopened where the video is', () async {
      engine = OpenEngine.media3;
      want = 'best';
      final src = hls('/film/master.m3u8');
      await host.opener.open(src);
      expect(host.opener.variant, isNull);
      engine = OpenEngine.media3OnMpv;
      host.position = const Duration(seconds: 40);
      int? seqAtReopen;
      await host.opener.handedToMpv(onReopen: () => seqAtReopen = host.opener.openSeq);
      expect(host.opener.variant, 1, reason: '"Best there is" goes on where mpv starts by itself');
      expect(host.opener.playUrl, StreamProxy.narrow(src.url, '$base/film/v1080.m3u8'));
      expect(seqAtReopen, host.opener.openSeq);
      expect(host.held, [const Duration(seconds: 40)]);
      final l = host.loads.last;
      expect(l.media.uri, contains('from=40.000'));
      expect(l.offset, const Duration(seconds: 36));
    });
  });
}
