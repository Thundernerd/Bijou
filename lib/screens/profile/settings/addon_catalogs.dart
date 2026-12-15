import 'dart:async';


import '../../../data/sources/addons.dart';
import '../../../data/sources/plugins/js_plugins.dart' show PluginEntry, PluginLog, PluginRepoInfo, PluginRepos;
import '../../../data/sources/plugins/plugin_catalogs.dart' show PluginCatalogs;
import '../../../data/catalog/meta_addons.dart' show MetaAddons;
import '../../home/addon_home.dart' show AddonHome;

import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../../../widgets/common.dart';
import 'settings_kit.dart';

/// What the plugins said on their last runs, newest at the bottom: what they found, their own
/// lines, what failed.
Future<void> showPluginLog(BuildContext context) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    backgroundColor: VyseColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    title: const Text('Plugin log', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    content: SizedBox(
      width: double.maxFinite,
      height: 360,
      child: ValueListenableBuilder<List<String>>(
        valueListenable: PluginLog.lines,
        builder: (context, lines, _) => lines.isEmpty
            ? Center(
                child: Text('Nothing yet. Plugins write here when they look for a title.', textAlign: TextAlign.center, style: TextStyle(color: VyseColors.textDim)),
              )
            : ListView(
                reverse: true, // (opens on the newest)
                children: [
                  for (final l in lines.reversed)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(l, style: TextStyle(fontSize: 12, height: 1.35, fontFamily: 'monospace', color: VyseColors.textDim)),
                    ),
                ],
              ),
      ),
    ),
    actions: [
      SettingsSmallButton(label: 'Clear', icon: Icons.delete_sweep_outlined, onTap: PluginLog.clear),
      SettingsSmallButton(label: 'Close', icon: Icons.close_rounded, primary: true, onTap: () => Navigator.pop(ctx)),
    ],
  ),
);

/// A plugin repository's plugins that list titles to browse, each on or off: those on put their
/// catalogs on Home, Discover and search, and their titles' pages come from them.
Future<void> showPluginCatalogs(BuildContext context, Addon a) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    backgroundColor: VyseColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    title: const Text('Catalogs to browse', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    content: SizedBox(width: double.maxFinite, height: 420, child: _PluginCatalogList(addon: a)),
    actions: [SettingsSmallButton(label: 'Done', icon: Icons.check_rounded, primary: true, onTap: () => Navigator.pop(ctx))],
  ),
);

class _PluginCatalogList extends StatefulWidget {
  const _PluginCatalogList({required this.addon});
  final Addon addon;

  @override
  State<_PluginCatalogList> createState() => _PluginCatalogListState();
}

class _PluginCatalogListState extends State<_PluginCatalogList> {
  late final Future<PluginRepoInfo> _info = _read();
  late final Set<String> _on = {...?widget.addon.browse};

  /// The repository as this device has it; read again when the copy here predates its plugins'
  /// catalogs (a Vega provider's come down again with them).
  Future<PluginRepoInfo> _read() async {
    final url = widget.addon.manifestUrl;
    var info = await PluginRepos.local(url) ?? await PluginRepos.install(url);
    final stale = info.plugins.any((p) => p.stale);
    if (stale) info = await PluginRepos.install(url);
    // none picked yet (added before catalogs were read): a scraper list's that list titles are on
    final unpicked = widget.addon.browse == null;
    if (unpicked) _on.addAll([for (final p in info.plugins) if (!p.vega && p.catalogs.isNotEmpty) p.id]);
    if (stale || unpicked) await Addons.setBrowse(widget.addon, [..._on]);
    return info;
  }

  bool _isOn(PluginEntry p) => _on.contains(p.id);

  void _flip(PluginEntry p) {
    setState(() {
      _on.contains(p.id) ? _on.remove(p.id) : _on.add(p.id);
    });
    unawaited(Addons.setBrowse(widget.addon, [..._on]));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PluginRepoInfo>(
    future: _info,
    builder: (context, snap) {
      if (snap.hasError) {
        return Center(
          child: Text("Couldn't read its plugins: ${snap.error}", textAlign: TextAlign.center, style: TextStyle(color: VyseColors.textDim)),
        );
      }
      final info = snap.data;
      if (info == null) {
        return Center(
          child: ValueListenableBuilder(
            valueListenable: PluginRepos.installing,
            builder: (context, i, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(height: 14),
                Text(
                  i == null || i.total == 0 ? 'Reading its plugins…' : 'Reading its plugins: ${i.done} of ${i.total}',
                  style: TextStyle(fontSize: 13, color: VyseColors.textDim),
                ),
              ],
            ),
          ),
        );
      }
      final listing = [for (final p in info.plugins) if (p.catalogs.isNotEmpty) p];
      if (listing.isEmpty) {
        return Center(
          child: Text(
            "None of its plugins lists titles to browse. They still find sources for what you play.",
            textAlign: TextAlign.center,
            style: TextStyle(color: VyseColors.textDim, height: 1.35),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Turned on, a plugin's catalogs show on Home, Discover and search, and its titles open on their own pages.",
            style: TextStyle(fontSize: 13, color: VyseColors.textDim, height: 1.35),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView(
              children: [
                for (final (i, p) in listing.indexed)
                  _PluginBrowseRow(plugin: p, on: _isOn(p), first: i == 0, onTap: () => _flip(p)),
              ],
            ),
          ),
        ],
      );
    },
  );
}

