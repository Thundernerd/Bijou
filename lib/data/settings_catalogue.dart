import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/interface_scale.dart' show InterfaceScale;
import '../core/lean.dart';
import '../core/nav_sections.dart' show NavItem, NavLayout;
import '../core/platform/device_performance.dart' show DevicePerformance;
import '../core/platform/platform_detector.dart' show PlatformDetector;
import '../core/platform/smooth_motion.dart' show SmoothMotion;
import '../core/platform/tizen_tv.dart';
import '../dpad/gamepad.dart' show Gamepad;
import '../mpv/mpv.dart' show Upscaler;
import '../screens/home/home_look.dart' show HomeCardSize, HomeCards, HomeLook;
import 'app_settings.dart';
import 'catalog/tmdb_key.dart' show TmdbKey;
import 'catalog/unreleased.dart' show Unreleased, UnreleasedMode;
import 'net.dart' show EncryptedDns;
import 'playback/intro_db.dart' show SegmentKind;
import 'playback/player_engine.dart';
import 'sources/debrid/debrid.dart';
import 'sources/torrents.dart';
import 'subtitles/subtitle_style.dart';

/// Every setting Bijou shows, said once: which section it is in, its words, what kind of control
/// it is, its options or range and how a value is written, and when this device offers it.
///
/// Two adapters draw from it: the TV's Settings pages (screens/profile/settings/catalogue_rows.dart,
/// placed by the tab files) and Edit on your phone (data/phone_edit/phone_settings.dart, in the
/// catalogue's own order). Neither has words, options or platform rules of its own for a setting
/// that is here. Settings are read and written through the [AppSettings] they belong to.
///
/// Words that follow the value (a subtitle that says what the pick does) are live: read
/// [CatalogueEntry.title] and [CatalogueEntry.subtitle] when drawing, and redraw on
/// [CatalogueEntry.watched].

/// Where an entry sits: Edit on your phone's sections. The TV's tabs and parts place entries their
/// own way, but every entry belongs to exactly one of these.
enum CatalogueSection {
  playback('Playback', 'How videos play by default.'),
  torrents('Torrents', 'For torrent sources, with P2P streaming on.'),
  player('Sound and picture', 'Set for this TV only.'),
  subtitles('Subtitles', 'Default captions for the player.'),
  appearance('Appearance', 'The light behind every page, how Home looks, and what the navbar shows.'),
  addons('Addons', 'Stremio addons for sources and subtitles.'),
  debrid('Debrid', 'Stream torrents from a debrid service instead of peer to peer.'),
  lists('Lists and tracking', 'What you watch here keeps your lists there up to date, once connected on the TV.'),
  profile('Profile and more', 'Your name here, privacy and updates.');

  const CatalogueSection(this.title, this.blurb);
  final String title;
  final String blurb;

  /// Whether this device has the section at all.
  bool get available => switch (this) {
    torrents => Torrents.supported,
    // An LG or a Samsung TV plays through its own player, which takes none of the sound and
    // picture options (the TV's own settings are where its sound and picture are set).
    player => !LinuxTv.isTv,
    _ => true,
  };

  /// Its entries, in order.
  List<CatalogueEntry> get entries => [for (final e in SettingsCatalogue.all) if (e.section == this) e];
}

/// The control an entry is.
enum CatalogueKind { group, toggle, choice, range, text, action, custom }

/// What one setting is. Its value goes through [read] and [write] on the kinds that have one.
sealed class CatalogueEntry {
  CatalogueEntry(
    this.section,
    this.id,
    this._title, {
    String? sub,
    String Function()? liveTitle,
    String? Function()? liveSub,
    bool Function()? when,
    this.onPhone = true,
    List<Listenable> watch = const [],
  }) : _sub = sub,
       _liveTitle = liveTitle,
       _liveSub = liveSub,
       _when = when,
       _watch = watch;

  final CatalogueSection section;

  /// Stable: the setting's key where there is one (the phone sends changes back by it).
  final String id;
  final String _title;
  final String? _sub;
  final String Function()? _liveTitle;
  final String? Function()? _liveSub;
  final bool Function()? _when;
  final List<Listenable> _watch;

  /// Offered by Edit on your phone. Off for what only makes sense on the device in your hand.
  final bool onPhone;

  CatalogueKind get kind;

  String get title => _liveTitle?.call() ?? _title;
  String? get subtitle => _liveSub != null ? _liveSub() : _sub;

  /// Whether this device and its engine offer it (its section's rule included).
  bool get available => section.available && (_when?.call() ?? true);

  /// What changes its value or its words.
  List<Listenable> get watched => _watch;
}

/// A heading over the entries after it (Edit on your phone; the TV has its own sections).
class GroupEntry extends CatalogueEntry {
  GroupEntry(CatalogueSection section, String title, {super.sub, super.liveTitle, super.when})
    : super(section, 'group.$title', title);
  @override
  CatalogueKind get kind => CatalogueKind.group;
}

/// A value the entry reads and writes; for most, a [Setting] as it is.
sealed class ValueEntry<T> extends CatalogueEntry {
  ValueEntry(
    super.section,
    super.id,
    super._title, {
    required this.read,
    required this.write,
    super.sub,
    super.liveTitle,
    super.liveSub,
    super.when,
    super.onPhone,
    super.watch,
  });
  final T Function() read;
  final void Function(T) write;
}

class ToggleEntry extends ValueEntry<bool> {
  ToggleEntry(super.section, super.id, super._title, {required super.read, required super.write, super.sub, super.liveTitle, super.liveSub, super.when, super.onPhone, super.watch, this.spoken});

  ToggleEntry.of(CatalogueSection section, Setting<bool> s, String title, {String? sub, String? Function()? liveSub, String Function()? liveTitle, bool Function()? when, bool onPhone = true, List<Listenable> watch = const []})
    : this(section, s.key, title, read: () => s.value, write: s.set, sub: sub, liveSub: liveSub, liveTitle: liveTitle, when: when, onPhone: onPhone, watch: [s, ...watch]);

  /// What a change is called on the TV's screen, when not its title ("Skip intro: off").
  final String? spoken;

  @override
  CatalogueKind get kind => CatalogueKind.toggle;
}

/// How a choice is laid out: a row of segments, a list that opens, or colour dots.
enum ChoiceLook { segments, list, colors }

/// One of a few values.
class ChoiceEntry<T> extends ValueEntry<T> {
  ChoiceEntry(
    super.section,
    super.id,
    super._title, {
    required super.read,
    required super.write,
    required List<T> Function() options,
    required this.label,
    this.look = ChoiceLook.segments,
    this.color,
    this.fallback,
    super.sub,
    super.liveTitle,
    super.liveSub,
    super.when,
    super.onPhone,
    super.watch,
  }) : _options = options;

  ChoiceEntry.of(
    CatalogueSection section,
    Setting<T> s,
    String title, {
    required List<T> Function() options,
    required String Function(T) label,
    ChoiceLook look = ChoiceLook.segments,
    int Function(T)? color,
    T Function()? read,
    void Function(T)? write,
    String? sub,
    String? Function()? liveSub,
    bool Function()? when,
    bool onPhone = true,
    List<Listenable> watch = const [],
  }) : this(
         section,
         s.key,
         title,
         read: read ?? () => s.value,
         write: write ?? s.set,
         options: options,
         label: label,
         look: look,
         color: color,
         fallback: s.fallback,
         sub: sub,
         liveSub: liveSub,
         when: when,
         onPhone: onPhone,
         watch: [s, ...watch],
       );

  final List<T> Function() _options;
  List<T> get options => _options();
  final String Function(T) label;
  final ChoiceLook look;

