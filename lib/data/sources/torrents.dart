import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:path_provider/path_provider.dart';
import 'package:torrserver_flutter/torrserver_flutter.dart';

import '../../core/platform/tizen_tv.dart';
import '../app_settings.dart';
import 'torrent_file_ask.dart';
import 'torrent_file_pick.dart';

export 'torrent_file_pick.dart' show EpisodeNotInTorrent;

class Torrents {
  static Future<TorrServerController>? _starting;
  static const _channel = MethodChannel('torrserver_flutter');
  static final _playing = <String>{};

  static bool get allowed => AppSettings.p2pStreaming.value;

  /// A Samsung TV starts no program of an app's own, so there the engine is a library in-process
  /// ([_samsungEngine]).
  static bool get supported =>
      !kIsWeb &&
      (TizenTv.isTv
          ? _samsungEngine != null
          : (Platform.isWindows || Platform.isAndroid || Platform.isMacOS || Platform.isLinux || (Platform.isIOS && _iosEngine)));

  static final String? _samsungEngine = TizenTv.isTv ? TizenTv.library('libtorrserver.so') : null;

  static bool _iosEngine = false;

  static Future<void> initialize() async {
    if (kIsWeb || !Platform.isIOS) return;
    try {
      _iosEngine = await _channel.invokeMethod<bool>('hasEngine') ?? false;
    } catch (_) {
      _iosEngine = false;
    }
  }

  /// On iOS the engine shares the app's own memory, and iOS ends an app that takes too much.
  static bool get _phone => Platform.isAndroid || Platform.isIOS;

  static bool get _tv => LinuxTv.isTv;

  static int get defaultMemory => _tv ? 128 : (_phone ? 256 : 1024);
  static List<int> get memoryChoices => _tv ? const [64, 128, 256, 512] : (_phone ? const [128, 256, 512, 1024] : const [512, 1024, 2048, 4096]);
  static int get memory => _chosen(AppSettings.torrentMemory.value, memoryChoices, defaultMemory);

  /// MB; never more than half the memory.
  static const defaultPreload = 4;
  static const preloadChoices = [4, 16, 32, 64];
  static int get preload => _chosen(AppSettings.torrentPreload.value, preloadChoices, defaultPreload).clamp(1, memory ~/ 2);

  static int get defaultConnections => _tv ? 100 : (_phone ? 150 : 300);
  static List<int> get connectionChoices => _tv ? const [50, 100, 150, 200] : (_phone ? const [50, 100, 150, 300] : const [100, 200, 300, 500]);
  static int get connections => _chosen(AppSettings.torrentConnections.value, connectionChoices, defaultConnections);

  static int _chosen(int saved, List<int> choices, int fallback) => choices.contains(saved) ? saved : fallback;

  static List<String> trackersIn(String text) => {
    for (final w in text.split(RegExp(r'[\s,]+')))
      if (RegExp(r'^(udp|https?|wss?)://[^\s/:]+(:\d+)?(/\S*)?$', caseSensitive: false).hasMatch(w)) w,
  }.toList();
  static List<String> get yourTrackers => trackersIn(AppSettings.torrentTrackers.value);

  @visibleForTesting
  static Map<String, Object> get debugEngineSettings => _fast;

