import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart';

import '../../core/nav_sections.dart';
import '../app_settings.dart';
import '../catalog/tmdb_key.dart' show TmdbKey;
import '../net.dart' show EncryptedDns;
import '../settings_catalogue.dart';
import '../sources/addons.dart';
import '../sources/debrid/debrid.dart';
import '../sources/torrents.dart';
import '../subtitles/subtitle_style.dart';

/// Edit on your phone: the settings catalogue (data/settings_catalogue.dart) drawn for the phone
/// page, in the catalogue's order and words. The phone page draws whatever this sends (it knows
/// controls, not settings), so a setting added to the catalogue shows up there with no change to
/// the page. Every change that comes back is checked against what is described before anything is
/// set: a change the TV doesn't offer is dropped.

/// A line the phone shows under something after the TV acted on it.
class PhoneNote {
  const PhoneNote(this.text, {this.bad = false});
  final String text;
  final bool bad;
  Map<String, Object?> toJson() => {'text': text, if (bad) 'bad': true};
}

/// What a change from the phone did: [what] for the TV's own screen ("Text size: 32"), [note]
/// for the phone, next to what changed.
class PhoneTook {
  const PhoneTook(this.what, [this.note]);
  final String? what;
  final PhoneNote? note;
}

abstract class PhoneItem {
  PhoneItem(this.id, this.title, [this.sub]);
  final String id;
  final String title;
  final String? sub;
  String get kind;
  Map<String, Object?> get fields => const {};

  /// What changes what this shows, so the TV sends its settings again.
  List<Listenable> get watched => const [];

  Map<String, Object?> toJson() => {'id': id, 'kind': kind, 'title': title, 'sub': ?sub, ...fields};

  /// Takes a change from the phone. Null: it made no sense here, and nothing changed.
  Future<PhoneTook?> take(Map<String, Object?> change);
}

class PhoneSection {
  const PhoneSection(this.id, this.title, this.blurb, this.items);
  final String id;
  final String title;
  final String blurb;
  final List<PhoneItem> items;
  Map<String, Object?> toJson() => {'id': id, 'title': title, 'blurb': blurb, 'items': [for (final i in items) i.toJson()]};
}

/// A heading inside a section.
class _Group extends PhoneItem {
  _Group(String title) : super('group.$title', title);
  @override
  String get kind => 'group';
  @override
  Future<PhoneTook?> take(Map<String, Object?> change) async => null;
}

/// An entry of the catalogue, drawn for the phone: its words, and what changes them.
abstract class _Entry<E extends CatalogueEntry> extends PhoneItem {
  _Entry(this.entry) : super(entry.id, entry.title, entry.subtitle);
  final E entry;
  @override
  List<Listenable> get watched => entry.watched;
}

class _Toggle extends _Entry<ToggleEntry> {
  _Toggle(super.entry);
  @override
  String get kind => 'toggle';
  @override
  Map<String, Object?> get fields => {'value': entry.read()};
  @override
  Future<PhoneTook?> take(Map<String, Object?> change) async {
    final v = change['v'];
    if (v is! bool) return null;
    entry.write(v);
    return PhoneTook('${entry.spoken ?? title}: ${v ? 'on' : 'off'}');
  }
}

/// One of a few values: pills (`choice`), colour dots (`colors`), or a list for long ones
/// (`select`).
class _Choice<T> extends _Entry<ChoiceEntry<T>> {
  _Choice(super.entry);
  @override
  String get kind => switch (entry.look) {
    ChoiceLook.segments => 'choice',
    ChoiceLook.list => 'select',
    ChoiceLook.colors => 'colors',
  };
  @override
  Map<String, Object?> get fields => {
    'value': entry.read(),
    'options': [
      for (final v in entry.options) {'v': v, 'l': entry.label(v), if (entry.color?.call(v) case final c?) 'c': cssColor(c)},
    ],
  };
  @override
  Future<PhoneTook?> take(Map<String, Object?> change) async {
    final v = change['v'];
    for (final o in entry.options) {
      if (o == v || (o is int && v is num && v == o)) {
        entry.write(o);
        final l = entry.label(o);
        return PhoneTook(l.isEmpty ? title : '$title: $l');
      }
    }
    return null;
  }
}