  /// An option's colour (ARGB), for colour dots and swatches.
  final int Function(T)? color;

  /// The setting's default, for the tests' sake (null for a value that isn't one setting).
  final T? fallback;

  /// Hands this to [f] with its type of value, for an adapter that holds it as a ChoiceEntry of
  /// anything.
  R typed<R>(R Function<V>(ChoiceEntry<V> e) f) => f<T>(this);

  @override
  CatalogueKind get kind => CatalogueKind.choice;
}

/// How a range's number is written. The phone page knows [phone]; [label] is the TV's words.
enum RangeFormat {
  plain('plain'),
  px('plain'),
  tenths('tenths'),
  percent('percent'),
  delay('delay');

  const RangeFormat(this.phone);
  final String phone;
}

/// A whole number from [min] to [max] in steps of [step], stepped with − and +.
class RangeEntry extends ValueEntry<int> {
  RangeEntry.of(
    CatalogueSection section,
    Setting<int> s,
    String title, {
    required this.min,
    required this.max,
    required this.step,
    this.format = RangeFormat.plain,
    this.zero,
    String Function(int)? label,
    super.sub,
    super.liveSub,
    super.when,
    super.onPhone,
  }) : _label = label,
       fallback = s.fallback,
       super(section, s.key, title, read: () => s.value, write: s.set, watch: [s]);

  final int min, max, step;
  final RangeFormat format;

  /// What 0 is called ("None", "Edge"), when it has a name.
  final String? zero;
  final String Function(int)? _label;
  final int fallback;

  /// Whether [n] is one of the range's steps.
  bool holds(int n) => n >= min && n <= max && (n - min) % step == 0;

  String label(int n) {
    if (_label case final l?) return l(n);
    if (n == 0 && zero != null) return zero!;
    return switch (format) {
      RangeFormat.tenths => _tenths(n),
      RangeFormat.percent => '$n%',
      RangeFormat.delay => '${n > 0 ? '+' : '−'}${(n.abs() / 1000).toStringAsFixed(2)} s',
      RangeFormat.px => '${n}px',
      RangeFormat.plain => '$n',
    };
  }

  @override
  CatalogueKind get kind => CatalogueKind.range;
}

/// A line of text, at most [max] long. Empty is not taken.
class TextEntry extends ValueEntry<String> {
  TextEntry.of(CatalogueSection section, Setting<String> s, String title, {required this.max, this.placeholder, super.sub, super.when, super.onPhone})
    : super(section, s.key, title, read: () => s.value, write: s.set, watch: [s]);
  final int max;
  final String? placeholder;
  @override
  CatalogueKind get kind => CatalogueKind.text;
}

/// A button that does something once ([run]), after [confirm] where the adapter asks.
class ActionEntry extends CatalogueEntry {
  ActionEntry(super.section, super.id, super._title, {required this.button, required this.confirm, required this.run, super.sub, super.when, super.onPhone});
  final String button;
  final String confirm;
  final void Function() run;
  @override
  CatalogueKind get kind => CatalogueKind.action;
}

/// The special ones. Each adapter draws them its own way, and collects what is typed or picked;
/// what the value is, what is refused (in the words shown) and what taking a value does is the
/// entry's, said once in its class below. A refusal's words end without a full stop: the TV
/// shows them as they are, the phone as a sentence.
enum CustomKind { dns, dnsAddress, trackers, subtitleFont, navOrder, addons, tmdbKey, debridKey }

class CustomEntry extends CatalogueEntry {
  CustomEntry(super.section, this.custom, super.id, super._title, {super.sub, super.liveTitle, super.liveSub, super.when, super.onPhone, super.watch});
  final CustomKind custom;
  @override
  CatalogueKind get kind => CatalogueKind.custom;
}

/// Encrypted DNS (EncryptedDns, data/net.dart): off, a preset, or Custom, which needs its
/// server's address first ([DnsAddressEntry]).
class DnsEntry extends CustomEntry {
  DnsEntry(CatalogueSection section, String id, String title, {super.sub, super.watch}) : super(section, CustomKind.dns, id, title);

  /// The choice in force, one of [options].
  String get value => EncryptedDns.choice;
  List<String> get options => EncryptedDns.choices;
  String label(String choice) => EncryptedDns.label(choice);

  /// What Encrypted DNS covers here, said under it.
  String get coverage => EncryptedDns.coverage(media3: PlayerEngine.isMedia3, tvPlayer: LinuxTv.isTv);

  /// Custom with no usable address saved: the address is asked for first (the TV opens its box,
  /// the phone says so).
  bool needsAddress(String choice) => choice == EncryptedDns.custom && EncryptedDns.parseAddress(AppSettings.dnsUrl.value) == null;

  /// Why [choice] can't be taken now; null when it can.
  String? validate(String choice) => !options.contains(choice)
      ? "That isn't one of the choices"
      : needsAddress(choice)
      ? 'Type your server\'s address in "Custom DNS server" below first'
      : null;

  /// Takes [choice] when [validate] has nothing against it. False: nothing changed.
  bool take(String choice) {
    if (validate(choice) != null) return false;
    AppSettings.dns.set(choice);
    return true;
  }
}

/// The Custom DNS-over-HTTPS server: checked by asking it for a name, then saved and used.
class DnsAddressEntry extends CustomEntry {
  DnsAddressEntry(CatalogueSection section, String id, String title, {super.sub, super.watch}) : super(section, CustomKind.dnsAddress, id, title);

  /// The longest address taken.
  static const max = 500;

  /// The address saved (as typed, once it was checked).
  String get value => AppSettings.dnsUrl.value;

  /// The server asked now: null when off, or Custom with no usable address.
  Uri? get server => EncryptedDns.server;

  /// How a server is checked (EncryptedDns.problemWith); a test's stand-in in its place.
  @visibleForTesting
  Future<String?> Function(Uri server)? debugCheck;

  /// Why [raw] isn't an address at all; null when it is one (whether it answers is [take]'s).
  String? validate(String raw) =>
      EncryptedDns.parseAddress(raw) == null ? "That isn't a DNS-over-HTTPS address. It looks like https://dns.example.com/dns-query" : null;

  /// Checks [raw] and, when it answers, saves it as the Custom server and turns Custom on. Null
  /// when done; else why not, and nothing changed.
  Future<String?> take(String raw) async {
    final u = EncryptedDns.parseAddress(raw);
    if (u == null) return validate(raw);
    final problem = await (debugCheck ?? EncryptedDns.problemWith)(u);
    if (problem != null) return problem;
    AppSettings.dnsUrl.set(u.toString());
    AppSettings.dns.set(EncryptedDns.custom);
    return null;
  }
}

/// Trackers of your own, added to every torrent: addresses split by spaces, commas or lines.
class TrackersEntry extends CustomEntry {
  TrackersEntry(CatalogueSection section, String id, String title, {super.liveSub, super.watch}) : super(section, CustomKind.trackers, id, title);

  /// The most text taken at once.
  static const max = 4000;

  List<String> get value => Torrents.yourTrackers;

  /// Saves the trackers in [text]; what isn't one is left out, and empty clears them. How many
  /// were [saved], and how many words were [leftOut].
  ({int saved, int leftOut}) take(String text) {
    final list = Torrents.trackersIn(text);
    AppSettings.torrentTrackers.set(list.join('\n'));
    final words = text.split(RegExp(r'[\s,]+')).where((w) => w.isNotEmpty).toSet();
    return (saved: list.length, leftOut: words.length - list.length);
  }
}

