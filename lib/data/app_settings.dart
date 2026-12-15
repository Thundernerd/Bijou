import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/platform/platform_detector.dart' show PlatformDetector;
import 'account/account_sync.dart' show SyncSource;
import 'profiles/profile_stores.dart';

/// One look for the app: the accent shown on the Appearance cards and the ambient glow the shell
/// lays over every page. [glow] null keeps each page's own haze untouched.
class AppTheme {
  const AppTheme(this.id, this.name, this.blurb, this.color, {this.glow = true, this.solidColor, this.solidBlurb});
  final String id;
  final String name;
  final String blurb;
  final Color color;
  final bool glow;

  /// In the Solid style ([AppSettings.themeStyle]): its own colour and words, where they differ.
  final Color? solidColor;
  final String? solidBlurb;

  /// Its colour and words in the style picked.
  Color get swatch => AppSettings.solidStyle ? (solidColor ?? color) : color;
  String get about => AppSettings.solidStyle ? (solidBlurb ?? blurb) : blurb;
}

const appThemes = [
  // VyseTV's own: amber on deep navy, a violet haze. In the Solid style: your system's colours
  // (Material You), or monochrome like the logo, and on a TV the logo's white on dark.
  AppTheme('vyse', 'Bijou', 'Amber light, violet haze', Color(0xFFFFA53A), glow: false, solidColor: Color(0xFFF1F1F1), solidBlurb: 'Your system colours, or monochrome like the logo'),
  AppTheme('crimson', 'Crimson', 'Low red glow, like a cinema', Color(0xFFE5383B)),
  AppTheme('abyss', 'Abyss', 'Deep navy, blue haze', Color(0xFF3B82F6)),
  AppTheme('amber', 'Amber', 'Warm gold undertones', Color(0xFFF59E0B)),
  AppTheme('bloom', 'Bloom', 'Dark rose, soft pink light', Color(0xFFEC4899)),
  AppTheme('canopy', 'Canopy', 'Emerald mist', Color(0xFF10B981)),
  AppTheme('glacier', 'Glacier', 'Steel blue, cyan frost', Color(0xFF06B6D4)),
  AppTheme('violet', 'Violet', 'Purple dusk', Color(0xFF8B5CF6)),
];

/// Where a [Setting] belongs: what is set aside with a profile, what syncs, what stays with
/// the device. Declared by the setting; never read from its key.
enum SettingScope {
  /// The profile's own, and synced with its account and the devices nearby.
  synced,

  /// The profile's name and picture: its own, but they travel on the account itself rather than
  /// with the settings, and a new profile doesn't start with them.
  identity,

  /// This device's (its screen, speakers, folders): every profile's, and never synced.
  device,
}

/// A saved preference you can listen to.
class Setting<T> extends ValueNotifier<T> {
  Setting(this.key, this.fallback, {this.keepOnReset = false}) : scope = SettingScope.synced, super(fallback);

  /// This device's: never set aside with a profile, never synced.
  Setting.device(this.key, this.fallback) : scope = SettingScope.device, keepOnReset = false, super(fallback);

  /// The profile's name and picture (see [SettingScope.identity]). Kept by a reset.
  Setting.identity(this.key, this.fallback) : scope = SettingScope.identity, keepOnReset = true, super(fallback);

  /// The name it is saved under. Never change one: what is saved under it would be lost.
  final String key;
  final T fallback;
  final SettingScope scope;

  /// Left as it is by "Reset preferences" (yours rather than a preference).
  final bool keepOnReset;

  void set(T v) {
    value = v;
    AppSettings._save(key, v);
  }
}

/// Everything on the Profile page, kept on this device until accounts land.
class AppSettings {
  static SharedPreferences? _prefs;

  // Profile
  static final displayName = Setting<String>.identity('profile.name', 'Guest');
  static final avatarUrl = Setting<String?>.identity('profile.avatar', null);
  static final avatarLabel = Setting<String?>.identity('profile.avatarLabel', null);

  // Appearance
  static final themeId = Setting<String>('look.theme', 'vyse');
  static AppTheme get theme => appThemes.firstWhere((t) => t.id == themeId.value, orElse: () => appThemes.first);

  /// Dark (the default), light, or as the system is: 'dark', 'light' or 'system'. A TV is always
  /// dark.
  static final themeMode = Setting<String>('look.mode', 'dark');