/// A number stepped through with − and +. `fmt` says how the phone writes it: `tenths` (25 is
/// 2.5), `percent`, `delay` (milliseconds as ±s), or `plain`; `zero` is what 0 is called.
class _Stepper extends _Entry<RangeEntry> {
  _Stepper(super.entry);
  @override
  String get kind => 'stepper';
  @override
  Map<String, Object?> get fields => {
    'value': entry.read(),
    'min': entry.min,
    'max': entry.max,
    'step': entry.step,
    'fmt': entry.format.phone,
    'zero': ?entry.zero,
  };
  @override
  Future<PhoneTook?> take(Map<String, Object?> change) async {
    final v = change['v'];
    if (v is! num || v != v.roundToDouble()) return null;
    final n = v.toInt();
    if (!entry.holds(n)) return null;
    entry.write(n);
    // (the TV's screen says a size as the phone writes it: a number)
    return PhoneTook('$title: ${entry.format == RangeFormat.px ? '$n' : entry.label(n)}');
  }
}

class _Text extends _Entry<TextEntry> {
  _Text(super.entry);
  @override
  String get kind => 'text';
  @override
  Map<String, Object?> get fields => {'value': entry.read(), 'max': entry.max, 'placeholder': ?entry.placeholder};
  @override
  Future<PhoneTook?> take(Map<String, Object?> change) async {
    final v = change['v'];
    if (v is! String) return null;
    final t = v.trim();
    if (t.isEmpty || t.length > entry.max) return null;
    entry.write(t);
    return PhoneTook('$title: $t');
  }
}

class _Action extends _Entry<ActionEntry> {
  _Action(super.entry);
  @override
  String get kind => 'action';
  @override
  Map<String, Object?> get fields => {'button': entry.button, 'confirm': entry.confirm};
  @override
  Future<PhoneTook?> take(Map<String, Object?> change) async {
    entry.run();
    return PhoneTook('$title: reset');
  }
}

/// Your trackers, typed on the phone: addresses split by spaces, commas or lines. Empty clears them.
class _Trackers extends PhoneItem {
  _Trackers(CustomEntry e) : super(e.id, e.title, 'Added to every torrent. Separate them with spaces');
  @override
  String get kind => 'text';
  @override
  Map<String, Object?> get fields => {'value': Torrents.yourTrackers.join(' '), 'max': 4000, 'placeholder': 'udp://tracker.example.org:1337/announce'};
  @override
  List<Listenable> get watched => [AppSettings.torrentTrackers];
  @override
  Future<PhoneTook?> take(Map<String, Object?> change) async {
    final v = change['v'];
    if (v is! String || v.length > 4000) return null;
    final list = Torrents.trackersIn(v);
    AppSettings.torrentTrackers.set(list.join('\n'));
    return PhoneTook('Your trackers: ${list.length}');
  }
}