/// The subtitle font, one of the fonts this device has (SubtitleStyle.available()).
class SubtitleFontEntry extends CustomEntry {
  SubtitleFontEntry(CatalogueSection section, String id, String title, {super.sub, super.when, super.watch})
    : super(section, CustomKind.subtitleFont, id, title);

  /// The family saved: '' is the bundled default.
  String get value => AppSettings.subtitleFont.value;

  /// How [family] is saved: as it is, the bundled default as ''.
  static String valueOf(String family) => family == SubtitleStyle.defaultFamily ? '' : family;

  void take(String family) => AppSettings.subtitleFont.set(valueOf(family));

  /// This entry as a list of [fonts] to pick from, for a page that draws it as a choice.
  ChoiceEntry<String> choiceOf(List<SubtitleFontChoice> fonts) => ChoiceEntry<String>(
    section,
    id,
    title,
    read: () => value,
    write: take,
    options: () => [for (final f in fonts) valueOf(f.family)],
    label: (v) => fonts.where((f) => valueOf(f.family) == v).firstOrNull?.name ?? v,
    look: ChoiceLook.list,
    sub: subtitle,
    watch: watched,
  );
}

/// The navbar's sections (NavLayout): in an order of your own, each on or off; one stays on.
class NavOrderEntry extends CustomEntry {
  NavOrderEntry(CatalogueSection section, String id, String title, {super.sub, super.watch}) : super(section, CustomKind.navOrder, id, title);

  /// The fewest sections showing.
  static const minOn = 1;

  List<NavItem> get value => NavLayout.all;
  bool isOn(NavItem s) => NavLayout.visible.contains(s);

  /// Takes a whole layout: [order], the ids of [value] each once, with [off] hidden. False, and
  /// nothing changed, for one that adds or loses a section or leaves fewer than [minOn] showing.
  bool take(List<String> order, Set<String> off) {
    final now = value;
    final byId = {for (final x in now) x.id: x};
    if (order.length != now.length || order.toSet().length != order.length || !order.every(byId.containsKey)) return false;
    if (now.length - off.where(byId.containsKey).length < minOn) return false;
    NavLayout.setOrder([for (final id in order) byId[id]!]);
    // switched on before any goes off, so the last one showing is never the one asked to go
    for (final x in now) {
      if (!off.contains(x.id)) NavLayout.setOn(x, true);
    }
    for (final x in now) {
      if (off.contains(x.id)) NavLayout.setOn(x, false);
    }
    return true;
  }

  /// The default order, everything showing.
  void reset() => NavLayout.reset();
}

/// Your own TMDB key: checked with TMDB, then kept in the keychain and used instead of Bijou's.
class TmdbKeyEntry extends CustomEntry {
  TmdbKeyEntry(CatalogueSection section, String id, String title, {super.sub, super.watch}) : super(section, CustomKind.tmdbKey, id, title);

  /// The longest key taken.
  static const max = 2000;

  /// Whether a key of your own is saved.
  bool get saved => TmdbKey.own.value;

  /// Checks [key] with TMDB and keeps it when TMDB takes it. Null when done; else why not, and
  /// nothing changed.
  Future<String?> take(String key) async {
    try {
      return await TmdbKey.save(key) ? null : "TMDB didn't accept that key. Check you copied all of it";
    } catch (_) {
      return "Couldn't reach TMDB. Try again in a moment";
    }
  }

  /// Forgets yours: Bijou's is used again.
  Future<void> remove() => TmdbKey.remove();
}

/// The key of the debrid service picked: checked with the service, kept in the keychain.
class DebridKeyEntry extends CustomEntry {
  DebridKeyEntry(CatalogueSection section, String id, String title, {super.liveTitle, super.sub, super.watch})
    : super(section, CustomKind.debridKey, id, title);

  /// The longest key taken.
  static const max = 500;

  /// The service picked; null for none.
  DebridProvider? get provider => Debrid.provider;

  /// Whether the service picked has its key saved.
  bool get saved => Debrid.keyed.value.contains(provider);

  /// The key saved for [p] ('' for none).
  Future<String> keyOf(DebridProvider p) async => await Debrid.keyOf(p) ?? '';

  /// Whose account [key] is with [p] (Debrid.describe); null when [p] doesn't take it.
  Future<String?> accountOf(DebridProvider p, String key) async {
    final user = await Debrid.verify(p, key);
    return user == null ? null : Debrid.describe(user);
  }

  /// Said when the key saved for [p] isn't taken any more.
  String savedRefused(DebridProvider p) => "${p.label} didn't accept the saved key. Paste a new one";

  /// Takes [key] for the service picked: checked with it, then saved; empty removes the saved
  /// one. [problem] when refused (nothing changed); else whose [account] it is (null: removed).
  Future<({String? problem, String? account})> take(String key) async {
    final p = provider;
    if (p == null) return (problem: 'Pick a service first', account: null);
    final k = key.trim();
    if (k.isEmpty) {
      await Debrid.saveKey(p, '');
      return (problem: null, account: null);
    }
    final account = await accountOf(p, k);
    if (account == null) return (problem: "${p.label} didn't accept that key. Check you copied all of it", account: null);
    await Debrid.saveKey(p, k);
    return (problem: null, account: account);
  }
}

String _tenths(int n) => (n / 10).toStringAsFixed(n % 10 == 0 ? 0 : 1);

String _size(int mb) => mb >= 1024 ? '${mb ~/ 1024} GB' : '$mb MB';

String _quality(String q) => switch (q) {
  'best' => 'Best there is',
  '2160' => '4K',
  'auto' => 'Automatic',
  _ => '${q}p',
};

bool get _m3 => PlayerEngine.isMedia3;

/// The skip buttons the player offers (AppSettings.skipButtonsOff lists the ones off).
Set<String> get _skipsOff => AppSettings.skipButtonsOff.value.split(',').where((s) => s.isNotEmpty).toSet();

void _offerSkip(SegmentKind k, bool on) {
  final off = _skipsOff;
  on ? off.remove(k.name) : off.add(k.name);
  AppSettings.skipButtonsOff.set([for (final x in SegmentKind.values) if (off.contains(x.name)) x.name].join(','));
}

ToggleEntry _skip(SegmentKind k, String name) => ToggleEntry(
  CatalogueSection.playback,
  'play.skip.${k.name}',
  name,
  read: () => !_skipsOff.contains(k.name),
  write: (on) => _offerSkip(k, on),
  watch: [AppSettings.skipButtonsOff],
  spoken: k.action,
);

/// A phone or tablet (not a TV, not a computer).
bool get _handheld => (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS) && !PlatformDetector.isTV();

/// The catalogue. Entries are named here for the TV's tab files; [all] is the phone's order.
abstract final class SettingsCatalogue {
  static const _playback = CatalogueSection.playback;
  static const _torrents = CatalogueSection.torrents;
  static const _player = CatalogueSection.player;
  static const _subtitles = CatalogueSection.subtitles;
  static const _appearance = CatalogueSection.appearance;
  static const _addons = CatalogueSection.addons;
  static const _debrid = CatalogueSection.debrid;
  static const _lists = CatalogueSection.lists;
  static const _profile = CatalogueSection.profile;

  // ---- Playback

  static final autoplayBest = ToggleEntry.of(
    _playback,
    AppSettings.autoplayBest,
    'Autoplay the best source',
    sub: 'The Next episode button plays the best match from your addons. '
        'Nothing starts by itself, and opening a title still shows its sources first. '
        'What counts as best is yours to set: Autoplay order',
  );
  static final autoSourceSwap = ToggleEntry.of(
    _playback,
    AppSettings.autoSourceSwap,
    'Auto-swap stalled sources',
    sub: 'Try the next source automatically if one fails to start or stalls',
  );
  static final hideCamStreams = ToggleEntry.of(
    _playback,
    AppSettings.hideCamStreams,
    'Hide CAM / TS copies',
    sub: 'Hide camera and telesync releases from addon source lists and autoplay',
  );