  /// How a theme colours the app: 'glow' (VyseTV's own: deep navy, the theme's colour in the
  /// accents and as a light glowing behind the pages) or 'solid' (the whole app in the theme's
  /// colours, Material You's tones, no glow).
  static final themeStyle = Setting<String>('look.style', 'glow');
  static bool get solidStyle => themeStyle.value == 'solid';

  /// A phone's navbar: 'slide' (every section in a bar that slides sideways) or 'more' (the
  /// first few, and the rest behind More).
  static final phoneNav = Setting<String>('look.phoneNav', 'slide');

  /// The size of the whole interface, in percent of its own (Settings > Appearance > Interface
  /// size): a zoom, for a screen where everything is too small or too big.
  static final uiScale = Setting<int>.device('device.scale', 100);

  /// The navbar: section ids in your order ('' = the default order) and the ones you hid, both
  /// comma-separated. Read and written through NavLayout (core/nav_sections.dart).
  static final navOrder = Setting<String>('look.navOrder', '');
  static final navOff = Setting<String>('look.navOff', '');

  /// Home (Settings > Appearance > Home). Read through HomeLook (screens/home/home_look.dart).
  /// The cards of its rows: 'classic', 'posters', 'backdrops' or 'mixed'; and their size:
  /// 'smaller', 'standard' or 'larger'.
  static final homeCards = Setting<String>('look.home.cards', 'classic');
  static final homeCardSize = Setting<String>('look.home.size', 'standard');
  // the slideshow at the top; the genre and collection cards
  static final homeHero = Setting<bool>('look.home.hero', true);
  static final homeCategories = Setting<bool>('look.home.categories', true);
  // backdrop cards show the title's logo art (true) or its name; posters their name below
  static final homeLogos = Setting<bool>('look.home.logos', true);
  // (on by default on a phone or tablet, which has no pointer to bring a poster's name up:
  // the user's ask, 2026-12-10, titles under posters everywhere)
  /// Settings > Appearance > Home: your Stremio addons' catalogs as rows on Home, and your
  /// plugin repositories' (the user's ask, 2026-12-11: Home with them "feels ugly"). Off: Home
  /// leaves them out; they're still in Discover.
  static final homeAddonRows = Setting<bool>('look.home.addonRows', true);
  static final homePluginRows = Setting<bool>('look.home.pluginRows', true);