/// A list in an order of your own, each one on or off: the navbar.
class _Order<T> extends PhoneItem {
  _Order(
    String id,
    String title, {
    String? sub,
    required this.list,
    required this.idOf,
    required this.labelOf,
    required this.isOn,
    required this.setOrder,
    required this.setOn,
    required this.reset,
    required this.watched,
    this.minOn = 1,
  }) : super(id, title, sub);
  final List<T> Function() list;
  final String Function(T) idOf;
  final String Function(T) labelOf;
  final bool Function(T) isOn;
  final void Function(List<T>) setOrder;
  final void Function(T, bool) setOn;
  final void Function() reset;
  final int minOn;
  @override
  final List<Listenable> watched;
  @override
  String get kind => 'order';
  @override
  Map<String, Object?> get fields => {
    'items': [for (final x in list()) {'id': idOf(x), 'l': labelOf(x), 'on': isOn(x)}],
    'minOn': minOn,
    'reset': 'Default order',
  };
  @override
  Future<PhoneTook?> take(Map<String, Object?> change) async {
    if (change['reset'] == true) {
      reset();
      return PhoneTook('$title: default order');
    }
    final order = change['order'];
    final off = change['off'];
    if (order is! List || off is! List) return null;
    final now = list();
    final byId = {for (final x in now) idOf(x): x};
    final ids = order.whereType<String>().toList();
    // the same ones, each once: nothing added, nothing lost
    if (ids.length != now.length || ids.toSet().length != ids.length || !ids.every(byId.containsKey)) return null;
    final offIds = off.whereType<String>().toSet();
    if (now.length - offIds.where(byId.containsKey).length < minOn) return null;
    setOrder([for (final id in ids) byId[id] as T]);
    // switched on before any goes off, so the last one showing is never the one asked to go
    for (final x in now) {
      if (!offIds.contains(idOf(x))) setOn(x, true);
    }
    for (final x in now) {
      if (offIds.contains(idOf(x))) setOn(x, false);
    }
    return PhoneTook('$title: changed');
  }
}

/// Stremio addons: the list, Remove, and Install from a link pasted on the phone. Their links
/// can hold keys, so only names go to the phone; an addon is known there by a hash of its link.
class _Addons extends PhoneItem {
  _Addons(CustomEntry e) : super(e.id, e.title, e.subtitle);
  @override
  String get kind => 'addons';
  static String _idOf(Addon a) => sha256.convert(utf8.encode(a.manifestUrl)).toString().substring(0, 16);
  @override
  Map<String, Object?> get fields => {
    'placeholder': 'https://…/manifest.json  or  stremio://…',
    'items': [
      for (final a in Addons.list.value)
        {
          'id': _idOf(a),
          'l': a.name,
          'sub': [a.streams && a.subtitles ? 'Sources and subtitles' : (a.streams ? 'Sources' : 'Subtitles'), if (a.builtIn) 'built in', if (!a.enabled) 'off'].join(' · '),
          'removable': a.source.actions.remove,
        },
    ],
  };
  @override
  List<Listenable> get watched => [Addons.list];
  @override
  Future<PhoneTook?> take(Map<String, Object?> change) async {
    final add = change['add'];
    if (add is String && add.trim().isNotEmpty && add.length <= 2000) {
      try {
        final a = await Addons.install(add.trim());
        final what = a.streams && a.subtitles ? ' (sources and subtitles)' : a.streams ? ' (sources)' : ' (subtitles)';
        return PhoneTook('Installed ${a.name}', PhoneNote('${a.name} is installed$what.'));
      } catch (e) {
        return PhoneTook(null, PhoneNote('$e', bad: true));
      }
    }
    final remove = change['remove'];
    if (remove is String) {
      final a = Addons.list.value.where((x) => _idOf(x) == remove && x.source.actions.remove).firstOrNull;
      if (a == null) return null;
      Addons.remove(a);
      return PhoneTook('Removed ${a.name}', PhoneNote('${a.name} is removed.'));
    }
    return null;
  }
}

/// The debrid key, typed (or pasted) on the phone: checked with the service, then kept in the
/// TV's keychain like one typed on the TV. It never comes back to the phone.
class _DebridKey extends PhoneItem {
  _DebridKey(CustomEntry e) : super(e.id, e.title, e.subtitle);
  @override
  String get kind => 'secret';
  @override
  Map<String, Object?> get fields {
    final p = Debrid.provider;
    if (p == null) return {'value': '', 'placeholder': 'Pick a service first'};
    return {
      'value': Debrid.keyed.value.contains(p) ? 'saved' : '',
      'placeholder': 'Paste your ${p.label} API key',
      'href': p.keyPage,
      'hrefLabel': 'Where to find your ${p.label} key',
      'button': 'Save',
    };
  }