  /// (not on an LG or a Samsung TV: their own player plays everything)
  static bool get _externalOffered => !kIsWeb && !LinuxTv.isTv;
  static final preferExternalPlayer = ToggleEntry.of(
    _playback,
    AppSettings.preferExternalPlayer,
    'Prefer external player',
    sub: 'Open videos directly in VLC, MPC-HC, PotPlayer, Infuse or your device player and keep Bijou paused',
    when: () => _externalOffered,
  );
  static final externalPlayerName = ChoiceEntry<String>.of(
    _playback,
    AppSettings.externalPlayerName,
    'External player app',
    options: () => const ['', 'VLC', 'MPC-HC', 'MPC-BE', 'PotPlayer', 'Infuse', 'Another app'],
    label: (v) => v.isEmpty ? 'Automatic' : v,
    look: ChoiceLook.list,
    liveSub: () {
      final picked = AppSettings.externalPlayerName.value;
      return picked.isEmpty ? 'Automatic (first available app on this device)' : 'Prefers $picked when available';
    },
    when: () => _externalOffered,
  );
  // (a Samsung TV: what it can't play as it is goes through the converter in the app. In
  // Playback, where the TV shows it: Sound and picture is hidden on LG and Samsung TVs)
  static final tvConverter = ToggleEntry.of(
    _playback,
    AppSettings.tvConverter,
    'Convert films for the TV',
    sub: "Film files play the way this TV plays best. Sound it can't play (DTS, TrueHD) becomes Dolby Digital. "
        'Off: files go to the TV as they are',
    when: () => TizenTv.isTv,
  );
  static final p2pStreaming = ToggleEntry.of(
    _playback,
    AppSettings.p2pStreaming,
    'P2P streaming',
    sub: 'Play torrent sources. You connect directly to other people, who can see your IP address',
  );
  static final preferredQuality = ChoiceEntry<String>.of(
    _playback,
    AppSettings.preferredQuality,
    'Preferred quality',
    options: () => const ['auto', 'best', '2160', '1080', '720', '480'],
    label: _quality,
    look: ChoiceLook.list,
    liveSub: () => switch (AppSettings.preferredQuality.value) {
      'auto' => "Each source starts where it plays best (most on 1080p). The player's Quality menu changes it",
      'best' => 'The highest a source has, 4K when there is one',
      final q => '${_quality(q)} when a source has it, or the nearest below',
    },
  );
  static final audioLanguage = ChoiceEntry<String>.of(
    _playback,
    AppSettings.audioLanguage,
    'Audio language',
    options: () => const ['', ...subtitleLanguages],
    label: (l) => l.isEmpty ? "The video's own" : l,
    look: ChoiceLook.list,
    sub: "The sound a video starts in when it has several. If it doesn't have that language, its own default plays",
  );
  static final audioServers = ToggleEntry.of(
    _playback,
    AppSettings.audioServers,
    'Servers in that language first',
    liveTitle: () {
      final l = AppSettings.audioLanguage.value;
      return l.isEmpty ? 'Servers in that language first' : 'Servers in $l first';
    },
    liveSub: () {
      final l = AppSettings.audioLanguage.value;
      return l.isEmpty
          ? "With an audio language picked and a title that isn't in it already, the servers that say they're in it are tried before the rest"
          : "When a title isn't in $l already, the servers that say they're in it (a dubbed server, a $l link) are tried before the rest";
    },
    watch: [AppSettings.audioLanguage],
  );
  static final autoNext = ToggleEntry.of(_playback, AppSettings.autoNext, 'Auto next episode', sub: 'Play the next episode when one ends');
  static final autoNextSeconds = ChoiceEntry<int>.of(
    _playback,
    AppSettings.autoNextSeconds,
    'Next episode countdown',
    options: () => const [5, 10, 15, 30, 60],
    label: (s) => '${s}s',
    liveSub: () => 'The next episode starts ${AppSettings.autoNextSeconds.value}s after the card comes up',
  );
  static final autoSubtitles = ToggleEntry.of(
    _playback,
    AppSettings.autoSubtitles,
    'Auto-enable subtitles',
    sub: 'Turn on captions in your language when a video starts',
  );
  static final gamepad = ToggleEntry.of(
    _playback,
    AppSettings.gamepad,
    'Game controllers',
    liveSub: () {
      final name = Gamepad.instance.connected.value;
      return '${name != null ? '$name connected. ' : ''}A or Cross selects, B or Circle goes back, X or Square opens the menu, '
          'Y or Start plays and pauses, the bumpers skip episodes and the triggers seek';
    },
    watch: [Gamepad.instance.connected],
  );
  static final seekSeconds = ChoiceEntry<int>.of(
    _playback,
    AppSettings.seekSeconds,
    'Seek amount',
    options: () => const [5, 10, 15, 30],
    label: (s) => '${s}s',
    liveSub: () => '${AppSettings.seekSeconds.value}s per skip (← → in the player)',
  );
  static final skipButtons = GroupEntry(_playback, 'Skip buttons', sub: 'Which ones the player offers. A part you turn off just plays');
  static final skipIntro = _skip(SegmentKind.intro, 'Intro');
  static final skipRecap = _skip(SegmentKind.recap, 'Recap');
  static final skipPreview = _skip(SegmentKind.preview, 'Preview');
  static final skipCredits = _skip(SegmentKind.credits, 'Credits');
  static List<ToggleEntry> get skips => [skipIntro, skipRecap, skipPreview, skipCredits];

  static final network = GroupEntry(_playback, 'Network');
  static final dns = DnsEntry(
    _playback,
    AppSettings.dns.key,
    'Encrypted DNS',
    sub: "Look up the sites Bijou uses over HTTPS with the service you pick, instead of your network's DNS. "
        "It gets past DNS blocks and keeps the lookups private. Off: your network's DNS",
    watch: [AppSettings.dns, AppSettings.dnsUrl],
  );
  static final dnsAddress = DnsAddressEntry(
    _playback,
    AppSettings.dnsUrl.key,
    'Custom DNS server',
    sub: 'Its DNS-over-HTTPS address. Checked, then used. An IP address alone becomes https://<that address>/dns-query.',
    watch: [AppSettings.dnsUrl],
  );

  // (only on the device in your hand)
  static final autoPip = ToggleEntry.of(
    _playback,
    AppSettings.autoPip,
    'Picture-in-picture when you leave',
    liveSub: () => defaultTargetPlatform == TargetPlatform.macOS
        ? "A playing video carries on in a small window when Bijou's window is covered, minimised or hidden. "
              'Off: it stays where it is'
        : 'A playing video carries on in a small window when you go to the home screen. Off: it stays in the app',
    when: () =>
        !kIsWeb &&
        !PlatformDetector.isTV() &&
        (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS),
    onPhone: false,
  );
  static final brightness = ChoiceEntry<int>.of(
    _playback,
    AppSettings.videoBrightness,
    'Brightness',
    options: () => const [70, 85, 100, 115, 130, 160, 200],
    label: (v) => '$v%',
    liveSub: () {
      final b = AppSettings.videoBrightness.value;
      return b == 100
          ? 'The picture as it comes. Brighter helps dark films, dimmer helps at night. On this device'
          : 'The picture at $b%. Also in the player: [ dimmer, ] brighter, \\ as it comes';
    },
    onPhone: false,
  );

  // ---- Torrents

