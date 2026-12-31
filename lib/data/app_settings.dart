import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/platform/platform_detector.dart' show PlatformDetector;
import 'account/account_sync.dart' show SyncSource;
import 'profiles/profile_stores.dart';

class AppTheme {
  const AppTheme(this.id, this.name, this.blurb, this.color, {this.glow = true, this.solidColor, this.solidBlurb});
  final String id;
  final String name;
  final String blurb;
  final Color color;
  final bool glow;

  final Color? solidColor;
  final String? solidBlurb;

  Color get swatch => AppSettings.solidStyle ? (solidColor ?? color) : color;
  String get about => AppSettings.solidStyle ? (solidBlurb ?? blurb) : blurb;
}

const appThemes = [
  AppTheme('vyse', 'Bijou', 'Amber light, violet haze', Color(0xFFFFA53A), glow: false, solidColor: Color(0xFFF1F1F1), solidBlurb: 'Your system colours, or monochrome like the logo'),
  AppTheme('crimson', 'Crimson', 'Low red glow, like a cinema', Color(0xFFE5383B)),
  AppTheme('abyss', 'Abyss', 'Deep navy, blue haze', Color(0xFF3B82F6)),
  AppTheme('amber', 'Amber', 'Warm gold undertones', Color(0xFFF59E0B)),
  AppTheme('bloom', 'Bloom', 'Dark rose, soft pink light', Color(0xFFEC4899)),
  AppTheme('canopy', 'Canopy', 'Emerald mist', Color(0xFF10B981)),
  AppTheme('glacier', 'Glacier', 'Steel blue, cyan frost', Color(0xFF06B6D4)),
  AppTheme('violet', 'Violet', 'Purple dusk', Color(0xFF8B5CF6)),
];

/// Declared by the setting, never inferred from its key.
enum SettingScope {
  synced,

  /// Travels on the account itself, not with the settings; a new profile doesn't start with it.
  identity,

  device,
}

class Setting<T> extends ValueNotifier<T> {
  Setting(this.key, this.fallback, {this.keepOnReset = false}) : scope = SettingScope.synced, super(fallback);

  Setting.device(this.key, this.fallback) : scope = SettingScope.device, keepOnReset = false, super(fallback);

  Setting.identity(this.key, this.fallback) : scope = SettingScope.identity, keepOnReset = true, super(fallback);

  /// Never change one: values saved under the old key would be lost.
  final String key;
  final T fallback;
  final SettingScope scope;

  final bool keepOnReset;

  void set(T v) {
    value = v;
    AppSettings._save(key, v);
  }
}

class AppSettings {
  static SharedPreferences? _prefs;

  static final displayName = Setting<String>.identity('profile.name', 'Guest');
  static final avatarUrl = Setting<String?>.identity('profile.avatar', null);
  static final avatarLabel = Setting<String?>.identity('profile.avatarLabel', null);

  static final themeId = Setting<String>('look.theme', 'vyse');
  static AppTheme get theme => appThemes.firstWhere((t) => t.id == themeId.value, orElse: () => appThemes.first);

  /// 'dark', 'light' or 'system'; a TV is always dark.
  static final themeMode = Setting<String>('look.mode', 'dark');

  /// 'glow' or 'solid'.
  static final themeStyle = Setting<String>('look.style', 'glow');
  static bool get solidStyle => themeStyle.value == 'solid';

  /// 'slide' or 'more'.
  static final phoneNav = Setting<String>('look.phoneNav', 'slide');

  /// Percent.
  static final uiScale = Setting<int>.device('device.scale', 100);

  /// Comma-separated section ids ('' = default order) and hidden ones; read through NavLayout.
  static final navOrder = Setting<String>('look.navOrder', '');
  static final navOff = Setting<String>('look.navOff', '');

