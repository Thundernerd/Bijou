// Which quality a stream starts on, for each engine (lib/screens/player/stream_opener.dart,
// VariantChoice): pure rules, as tables.
//  - mpv never gets a master with several qualities: it plays one, from the master narrowed to
//    it (1080p when nothing says, else what Settings > Playback > Preferred quality asks for);
//  - Media3 and a TV's player take the whole master on "Best there is", and choose as they play;
//  - Media3 handing a video to mpv goes on as mpv would, keeping a size you chose;
//  - a source with its own files per quality plays one of them, as it is;
//  - an .mpd goes through the relay on mpv only.
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/playback/stream_proxy.dart';
import 'package:vyse_tv/data/sources/sources.dart';
import 'package:vyse_tv/screens/player/stream_opener.dart';

const _master = 'https://cdn.test/master.m3u8';

StreamSource _hls({String url = _master, List<({String label, String url})> qualities = const [], bool playsUrlFirst = false, bool hls = true}) =>
    StreamSource(url: url, server: 'test', quality: '', referrer: '', userAgent: '', qualities: qualities, playsUrlFirst: playsUrlFirst, hls: hls);

const _v2160 = StreamVariant(url: 'https://cdn.test/v2160.m3u8', width: 3840, height: 2160, bandwidth: 16000000);
const _v1080 = StreamVariant(url: 'https://cdn.test/v1080.m3u8', width: 1920, height: 1080, bandwidth: 6000000);
const _v720 = StreamVariant(url: 'https://cdn.test/v720.m3u8', width: 1280, height: 720, bandwidth: 3000000);
const _sized = [_v2160, _v1080, _v720];
const _unsized = [StreamVariant(url: 'https://cdn.test/low.m3u8', bandwidth: 2000000), StreamVariant(url: 'https://cdn.test/high.m3u8', bandwidth: 8000000)];

String _narrowed(StreamVariant v) => StreamProxy.narrow(_master, v.url);