  @override
  List<Listenable> get watched => [AppSettings.debridProvider, Debrid.keyed];
  @override
  Future<PhoneTook?> take(Map<String, Object?> change) async {
    final key = change['v'];
    final p = Debrid.provider;
    if (key is! String || key.trim().isEmpty || key.length > 500) return null;
    if (p == null) return const PhoneTook(null, PhoneNote('Pick a service first.', bad: true));
    final user = await Debrid.verify(p, key.trim());
    if (user == null) return PhoneTook(null, PhoneNote("${p.label} didn't accept that key. Check you copied all of it.", bad: true));
    await Debrid.saveKey(p, key.trim());
    return PhoneTook('Connected to ${p.label}', PhoneNote('Connected to ${p.label}. ${Debrid.describe(user)}'.trim()));
  }
}

/// Your own TMDB key, pasted on the phone: checked with TMDB, then kept in the TV's keychain like
/// one typed on the TV, and used instead of VyseTV's. It never comes back to the phone.
class _TmdbKey extends PhoneItem {
  _TmdbKey(CustomEntry e) : super(e.id, e.title, e.subtitle);
  @override
  String get kind => 'secret';
  @override
  Map<String, Object?> get fields => {
    'value': TmdbKey.own.value ? 'saved' : '',
    'placeholder': 'Paste your API key or API Read Access Token',
    'href': 'https://www.themoviedb.org/settings/api',
    'hrefLabel': 'Where to find your TMDB key',
    'button': 'Save',
  };

  @override
  List<Listenable> get watched => [TmdbKey.own];
  @override
  Future<PhoneTook?> take(Map<String, Object?> change) async {
    final key = change['v'];
    if (key is! String || key.trim().isEmpty || key.length > 2000) return null;
    try {
      if (!await TmdbKey.save(key)) return const PhoneTook(null, PhoneNote("TMDB didn't accept that key. Check you copied all of it.", bad: true));
      return const PhoneTook('Your TMDB key is used now', PhoneNote('Saved. TMDB is asked with your key now.'));
    } catch (_) {
      return const PhoneTook(null, PhoneNote("Couldn't reach TMDB. Try again in a moment.", bad: true));
    }
  }
}

/// Encrypted DNS (EncryptedDns, data/net.dart): off, a preset, or Custom, which needs its
/// server's address first ([_DnsAddress]).
class _Dns extends PhoneItem {
  // (what it covers here said after what it does: the TV says it under the choices)
  _Dns(CustomEntry e) : super(e.id, e.title, '${e.subtitle} ${SettingsCatalogue.dnsCoverage}');
  @override
  String get kind => 'select';
  @override
  Map<String, Object?> get fields => {
    'value': EncryptedDns.choice,
    'options': [for (final c in EncryptedDns.choices) {'v': c, 'l': EncryptedDns.label(c)}],
  };
  @override
  List<Listenable> get watched => [AppSettings.dns, AppSettings.dnsUrl];
  @override
  Future<PhoneTook?> take(Map<String, Object?> change) async {
    final v = change['v'];
    if (v is! String || !EncryptedDns.choices.contains(v)) return null;
    if (v == EncryptedDns.custom && EncryptedDns.parseAddress(AppSettings.dnsUrl.value) == null) {
      return const PhoneTook(null, PhoneNote('Type your server\'s address in "Custom DNS server" below first.', bad: true));
    }
    AppSettings.dns.set(v);
    return PhoneTook('Encrypted DNS: ${EncryptedDns.label(v)}');
  }
}