  static Future<TorrServerController> _ready() => _starting ??= () async {
    final c = createTorrServerController(inProcessLibrary: _samsungEngine);
    final dir = await _dataDir();
    await _wipe(dir, keepPid: true); // whatever a crashed run left (keepPid: the old process's id stays, so it's killed)
    try {
      // (an LG TV: the engine's own page answers this TV only, not the network it is on)
      await c.start(dataDir: dir, extraArgs: _tv ? const ['-i', '127.0.0.1'] : null);
    } catch (_) {
      _starting = null;
      rethrow;
    }
    _controller = c;
    if (Platform.isWindows && c is TorrServerControllerSubprocess && c.pid != null) {
      try {
        await const MethodChannel('vyse/process').invokeMethod<bool>('adopt', c.pid);
      } catch (_) {}
      // and a hidden watcher, for the rare launcher whose own job keeps the one above from taking
      try {
        final dirPath = dir.path.replaceAll("'", "''");
        final w = await Process.start(
          'powershell.exe',
          [
            '-NoProfile',
            '-NonInteractive',
            '-WindowStyle',
            'Hidden',
            '-Command',
            ('Wait-Process -Id $pid -ErrorAction SilentlyContinue; '
                'Stop-Process -Id ${c.pid} -Force -ErrorAction SilentlyContinue; '
                'Start-Sleep -Milliseconds 500; '
                "Remove-Item -Recurse -Force -ErrorAction SilentlyContinue '$dirPath\\*'"),
          ],
        );
        // (a detached PowerShell quits at once; a normal child outlives VyseTV all the same)
        unawaited(w.stdout.drain<void>());
        unawaited(w.stderr.drain<void>());
      } catch (_) {}
    }
    try {
      _exit ??= AppLifecycleListener(
        onDetach: () => unawaited(shutdown()),
        onExitRequested: () async {
          await shutdown();
          return AppExitResponse.exit;
        },
      );
    } catch (_) {
    }
    // (an LG TV may end a program of an app that is not in front: looked at on the way back)
    if (Platform.isIOS || _tv) {
      try {
        _resume ??= AppLifecycleListener(onResume: () => unawaited(_checkAlive()));
      } catch (_) {}
    }
    try {
      final want = _fast;
      final s = await c.getSettings();
      await c.setSettings(TorrServerSettings.fromJson({...s.toJson(), ...want}));
      _applied = want;
    } catch (_) {}
    if (AppSettings.publicTrackers.value) unawaited(_loadTrackers());
    return c;
  }();

  static Map<String, Object>? _applied;

  /// Taking settings restarts the engine's torrent side and drops its torrents, so it only happens
  /// when [idle].
  static Future<void> _tune(TorrServerController c, {required bool idle}) async {
    final want = _fast;
    if (!idle || _applied == null || mapEquals(_applied, want)) return;
    try {
      final s = await c.getSettings();
      await c.setSettings(TorrServerSettings.fromJson({...s.toJson(), ...want}));
      _applied = want;
    } catch (_) {}
  }

  static Map<String, Object> get _fast => {
    'UseDisk': false,
    'RemoveCacheOnDrop': true,
    'CacheSize': memory << 20,
    'ReaderReadAHead': 95,
    'PreloadCache': 2,
    'ConnectionsLimit': connections,
    // IPv6 off: without working IPv6 the engine spends its slots on unreachable peers and stalls
    // (measured: 1.3-2.4 MB/s with stalls on, 4.1-4.8 MB/s off).
    'EnableIPv6': false,
    'RetrackersMode': AppSettings.publicTrackers.value ? 1 : 0,
    'ResponsiveMode': true,
    'ForceEncrypt': false,
    'DisableTCP': false,
    'DisableUTP': false,
    // iOS: asking the router for a port and looking for peers on the local network both need
    // a permission (and an entitlement a sideloaded app can't have), so neither is tried there
    'DisableUPNP': Platform.isIOS || _tv,
    'DisableDHT': false,
    'DisablePEX': false,
    'DisableUpload': !AppSettings.torrentUpload.value,
    'DownloadRateLimit': 0,
    'UploadRateLimit': 0,
    'EnableLPD': !Platform.isIOS && !_tv,
    'TorrentDisconnectTimeout': 120,
    'EnableDLNA': false,
    'EnableBonjour': false,
  };

  static List<String> _trackers = const [
    'udp://tracker.opentrackr.org:1337/announce',
    'udp://open.demonii.com:1337/announce',
    'udp://open.stealth.si:80/announce',
    'udp://tracker.torrent.eu.org:451/announce',
    'udp://exodus.desync.com:6969/announce',
    'udp://explodie.org:6969/announce',
    'udp://tracker.qu.ax:6969/announce',
    'udp://tracker.dler.org:6969/announce',
    'udp://tracker.theoks.net:6969/announce',
    'udp://opentracker.io:6969/announce',
    'udp://tracker-udp.gbitt.info:80/announce',
    'udp://p4p.arenabg.com:1337/announce',
    'udp://open.tracker.cl:1337/announce',
    'http://tracker.opentrackr.org:1337/announce',
    'udp://tracker.tiny-vps.com:6969/announce',
    'udp://tracker.cyberia.is:6969/announce',
  ];