  static final torrentMemory = ChoiceEntry<int>.of(
    _torrents,
    AppSettings.torrentMemory,
    'Memory',
    options: () => Torrents.memoryChoices,
    label: _size,
    read: () => Torrents.memory,
    sub: 'How much of the video is kept ready. More plays smoother; too much can close Bijou on a device with little memory',
  );
  static final torrentPreload = ChoiceEntry<int>.of(
    _torrents,
    AppSettings.torrentPreload,
    'Load before playing',
    options: () => Torrents.preloadChoices,
    label: _size,
    read: () => Torrents.preload,
    sub: 'More takes longer to start, with fewer stops early on',
    watch: [AppSettings.torrentMemory],
  );
  static final torrentConnections = ChoiceEntry<int>.of(
    _torrents,
    AppSettings.torrentConnections,
    'Connections',
    options: () => Torrents.connectionChoices,
    label: (n) => '$n',
    read: () => Torrents.connections,
    sub: 'Peers per torrent at once. Fewer can help a slow router',
  );
  static final torrentUpload = ToggleEntry.of(_torrents, AppSettings.torrentUpload, 'Upload while watching', sub: 'Peers send more to those who share. Off: download only');
  static final publicTrackers = ToggleEntry.of(
    _torrents,
    AppSettings.publicTrackers,
    'Public trackers',
    sub: 'Add well-known public trackers to every torrent, to find more peers',
  );
  static final trackers = TrackersEntry(
    _torrents,
    AppSettings.torrentTrackers.key,
    'Your trackers',
    liveSub: () {
      final yours = Torrents.yourTrackers.length;
      return yours == 0 ? 'Trackers of your own, added to every torrent' : '$yours added to every torrent';
    },
    watch: [AppSettings.torrentTrackers],
  );

  // ---- Sound and picture

  static final engine = ChoiceEntry<String>(
    _player,
    'device.engine',
    'Player engine',
    read: () => PlayerEngine.current,
    write: PlayerEngine.choose,
    options: () => const [PlayerEngine.media3, PlayerEngine.mpv],
    label: (v) => v == PlayerEngine.media3 ? 'Media3' : 'mpv',
    liveSub: () => _m3
        ? "Media3 is Android's own player. "
              'Upscaling, ambient lighting, the 5.1 limit and some subtitle styling need mpv. Applies from the next video'
        : 'mpv has upscaling, ambient lighting, the 5.1 limit and every subtitle style. Applies from the next video',
    when: () => PlayerEngine.offered,
    watch: [PlayerEngine.changes],
  );
  static final mpvHandOver = ToggleEntry.of(
    _player,
    AppSettings.mpvHandOver,
    "Switch to mpv when Media3 can't play",
    sub: 'mpv carries on from the same spot. Off: the video is said not to play, and you pick another source',
    when: () => _m3,
  );
  static final videoDecoding = ChoiceEntry<String>(
    _player,
    AppSettings.videoDecoding.key,
    'Video decoding',
    read: () => PlayerEngine.videoDecoding,
    write: PlayerEngine.chooseVideoDecoding,
    options: () => PlayerEngine.decodings,
    label: PlayerEngine.decodingLabel,
    fallback: PlayerEngine.decodeAuto,
    liveSub: () => '${PlayerEngine.decodingNote(PlayerEngine.videoDecoding)}. Applies from the next video',
    when: () => _m3,
    watch: [AppSettings.videoDecoding],
  );
  static final avoidSoftwareAv1 = ToggleEntry.of(
    _player,
    AppSettings.avoidSoftwareAv1,
    'Prefer H.264 over software AV1',
    sub: 'Automatically skips CPU-heavy 1080p/4K/48fps AV1 streams when this device has no hardware AV1 decoder',
    when: () => PlayerEngine.offered,
    onPhone: false,
  );
  static final audioDelay = RangeEntry.of(
    _player,
    AppSettings.audioDelayMs,
    'Audio sync',
    min: -5000,
    max: 5000,
    step: 50,
    format: RangeFormat.delay,
    zero: 'In sync',
    sub: 'Fixes lip-sync. + plays the sound later',
  );
  static final audioChannels = ChoiceEntry<String>.of(
    _player,
    AppSettings.audioChannels,
    'Channels',
    options: () => [
      'original',
      if (!_m3) 'surround51',
      'stereo',
    ],
    label: (v) => switch (v) {
      'surround51' => '5.1',
      'stereo' => 'Stereo',
      _ => 'Original',
    },
    // (Media3 has no 5.1 limit: it plays that choice as Original)
    read: () {
      final v = AppSettings.audioChannels.value;
      return _m3 && v == 'surround51' ? 'original' : v;
    },
    sub: 'Stereo folds surround down for headphones and TV speakers',
  );
  static final volumeLevelling = ToggleEntry.of(_player, AppSettings.volumeLevelling, 'Volume levelling', sub: 'Evens out quiet talk and loud action');
  static final audioPassthrough = ToggleEntry.of(
    _player,
    AppSettings.audioPassthrough,
    'Passthrough',
    sub: 'Sends Dolby and DTS, Atmos too, untouched to a TV or receiver that takes them. Not with levelling, stereo or other speeds',
    when: () => !Platform.isIOS,
  );
  static final upscaler = ChoiceEntry<String>.of(
    _player,
    AppSettings.upscaler,
    'Upscaling',
    options: () => [for (final u in Upscaler.offered) u.id],
    label: (id) => Upscaler.offered.where((u) => u.id == id).firstOrNull?.label ?? id,
    when: () => !_m3,
  );
  static final ambientLight = ToggleEntry.of(
    _player,
    AppSettings.ambientLight,
    'Ambient lighting',
    sub: 'Fills the black bars with a soft glow of the picture',
    when: () => !_m3,
  );
  static final hdrOutput = ToggleEntry.of(
    _player,
    AppSettings.hdrOutput,
    'HDR',
    sub: 'Real HDR on an HDR screen. Off maps it to SDR',
    when: () => Platform.isWindows || Platform.isLinux,
  );
  static final matchRefreshRate = ToggleEntry.of(
    _player,
    AppSettings.matchRefreshRate,
    'Match refresh rate',
    sub: "Switches the screen to the video's frame rate",
    when: () => Platform.isWindows || Platform.isAndroid,
  );

  // ---- Subtitles

  /// Off is Auto-enable subtitles off; a language turns it back on.
  static void _pickSubtitleLanguage(String l) {
    AppSettings.autoSubtitles.set(l != 'Off');
    if (l != 'Off') AppSettings.subtitleLanguage.set(l);
  }