  static final homeNames = Setting<bool>('look.home.names', defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  /// A film's page lists every film of its series in release order, in a Franchise tab of its
  /// own (Settings > Appearance). Off: no Franchise tab.
  static final franchise = Setting<bool>('look.franchise', true);

  /// A show's episodes split as its "Seasons" group on TMDB has them, where it has one, and the
  /// split picked by hand for a show (a JSON map of its TMDB id to the group's, '' for TMDB's
  /// own): data/catalog/season_layouts.dart.
  static final preferSeasonGroups = Setting<bool>('look.seasonGroups', true);
  static final seasonLayouts = Setting<String>('look.seasonLayouts', '{}');

  /// Where titles not out yet show (Settings > Appearance > Unreleased titles): 'browse' (not on
  /// Home, Discover or catalog rows, but Search finds them), 'everywhere' (not in Search
  /// either) or 'show' (everything). Read through Unreleased (data/catalog/unreleased.dart).
  static final unreleased = Setting<String>('look.unreleased', 'browse');

  // My List page
  static final myListGrid = Setting<bool>('list.grid', true);
  static final myListSort = Setting<int>('list.sort', 0);

  // Anime: adult titles may show (turned on in the filters, after saying you're 18 or older)
  static final animeAdult = Setting<bool>('anime.adult', false);

  // Stremio addons you installed (JSON list; their links can hold your debrid keys, so they
  // travel only to your own account)
  static final addons = Setting<String>('addons.list', '[]', keepOnReset: true);
  static final showAdultHomeCatalogs = Setting<bool>('addons.adultHome', true);

  // Playback
  static final autoNext = Setting<bool>('play.autoNext', true);
  static final autoplayBest = Setting<bool>('play.autoplayBest', false);
  // Your own order for it (AutoplayOrder): its steps as JSON, '' for the built-in order; and
  // whether something outside your steps may play when none of them has a source
  static final autoplayOrder = Setting<String>('play.autoplayOrder', '');
  static final autoplayRest = Setting<bool>('play.autoplayRest', true);
  static final hideCamStreams = Setting<bool>('play.hideCam', false);
  static final autoSourceSwap = Setting<bool>('play.autoSourceSwap', true);
  static final reportedBadStreams = Setting<String>('play.badStreams', '[]');
  static final autoSubtitles = Setting<bool>('play.autoSubs', true);
  /// Whether subtitles should start automatically (off when Auto-enable is off or Default language is Off/None).
  static bool get subtitlesEnabled {
    if (!autoSubtitles.value) return false;
    final lang = subtitleLanguage.value.trim().toLowerCase();
    return lang.isNotEmpty && lang != 'off' && lang != 'none';
  }
  static final avoidSoftwareAv1 = Setting<bool>('play.avoidSoftAv1', true);
  static final seekSeconds = Setting<int>('play.seek', 10);

  /// The quality a link starts on when it comes in several (Settings > Playback > Quality):
  /// 'auto' (as each source plays best: most start on 1080p), 'best' (the
  /// highest there is), or a height: '2160', '1080', '720', '480' (that, or the nearest below).
  /// 'best' unless chosen otherwise (the user, 2026-12-12: "default it to best
  /// there is"; it was 'auto').
  static final preferredQuality = Setting<String>('play.quality', 'best');

  /// Seconds the Next episode countdown runs before it plays by itself (5 to 60).
  static final autoNextSeconds = Setting<int>('play.autoNextSeconds', 10);

  /// The sound a video starts in when it has several, by language name ('English', 'Japanese'),
  /// or '' for the video's own default.
  static final audioLanguage = Setting<String>('play.audioLang', '');

  /// With an [audioLanguage] picked and a title that isn't in it already: the servers that say
  /// they're in it (a dubbed server, a link in that language) are tried first.
  static final audioServers = Setting<bool>('play.audioServers', true);

  /// Settings > Playback > Downloads: the folder new downloads go in on this device ('' the
  /// usual one: Downloads/VyseTV on a computer, the app's own on a phone or TV). On Android a
  /// USB drive's or memory card's folder for VyseTV.
  static final downloadFolder = Setting<String>.device('device.downloadFolder', '');

  /// Settings > Appearance > Smooth motion (an Android phone or tablet): the screen's fastest
  /// refresh rate, 90 or 120 Hz, while VyseTV is in front (core/platform/smooth_motion.dart).
  static final smoothMotion = Setting<bool>.device('device.smoothMotion', true);

  /// The picture's brightness in the player, in percent (50 to 200; 100 is as it comes).
  static final videoBrightness = Setting<int>.device('device.brightness', 100);

  /// The content warning (rating and what's in it) the player shows for a few seconds when a
  /// film or an episode starts (Settings > Appearance > Player).
  static final contentWarning = Setting<bool>('look.contentWarning', true);

  /// The source each title was last played from (data/sources/last_source.dart),
  /// on this device only.
  static final lastSources = Setting<String>.device('device.lastSources', '{}');
  // Skip buttons the player doesn't offer (SegmentKind names, comma-separated: intro, recap,
  // preview, credits); that part then just plays
  static final skipButtonsOff = Setting<String>('play.skipOff', '');
  // P2P (torrent) sources: off until you allow them, since peers can see your IP address
  static final p2pStreaming = Setting<bool>('play.p2p', false);

  // Anime lists: episodes you finish here update AniList (once connected)
  static final trackAniList = Setting<bool>('trackers.anilist', true);
  // finishing episode 1 of something already Completed starts a rewatch there
  static final trackRewatches = Setting<bool>('trackers.rewatches', false);
  // Simkl: what you watch (start / pause / stop), My List as "plan to watch", and, only if
  // turned on, History removals (which clear that title's watch history on Simkl)
  static final simklScrobble = Setting<bool>('trackers.simkl', true);
  static final simklList = Setting<bool>('trackers.simkl.list', true);
  static final simklHistory = Setting<bool>('trackers.simkl.history', false);
  // Trakt: the same three (History removals only take off plays VyseTV itself sent)
  static final traktScrobble = Setting<bool>('trackers.trakt', true);
  static final traktList = Setting<bool>('trackers.trakt.list', true);
  static final traktHistory = Setting<bool>('trackers.trakt.history', false);

  // Subtitles
  static final subtitleLanguage = Setting<String>('subs.lang', 'English');
  // A downloaded subtitle lined up with the video's own subtitles, when it has some
  static final autoSyncSubtitles = Setting<bool>('subs.autoSync', true);
  // Timings the automatic sync found by listening, per video and subtitle file (sync_memory.dart)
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

  // Player (mpv). `device.` keys describe this device's screen and speakers, so they stay
  // here and never sync to the account (see [synced]).
  static final audioDelayMs = Setting<int>.device('device.audioDelay', 0); // lip-sync, + = audio later
  // Dolby and DTS go to the TV or receiver as they are, not decoded here. Atmos only gets there
  // that way, so on an Android TV it starts on (as upstream has it): both engines send only what
  // the TV's sound output says it takes and decode the rest. Off until 2026-11-25, when testers
  // with Atmos systems never got Atmos. A choice made by hand is kept.
  static bool get passthroughStartsOn => defaultTargetPlatform == TargetPlatform.android && PlatformDetector.isTV();
  static final audioPassthrough = Setting<bool>.device('device.passthrough', passthroughStartsOn);
  static final audioChannels = Setting<String>.device('device.channels', 'original'); // original, surround51, stereo
  static final hdrOutput = Setting<bool>.device('device.hdr', true);
  static final matchRefreshRate = Setting<bool>.device('device.matchRefresh', false);
  // The video engine on an Android TV: '' (not chosen: Media3), 'media3' or 'mpv'. Read through
  // PlayerEngine (data/playback/player_engine.dart).
  static final playerEngine = Setting<String>.device('device.engine', '');
  // Media3 hands a video it can't play to mpv, which carries on from the same spot (on unless
  // turned off). Read through PlayerEngine.handOver.
  static final mpvHandOver = Setting<bool>.device('device.handOver', true);
  // A Samsung TV: film files (a torrent's, a link's) play through the TV converter
  // (core/platform/tv_converter.dart), which hands the TV's player what it plays best. Off: the
  // file goes to the TV's player as it is. Read by PlayerTizen.
  static final tvConverter = Setting<bool>.device('device.tvConverter', true);
  // How Media3 decodes video on an Android TV: 'auto' (the TV's own decoders, and FFmpeg in the
  // app for what they can't decode, up to 1080p), 'hardware' or 'software'. Read through
  // PlayerEngine.videoDecoding.
  static final videoDecoding = Setting<String>.device('device.videoDecoding', 'auto');
  // Fewer animations and less paint, for a TV's chip: '' (not chosen: on for an Android TV),
  // 'on' or 'off'. Read through Lean (core/lean.dart).
  static final leanMotion = Setting<String>.device('device.lean', '');
  // A TV: Flutter's frame graphs and a line of what the app runs with, over every page, for
  // testers (core/frame_timing.dart)
  static final frameTiming = Setting<bool>.device('device.frameTiming', false);
  // An Android TV: what draws the app, '' (the automatic choice), 'skia' or 'impeller'. Read by
  // the activity before the engine starts (RendererChoice in FlutterRendererPolicy.kt), so it
  // applies at the next start.
  static final renderer = Setting<String>.device('device.renderer', '');
  // The picture's shape on this screen: 'fit', 'fill' or 'stretch' (screens/player/picture_shape.dart).
  static final pictureShape = Setting<String>.device('device.shape', 'fit');
  // A phone or tablet: the player turns the screen sideways as it opens (off: it goes the way
  // the device is held)
  static final playSideways = Setting<bool>.device('device.playSideways', true);
  // A phone, tablet or Mac: a playing video goes on in a small window when you leave it (a
  // phone's home screen; a Mac's window covered, minimised or hidden). Off: it stays in the
  // app. Read by Pip (mpv/extras/pip.dart).
  static final autoPip = Setting<bool>.device('device.autoPip', true);
  static final preferExternalPlayer = Setting<bool>.device('device.externalPlayer', false);
  static final externalPlayerName = Setting<String>.device('device.externalPlayerName', '');
  static final volumeLevelling = Setting<bool>('play.levelling', false);
  static final upscaler = Setting<String>('play.upscaler', 'none');
  static final ambientLight = Setting<bool>('play.ambient', false);


  /// Debrid (Settings → Debrid): which service, and whether torrents go through it. On this
  /// device only, like the key itself (in the keychain).
  static final debridProvider = Setting<String>.device('device.debrid.provider', '');
  static final debridOn = Setting<bool>.device('device.debrid.on', true);

  // Updates: whether VyseTV looks for a newer version by itself, and a version you said no to.
  static final updateAuto = Setting<bool>.device('device.update.auto', true);
  static final updateSkipped = Setting<String>.device('device.update.skipped', '');

  // Addons: when their manifests were last read again (ms since 1970), to keep them current.
  static final addonsRefreshed = Setting<int>.device('device.addons.refreshed', 0);
  static final addonsAutoUpdate = Setting<bool>('addons.autoUpdate', true);
  static final syncDebridKeys = Setting<bool>('sync.debridKeys', false);
  static final hideSpoilers = Setting<bool>('look.hideSpoilers', false);
  static final hideCopyAndDownload = Setting<bool>('play.hideCopyDownload', false);
  static final disableTorrentDebrid = Setting<bool>('play.disableTorrents', false);

  // Torrents (Settings > Playback > Torrents). Memory (MB), what loads before playing (MB) and
  // connections describe this device, 0 being its default (Torrents has them); your trackers,
  // one per line, travel with your account.
  static final torrentMemory = Setting<int>.device('device.torrent.memory', 0);
  static final torrentPreload = Setting<int>.device('device.torrent.preload', 0);
  static final torrentConnections = Setting<int>.device('device.torrent.connections', 0);
  static final torrentUpload = Setting<bool>.device('device.torrent.upload', true);
  static final torrentTrackers = Setting<String>('play.trackers', '');
  static final publicTrackers = Setting<bool>('play.publicTrackers', true);

  // Encrypted DNS (Settings > Playback > Network): the DNS-over-HTTPS server names are looked
  // up with, '' (off: the network's own DNS), 'cloudflare', 'google', 'quad9' or 'custom', and
  // the custom server's address. The network belongs to the device, so neither syncs. Read
  // through EncryptedDns (data/net.dart).
  static final dns = Setting<String>.device('device.dns', '');
  static final dnsUrl = Setting<String>.device('device.dns.url', '');

  // Discord (Settings > Account > Discord, on a computer): your Discord status says what you watch
  // and listen to here; Show titles off says only what kind of thing (no names, no
  // pictures). Read by DiscordPresence (data/discord). This computer's own, never synced.
  static final discord = Setting<bool>.device('device.discord', true);
  static final discordTitles = Setting<bool>.device('device.discord.titles', true);

  // Game controllers: an Xbox, PlayStation, Switch Pro or other controller moves the focus,
  // presses, goes back, and plays, pauses, seeks and skips in the player (dpad/gamepad.dart).
  // Off: the app leaves controllers alone (an Android device's own handling of one stays). This
  // device's own, never synced.
  static final gamepad = Setting<bool>.device('device.gamepad', true);

  // Whether this device is in VyseTV's count of devices in use (data/usage/usage_count.dart: a
  // random number, the kind of device and the app's version, once a day and while open; no
  // account and nothing you watch). This device's own, never synced.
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
        torrentMemory, torrentPreload, torrentConnections, torrentUpload, torrentTrackers, publicTrackers, myListGrid, myListSort, animeAdult,
        dns, dnsUrl, discord, discordTitles, gamepad, usageCount,
        preferredQuality, autoNextSeconds, audioLanguage, audioServers, downloadFolder, smoothMotion, videoBrightness, contentWarning, lastSources,
      ];