  static Future<void> _loadTrackers() async {
    try {
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 6);
      final rq = await c.getUrl(Uri.parse('https://raw.githubusercontent.com/ngosang/trackerslist/master/trackers_best.txt'));
      final r = await rq.close().timeout(const Duration(seconds: 8));
      final text = await r.transform(const SystemEncoding().decoder).join();
      final list = [
        for (final l in const LineSplitter().convert(text))
          if (l.trim().contains('://')) l.trim(),
      ];
      if (list.length >= 5) _trackers = list;
      c.close();
    } catch (_) {}
  }

  static void warmUp() {
    if (supported && allowed) unawaited(_ready().then((_) {}, onError: (Object _) {}));
  }

  static final _prepared = <String>{};

  static final _downloading = <String>{};

  static Future<String> holdForDownload(String infoHash, int fileIndex, {List<String> trackers = const [], String? title}) async {
    if (!allowed) throw StateError('P2P streaming is off');
    final hash = infoHash.toLowerCase();
    final first = _downloading.add(hash) && _playing.isEmpty && _downloading.length == 1;
    final c = await _ready();
    await _tune(c, idle: first);
    await c.addTorrent(magnet: _magnet(hash, trackers, title), title: title);
    if (first && Platform.isAndroid) {
      unawaited(_channel.invokeMethod<void>('startForegroundService').catchError((Object _) {}));
    }
    return c.streamUrl(hash, fileIndex: fileIndex).toString();
  }

  static Future<void> downloadDone(String infoHash) async {
    final hash = infoHash.toLowerCase();
    if (!_downloading.remove(hash)) return;
    if (_playing.contains(hash)) return;
    _prepared.remove(hash);
    await _remove(hash);
    if (_playing.isEmpty && _downloading.isEmpty && Platform.isAndroid) {
      unawaited(_channel.invokeMethod<void>('stopForegroundService').catchError((Object _) {}));
    }
  }

  static Future<({String path, int length})?> fileOf(String infoHash, int fileIndex) async {
    final c = await _starting;
    if (c == null) return null;
    try {
      final f = (await c.getTorrent(infoHash.toLowerCase())).fileStats.where((f) => f.id == fileIndex).firstOrNull;
      return f == null ? null : (path: f.path, length: f.length);
    } catch (_) {
      return null;
    }
  }

  static void prepare(String infoHash, {List<String> trackers = const [], String? title}) {
    final hash = infoHash.toLowerCase();
    if (!supported || !allowed || !_prepared.add(hash)) return;
    unawaited(() async {
      try {
        final c = await _ready();
        await _tune(c, idle: _playing.isEmpty && _downloading.isEmpty);
        await c.addTorrent(magnet: _magnet(hash, trackers, title), title: title);
      } catch (_) {
        _prepared.remove(hash);
      }
    }());
  }

  static String magnet(String hash, {List<String> trackers = const [], String? title}) => _magnet(hash, trackers, title);

  static String _magnet(String hash, List<String> trackers, String? title) {
    final m = StringBuffer('magnet:?xt=urn:btih:$hash');
    if (title != null) m.write('&dn=${Uri.encodeQueryComponent(title)}');
    for (final t in {...trackers, ...yourTrackers, if (AppSettings.publicTrackers.value) ..._trackers}) {
      m.write('&tr=${Uri.encodeQueryComponent(t)}');
    }
    return m.toString();
  }

  static Future<String> open(
    String infoHash, {
    int? fileIdx,
    String? filename,
    List<String> trackers = const [],
    String? title,
    int? season,
    int? episode,
    String? episodeTitle,
    AskTorrentFile? ask,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    if (!allowed) throw StateError('P2P streaming is off');
    final hash = infoHash.toLowerCase();
    // claimed at once, before anything waits: the sources list closing (and letting go of the
    // torrents it only prepared) mustn't take this one
    final first = _playing.add(hash) && _playing.length == 1;
    final c = await _ready();
    await _tune(c, idle: first && _downloading.isEmpty);
    // re-added if it was let go meanwhile (adding one already there just returns it)
    await c.addTorrent(magnet: _magnet(hash, trackers, title), title: title);
    if (first && Platform.isAndroid) {
      unawaited(_channel.invokeMethod<void>('startForegroundService').catchError((Object _) {}));
    }
    final until = DateTime.now().add(timeout);
    var files = const <TorrentFileStat>[];
    while (files.isEmpty) {
      if (DateTime.now().isAfter(until)) throw TimeoutException('No peers answered');
      try {
        files = (await c.getTorrent(hash)).fileStats;
      } catch (_) {}
      if (files.isEmpty) await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    final pick = ask != null
        ? await chooseTorrentFile<TorrentFileStat>(files, pathOf: (f) => f.path, sizeOf: (f) => f.length, ask: ask)
        : pickTorrentFile<TorrentFileStat>(
            files,
            pathOf: (f) => f.path,
            sizeOf: (f) => f.length,
            idOf: (f) => f.id,
            filename: filename,
            fileIdx: fileIdx,
            season: season,
            episode: episode,
            episodeTitle: episodeTitle,
            torrentName: title,
          );
    final url = c.streamUrl(hash, fileIndex: pick.id, name: pick.path).toString();
    await _warm(url, pick.length);
    return url;
  }

  static const _tail = 6 << 20;

  /// A player reads the start, then the end (MKV index, MP4 moov), and gives up on a stream left
  /// waiting too long on them.
  static Future<void> _warm(String url, int length) async {
    final client = HttpClient();
    Future<void> read(int from, int to) async {
      final rq = await client.getUrl(Uri.parse(url));
      rq.headers.set(HttpHeaders.rangeHeader, 'bytes=$from-$to');
      await (await rq.close()).drain<void>();
    }

    final head = preload << 20;
    try {
      await Future.wait([
        read(0, (length < head ? length : head) - 1),
        if (length > head + _tail) read(length - _tail, length - 1),
      ]).timeout(const Duration(seconds: 90));
    } catch (_) {
    } finally {
      client.close(force: true);
    }
  }

  static Future<List<({String path, String url})>> subtitleFiles(String infoHash) async {
    final c = await _starting;
    if (c == null) return const [];
    final hash = infoHash.toLowerCase();
    try {
      final files = (await c.getTorrent(hash)).fileStats;
      return [
        for (final f in files)
          if (RegExp(r'\.(srt|ass|ssa|vtt)$', caseSensitive: false).hasMatch(f.path)) (path: f.path, url: c.streamUrl(hash, fileIndex: f.id, name: f.path).toString()),
      ];
    } catch (_) {
      return const [];
    }
  }

  static Future<TorrentInfo?> stats(String infoHash) async {
    final c = await _starting;
    if (c == null) return null;
    try {
      return await c.getTorrent(infoHash.toLowerCase());
    } catch (_) {
      return null;
    }
  }

  static Future<void> release(String infoHash) async {
    final hash = infoHash.toLowerCase();
    _prepared.remove(hash);
    _playing.remove(hash);
    if (_downloading.contains(hash)) return;
    await _remove(hash);
    if (_playing.isEmpty && Platform.isAndroid) {
      unawaited(_channel.invokeMethod<void>('stopForegroundService').catchError((Object _) {}));
    }
  }

  static Future<void> forgetPrepared() async {
    final left = _prepared.where((h) => !_playing.contains(h) && !_downloading.contains(h)).toList();
    _prepared.removeAll(left);
    for (final h in left) {
      await _remove(h);
    }
  }

  static Future<void> _remove(String hash) async {
    final c = _controller;
    if (c == null) return;
    try {
      await c.removeTorrent(hash);
    } catch (_) {}
  }

  static TorrServerController? _controller;
  static AppLifecycleListener? _exit;
  static AppLifecycleListener? _resume;

  /// iOS can take the in-app engine's sockets in the background: an engine that no longer answers
  /// is dropped.
  static Future<void> _checkAlive() async {
    final c = _controller;
    if (c == null) return;
    try {
      await c.echo().timeout(const Duration(seconds: 3));
    } catch (_) {
      if (!identical(_controller, c)) return;
      _controller = null;
      _starting = null;
      _playing.clear();
      _prepared.clear();
      _downloading.clear();
      try {
        await c.stop();
      } catch (_) {}
    }
  }

  static Future<void> shutdown() async {
    final c = _controller;
    _controller = null;
    _starting = null;
    _playing.clear();
    _prepared.clear();
    _downloading.clear();
    if (c != null) {
      try {
        await c.stop();
      } catch (_) {}
    }
    try {
      await _wipe(await _dataDir(), keepPid: false);
    } catch (_) {}
  }

  static Future<Directory> _dataDir() async {
    try {
      return Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}torrserver_data');
    } catch (_) {
      return Directory('${Directory.systemTemp.path}${Platform.pathSeparator}vyse_torrserver');
    }
  }

  static Future<void> _wipe(Directory dir, {required bool keepPid}) async {
    if (!await dir.exists()) return;
    await for (final e in dir.list()) {
      if (keepPid && e.path.endsWith('torrserver.pid')) continue;
      try {
        await e.delete(recursive: true);
      } catch (_) {
        // still held by a process on its way out
      }
    }
  }
}