/// One plugin in [_PluginCatalogList]: its name, its catalogs, and whether they show. The whole
/// row is the switch (one stop for a remote).
class _PluginBrowseRow extends StatelessWidget {
  const _PluginBrowseRow({required this.plugin, required this.on, required this.first, required this.onTap});
  final PluginEntry plugin;
  final bool on;
  final bool first;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final names = [for (final c in plugin.catalogs) if (!c.searchOnly) c.name];
    final what = [
      if (names.isNotEmpty) '${names.length} catalog${names.length == 1 ? '' : 's'}: ${names.take(4).join(', ')}${names.length > 4 ? '…' : ''}',
      if (plugin.catalogs.any((c) => c.search)) 'search',
    ].join(' · ');
    return Pressable(
      onTap: onTap,
      autofocus: first,
      builder: (context, hovered, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: Colors.white.withValues(alpha: hovered ? .08 : .04)),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(PluginCatalogs.plainName(plugin.name), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                  if (what.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(what, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.3)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            // (the row is what a press or OK turns: this only shows it)
            ExcludeFocus(child: IgnorePointer(child: SettingsSwitch(value: on, onChanged: (_) {}))),
          ],
        ),
      ),
    );
  }
}

/// A Stremio addon's catalogs, each on or off: those on are its rows on Home (the first five;
/// the rest are cards under "More from …") and its lists on Discover. The same as a plugin
/// repository's "Catalogs to browse", for the user, 2026-11-27: "make the same happen for stremio
/// addons".
Future<void> showAddonCatalogs(BuildContext context, Addon a) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    backgroundColor: VyseColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    title: Text('Rows on Home · ${a.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    content: SizedBox(width: double.maxFinite, height: 420, child: AddonCatalogList(addon: a)),
    actions: [SettingsSmallButton(label: 'Done', icon: Icons.check_rounded, primary: true, onTap: () => Navigator.pop(ctx))],
  ),
);

class AddonCatalogList extends StatefulWidget {
  const AddonCatalogList({super.key, required this.addon});
  final Addon addon;

  /// The catalogs of [a] that can be on Home or Discover (not those only a search answers).
  static List<AddonCatalog> listed(Addon a) => [for (final c in a.catalogs) if (c.board || c.browsable) c];

  @override
  State<AddonCatalogList> createState() => _AddonCatalogListState();
}

class _AddonCatalogListState extends State<AddonCatalogList> {
  late final Set<String> _off = {...widget.addon.catalogsOff};

  void _flip(AddonCatalog c) {
    final key = Addon.catalogKey(c);
    setState(() => _off.contains(key) ? _off.remove(key) : _off.add(key));
    Addons.setCatalogsOff(widget.addon, [..._off]);
  }

  @override
  Widget build(BuildContext context) {
    final all = AddonCatalogList.listed(widget.addon);
    // where each one that is on lands: the first rows on Home, then cards
    var rows = 0;
    String where(AddonCatalog c) {
      if (_off.contains(Addon.catalogKey(c))) return 'Off';
      if (c.board && rows < AddonHome.rows) {
        rows++;
        return 'A row on Home';
      }
      return 'A card under "More from ${widget.addon.name}", and on Discover';
    }

    final rowsOf = [for (final c in all.where((c) => c.board)) (c, where(c)), for (final c in all.where((c) => !c.board)) (c, where(c))];
    final order = {for (final r in rowsOf) r.$1: r.$2};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Turned off, a catalog leaves Home and Discover, and the next one takes its place. Search still asks it.',
          style: TextStyle(fontSize: 13, color: VyseColors.textDim, height: 1.35),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ListView(
            children: [
              for (final (i, c) in all.indexed)
                _CatalogSwitchRow(
                  name: MetaAddons.catalogTitle(c),
                  what: order[c] ?? '',
                  on: !_off.contains(Addon.catalogKey(c)),
                  first: i == 0,
                  onTap: () => _flip(c),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One catalog in [AddonCatalogList]: its name, where it shows, and the switch. The whole row is
/// the switch (one stop for a remote), as a plugin's in "Catalogs to browse".
class _CatalogSwitchRow extends StatelessWidget {
  const _CatalogSwitchRow({required this.name, required this.what, required this.on, required this.first, required this.onTap});
  final String name;
  final String what;
  final bool on;
  final bool first;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    autofocus: first,
    builder: (context, hovered, _) => AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: Colors.white.withValues(alpha: hovered ? .08 : .04)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                if (what.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(what, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.3)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          // (the row is what a press or OK turns: this only shows it)
          ExcludeFocus(child: IgnorePointer(child: SettingsSwitch(value: on, onChanged: (_) {}))),
        ],
      ),
    ),
  );
}