  static Future<void> initialize() async {
    final p = _prefs = await SharedPreferences.getInstance();
    for (final s in _all) {
      final v = p.get(s.key);
      if (v != null && (s.fallback == null || v.runtimeType == s.fallback.runtimeType)) s.value = v;
    }
  }

  /// Reads every setting again (another profile's are in place): one not saved goes back to its
  /// default.
  static void reload() {
    final p = _prefs;
    if (p == null) return;
    for (final s in _all) {
      final v = p.get(s.key);
      s.value = v != null && (s.fallback == null || v.runtimeType == s.fallback.runtimeType) ? v : s.fallback;
    }
  }

  /// Every setting.
  static List<Setting<Object?>> get all => List.unmodifiable(_all);

  /// The saved names of the settings a new profile can start with, copied from the one in use:
  /// the profile's own ones, but not its name and picture.
  static Set<String> get preferenceKeys => {for (final s in _all) if (s.scope == SettingScope.synced) s.key};

  /// The settings as a store of a profile's own data (data/profiles/profile_stores.dart): every
  /// one but the device's is set aside with the profile; read first as the app starts, and again
  /// on a switch right after the account (a setting that goes to the account then goes to the
  /// new profile's own).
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

  // ── account sync (name and avatar travel on the account itself) ──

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

  /// Back to defaults. Kept: what each setting says to keep ([Setting.keepOnReset]): the profile
  /// (name and avatar) and installed addons (they can hold debrid keys), which are yours rather
  /// than preferences.
  static void resetPreferences() {
    for (final s in _all) {
      if (s.keepOnReset) continue;
      s.set(s.fallback);
    }
  }
}
