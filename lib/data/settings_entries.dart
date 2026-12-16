import 'package:flutter/foundation.dart';

import '../core/nav_sections.dart' show NavItem, NavLayout;
import '../core/platform/tizen_tv.dart';
import 'app_settings.dart';
import 'catalog/tmdb_key.dart' show TmdbKey;
import 'net.dart' show EncryptedDns;
import 'playback/player_engine.dart';
import 'settings_catalogue.dart' show SettingsCatalogue;
import 'sources/debrid/debrid.dart';
import 'sources/torrents.dart';
import 'subtitles/subtitle_style.dart';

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

  bool get available => switch (this) {
    torrents => Torrents.supported,
    // An LG or a Samsung TV plays through its own player, which takes none of the sound and
    // picture options (the TV's own settings are where its sound and picture are set).
    player => !LinuxTv.isTv,
    _ => true,
  };

  List<CatalogueEntry> get entries => [for (final e in SettingsCatalogue.all) if (e.section == this) e];
}

enum CatalogueKind { group, toggle, choice, range, text, action, custom }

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

  /// Stable: the phone sends changes back by it.
  final String id;
  final String _title;
  final String? _sub;
  final String Function()? _liveTitle;
  final String? Function()? _liveSub;
  final bool Function()? _when;
  final List<Listenable> _watch;

  final bool onPhone;

  CatalogueKind get kind;

  String get title => _liveTitle?.call() ?? _title;
  String? get subtitle => _liveSub != null ? _liveSub() : _sub;

  bool get available => section.available && (_when?.call() ?? true);

  List<Listenable> get watched => _watch;
}

class GroupEntry extends CatalogueEntry {
  GroupEntry(CatalogueSection section, String title, {super.sub, super.liveTitle, super.when})
    : super(section, 'group.$title', title);
  @override
  CatalogueKind get kind => CatalogueKind.group;
}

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

  final String? spoken;

  @override
  CatalogueKind get kind => CatalogueKind.toggle;
}

enum ChoiceLook { segments, list, colors }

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

  final int Function(T)? color;

  final T? fallback;

  R typed<R>(R Function<V>(ChoiceEntry<V> e) f) => f<T>(this);

  @override
  CatalogueKind get kind => CatalogueKind.choice;
}

enum RangeFormat {
  plain('plain'),
  px('plain'),
  tenths('tenths'),
  percent('percent'),
  delay('delay');

  const RangeFormat(this.phone);
  final String phone;
}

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

  final String? zero;
  final String Function(int)? _label;
  final int fallback;

  bool holds(int n) => n >= min && n <= max && (n - min) % step == 0;

  String label(int n) {
    if (_label case final l?) return l(n);
    if (n == 0 && zero != null) return zero!;
    return switch (format) {
      RangeFormat.tenths => tenthsLabel(n),
      RangeFormat.percent => '$n%',
      RangeFormat.delay => '${n > 0 ? '+' : '−'}${(n.abs() / 1000).toStringAsFixed(2)} s',
      RangeFormat.px => '${n}px',
      RangeFormat.plain => '$n',
    };
  }

  @override
  CatalogueKind get kind => CatalogueKind.range;
}

class TextEntry extends ValueEntry<String> {
  TextEntry.of(CatalogueSection section, Setting<String> s, String title, {required this.max, this.placeholder, super.sub, super.when, super.onPhone})
    : super(section, s.key, title, read: () => s.value, write: s.set, watch: [s]);
  final int max;
  final String? placeholder;
  @override
  CatalogueKind get kind => CatalogueKind.text;
}

class ActionEntry extends CatalogueEntry {
  ActionEntry(super.section, super.id, super._title, {required this.button, required this.confirm, required this.run, super.sub, super.when, super.onPhone});
  final String button;
  final String confirm;
  final void Function() run;
  @override
  CatalogueKind get kind => CatalogueKind.action;
}

/// A refusal's words end without a full stop: the TV shows them as they are, the phone as a sentence.
enum CustomKind { dns, dnsAddress, trackers, subtitleFont, navOrder, addons, tmdbKey, debridKey }

class CustomEntry extends CatalogueEntry {
  CustomEntry(super.section, this.custom, super.id, super._title, {super.sub, super.liveTitle, super.liveSub, super.when, super.onPhone, super.watch});
  final CustomKind custom;
  @override
  CatalogueKind get kind => CatalogueKind.custom;
}

