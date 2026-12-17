import 'dart:async';

import '../../../data/sources/addon_source.dart' show CatalogPicker;
import '../../../data/sources/addons.dart';
import '../../../data/sources/plugins/js_plugins.dart' show PluginRepos;
import '../plugin_index_page.dart';
import '../panel_kit.dart' show plainError;
import '../phone_edit_dialog.dart' show showPhoneEditDialog;
import '../../../core/tv_theme.dart' show tvLook, TvTheme;
import '../../../widgets/tv.dart' show TvSurface;
import '../../../data/phone_edit/phone_session.dart' show PhoneSession;
import '../../../dpad/dpad_traversal.dart' show DpadStart;
import '../../../core/nav.dart' show ShellRoute;
import '../../../data/catalog/meta_addons.dart' show MetaAddons;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../core/layout.dart';
import '../../../core/theme.dart';
import '../../../data/app_settings.dart';
import '../../../data/settings_catalogue.dart';
import 'catalogue_rows.dart';
import 'settings_kit.dart';
import 'tmdb_key_section.dart';
import 'addon_catalogs.dart';

class AddonsTab extends StatefulWidget {
  const AddonsTab({super.key});

  @override
  State<AddonsTab> createState() => _AddonsTabState();
}

class _AddonsTabState extends State<AddonsTab> {
  final _link = TextEditingController();
  bool _busy = false;
  String? _message;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    Addons.start();
  }

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _install() async {
    final text = _link.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final a = await Addons.install(text);
      _link.clear();
      _failed = false;
      final gives = [if (a.catalogs.isNotEmpty) 'catalogs', if (a.meta) 'details', if (a.streams) 'sources', if (a.subtitles) 'subtitles'];
      final what = gives.length < 2 ? gives.join() : '${gives.take(gives.length - 1).join(', ')} and ${gives.last}';
      _message = a.plugins
          ? '${a.name} is installed (${a.description}). Their sources show with your other addons.'
          : '${a.name} is installed ($what).${a.catalogs.isNotEmpty ? ' Its catalogs are on Home, Discover and search.' : ''}';
    } catch (e) {
      _failed = true;
      _message = plainError(e, "Couldn't add that addon. Check the link and your connection, then try again.");
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SettingsSection(
        title: 'Add an addon',
        subtitle: '${tvLook ? 'Type or paste' : 'Paste'} a Stremio addon link, or a plugin repository (a repo.json or a scraper list). Metadata addons add their catalogs to Home, Discover and search; '
            'stream addons and plugins fill the sources screen; subtitle addons add their files to every video.',
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _link,
                        enabled: !_busy,
                        onSubmitted: (_) => _install(),
                        style: const TextStyle(fontSize: 14),
                        decoration: InputDecoration(
                          hintText: 'https://…/manifest.json,  stremio://…  or a repo.json',
                          hintStyle: TextStyle(color: VyseColors.textFaint),
                          isDense: true,
                          filled: true,
                          fillColor: VyseColors.ink.withValues(alpha: .05),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                          prefixIcon: Icon(Icons.link_rounded, size: 18, color: VyseColors.textDim),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: VyseColors.stroke)),
                          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: VyseColors.stroke)),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: VyseColors.accent.withValues(alpha: .7)),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    // on a TV the button stays while it works: swapped for a spinner, it took the ring with it
                    _busy && !tvLook
                        ? const SizedBox(width: 92, child: Center(child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))))
                        : SettingsSmallButton(label: _busy ? 'Installing…' : 'Install', icon: Icons.add_rounded, primary: true, onTap: _busy ? () {} : _install),
                  ],
                ),
                if (tvLook && PhoneSession.available) ...[
                  const SizedBox(height: 12),
                  SettingsSmallButton(label: 'Edit on your phone', icon: Icons.qr_code_2_rounded, onTap: () => showPhoneEditDialog(context)),
                ],
                if (_busy)
                  ValueListenableBuilder(
                    valueListenable: PluginRepos.installing,
                    builder: (context, i, _) => i == null || i.total == 0
                        ? const SizedBox.shrink()
                        : Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Text('Downloading its plugins: ${i.done} of ${i.total}', style: TextStyle(fontSize: 13, color: VyseColors.textDim)),
                          ),
                  ),
                if (_message != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(_failed ? Icons.error_outline_rounded : Icons.check_circle_rounded, size: 16, color: _failed ? settingsDanger : const Color(0xFF3DDC97)),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_message!, style: TextStyle(fontSize: 13, color: _failed ? settingsDanger : VyseColors.textDim, height: 1.35))),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      SettingsSection(
        title: 'Find plugins',
        subtitle: 'Scraper repositories from the community, checked every day. Search them and add one with a press.',
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Align(
              alignment: Alignment.centerLeft,
              child: SettingsSmallButton(
                label: 'Browse plugins',
                icon: Icons.travel_explore_rounded,
                primary: true,
                onTap: () => Navigator.of(context).push(ShellRoute<void>(child: const PluginIndexPage())),
              ),
            ),
          ),
        ],
      ),
      const TmdbKeySection(),
      SettingsSection(
        title: 'Content visibility',
        children: [
          SettingsRow(
            title: 'Show 18+ extension rows on Home',
            subtitle: 'Off keeps 18+ extensions out of Home while leaving them in Search and Discover',
            trailing: SettingsToggle(AppSettings.showAdultHomeCatalogs),
          ),
        ],
      ),
      ValueListenableBuilder<List<Addon>>(
        valueListenable: Addons.list,
        builder: (context, list, _) => SettingsSection(
          title: 'Your addons',
          subtitle: list.isEmpty
              ? null
              : 'Home rows and sources follow this order. Torrent results play with P2P streaming (Playback) or your debrid service (Debrid).',
          children: [
            CatalogueRow(SettingsCatalogue.addonsAutoUpdate),
            if (list.any((a) => a.source.actions.remote))
              SettingsRow(
                title: 'Addon health & updates',
                subtitle: 'Refresh manifests and check whether each remote addon responds',
                trailing: SettingsSmallButton(
                  label: 'Check updates now',
                  icon: Icons.refresh_rounded,
                  onTap: () => unawaited(Addons.refresh(force: true)),
                ),
              ),
            if (list.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 22),
                child: Text('No addons yet. Paste one above.', style: TextStyle(fontSize: 13.5, color: VyseColors.textDim)),
              )
            else
              for (final (i, a) in list.indexed) _AddonRow(key: ValueKey(a.manifestUrl), addon: a, first: i == 0, last: i == list.length - 1),
          ],
        ),
      ),
      const _AddonLists(),
    ],
  );
}