  static final subtitleLanguage = ChoiceEntry<String>(
    _subtitles,
    AppSettings.subtitleLanguage.key,
    'Default language',
    read: () => AppSettings.subtitlesEnabled ? AppSettings.subtitleLanguage.value : 'Off',
    write: _pickSubtitleLanguage,
    options: () => const ['Off', ...subtitleLanguages],
    label: (l) => l == 'Off' ? 'None (Off)' : l,
    look: ChoiceLook.list,
    fallback: AppSettings.subtitleLanguage.fallback,
    sub: "If a video doesn't have it, no subtitles are loaded. Off: every video starts without subtitles",
    watch: [AppSettings.subtitleLanguage, AppSettings.autoSubtitles],
  );
  static final autoSyncSubtitles = ToggleEntry.of(
    _subtitles,
    AppSettings.autoSyncSubtitles,
    'Sync automatically',
    sub: "Lines downloaded subtitles up with the video's own, or with the voices in it",
  );
  static final captionStyle = GroupEntry(_subtitles, 'Caption style');
  static final subtitleFont = SubtitleFontEntry(
    _subtitles,
    AppSettings.subtitleFont.key,
    'Font',
    sub: 'Go Noto covers every language. Other fonts fall back to it for letters they lack.',
    when: () => !_m3,
    watch: [AppSettings.subtitleFont],
  );
  static final subtitleBold = ToggleEntry.of(_subtitles, AppSettings.subtitleBold, 'Bold');
  static final subtitleItalic = ToggleEntry.of(_subtitles, AppSettings.subtitleItalic, 'Italic');
  static final subtitleSize = RangeEntry.of(
    _subtitles,
    AppSettings.subtitleSize,
    'Text size',
    min: captionSizeMin,
    max: captionSizeMax,
    step: captionSizeStep,
    format: RangeFormat.px,
  );
  static final subtitleColor = ChoiceEntry<int>.of(
    _subtitles,
    AppSettings.subtitleColor,
    'Text colour',
    options: () => captionColors,
    label: (_) => '',
    look: ChoiceLook.colors,
    color: (c) => c,
  );
  static final subtitleSpacing = RangeEntry.of(
    _subtitles,
    AppSettings.subtitleSpacing,
    'Letter spacing',
    min: -20,
    max: 50,
    step: 5,
    format: RangeFormat.tenths,
    zero: 'Normal',
    when: () => !_m3,
  );
  static final backgroundBox = GroupEntry(_subtitles, 'Background box');
  static final subtitleBackground = ChoiceEntry<int>.of(
    _subtitles,
    AppSettings.subtitleBackground,
    'Box',
    options: () => captionBoxLevels,
    label: (v) => v == 0 ? 'None' : '$v%',
    liveSub: () => _m3 ? 'A box behind the text. With no box, the outline below is used.' : 'A box behind the text. With no box, the outline and shadow below are used.',
    watch: [PlayerEngine.changes],
  );
  static final subtitleBackColor = ChoiceEntry<int>.of(
    _subtitles,
    AppSettings.subtitleBackColor,
    'Box colour',
    options: () => captionBoxColors,
    label: (_) => '',
    look: ChoiceLook.colors,
    color: (c) => c,
  );
  static final outlineAndShadow = GroupEntry(_subtitles, 'Outline and shadow', liveTitle: () => _m3 ? 'Outline' : 'Outline and shadow');
  static final subtitleOutline = RangeEntry.of(
    _subtitles,
    AppSettings.subtitleOutline,
    'Outline',
    min: 0,
    max: 80,
    step: 5,
    format: RangeFormat.tenths,
    zero: 'None',
    // (Media3 draws it at one thickness)
    label: (v) => v == 0 ? 'None' : (_m3 ? 'On' : _tenths(v)),
    liveSub: () => _m3 ? 'On or off: Media3 draws it at one thickness' : null,
  );
  static final subtitleOutlineColor = ChoiceEntry<int>.of(
    _subtitles,
    AppSettings.subtitleOutlineColor,
    'Outline colour',
    options: () => captionOutlineColors,
    label: (_) => '',
    look: ChoiceLook.colors,
    color: (c) => c,
  );
  static final subtitleShadow = RangeEntry.of(
    _subtitles,
    AppSettings.subtitleShadow,
    'Shadow',
    min: 0,
    max: 60,
    step: 5,
    format: RangeFormat.tenths,
    zero: 'None',
    when: () => !_m3,
  );
  static final subtitleShadowColor = ChoiceEntry<int>.of(
    _subtitles,
    AppSettings.subtitleShadowColor,
    'Shadow strength',
    options: () => const [0x60000000, 0xA0000000, 0xFF000000],
    label: (v) => switch (v) {
      0x60000000 => 'Soft',
      0xA0000000 => 'Medium',
      _ => 'Strong',
    },
    when: () => !_m3,
  );
  static final subtitleBlur = RangeEntry.of(
    _subtitles,
    AppSettings.subtitleBlur,
    'Soft edges',
    min: 0,
    max: 30,
    step: 5,
    format: RangeFormat.tenths,
    zero: 'Off',
    sub: 'Blurs the outline a little',
    when: () => !_m3,
  );
  static final position = GroupEntry(_subtitles, 'Position');
  static final subtitleTop = ChoiceEntry<bool>.of(
    _subtitles,
    AppSettings.subtitleTop,
    'Place at',
    options: () => const [false, true],
    label: (v) => v ? 'Top' : 'Bottom',
  );
  static final subtitleLift = RangeEntry.of(
    _subtitles,
    AppSettings.subtitleLift,
    'Distance from the edge',
    min: 0,
    max: 45,
    step: 1,
    format: RangeFormat.percent,
    zero: 'Edge',
    sub: "Of the screen's height. Bottom subtitles still move up while the controls show.",
  );
  static final subtitleOnPicture = ToggleEntry.of(
    _subtitles,
    AppSettings.subtitleOnPicture,
    'Keep on the picture',
    sub: "Never put subtitles in a film's black bars",
  );

  // (Media3 leaves styled subtitles as their makers styled them, and an LG or a Samsung TV's
  // player reads them as plain text: nothing to choose there)
  static bool get _assOffered => !_m3 && !LinuxTv.isTv;
  static final styledSubtitles = GroupEntry(
    _subtitles,
    'Styled subtitles',
    sub: 'Anime fansubs (ASS/SSA) often bring their own fonts, colours, signs and karaoke.',
    when: () => _assOffered,
  );
  static final subtitleAss = ChoiceEntry<String>.of(
    _subtitles,
    AppSettings.subtitleAss,
    'Show them',
    options: () => const ['scale', 'force', 'strip'],
    label: (v) => switch (v) {
      'force' => 'Use my style',
      'strip' => 'Plain',
      _ => 'Keep as made',
    },
    liveSub: () => switch (AppSettings.subtitleAss.value) {
      'force' => 'Your font and colours on everything. Signs and karaoke can look wrong.',
      'strip' => 'Plain text in your style: no signs, karaoke or positions.',
      _ => 'As their makers styled them, only scaled to the screen.',
    },
    when: () => _assOffered,
  );
  static final resetCaption = ActionEntry(
    _subtitles,
    'subs.reset',
    'Caption style',
    sub: 'Back to how Bijou draws subtitles out of the box',
    button: 'Reset',
    confirm: 'Reset the caption style on the TV?',
    run: SubtitleStyle.resetCaption,
  );

  // ---- Appearance