  /// 'classic', 'posters', 'backdrops' or 'mixed'; [homeCardSize]: 'smaller', 'standard' or 'larger'.
  static final homeCards = Setting<String>('look.home.cards', 'classic');
  static final homeCardSize = Setting<String>('look.home.size', 'standard');
  static final homeHero = Setting<bool>('look.home.hero', true);
  static final homeCategories = Setting<bool>('look.home.categories', true);
  static final homeLogos = Setting<bool>('look.home.logos', true);
  static final homeAddonRows = Setting<bool>('look.home.addonRows', true);
  static final homePluginRows = Setting<bool>('look.home.pluginRows', true);

  static final homeNames = Setting<bool>('look.home.names', defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  static final franchise = Setting<bool>('look.franchise', true);

  /// [seasonLayouts]: JSON map of TMDB show id to episode group id, '' for TMDB's own.
  static final preferSeasonGroups = Setting<bool>('look.seasonGroups', true);
  static final seasonLayouts = Setting<String>('look.seasonLayouts', '{}');

  /// 'browse', 'everywhere' or 'show'; read through Unreleased.
  static final unreleased = Setting<String>('look.unreleased', 'browse');

  static final myListGrid = Setting<bool>('list.grid', true);
  static final myListSort = Setting<int>('list.sort', 0);

  static final animeAdult = Setting<bool>('anime.adult', false);

  /// The Anime tab's view: 'browse' or 'seasonal' (anything else reads as Browse).
  static final animeView = Setting<String>('anime.view', 'browse');

  // Links can hold debrid keys, so they travel only to your own account.
  static final addons = Setting<String>('addons.list', '[]', keepOnReset: true);
  static final showAdultHomeCatalogs = Setting<bool>('addons.adultHome', true);

  static final autoNext = Setting<bool>('play.autoNext', true);
  static final autoplayBest = Setting<bool>('play.autoplayBest', false);
  // [autoplayOrder]: steps as JSON, '' for the built-in order.
  static final autoplayOrder = Setting<String>('play.autoplayOrder', '');
  static final autoplayRest = Setting<bool>('play.autoplayRest', true);
  static final hideCamStreams = Setting<bool>('play.hideCam', false);
  static final autoSourceSwap = Setting<bool>('play.autoSourceSwap', true);
  static final reportedBadStreams = Setting<String>('play.badStreams', '[]');
  static final autoSubtitles = Setting<bool>('play.autoSubs', true);
  static bool get subtitlesEnabled {
    if (!autoSubtitles.value) return false;
    final lang = subtitleLanguage.value.trim().toLowerCase();
    return lang.isNotEmpty && lang != 'off' && lang != 'none';
  }
  static final avoidSoftwareAv1 = Setting<bool>('play.avoidSoftAv1', true);
  static final seekSeconds = Setting<int>('play.seek', 10);

  /// 'auto', 'best', or a height ('2160', '1080', ...: that or the nearest below).
  static final preferredQuality = Setting<String>('play.quality', 'best');

  /// Seconds (5 to 60).
  static final autoNextSeconds = Setting<int>('play.autoNextSeconds', 10);

  /// How far into a film or an episode, in percent, it counts as watched (Settings > Playback >
  /// Episodes): it leaves Continue watching, gets its tick, and Play moves on to the next episode.
  /// One of [watchedAtChoices]; 95, VyseTV's own point, unless changed.
  static final watchedAt = Setting<int>('play.watchedAt', 95);
  static const watchedAtChoices = [70, 75, 80, 85, 90, 95];

  /// Language name ('English'), or '' for the video's own default.
  static final audioLanguage = Setting<String>('play.audioLang', '');

  static final audioServers = Setting<bool>('play.audioServers', true);

  /// '' for the platform default folder.
  static final downloadFolder = Setting<String>.device('device.downloadFolder', '');

  static final smoothMotion = Setting<bool>.device('device.smoothMotion', true);

  /// Percent (50 to 200).
  static final videoBrightness = Setting<int>.device('device.brightness', 100);

  static final contentWarning = Setting<bool>('look.contentWarning', true);

  static final lastSources = Setting<String>.device('device.lastSources', '{}');
  // SegmentKind names, comma-separated.
  static final skipButtonsOff = Setting<String>('play.skipOff', '');
  // P2P (torrent) sources: off until you allow them, since peers can see your IP address
  static final p2pStreaming = Setting<bool>('play.p2p', false);

  static final trackAniList = Setting<bool>('trackers.anilist', true);
  static final trackRewatches = Setting<bool>('trackers.rewatches', false);
  static final simklScrobble = Setting<bool>('trackers.simkl', true);
  static final simklList = Setting<bool>('trackers.simkl.list', true);
  // Removals here clear that title's whole watch history on Simkl, so this is opt-in.
  static final simklHistory = Setting<bool>('trackers.simkl.history', false);
  static final traktScrobble = Setting<bool>('trackers.trakt', true);
  static final traktList = Setting<bool>('trackers.trakt.list', true);
  // Removals here only take off plays this app sent.
  static final traktHistory = Setting<bool>('trackers.trakt.history', false);

  static final subtitleLanguage = Setting<String>('subs.lang', 'English');
  static final autoSyncSubtitles = Setting<bool>('subs.autoSync', true);
  static final subtitleSyncMemory = Setting<String>.device('device.subs.syncMemory', '{}');
  // (on a TV, read from across the room, they start larger; a size the user chose is kept)
  static final subtitleSize = Setting<int>('subs.size', PlatformDetector.isTV() ? 44 : 28);
  static final subtitleColor = Setting<int>('subs.color', 0xFFFFFFFF);
  static final subtitleBackground = Setting<int>('subs.bg', 75);
  // How mpv/libass draws them (Settings > Subtitles). Tenths are stored as ints (25 = 2.5).
  static final subtitleFont = Setting<String>('subs.font', ''); // '' = Go Noto, bundled
  static final subtitleBold = Setting<bool>('subs.bold', true);
  static final subtitleItalic = Setting<bool>('subs.italic', false);
  static final subtitleBackColor = Setting<int>('subs.bgColor', 0xFF000000); // the box, its opacity is subs.bg
  static final subtitleOutline = Setting<int>('subs.outline', 25);
  static final subtitleOutlineColor = Setting<int>('subs.outlineColor', 0xFF000000);
  static final subtitleShadow = Setting<int>('subs.shadow', 10);
  static final subtitleShadowColor = Setting<int>('subs.shadowColor', 0xA0000000);
  static final subtitleBlur = Setting<int>('subs.blur', 0);
  static final subtitleSpacing = Setting<int>('subs.spacing', 0);
  static final subtitleTop = Setting<bool>('subs.top', false);
  static final subtitleLift = Setting<int>('subs.lift', 0); // % of the height from its edge
  static final subtitleOnPicture = Setting<bool>('subs.onPicture', false); // never in the black bars
  static final subtitleAss = Setting<String>('subs.ass', 'scale'); // styled subs: scale, force, strip

  static final audioDelayMs = Setting<int>.device('device.audioDelay', 0); // lip-sync, + = audio later
  // Atmos only reaches the TV via passthrough, so it starts on for Android TV; both engines decode
  // whatever the TV's sound output says it doesn't take.
  static bool get passthroughStartsOn => defaultTargetPlatform == TargetPlatform.android && PlatformDetector.isTV();
  static final audioPassthrough = Setting<bool>.device('device.passthrough', passthroughStartsOn);
  static final audioChannels = Setting<String>.device('device.channels', 'original'); // original, surround51, stereo
  static final hdrOutput = Setting<bool>.device('device.hdr', true);
  static final matchRefreshRate = Setting<bool>.device('device.matchRefresh', false);
  // '' (not chosen: Media3), 'media3' or 'mpv'.
  static final playerEngine = Setting<String>.device('device.engine', '');
  static final mpvHandOver = Setting<bool>.device('device.handOver', true);
  static final tvConverter = Setting<bool>.device('device.tvConverter', true);
  // 'auto' (hardware, FFmpeg fallback up to 1080p), 'hardware' or 'software'.
  static final videoDecoding = Setting<String>.device('device.videoDecoding', 'auto');
  // '' (not chosen: on for an Android TV), 'on' or 'off'.
  static final leanMotion = Setting<String>.device('device.lean', '');
  static final frameTiming = Setting<bool>.device('device.frameTiming', false);
  // '', 'skia' or 'impeller'. Read natively before the engine starts, so it applies at the next start.
  static final renderer = Setting<String>.device('device.renderer', '');
  // 'fit', 'fill' or 'stretch'.
  static final pictureShape = Setting<String>.device('device.shape', 'fit');
  static final playSideways = Setting<bool>.device('device.playSideways', true);
  static final autoPip = Setting<bool>.device('device.autoPip', true);
  static final preferExternalPlayer = Setting<bool>.device('device.externalPlayer', false);
  static final externalPlayerName = Setting<String>.device('device.externalPlayerName', '');
  static final volumeLevelling = Setting<bool>('play.levelling', false);
  static final upscaler = Setting<String>('play.upscaler', 'none');
  static final ambientLight = Setting<bool>('play.ambient', false);

  static final debridProvider = Setting<String>.device('device.debrid.provider', '');
  static final debridOn = Setting<bool>.device('device.debrid.on', true);

  static final updateAuto = Setting<bool>.device('device.update.auto', true);
  static final updateSkipped = Setting<String>.device('device.update.skipped', '');

  // ms since epoch.
  static final addonsRefreshed = Setting<int>.device('device.addons.refreshed', 0);
  static final addonsAutoUpdate = Setting<bool>('addons.autoUpdate', true);
  static final syncDebridKeys = Setting<bool>('sync.debridKeys', false);
  static final hideSpoilers = Setting<bool>('look.hideSpoilers', false);
  static final hideCopyAndDownload = Setting<bool>('play.hideCopyDownload', false);
  static final disableTorrentDebrid = Setting<bool>('play.disableTorrents', false);

  // Memory and preload in MB, 0 meaning the device default; trackers one per line.
  static final torrentMemory = Setting<int>.device('device.torrent.memory', 0);
  static final torrentPreload = Setting<int>.device('device.torrent.preload', 0);
  static final torrentConnections = Setting<int>.device('device.torrent.connections', 0);
  static final torrentUpload = Setting<bool>.device('device.torrent.upload', true);
  static final torrentTrackers = Setting<String>('play.trackers', '');
  static final publicTrackers = Setting<bool>('play.publicTrackers', true);

  // '' (off), 'cloudflare', 'google', 'quad9' or 'custom' ([dnsUrl]).
  static final dns = Setting<String>.device('device.dns', '');
  static final dnsUrl = Setting<String>.device('device.dns.url', '');

  static final discord = Setting<bool>.device('device.discord', true);
  static final discordTitles = Setting<bool>.device('device.discord.titles', true);

  static final gamepad = Setting<bool>.device('device.gamepad', true);

  static final usageCount = Setting<bool>.device('device.usageCount', true);

  static List<Setting<Object?>> get _all => [
        displayName, avatarUrl, avatarLabel, themeId, themeMode, themeStyle, phoneNav, uiScale, navOrder, navOff,
        homeCards, homeCardSize, homeHero, homeCategories, homeLogos, homeNames, homeAddonRows, homePluginRows, franchise, preferSeasonGroups, seasonLayouts, unreleased,
        addons, showAdultHomeCatalogs, autoNext, autoplayBest, autoplayOrder, autoplayRest, hideCamStreams, autoSourceSwap, reportedBadStreams, autoSubtitles, avoidSoftwareAv1, seekSeconds, skipButtonsOff, p2pStreaming, trackAniList, trackRewatches, simklScrobble, simklList, simklHistory,
        traktScrobble, traktList, traktHistory,
        subtitleLanguage, autoSyncSubtitles, subtitleSyncMemory, subtitleSize, subtitleColor,
        subtitleBackground, subtitleFont, subtitleBold, subtitleItalic, subtitleBackColor, subtitleOutline, subtitleOutlineColor,
        subtitleShadow, subtitleShadowColor, subtitleBlur, subtitleSpacing, subtitleTop, subtitleLift, subtitleOnPicture, subtitleAss,
        audioDelayMs, audioPassthrough, audioChannels, hdrOutput, matchRefreshRate, playerEngine, mpvHandOver, tvConverter, videoDecoding, leanMotion, frameTiming, renderer, pictureShape, playSideways, autoPip, preferExternalPlayer, externalPlayerName, volumeLevelling,
        upscaler, ambientLight, debridProvider, debridOn, syncDebridKeys, addonsAutoUpdate, updateAuto, updateSkipped, addonsRefreshed,
        hideSpoilers, hideCopyAndDownload, disableTorrentDebrid,
        torrentMemory, torrentPreload, torrentConnections, torrentUpload, torrentTrackers, publicTrackers, myListGrid, myListSort, animeAdult, animeView,
        dns, dnsUrl, discord, discordTitles, gamepad, usageCount,
        preferredQuality, autoNextSeconds, watchedAt, audioLanguage, audioServers, downloadFolder, smoothMotion, videoBrightness, contentWarning, lastSources,
      ];

  static Future<void> initialize() async {
    final p = _prefs = await SharedPreferences.getInstance();
    for (final s in _all) {
      final v = p.get(s.key);
      if (v != null && (s.fallback == null || v.runtimeType == s.fallback.runtimeType)) s.value = v;
    }
  }

  static void reload() {
    final p = _prefs;
    if (p == null) return;
    for (final s in _all) {
      final v = p.get(s.key);
      s.value = v != null && (s.fallback == null || v.runtimeType == s.fallback.runtimeType) ? v : s.fallback;
    }
  }

  static List<Setting<Object?>> get all => List.unmodifiable(_all);

  static Set<String> get preferenceKeys => {for (final s in _all) if (s.scope == SettingScope.synced) s.key};

  /// Reloaded on a profile switch right after the account, so account-bound settings land on the new profile.
  static final store = ProfileStore(
    name: 'settings',
    keys: {for (final s in _all) if (s.scope != SettingScope.device) s.key},
    load: initialize,
    loadAt: StoreLoad.first,
    reload: () async => reload(),
    reloadOrder: 1,
    sync: SyncSource(
      kind: 'settings',
      snapshot: syncSnapshot,
      apply: syncApply,
      changes: anySynced,
      remoteWinsFirst: true,
    ),
  );

  static void _save(String key, Object? v) {
    final p = _prefs;
    if (p == null) return;
    switch (v) {
      case null:
        p.remove(key);
      case bool b:
        p.setBool(key, b);
      case int i:
        p.setInt(key, i);
      case String s:
        p.setString(key, s);
    }
  }

  static List<Setting<Object?>> get synced => _all.where((s) => s.scope == SettingScope.synced).toList();
  static final Listenable anySynced = Listenable.merge(synced);

  static Future<Map<String, Map<String, dynamic>>> syncSnapshot() async => {for (final s in synced) s.key: {'v': s.value}};

  static Future<void> syncApply(String key, Map<String, dynamic>? data) async {
    if (data == null) return;
    final s = synced.where((x) => x.key == key).firstOrNull;
    if (s == null) return;
    var v = data['v'];
    if (v is double && s.fallback is int) v = v.toInt();
    try {
      s.set(v);
    } catch (_) {
      // wrong type from an older build: keep ours
    }
  }

  static void resetPreferences() {
    for (final s in _all) {
      if (s.keepOnReset) continue;
      s.set(s.fallback);
    }
  }
}