class _AddonLists extends StatefulWidget {
  const _AddonLists();

  @override
  State<_AddonLists> createState() => _AddonListsState();
}

class _AddonListsState extends State<_AddonLists> {
  static const _first = 20; // shown before "Show all"
  final _search = TextEditingController();
  String _query = '';
  String? _picked;
  Future<List<Addon>>? _future;
  String? _futureOf;
  bool _all = false;
  final _busy = <String>{};
  final _failed = <String, String>{};

  @override
  void initState() {
    super.initState();
    _search.addListener(() {
      final q = _search.text.trim();
      if (q != _query) setState(() => _query = q);
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  static String _key((Addon, AddonCatalog) l) => '${l.$1.manifestUrl}|${l.$2.id}';

  static List<(Addon, AddonCatalog)> _lists(List<Addon> installed) {
    final out = <String, (Addon, AddonCatalog)>{};
    for (final a in installed) {
      if (!a.enabled) continue;
      for (final c in a.addonCatalogs) {
        final k = _key((a, c));
        if (out[k] == null || c.type == 'all') out[k] = (a, c);
      }
    }
    return out.values.toList();
  }

  Future<void> _install(Addon a) async {
    setState(() {
      _busy.add(a.manifestUrl);
      _failed.remove(a.manifestUrl);
    });
    try {
      await Addons.install(a.manifestUrl);
    } catch (e) {
      _failed[a.manifestUrl] = plainError(e, "Couldn't install ${a.name}. Check your connection and try again.");
    }
    if (mounted) setState(() => _busy.remove(a.manifestUrl));
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<Addon>>(
    valueListenable: Addons.list,
    builder: (context, installed, _) {
      final lists = _lists(installed);
      if (lists.isEmpty) return const SizedBox.shrink();
      final picked = lists.where((l) => _key(l) == _picked).firstOrNull ?? lists.first;
      if (_futureOf != _key(picked)) {
        _futureOf = _key(picked);
        _future = MetaAddons.addonList(picked.$1, picked.$2);
      }
      bool has(Addon a) => installed.any((x) => x.manifestUrl == a.manifestUrl || x.id == a.id);
      return SettingsSection(
        title: 'Find addons',
        subtitle: 'From the lists your addons offer. Installing one adds it to Your addons.',
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final l in lists)
                  SettingsSmallButton(
                    label: '${l.$2.name} · ${l.$1.name}',
                    primary: _key(l) == _key(picked),
                    onTap: () => setState(() {
                      _picked = _key(l);
                      _all = false;
                    }),
                  ),
              ],
            ),
          ),
          FutureBuilder<List<Addon>>(
            future: _future,
            builder: (context, snap) {
              if (snap.hasError) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          "Couldn't load this list from ${picked.$1.name}. Check your connection and try again.",
                          style: TextStyle(fontSize: 13.5, color: VyseColors.textDim),
                        ),
                      ),
                      const SizedBox(width: 16),
                      SettingsSmallButton(
                        label: 'Try again',
                        icon: Icons.refresh_rounded,
                        // (a failed list isn't kept, so asking again fetches it again)
                        onTap: () => setState(() => _futureOf = null),
                      ),
                    ],
                  ),
                );
              }
              final found = snap.data;
              if (found == null) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))),
                );
              }
              if (found.isEmpty) {
                return Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text('This list is empty.', style: TextStyle(fontSize: 13.5, color: VyseColors.textDim)),
                );
              }
              final q = _query.toLowerCase();
              final filtered = q.isEmpty
                  ? found
                  : [
                      for (final a in found)
                        if (a.name.toLowerCase().contains(q) || a.description.toLowerCase().contains(q)) a,
                    ];
              final shown = (_all || q.isNotEmpty) ? filtered : filtered.take(_first).toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: TextField(
                      controller: _search,
                      autocorrect: false,
                      enableSuggestions: false,
                      cursorColor: VyseColors.accent,
                      style: const TextStyle(fontSize: 14),
                      decoration: InputDecoration(
                        hintText: 'Search ${picked.$2.name} (${found.length} addons)',
                        hintStyle: TextStyle(color: VyseColors.textFaint, fontSize: 13.5),
                        prefixIcon: Icon(Icons.search_rounded, size: 18, color: VyseColors.textDim),
                        suffixIcon: _query.isEmpty
                            ? null
                            : IconButton(
                                icon: Icon(Icons.close_rounded, size: 18, color: VyseColors.textDim),
                                onPressed: () => _search.clear(),
                              ),
                        isDense: true,
                        filled: true,
                        fillColor: VyseColors.bg,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: VyseColors.stroke),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: VyseColors.stroke),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: VyseColors.accent),
                        ),
                      ),
                    ),
                  ),
                  if (filtered.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Text('No addons match "$_query".', style: TextStyle(fontSize: 13.5, color: VyseColors.textDim)),
                    ),
                  for (final (i, a) in shown.indexed) ...[
                    if (i > 0) Divider(height: 1, thickness: 1, color: VyseColors.stroke),
                    _ListedAddon(
                      addon: a,
                      installed: has(a),
                      busy: _busy.contains(a.manifestUrl),
                      error: _failed[a.manifestUrl],
                      onInstall: () => _install(a),
                    ),
                  ],
                  if (q.isEmpty && shown.length < filtered.length) ...[
                    Divider(height: 1, thickness: 1, color: VyseColors.stroke),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: SettingsSmallButton(label: 'Show all ${filtered.length}', onTap: () => setState(() => _all = true)),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      );
    },
  );
}