  static final themeStyle = ChoiceEntry<String>.of(
    _appearance,
    AppSettings.themeStyle,
    'Style',
    options: () => const ['glow', 'solid'],
    label: (s) => s == 'solid' ? 'Solid' : 'Bijou',
    liveSub: () => AppSettings.themeStyle.value == 'solid'
        ? "Solid: the whole app in your theme's colours, no glow"
        : 'Bijou: deep navy, your theme in the accents and glowing behind the pages',
  );
  // (a TV is always dark)
  static final themeMode = ChoiceEntry<String>.of(
    _appearance,
    AppSettings.themeMode,
    'Light or dark',
    options: () => const ['dark', 'light', 'system'],
    label: (m) => switch (m) {
      'light' => 'Light',
      'system' => 'System',
      _ => 'Dark',
    },
    sub: 'Dark by default. System follows your device',
    when: () => !PlatformDetector.isTV(),
    onPhone: false,
  );
  static final themeId = ChoiceEntry<String>.of(
    _appearance,
    AppSettings.themeId,
    'Look',
    options: () => [for (final t in appThemes) t.id],
    label: (id) => appThemes.where((t) => t.id == id).firstOrNull?.name ?? id,
    color: (id) => appThemes.where((t) => t.id == id).firstOrNull?.swatch.toARGB32() ?? 0,
  );
  static final uiScale = ChoiceEntry<int>.of(
    _appearance,
    AppSettings.uiScale,
    'Interface size',
    options: () => InterfaceScale.steps,
    label: (s) => '$s%',
    sub: 'Everything bigger or smaller, on this device. Smaller fits more on the screen; bigger reads better from across the room',
  );
  static final smoothMotion = ToggleEntry.of(
    _appearance,
    AppSettings.smoothMotion,
    'Smooth motion',
    sub: "Draws Bijou at your screen's fastest refresh rate (90 or 120 Hz) when it has one. Uses a little more battery",
    when: () => SmoothMotion.offered,
    onPhone: false,
  );
  static final home = GroupEntry(_appearance, 'Home');
  static final homeCards = ChoiceEntry<String>.of(
    _appearance,
    AppSettings.homeCards,
    'Cards',
    options: () => [for (final c in HomeCards.values) c.name],
    label: (n) => HomeCards.values.firstWhere((c) => c.name == n, orElse: () => HomeCards.classic).label,
    read: () => HomeLook.cards.name,
    liveSub: () => HomeLook.cards.blurb,
  );
  static final homeCardSize = ChoiceEntry<String>.of(
    _appearance,
    AppSettings.homeCardSize,
    'Card size',
    options: () => [for (final s in HomeCardSize.values) s.name],
    label: (n) => HomeCardSize.values.firstWhere((s) => s.name == n, orElse: () => HomeCardSize.standard).label,
    read: () => HomeLook.size.name,
    sub: 'Larger reads better from across the room; smaller fits more on the screen',
  );
  static final homeHero = ToggleEntry.of(
    _appearance,
    AppSettings.homeHero,
    'Hero carousel',
    sub: 'The big slideshow of featured titles at the top. Off: Home is only rows',
  );
  static final homeCategories = ToggleEntry.of(
    _appearance,
    AppSettings.homeCategories,
    'Genre and collection cards',
    sub: "Explore genres, and each addon's More from cards. Off: they're still in Discover",
  );
  static final homeAddonRows = ToggleEntry.of(
    _appearance,
    AppSettings.homeAddonRows,
    'Addon rows',
    sub: "Your Stremio addons' catalogs as rows on Home. Off: Home leaves them out; they're still in Discover",
  );
  static final homePluginRows = ToggleEntry.of(
    _appearance,
    AppSettings.homePluginRows,
    'Plugin rows',
    sub: "Your plugin repositories' catalogs as rows on Home. Off: Home leaves them out; they're still in Discover",
  );
  static final homeLogos = ChoiceEntry<bool>.of(
    _appearance,
    AppSettings.homeLogos,
    'On backdrop cards',
    options: () => const [true, false],
    label: (v) => v ? 'Logo' : 'Name',
    sub: "The title's logo art, or its name in plain letters",
  );
  static final homeNames = ToggleEntry.of(
    _appearance,
    AppSettings.homeNames,
    'Names under posters',
    sub: "The title and its year under every poster: Home, Discover, Movies, TV Shows, Anime, My List and a title's rows. On a TV they're always there",
  );
  static final unreleased = ChoiceEntry<String>.of(
    _appearance,
    AppSettings.unreleased,
    'Unreleased titles',
    options: () => [for (final m in UnreleasedMode.values) m.name],
    label: (n) => UnreleasedMode.values.firstWhere((m) => m.name == n, orElse: () => UnreleasedMode.browse).label,
    read: () => Unreleased.mode.name,
    liveSub: () => Unreleased.mode.blurb,
  );
  static final titlePages = GroupEntry(_appearance, 'Title pages and the player');
  static final franchise = ToggleEntry.of(
    _appearance,
    AppSettings.franchise,
    'Complete franchise',
    sub: "A film's page lists every film of its series, numbered in release order, in a Franchise tab",
  );
  static final preferSeasonGroups = ToggleEntry.of(
    _appearance,
    AppSettings.preferSeasonGroups,
    'Prefer "Seasons" order',
    sub: "Splits a show's episodes by its Seasons group on TMDB when it has one. Off: TMDB's default. Any show can be set by itself, over its episode list",
  );
  static final contentWarning = ToggleEntry.of(
    _appearance,
    AppSettings.contentWarning,
    'Content warning',
    sub: "For a few seconds when a film or an episode starts: its age rating and what's in it "
        '(violence, language, nudity, drugs), top left',
  );
  static final playSideways = ToggleEntry.of(
    _appearance,
    AppSettings.playSideways,
    'Play videos sideways',
    sub: 'The player turns the screen sideways by itself. Off: it follows how you hold your phone',
    when: () => _handheld,
    onPhone: false,
  );
  static final interface = GroupEntry(_appearance, 'Interface');
  static final lean = ToggleEntry(
    _appearance,
    'device.lean',
    'Lighter interface',
    read: () => Lean.on,
    write: Lean.choose,
    sub: 'Fewer animations and effects, so Bijou stays quick on this TV. Switch it off for the full look if your TV keeps up',
    watch: [Lean.changes],
  );
  static final frameTiming = ToggleEntry.of(
    _appearance,
    AppSettings.frameTiming,
    'Show frame timing',
    sub: 'Graphs of how long each frame takes to draw, over every page, with the renderer, the picture memory in use and the screen size. For testing: a photo of it shows how this TV copes',
  );
  static final renderer = ChoiceEntry<String>.of(
    _appearance,
    AppSettings.renderer,
    'Renderer',
    options: () => const ['', 'skia', 'impeller'],
    label: (v) => switch (v) {
      'skia' => 'Skia',
      'impeller' => 'Impeller',
      _ => 'Automatic',
    },
    read: () {
      final v = AppSettings.renderer.value;
      return const ['skia', 'impeller'].contains(v) ? v : '';
    },
    liveSub: () {
      final auto = DevicePerformance.rendererAutomatic, now = DevicePerformance.renderer;
      return 'What draws Bijou. One can be quicker than the other on a given TV: compare them with the frame timing. '
          'Automatic picks for this TV${auto == null ? '' : ' ($auto here)'}. A change applies the next time Bijou starts'
          '${now == null ? '' : '; $now draws it now'}';
    },
    when: () => defaultTargetPlatform == TargetPlatform.android,
  );
  static final navOrder = NavOrderEntry(
    _appearance,
    'nav',
    'Navigation',
    sub: 'The sections in the navbar, in order. Switch one off to hide it. Bijou opens on the first one showing.',
    watch: [NavLayout.changes],
  );
  static final phoneNav = ChoiceEntry<String>.of(
    _appearance,
    AppSettings.phoneNav,
    'Phone navbar',
    options: () => const ['slide', 'more'],
    label: (v) => v == 'more' ? 'More button' : 'Sliding',
    liveSub: () => AppSettings.phoneNav.value == 'more' ? 'The first sections, and the rest behind More' : 'Every section, in a bar you slide sideways',
    when: () => !PlatformDetector.isTV(),
    onPhone: false,
  );

  // ---- Addons

  static final addonsAutoUpdate = ToggleEntry.of(
    _addons,
    AppSettings.addonsAutoUpdate,
    'Auto-update addons & repos on launch',
    sub: 'Checks installed addon manifests and plugin repositories once a day automatically',
  );
  static final tmdbKey = TmdbKeyEntry(
    _addons,
    'tmdb.key',
    'TMDB key',
    sub: "Your own key from themoviedb.org, used instead of Bijou's. Kept in this TV's keychain; it never goes to your Bijou account.",
    watch: [TmdbKey.own],
  );
  static final addons = CustomEntry(_addons, CustomKind.addons, 'addons', 'Your addons', sub: 'Paste a Stremio addon link to install it on the TV.');