void main() {
  group('a master playlist: the quality it starts on, and what is opened', () {
    // (engine, preferred quality, the master's qualities) → (pick, address)
    final rows = <(OpenEngine, String, List<StreamVariant>, int?, String)>[
      // mpv: one quality, narrowed from the master
      (OpenEngine.mpv, 'auto', _sized, 1, _v1080.url), // 1080p when the master has it
      (OpenEngine.mpv, 'best', _sized, 0, _v2160.url),
      (OpenEngine.mpv, '720', _sized, 2, _v720.url),
      (OpenEngine.mpv, 'auto', [_v2160, _v720], 1, _narrowed(_v720)), // no 1080p: mpvStart, at or below 1080p
      (OpenEngine.mpv, 'auto', [_v2160], 0, _narrowed(_v2160)), // only bigger ones: the smallest
      (OpenEngine.mpv, 'auto', _unsized, 1, _narrowed(_unsized[1])), // no sizes: the highest bitrate
      (OpenEngine.mpv, 'auto', const [], null, _master), // not a master: as it is
      // Media3 and a TV's player: "Best there is" is the whole master
      (OpenEngine.media3, 'best', _sized, null, _master),
      (OpenEngine.tv, 'best', _sized, null, _master),
      (OpenEngine.media3, 'auto', _sized, 1, _v1080.url),
      (OpenEngine.tv, '720', _sized, 2, _v720.url),
      (OpenEngine.media3, 'auto', [_v2160, _v720], null, _master), // nothing says: the whole master
      // Media3 already handed to mpv: as mpv
      (OpenEngine.media3OnMpv, 'best', _sized, 0, _v2160.url),
      (OpenEngine.media3OnMpv, 'auto', [_v2160, _v720], 1, _narrowed(_v720)),
    ];
    for (final (engine, want, variants, pick, url) in rows) {
      test('${engine.name}, preferred $want, ${variants.map((v) => v.label).join('/')}', () {
        final got = VariantChoice.start(variants, src: _hls(), entry: _master, engine: engine, want: want);
        expect(got.pick, pick);
        expect(got.url, url);
      });
    }

    test("the source's own address first, when it plays that first", () {
      final src = _hls(url: _v720.url, playsUrlFirst: true);
      expect(VariantChoice.start(_sized, src: src, entry: _master, engine: OpenEngine.mpv, want: 'auto').pick, 2);
      expect(VariantChoice.start(_sized, src: src, entry: _master, engine: OpenEngine.mpv, want: '1080').pick, 1, reason: 'a size you chose comes before it');
    });
  });

  group("a source with its own file per quality", () {
    final files = [(label: '4K', url: 'https://cdn.test/4k.mp4'), (label: '1080p', url: 'https://cdn.test/1080.mp4'), (label: '720p', url: 'https://cdn.test/720.mp4')];
    final rows = <(OpenEngine, String, int, bool)>[
      (OpenEngine.mpv, 'auto', 1, true),
      (OpenEngine.mpv, 'best', 0, true),
      (OpenEngine.media3, '720', 2, true),
      (OpenEngine.tv, 'auto', 1, true),
    ];
    for (final (engine, want, file, direct) in rows) {
      test('${engine.name}, preferred $want: file $file, played as it is', () {
        final e = VariantChoice.entry(_hls(url: files.first.url, qualities: files, hls: false), engine, want: want);
        expect(e.file, file);
        expect(e.url, files[file].url);
        expect(e.direct, direct);
        expect(e.files.map((f) => f.label), ['4K', '1080p', '720p']);
      });
    }
  });

  group('DASH: through the relay on mpv only', () {
    const mpd = 'https://cdn.test/film.mpd';
    for (final (engine, relay) in [(OpenEngine.mpv, true), (OpenEngine.media3, false), (OpenEngine.tv, false), (OpenEngine.media3OnMpv, false)]) {
      test(engine.name, () {
        final e = VariantChoice.entry(_hls(url: mpd, hls: false), engine, want: 'auto');
        expect(e.relayDash, relay);
        expect(e.direct, !relay);
      });
    }
    test('an HLS master is never direct', () {
      expect(VariantChoice.entry(_hls(), OpenEngine.media3, want: 'auto').direct, isFalse);
    });
  });

  group('Media3 hands a whole master to mpv', () {
    final rows = <(String, List<StreamVariant>, int)>[
      ('best', _sized, 1), // "Best there is": where mpv starts by itself
      ('auto', _sized, 1),
      ('720', _sized, 2), // a size you chose is kept
      ('2160', _sized, 0),
      ('auto', _unsized, 1),
    ];
    for (final (want, variants, pick) in rows) {
      test('preferred $want, ${variants.map((v) => v.label).join('/')}: $pick', () => expect(VariantChoice.handOver(variants, want: want), pick));
    }
  });

  group('a quality picked in the menu', () {
    test('a quality: its own address; Auto on mpv: the highest decodable, narrowed', () {
      final doubted = [_v2160.doubted(), _v1080, _v720];
      expect(VariantChoice.picked(2, doubted, src: _hls(), engine: OpenEngine.mpv), (url: _v720.url, direct: false));
      expect(VariantChoice.picked(null, doubted, src: _hls(), engine: OpenEngine.mpv), (url: _narrowed(_v1080), direct: false));
      expect(VariantChoice.picked(null, doubted, src: _hls(), engine: OpenEngine.media3), (url: _master, direct: false), reason: 'Media3 takes the whole master');
    });
    test('a plain file: played as it is; DASH on mpv goes through the relay', () {
      final files = [const StreamVariant(url: 'https://cdn.test/a.mp4', name: '1080p'), const StreamVariant(url: 'https://cdn.test/b.mpd', name: '720p')];
      final src = _hls(url: 'https://cdn.test/a.mp4', hls: false);
      expect(VariantChoice.picked(0, files, src: src, engine: OpenEngine.mpv).direct, isTrue);
      expect(VariantChoice.picked(1, files, src: src, engine: OpenEngine.mpv).direct, isFalse);
      expect(VariantChoice.picked(1, files, src: src, engine: OpenEngine.media3).direct, isTrue);
      expect(VariantChoice.picked(null, files, src: src, engine: OpenEngine.mpv).url, src.url);
    });
  });

  group('stepping down from a picture too big for the decoder', () {
    final rows = <(List<StreamVariant>, int?, int?, int?)>[
      (_sized, 0, null, 1), // 4K playing: 1080p
      (_sized, 1, null, null), // 1080p playing: nothing to step down to
      (_sized, null, 2160, 1), // Auto, a 4K picture refused
      (_sized, null, null, 1), // Auto, size not said
      ([_v2160], 0, null, null), // nothing smaller
      ([_v2160, const StreamVariant(url: 'x', width: 2560, height: 1440)], 0, null, 1), // nothing at or below 1080p: the next smaller
    ];
    for (final (variants, playing, failed, to) in rows) {
      test('${variants.map((v) => v.label).join('/')}, playing $playing, refused $failed → $to', () {
        expect(VariantChoice.stepDown(variants, playing, failedLines: failed), to);
      });
    }
  });

  group('the preferred quality', () {
    test('Automatic, or one quality: no preference', () {
      expect(VariantChoice.preferred(_sized, 'auto'), isNull);
      expect(VariantChoice.preferred([_v1080], 'best'), isNull);
    });
    test('a height: that, or the nearest below it, else the smallest', () {
      expect(VariantChoice.preferred(_sized, '1080'), 1);
      expect(VariantChoice.preferred(_sized, '1440'), 1);
      expect(VariantChoice.preferred(_sized, '480'), 2);
      expect(VariantChoice.preferred(_unsized, '1080'), isNull, reason: 'no sizes to go by');
    });
    test('Best: the tallest, else the highest bitrate', () {
      expect(VariantChoice.preferred(_sized, 'best'), 0);
      expect(VariantChoice.preferred(_unsized, 'best'), 1);
    });
  });
}