class _ListedAddon extends StatelessWidget {
  const _ListedAddon({required this.addon, required this.installed, required this.busy, required this.onInstall, this.error});
  final Addon addon;
  final bool installed;
  final bool busy;
  final String? error;
  final VoidCallback onInstall;

  @override
  Widget build(BuildContext context) {
    final a = addon;
    final phone = Layout.isPhone(context);
    final logo = ClipRRect(
      borderRadius: BorderRadius.circular(11),
      child: SizedBox.square(
        dimension: 42,
        child: a.logo == null ? _Initial(a.name) : CachedNetworkImage(imageUrl: a.logo!, fit: BoxFit.cover, errorWidget: (_, _, _) => _Initial(a.name)),
      ),
    );
    final Widget action = installed
        ? const SettingsKind('Installed', Icons.check_rounded)
        : busy
        ? const SizedBox(width: 92, child: Center(child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))))
        : a.needsSetup
        ? SettingsSmallButton(
            label: 'Set up',
            icon: Icons.tune_rounded,
            onTap: () => openSettingsLink(context, a.source.actions.configure ?? '${a.base}/configure'),
          )
        : SettingsSmallButton(label: 'Install', icon: Icons.add_rounded, primary: true, onTap: onInstall);
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(a.name, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
            if (a.version.isNotEmpty) Text('v${a.version}', style: TextStyle(fontSize: 12, color: VyseColors.textFaint)),
            if (a.catalogs.isNotEmpty) const SettingsKind('Catalogs', Icons.view_carousel_outlined),
            if (a.meta) const SettingsKind('Details', Icons.info_outline_rounded),
            if (a.streams) const SettingsKind('Sources', Icons.play_circle_outline_rounded),
            if (a.subtitles) const SettingsKind('Subtitles', Icons.closed_caption_outlined),
          ],
        ),
        if (a.description.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(a.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.35)),
        ],
        if (error != null) ...[
          const SizedBox(height: 6),
          Text(error!, style: const TextStyle(fontSize: 12.5, color: settingsDanger, height: 1.35)),
        ],
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: phone
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [logo, const SizedBox(width: 14), Expanded(child: info)]),
                const SizedBox(height: 10),
                Align(alignment: Alignment.centerRight, child: action),
              ],
            )
          : Row(children: [logo, const SizedBox(width: 16), Expanded(child: info), const SizedBox(width: 16), action]),
    );
  }
}