  // ---- Debrid

  static final debridProvider = ChoiceEntry<String>.of(
    _debrid,
    AppSettings.debridProvider,
    'Service',
    options: () => ['', for (final p in DebridProvider.values) p.id],
    label: (id) => DebridProvider.values.where((p) => p.id == id).firstOrNull?.label ?? 'None',
    sub: 'A debrid service downloads the torrent on its own servers and streams it to you over HTTPS. Nothing is shared peer to peer from your device.',
  );
  static final debridKey = DebridKeyEntry(
    _debrid,
    'debrid.key',
    'Key',
    liveTitle: () => Debrid.provider == null ? 'Key' : '${Debrid.provider!.label} key',
    sub: "Kept in this device's keychain. It never goes to your Bijou account.",
    watch: [AppSettings.debridProvider, Debrid.keyed],
  );
  static final debridOn = ToggleEntry.of(
    _debrid,
    AppSettings.debridOn,
    'Play torrents through debrid',
    liveSub: () {
      final p = Debrid.provider;
      return Debrid.active
          ? 'On: torrents play from ${Debrid.name} instead of peer to peer.'
          : p == null
          ? 'Pick a service and save its key first.'
          : !Debrid.keyed.value.contains(p)
          ? 'Save your ${p.label} key first.'
          : 'Off: torrents play peer to peer (when P2P streaming is allowed in Playback).';
    },
    watch: [AppSettings.debridProvider, Debrid.keyed],
  );
  static final syncDebridKeys = ToggleEntry(
    _debrid,
    AppSettings.syncDebridKeys.key,
    'Sync debrid keys across my devices',
    read: () => AppSettings.syncDebridKeys.value,
    write: (on) {
      AppSettings.syncDebridKeys.set(on);
      if (on) Debrid.syncRevision.value++;
    },
    sub: 'Opt-in: saves your debrid API keys to your Bijou account so other signed-in devices receive them automatically',
    watch: [AppSettings.syncDebridKeys],
  );

  // ---- Lists and tracking

  static final trackAniList = ToggleEntry.of(_lists, AppSettings.trackAniList, 'Update AniList progress', sub: 'Anime episodes you finish here count there');
  static final trackRewatches = ToggleEntry.of(
    _lists,
    AppSettings.trackRewatches,
    'Count rewatches',
    sub: 'Finishing episode 1 of something you completed starts a rewatch there',
  );
  static final simkl = GroupEntry(_lists, 'Simkl');
  static final simklScrobble = ToggleEntry.of(_lists, AppSettings.simklScrobble, 'Scrobble what I watch', sub: 'Films, shows and anime, as you play them');
  static final simklList = ToggleEntry.of(_lists, AppSettings.simklList, 'Sync My List', sub: 'Adding here puts it on your Simkl plan to watch');
  static final simklHistory = ToggleEntry.of(
    _lists,
    AppSettings.simklHistory,
    'History removals reach Simkl',
    sub: 'Removing a title from History here also clears its watch history on Simkl',
  );
  static final trakt = GroupEntry(_lists, 'Trakt');
  static final traktScrobble = ToggleEntry.of(_lists, AppSettings.traktScrobble, 'Scrobble what I watch', sub: 'Films, shows and anime, as you play them');
  static final traktList = ToggleEntry.of(_lists, AppSettings.traktList, 'Sync My List', sub: 'Adding here puts it on your Trakt watchlist');
  static final traktHistory = ToggleEntry.of(
    _lists,
    AppSettings.traktHistory,
    'History removals reach Trakt',
    sub: 'Removing a title from History here also removes the plays Bijou sent to Trakt',
  );

  // ---- Profile and more

  static final displayName = TextEntry.of(_profile, AppSettings.displayName, 'Display name', max: 24, placeholder: 'Your name');
  static final hideSpoilers = ToggleEntry.of(_profile, AppSettings.hideSpoilers, 'Hide spoilers (Spoiler Guard)', sub: 'Hides episode descriptions, overviews and ratings');
  static final hideCopyAndDownload = ToggleEntry.of(
    _profile,
    AppSettings.hideCopyAndDownload,
    'Hide Copy Link & Download buttons',
    sub: 'Hides link copying and download actions in player & sources',
  );
  static final disableTorrentDebrid = ToggleEntry.of(
    _profile,
    AppSettings.disableTorrentDebrid,
    'Disable Torrent & Debrid sources',
    sub: 'Direct HTTPS/server streams only',
  );
  static final updateAuto = ToggleEntry.of(
    _profile,
    AppSettings.updateAuto,
    'Check for updates automatically',
    sub: 'Looks for a new version when Bijou starts, and tells you',
  );

  /// Every entry, in the phone's order: section by section, as Settings has them.
  static final List<CatalogueEntry> all = List.unmodifiable(<CatalogueEntry>[
    // Playback
    autoplayBest,
    autoSourceSwap,
    hideCamStreams,
    preferExternalPlayer,
    externalPlayerName,
    tvConverter,
    p2pStreaming,
    preferredQuality,
    audioLanguage,
    audioServers,
    autoNext,
    autoNextSeconds,
    autoSubtitles,
    gamepad,
    seekSeconds,
    skipButtons,
    ...skips,
    network,
    dns,
    dnsAddress,
    autoPip,
    brightness,
    // Torrents
    torrentMemory,
    torrentPreload,
    torrentConnections,
    torrentUpload,
    publicTrackers,
    trackers,
    // Sound and picture
    engine,
    mpvHandOver,
    videoDecoding,
    avoidSoftwareAv1,
    audioDelay,
    audioChannels,
    volumeLevelling,
    audioPassthrough,
    upscaler,
    ambientLight,
    hdrOutput,
    matchRefreshRate,
    // Subtitles
    subtitleLanguage,
    autoSyncSubtitles,
    captionStyle,
    subtitleFont,
    subtitleBold,
    subtitleItalic,
    subtitleSize,
    subtitleColor,
    subtitleSpacing,
    backgroundBox,
    subtitleBackground,
    subtitleBackColor,
    outlineAndShadow,
    subtitleOutline,
    subtitleOutlineColor,
    subtitleShadow,
    subtitleShadowColor,
    subtitleBlur,
    position,
    subtitleTop,
    subtitleLift,
    subtitleOnPicture,
    styledSubtitles,
    subtitleAss,
    resetCaption,
    // Appearance
    themeStyle,
    themeMode,
    themeId,
    uiScale,
    smoothMotion,
    home,
    homeCards,
    homeCardSize,
    homeHero,
    homeCategories,
    homeAddonRows,
    homePluginRows,
    homeLogos,
    homeNames,
    unreleased,
    titlePages,
    franchise,
    preferSeasonGroups,
    contentWarning,
    playSideways,
    interface,
    lean,
    frameTiming,
    renderer,
    navOrder,
    phoneNav,
    // Addons
    addonsAutoUpdate,
    tmdbKey,
    addons,
    // Debrid
    debridProvider,
    debridKey,
    debridOn,
    syncDebridKeys,
    // Lists and tracking
    trackAniList,
    trackRewatches,
    simkl,
    simklScrobble,
    simklList,
    simklHistory,
    trakt,
    traktScrobble,
    traktList,
    traktHistory,
    // Profile and more
    displayName,
    hideSpoilers,
    hideCopyAndDownload,
    disableTorrentDebrid,
    updateAuto,
  ]);

  /// The entry with [id], if there is one.
  static CatalogueEntry? byId(String id) => all.where((e) => e.id == id).firstOrNull;
}