class DnsEntry extends CustomEntry {
  DnsEntry(CatalogueSection section, String id, String title, {super.sub, super.watch}) : super(section, CustomKind.dns, id, title);

  String get value => EncryptedDns.choice;
  List<String> get options => EncryptedDns.choices;
  String label(String choice) => EncryptedDns.label(choice);

  String get coverage => EncryptedDns.coverage(media3: PlayerEngine.isMedia3, tvPlayer: LinuxTv.isTv);

  bool needsAddress(String choice) => choice == EncryptedDns.custom && EncryptedDns.parseAddress(AppSettings.dnsUrl.value) == null;

  String? validate(String choice) => !options.contains(choice)
      ? "That isn't one of the choices"
      : needsAddress(choice)
      ? 'Type your server\'s address in "Custom DNS server" below first'
      : null;

  bool take(String choice) {
    if (validate(choice) != null) return false;
    AppSettings.dns.set(choice);
    return true;
  }
}

class DnsAddressEntry extends CustomEntry {
  DnsAddressEntry(CatalogueSection section, String id, String title, {super.sub, super.watch}) : super(section, CustomKind.dnsAddress, id, title);

  static const max = 500;

  String get value => AppSettings.dnsUrl.value;

  Uri? get server => EncryptedDns.server;

  @visibleForTesting
  Future<String?> Function(Uri server)? debugCheck;

  String? validate(String raw) =>
      EncryptedDns.parseAddress(raw) == null ? "That isn't a DNS-over-HTTPS address. It looks like https://dns.example.com/dns-query" : null;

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

class TrackersEntry extends CustomEntry {
  TrackersEntry(CatalogueSection section, String id, String title, {super.liveSub, super.watch}) : super(section, CustomKind.trackers, id, title);

  static const max = 4000;

  List<String> get value => Torrents.yourTrackers;

  ({int saved, int leftOut}) take(String text) {
    final list = Torrents.trackersIn(text);
    AppSettings.torrentTrackers.set(list.join('\n'));
    final words = text.split(RegExp(r'[\s,]+')).where((w) => w.isNotEmpty).toSet();
    return (saved: list.length, leftOut: words.length - list.length);
  }
}

class SubtitleFontEntry extends CustomEntry {
  SubtitleFontEntry(CatalogueSection section, String id, String title, {super.sub, super.when, super.watch})
    : super(section, CustomKind.subtitleFont, id, title);

  /// The family saved: '' is the bundled default.
  String get value => AppSettings.subtitleFont.value;

  static String valueOf(String family) => family == SubtitleStyle.defaultFamily ? '' : family;

  void take(String family) => AppSettings.subtitleFont.set(valueOf(family));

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

class NavOrderEntry extends CustomEntry {
  NavOrderEntry(CatalogueSection section, String id, String title, {super.sub, super.watch}) : super(section, CustomKind.navOrder, id, title);

  static const minOn = 1;

  List<NavItem> get value => NavLayout.all;
  bool isOn(NavItem s) => NavLayout.visible.contains(s);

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

  void reset() => NavLayout.reset();
}

class TmdbKeyEntry extends CustomEntry {
  TmdbKeyEntry(CatalogueSection section, String id, String title, {super.sub, super.watch}) : super(section, CustomKind.tmdbKey, id, title);

  static const max = 2000;

  bool get saved => TmdbKey.own.value;

  Future<String?> take(String key) async {
    try {
      return await TmdbKey.save(key) ? null : "TMDB didn't accept that key. Check you copied all of it";
    } catch (_) {
      return "Couldn't reach TMDB. Try again in a moment";
    }
  }

  Future<void> remove() => TmdbKey.remove();
}

class DebridKeyEntry extends CustomEntry {
  DebridKeyEntry(CatalogueSection section, String id, String title, {super.liveTitle, super.sub, super.watch})
    : super(section, CustomKind.debridKey, id, title);

  static const max = 500;

  DebridProvider? get provider => Debrid.provider;

  bool get saved => Debrid.keyed.value.contains(provider);

  Future<String> keyOf(DebridProvider p) async => await Debrid.keyOf(p) ?? '';

  Future<String?> accountOf(DebridProvider p, String key) async {
    final user = await Debrid.verify(p, key);
    return user == null ? null : Debrid.describe(user);
  }

  String savedRefused(DebridProvider p) => "${p.label} didn't accept the saved key. Paste a new one";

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

String tenthsLabel(int n) => (n / 10).toStringAsFixed(n % 10 == 0 ? 0 : 1);