class _AddonRow extends StatelessWidget {
  // keyed by its manifest, so Move up and Move down take the row, and the ring on it, along
  const _AddonRow({super.key, required this.addon, required this.first, required this.last});
  final Addon addon;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final a = addon;
    final can = a.source.actions;
    final phone = Layout.isPhone(context);
    final logo = ClipRRect(
      borderRadius: BorderRadius.circular(11),
      child: SizedBox.square(
        dimension: 46,
        child: a.logo == null
            ? _Initial(a.name)
            : CachedNetworkImage(imageUrl: a.logo!, fit: BoxFit.cover, errorWidget: (_, _, _) => _Initial(a.name)),
      ),
    );
    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingsIconAction(icon: Icons.arrow_upward_rounded, tooltip: 'Move up', onTap: first ? null : () => Addons.move(a, -1)),
        SettingsIconAction(icon: Icons.arrow_downward_rounded, tooltip: 'Move down', onTap: last ? null : () => Addons.move(a, 1)),
        if (can.configure case final url?)
          SettingsIconAction(
            icon: Icons.tune_rounded,
            tooltip: 'Configure (then paste the new link above)',
            onTap: () => openSettingsLink(context, url),
          ),
        if (can.pick == CatalogPicker.plugins)
          SettingsIconAction(icon: Icons.view_carousel_outlined, tooltip: 'Catalogs to browse', onTap: () => showPluginCatalogs(context, a)),
        if (can.pick == CatalogPicker.rows && AddonCatalogList.listed(a).isNotEmpty)
          SettingsIconAction(icon: Icons.view_carousel_outlined, tooltip: 'Rows on Home', onTap: () => showAddonCatalogs(context, a)),
        if (can.log) SettingsIconAction(icon: Icons.receipt_long_rounded, tooltip: 'Plugin log', onTap: () => showPluginLog(context)),
        // a built-in addon is part of the app: it is turned off, not removed
        if (can.remove) SettingsIconAction(icon: Icons.delete_outline_rounded, tooltip: 'Remove', danger: true, onTap: () => Addons.remove(a)),
        const SizedBox(width: 8),
        SettingsSwitch(value: a.enabled, onChanged: (on) => Addons.setEnabled(a, on)),
      ],
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(a.name, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: a.enabled ? VyseColors.text : VyseColors.textDim)),
            if (a.version.isNotEmpty) Text('v${a.version}', style: TextStyle(fontSize: 12, color: VyseColors.textFaint)),
            for (final tag in a.categoryTags) SettingsKind(tag.label, _categoryIcon(tag.label), accent: tag.adult),
            if (can.remote)
              ValueListenableBuilder<Map<String, AddonHealth>>(
                valueListenable: Addons.health,
                builder: (context, map, _) {
                  final status = map[a.manifestUrl] ?? AddonHealth.unknown;
                  if (status == AddonHealth.unknown) return const SizedBox.shrink();
                  final ok = status == AddonHealth.ok;
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: ok ? const Color(0xFF3DDC97) : const Color(0xFFFF6B6B)),
                      ),
                      const SizedBox(width: 4),
                      Text(ok ? 'Reachable' : 'Unreachable', style: TextStyle(fontSize: tvLook ? 12 : 11.5, color: ok ? const Color(0xFF3DDC97) : const Color(0xFFFF6B6B), fontWeight: FontWeight.w600)),
                    ],
                  );
                },
              ),
            if (a.builtIn) const SettingsKind('Built in', Icons.verified_outlined),
            if (a.plugins) const SettingsKind('Plugins', Icons.code_rounded),
            if (a.catalogs.isNotEmpty || a.manifestUrl == Addon.tmdb.manifestUrl) const SettingsKind('Catalogs', Icons.view_carousel_outlined),
            if (a.meta) const SettingsKind('Details', Icons.info_outline_rounded),
            if (a.streams) const SettingsKind('Sources', Icons.play_circle_outline_rounded),
            if (a.subtitles) const SettingsKind('Subtitles', Icons.closed_caption_outlined),
          ],
        ),
        if (a.description.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(a.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.35)),
        ],
        if (a.manifestUrl == Addon.tmdb.manifestUrl && !a.enabled && Addons.catalogAddons.isEmpty) ...[
          const SizedBox(height: 6),
          const Text(
            'With TMDB off and no metadata addon on, Home, Discover and search have nothing to show.',
            style: TextStyle(fontSize: 12.5, color: settingsDanger, height: 1.35),
          ),
        ],
      ],
    );
    if (tvLook) return _tv(context, logo, info);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: phone
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [logo, const SizedBox(width: 14), Expanded(child: info)]),
                const SizedBox(height: 10),
                Align(alignment: Alignment.centerRight, child: controls),
              ],
            )
          : Row(
              children: [
                logo,
                const SizedBox(width: 16),
                Expanded(child: info),
                const SizedBox(width: 16),
                controls,
              ],
            ),
    );
  }
}