/// The Custom DNS-over-HTTPS server, typed on the phone: asked for a name first, then saved and
/// used, as Check and save does on the TV.
class _DnsAddress extends PhoneItem {
  _DnsAddress(CustomEntry e) : super(e.id, e.title, e.subtitle);
  @override
  String get kind => 'text';
  @override
  Map<String, Object?> get fields => {'value': AppSettings.dnsUrl.value, 'max': 500, 'placeholder': 'https://dns.example.com/dns-query'};
  @override
  List<Listenable> get watched => [AppSettings.dnsUrl];
  @override
  Future<PhoneTook?> take(Map<String, Object?> change) async {
    final v = change['v'];
    if (v is! String || v.trim().isEmpty || v.length > 500) return null;
    final problem = await EncryptedDns.chooseCustom(v);
    if (problem != null) return PhoneTook(null, PhoneNote('$problem.', bad: true));
    return PhoneTook('Encrypted DNS: your server', PhoneNote('Saved. Names are looked up with ${EncryptedDns.server} now.'));
  }
}

String cssColor(int argb) {
  String hex(int v) => v.toRadixString(16).padLeft(2, '0');
  final a = (argb >> 24) & 0xFF;
  final rgb = '#${hex((argb >> 16) & 0xFF)}${hex((argb >> 8) & 0xFF)}${hex(argb & 0xFF)}';
  return a == 0xFF ? rgb : '$rgb${hex(a)}';
}

/// The sections, as Settings has them, drawn from the catalogue (data/settings_catalogue.dart).
/// [fonts]: the subtitle fonts this device has (SubtitleStyle.available()).
List<PhoneSection> phoneSections({required List<SubtitleFontChoice> fonts}) => [
  for (final section in CatalogueSection.values)
    if (section.available)
      PhoneSection(section.name, section.title, section.blurb, [
        for (final e in section.entries)
          if (e.onPhone && e.available) _item(e, fonts),
      ]),
];

PhoneItem _item(CatalogueEntry e, List<SubtitleFontChoice> fonts) => switch (e) {
  GroupEntry() => _Group(e.title),
  ToggleEntry() => _Toggle(e),
  ChoiceEntry() => e.typed(<V>(c) => _Choice<V>(c)),
  RangeEntry() => _Stepper(e),
  TextEntry() => _Text(e),
  ActionEntry() => _Action(e),
  CustomEntry(custom: CustomKind.dns) => _Dns(e),
  CustomEntry(custom: CustomKind.dnsAddress) => _DnsAddress(e),
  CustomEntry(custom: CustomKind.trackers) => _Trackers(e),
  CustomEntry(custom: CustomKind.subtitleFont) => _Choice<String>(_fontChoice(e, fonts)),
  CustomEntry(custom: CustomKind.navOrder) => _Order<NavItem>(
    e.id,
    e.title,
    sub: e.subtitle,
    list: () => NavLayout.all,
    idOf: (s) => s.id,
    labelOf: (s) => s.label,
    isOn: (s) => NavLayout.visible.contains(s),
    setOrder: NavLayout.setOrder,
    setOn: NavLayout.setOn,
    reset: NavLayout.reset,
    watched: e.watched,
  ),
  CustomEntry(custom: CustomKind.addons) => _Addons(e),
  CustomEntry(custom: CustomKind.tmdbKey) => _TmdbKey(e),
  CustomEntry(custom: CustomKind.debridKey) => _DebridKey(e),
};

/// The subtitle font, on the phone a list of the fonts this TV has (the TV opens its own picker).
ChoiceEntry<String> _fontChoice(CustomEntry e, List<SubtitleFontChoice> fonts) => ChoiceEntry<String>(
  e.section,
  e.id,
  e.title,
  read: () => AppSettings.subtitleFont.value,
  write: AppSettings.subtitleFont.set,
  options: () => [for (final f in fonts) f.family == SubtitleStyle.defaultFamily ? '' : f.family],
  label: (v) => fonts.where((f) => (f.family == SubtitleStyle.defaultFamily ? '' : f.family) == v).firstOrNull?.name ?? v,
  look: ChoiceLook.list,
  sub: e.subtitle,
  watch: e.watched,
);