extension on _AddonRow {
  /// A TV shows no tooltips: a row of round icons under the addon, and beside them the name of the
  /// one the ring is on.
  Widget _tv(BuildContext context, Widget logo, Widget info) {
    final a = addon;
    final can = a.source.actions;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              logo,
              const SizedBox(width: 16),
              Expanded(child: info),
              const SizedBox(width: 16),
              SettingsSwitch(value: a.enabled, onChanged: (on) => Addons.setEnabled(a, on)),
            ],
          ),
          const SizedBox(height: 12),
          _TvAddonActions([
            // At the top (or the bottom) the arrow stays, inert, so the ring that moved it there is not dropped.
            _TvAddonAction('Move up', Icons.arrow_upward_rounded, () => Addons.move(a, -1), inert: first),
            _TvAddonAction('Move down', Icons.arrow_downward_rounded, () => Addons.move(a, 1), inert: last),
            if (can.configure case final url?)
              _TvAddonAction('Configure', Icons.tune_rounded, () => openSettingsLink(context, url)),
            if (can.pick == CatalogPicker.plugins)
              _TvAddonAction('Catalogs to browse', Icons.view_carousel_outlined, () => showPluginCatalogs(context, a)),
            if (can.pick == CatalogPicker.rows && AddonCatalogList.listed(a).isNotEmpty)
              _TvAddonAction('Rows on Home', Icons.view_carousel_outlined, () => showAddonCatalogs(context, a)),
            if (can.log) _TvAddonAction('Plugin log', Icons.receipt_long_rounded, () => showPluginLog(context)),
            if (can.remove)
              _TvAddonAction('Remove', Icons.delete_outline_rounded, danger: true, () async {
                if (await _confirmRemove(context, a)) Addons.remove(a);
              }),
          ]),
          if (can.configure != null) ...[
            const SizedBox(height: 8),
            Text('Configure opens its settings page. Then put the new link it gives you in Add an addon above.',
                style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.35)),
          ],
        ],
      ),
    );
  }
}

class _TvAddonAction {
  const _TvAddonAction(this.label, this.icon, this.onTap, {this.inert = false, this.danger = false});
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool inert, danger;
}

/// An addon's actions on a TV: round icon buttons, and beside them one line naming the focused
/// one. The line is always there, empty while the ring is elsewhere, so nothing moves.
class _TvAddonActions extends StatefulWidget {
  const _TvAddonActions(this.actions);
  final List<_TvAddonAction> actions;

  static const size = 40.0;

  @override
  State<_TvAddonActions> createState() => _TvAddonActionsState();
}

class _TvAddonActionsState extends State<_TvAddonActions> {
  String? _on;

  void _focus(String label, bool focused) {
    if (focused) {
      setState(() => _on = label);
    } else if (_on == label) {
      setState(() => _on = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const size = _TvAddonActions.size;
    return SizedBox(
      height: size,
      child: Row(
        children: [
          for (final (i, x) in widget.actions.indexed) ...[
            // the 1.1 scale grows each button 2 px a side: 12 px apart they never touch
            if (i > 0) const SizedBox(width: 12),
            Opacity(
              opacity: x.inert ? .45 : 1,
              child: TvSurface(
                key: ValueKey('addon-action:${x.label}'),
                tooltip: x.label,
                onTap: x.inert ? () {} : x.onTap,
                onFocusChange: (on) => _focus(x.label, on),
                radius: BorderRadius.circular(size / 2),
                width: size,
                height: size,
                scale: TvTheme.maybeOf(context)?.buttonScale,
                content: x.danger ? settingsDanger : scheme.onSurface,
                focusedContainer: x.danger ? settingsDanger : scheme.onSurface,
                focusedContent: scheme.onInverseSurface,
                restingBorder: BorderSide(color: (x.danger ? settingsDanger : scheme.outline).withValues(alpha: .6)),
                child: Center(child: Icon(x.icon, size: size * .5)),
              ),
            ),
          ],
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              _on ?? '',
              key: const ValueKey('addon-action-caption'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: VyseColors.textDim),
            ),
          ),
        ],
      ),
    );
  }
}

Future<bool> _confirmRemove(BuildContext context, Addon a) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: VyseColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Remove ${a.name}?', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        content: Text(
          'It leaves Your addons, with its rows and sources. You can install it again from its link.',
          style: TextStyle(color: VyseColors.textDim),
        ),
        actions: [
          DpadStart(child: TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel'))),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove', style: TextStyle(color: settingsDanger, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    ) ??
    false;

class _Initial extends StatelessWidget {
  const _Initial(this.name);
  final String name;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: VyseColors.accent.withValues(alpha: .18),
    child: Center(
      child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
    ),
  );
}

IconData _categoryIcon(String label) => switch (label) {
  '18+' => Icons.local_fire_department_rounded,
  'Anime' => Icons.auto_awesome_rounded,
  'Asian Drama' => Icons.theaters_rounded,
  'Movies' => Icons.movie_outlined,
  'Series' => Icons.tv_rounded,
  _ => Icons.category_outlined,
};
