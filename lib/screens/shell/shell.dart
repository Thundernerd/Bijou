import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/baked_gradient.dart';
import '../../core/layout.dart';
import '../../core/nav.dart';
import '../../core/nav_sections.dart';
import '../../core/theme.dart';
import '../../core/tv_theme.dart' show tvLook;
import '../../core/lean.dart';
import '../../data/app_settings.dart';
import '../../data/catalog/discover.dart';
import '../../data/discord/discord_status.dart';
import '../../data/lan_sync/lan_bubble_sync.dart';
import '../../data/updates/updater.dart';
import '../../dpad/covered_route_focus_boundary.dart';
import '../../dpad/dpad_reveal.dart';
import '../../dpad/dpad_root.dart' show DpadBackScope;
import '../../dpad/dpad_traversal.dart';
import '../../dpad/input_mode_tracker.dart';
import '../../dpad/key_event_utils.dart';
import '../../core/platform/apple_tv.dart';
import '../../core/platform/tizen_tv.dart' show LinuxTv;
import '../../widgets/dialogs/update_dialog.dart';
import '../../widgets/common.dart';
import '../anime/anime_page.dart';
import '../discover/discover_page.dart';
import '../downloads/downloads_page.dart';
import '../home/home_page.dart';
import '../library/history_page.dart';
import '../library/my_list_page.dart';
import '../profile/lan_bubble_offer.dart' show showBubbleOfferDialogIfPending;
import 'bottom_bar.dart';
import 'floating.dart';
import 'side_rail.dart';
import 'window_bar.dart';
import '../profile/profile_page.dart';
import '../search/search_page.dart';

export 'bottom_bar.dart' show BottomBar;
export 'side_rail.dart' show SideRail, Avatar;
export 'window_bar.dart' show WindowBar, WindowBarLayer;

bool _updateOffered = false;

Widget _tabRoot(NavItem item) => switch (item.id) {
      'home' => const HomePage(),
      'discover' => const DiscoverPage(),
      'search' => const SearchPage(),
      'movies' => const DiscoverPage(
          title: 'Movies',
          subtitle: 'Every film on TMDB',
          initial: DiscoverQuery(type: MediaType.movie),
        ),
      'tv' => const DiscoverPage(
          title: 'TV Shows',
          subtitle: 'Series from around the world',
          initial: DiscoverQuery(type: MediaType.tv),
        ),
      'anime' => const AnimePage(views: true),
      'top' => const DiscoverPage(
          title: 'Top Rated',
          subtitle: 'The highest-rated titles of all time',
          initial: DiscoverQuery(sort: SortBy.topRated),
        ),
      'list' => const MyListPage(),
      'downloads' => const DownloadsPage(),
      'history' => const HistoryPage(),
      _ => _PlaceholderPage(item: item),
    };

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();

  static NavigatorState? uncover() {
    final s = _AppShellState._live;
    if (s == null || !s.mounted) return null;
    final route = s._route;
    if (route != null && route.isActive) rootNavigatorKey.currentState?.popUntil((r) => r == route);
    return s._nav(s._current).currentState;
  }

  /// Switches to section [id], as picking it in the rail or bar does: the way forward from an empty page.
  static void show(String id) {
    final s = _AppShellState._live;
    if (s == null || !s.mounted) return;
    s._select(id);
  }
}

class _AppShellState extends State<AppShell> {
  static _AppShellState? _live;

  ModalRoute<Object?>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  String _current = NavLayout.visible.first.id;

  late final List<String> _visited = [_current];

  bool _inBar = true;

  final _settingsCounts = <String, int>{};
  int get _settingsOpen => _settingsCounts[_current] ?? 0;
  bool _railOpen = false;
  void _updateChanged() {
    final u = Updater.instance.newer;
    if (u == null || Updater.instance.stage != UpdateStage.available || _updateOffered || !Updater.instance.shouldOffer(u)) return;
    _updateOffered = true;
    void offer([int tries = 0]) {
      if (!mounted || Updater.instance.shownThisRun || Updater.instance.newer == null || Updater.instance.busy) return;
      if (Navigator.of(context, rootNavigator: true).canPop()) {
        if (tries < 40) Timer(const Duration(minutes: 3), () => offer(tries + 1));
        return;
      }
      showUpdateDialog(context);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => offer());
    // (a frame is asked for: on a still screen none may come until a key is pressed, and the box
    // would then come up under that key press instead of now)
    WidgetsBinding.instance.scheduleFrame();
  }

  void _pairOfferChanged() {
    if (!mounted || LanBubbleSync.instance.pendingPairOffer.value == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(showBubbleOfferDialogIfPending(context, LanBubbleSync.instance));
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  static const _deepLinkChannel = MethodChannel('vyse/deep_link');

  Future<void> _handleIncomingDeepLink(String? raw) async {
    if (!mounted || raw == null || raw.trim().isEmpty) return;
    final bubbleId = await LanBubbleSync.instance.handleDeepLinkUri(raw);
    if (!mounted || bubbleId == null) return;
    showToast(
      context,
      Text(
        'Joined LAN Bubble $bubbleId',
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      icon: Icons.hub_rounded,
    );
  }

  late final _navRegion = DpadRegionNode(debugLabel: 'navbar', onExit: _leaveNav);
  late final _pageRegion = DpadRegionNode(debugLabel: 'page', onExit: _leavePage);
  late final _windowRegion = DpadRegionNode(debugLabel: 'window buttons', onExit: _leaveWindow);

  final _navNodes = <String, FocusNode>{};
  FocusNode _navNode(String id) => _navNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'navbar: $id'));

  late final _section = ValueNotifier<String>(_current);

  bool get _phone => Layout.isPhone(context);
  bool get _dpad => InputModeTracker.currentMode == InputMode.keyboard;

  bool _leavePage(TraversalDirection d) {
    return d == (_phone ? TraversalDirection.down : TraversalDirection.left) && _focusNav();
  }

  bool _leaveNav(TraversalDirection d) {
    if (d == (_phone ? TraversalDirection.up : TraversalDirection.right)) return _focusPage();
    if (!_phone && d == TraversalDirection.up) return Dpad.enter(_windowRegion);
    return false;
  }

  bool _leaveWindow(TraversalDirection d) => (d == TraversalDirection.down || d == TraversalDirection.left) && _focusNav();

  bool _focusNav() => Dpad.enter(_navRegion, prefer: _navNodes[_current]);

  bool _focusPage() => Dpad.enter(_pageRegion);

  @override
  void initState() {
    super.initState();
    _live = this;
    DiscordStatus.section.value = _current;
    WidgetsBinding.instance.addPostFrameCallback((_) => FloatingLayer.attach());
    NavLayout.changes.addListener(_layoutChanged);
    FloatingLayer.onLeave = () => Dpad.enter(_navRegion);
    Updater.instance.addListener(_updateChanged);
    LanBubbleSync.instance.pendingPairOffer.addListener(_pairOfferChanged);
    _deepLinkChannel.setMethodCallHandler((call) async {
      if (call.method == 'onLink') {
        unawaited(_handleIncomingDeepLink(call.arguments as String?));
      }
    });
    unawaited(
      _deepLinkChannel
          .invokeMethod<String>('getInitialLink')
          .then(_handleIncomingDeepLink)
          .catchError((Object _) {}),
    );
    unawaited(Updater.instance.initialize());
    if (AppleTv.isTv) FocusManager.instance.addListener(_menuToSystem);
  }

  @override
  void dispose() {
    if (_live == this) _live = null;
    FloatingLayer.onLeave = null;
    FloatingLayer.detach();
    NavLayout.changes.removeListener(_layoutChanged);
    Updater.instance.removeListener(_updateChanged);
    LanBubbleSync.instance.pendingPairOffer.removeListener(_pairOfferChanged);
    _deepLinkChannel.setMethodCallHandler(null);
    if (AppleTv.isTv) {
      FocusManager.instance.removeListener(_menuToSystem);
      AppleTv.setMenuToSystem(false);
    }
    _navRegion.dispose();
    _pageRegion.dispose();
    _windowRegion.dispose();
    for (final n in _navNodes.values) {
      n.dispose();
    }
    _section.dispose();
    super.dispose();
  }

  final _navigators = <String, GlobalKey<NavigatorState>>{};
  GlobalKey<NavigatorState> _nav(String id) => _navigators.putIfAbsent(id, GlobalKey<NavigatorState>.new);

  /// Apple TV: at the top (first section, its navbar entry focused, nothing open) the remote's Menu
  /// goes to the system; anywhere else it is the app's Back ([_onSystemBack]).
  void _menuToSystem() {
    if (!mounted) return;
    final top =
        _current == NavLayout.visible.first.id &&
        _navRegion.hasFocus &&
        !FloatingLayer.region.hasFocus &&
        !(_nav(_current).currentState?.canPop() ?? false) &&
        !(rootNavigatorKey.currentState?.canPop() ?? false);
    AppleTv.setMenuToSystem(top);
  }

  void _closeProfileIn(String tabId) {
    if ((_settingsCounts[tabId] ?? 0) <= 0) return;
    final nav = _nav(tabId).currentState;
    if (nav == null) return;
    var closedProfile = false;
    nav.popUntil((r) {
      if (closedProfile || r.isFirst) return true;
      closedProfile = r.settings.name == ProfilePage.route;
      return false;
    });
  }

  void _go(String id) {
    final prev = _current;
    if (prev != id) {
      _closeProfileIn(prev);
      _closeProfileIn(id);
    }
    setState(() {
      _current = id;
      if (!_visited.contains(id)) _visited.add(id);
      _inBar = NavLayout.shows(id);
    });
    _section.value = id;
    DiscordStatus.section.value = id;
    DiscordStatus.inSettings.value = _settingsOpen > 0;
  }

  void _select(String id) {
    if (id == _current) {
      _nav(id).currentState?.popUntil((r) => r.isFirst);
    } else {
      _go(id);
    }
    if (_dpad) _focusPage();
  }

  void _layoutChanged() {
    if (!mounted) return;
    setState(() {});
    _settle();
  }

  /// The section on screen was switched off: go to the first one still showing. Not while Settings is
  /// open inside it, or the page with the switch would vanish; that case is settled when Settings closes.
  void _settle() {
    if (!mounted) return;
    if (NavLayout.shows(_current)) {
      _inBar = true;
    } else if (_inBar && _settingsOpen == 0) {
      _go(NavLayout.visible.first.id);
    }
  }

  void _settingsRoute(String id, bool opened) {
    final prev = _settingsCounts[id] ?? 0;
    final next = opened ? prev + 1 : (prev > 0 ? prev - 1 : 0);
    _settingsCounts[id] = next;
    if (id != _current) return;
    if (!opened) {
      // after the pop that reported it has finished
      scheduleMicrotask(_settle);
    }
    DiscordStatus.inSettings.value = next > 0;
  }

  void _openProfile() {
    final nav = _nav(_current).currentState;
    if (nav == null) return;
    var open = false;
    nav.popUntil((r) {
      open = r.settings.name == ProfilePage.route;
      return true;
    });
    if (!open) nav.push(ShellRoute(settings: const RouteSettings(name: ProfilePage.route), child: const ProfilePage()));
    if (_dpad) _focusPage();
  }

  /// Back from the system or a key. Never leaves the app on a desktop, where Escape must not close the window.
  void _onSystemBack() {
    final byKey = BackKeyCoordinator.consumeIfHandled();
    if (byKey && FloatingLayer.region.hasFocus) {
      Dpad.enter(_navRegion);
      return;
    }
    if (DpadBackScope.handle()) return;
    final nav = _nav(_current).currentState;
    final home = NavLayout.visible.first.id;
    if (nav != null && nav.canPop()) {
      nav.pop();
      return;
    }
    // A key while a mouse or a finger is in charge only ever leaves a page: Escape must not
    // send a desktop user to another section.
    if (byKey && !_dpad) return;
    if (byKey && !_navRegion.hasFocus && _focusNav()) return;
    if (_current != home) {
      _go(home);
      if (byKey) {
        _focusNav();
        // A section's navigator takes focus for itself when it first appears (Flutter's
        // Navigator autofocuses, whoever holds focus). This Back was to the navbar: once the
        // new section is up and has done that, focus goes back where it was put.
        WidgetsBinding.instance.addPostFrameCallback((_) => scheduleMicrotask(() {
              if (mounted && !_navRegion.hasFocus) _focusNav();
            }));
      }
    } else if (!isDesktopNative) {
      // An LG or a Samsung TV asks first: there Back is the remote's busiest key, and one press too many
      // closed the app.
      if (LinuxTv.isTv) {
        unawaited(_askToLeave());
      } else {
        SystemNavigator.pop();
      }
    }
  }

  bool _asking = false;

  Future<void> _askToLeave() async {
    if (_asking) return;
    _asking = true;
    try {
      final leave = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: VyseColors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('Leave Bijou?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          actions: [
            TextButton(autofocus: true, onPressed: () => Navigator.pop(ctx, false), child: const Text('Stay')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: VyseColors.accent, foregroundColor: Colors.black),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Leave', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      );
      if (leave == true) await SystemNavigator.pop();
    } finally {
      _asking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    final id = _current;

    // Visited tabs stay mounted, keyed by section id, so reordering the navbar never resets a tab.
    final activeIndex = _visited.indexOf(id);
    final page = IndexedStack(
      index: activeIndex < 0 ? 0 : activeIndex,
      sizing: StackFit.expand,
      children: [
        for (final tabId in _visited)
          TickerMode(
            key: ValueKey('tab:$tabId'),
            enabled: tabId == id,
            child: _TabNavigator(
              key: ValueKey(tabId),
              id: tabId,
              current: _section,
              navigatorKey: _nav(tabId),
              root: _tabRoot(navItem(tabId)),
              onSettings: (opened) => _settingsRoute(tabId, opened),
            ),
          ),
      ],
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onSystemBack();
      },
      child: CoveredRouteFocusBoundary(child: _scaffold(context, phone, page)),
    );
  }

  Widget _scaffold(BuildContext context, bool phone, Widget page) {
    // read above the Scaffold: inside it, the keyboard's height is already taken out
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final sections = NavLayout.visible;
    return Scaffold(
      backgroundColor: VyseColors.bg,
      body: Stack(children: [
        Positioned.fill(
          child: DpadInsets(
            insets: EdgeInsets.only(
              top: Layout.windowChrome(context),
              left: phone ? 0 : Layout.railCollapsed,
              bottom: phone ? 80 + MediaQuery.paddingOf(context).bottom : 0,
            ),
            child: DpadRegion(node: _pageRegion, child: page),
          ),
        ),
        // its own layer: the page scrolling underneath doesn't repaint it
        const Positioned.fill(child: RepaintBoundary(child: _AmbientGlow())),
        if (!phone) ...[
          Positioned.fill(
            child: IgnorePointer(
              ignoring: !_railOpen,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _railOpen ? () => FocusManager.instance.primaryFocus?.unfocus() : null,
                child: AnimatedOpacity(
                  opacity: _railOpen ? 1 : 0,
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOut,
                  // (the page's colour across the open rail, then fading: a bright poster behind the labels
                  // drowned the focus ring on them)
                  child: LayoutBuilder(builder: (context, c) {
                    final w = c.maxWidth <= 0 ? 1.0 : c.maxWidth;
                    final rail = (Layout.railExpanded / w).clamp(.1, .6).toDouble();
                    return GradientBox(
                      gradient: LinearGradient(
                        colors: [VyseColors.bg.withValues(alpha: .95), VyseColors.bg.withValues(alpha: .9), VyseColors.bg.withValues(alpha: 0)],
                        stops: [0, rail, (rail + .25).clamp(rail, 1.0).toDouble()],
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: DpadRegion(
              node: _navRegion,
              child: SideRail(
                items: sections,
                selected: _current,
                onSelect: _select,
                onProfile: _openProfile,
                onOpenChanged: (v) => setState(() => _railOpen = v),
                region: _navRegion,
                focusNodeFor: _navNode,
              ),
            ),
          ),
        ],
        if (phone)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            // out of the way while typing (it would sit right on top of the text box)
            child: keyboardOpen
                ? const SizedBox.shrink()
                : DpadRegion(
                    node: _navRegion,
                    child: BottomBar(items: sections, selected: _current, onSelect: _select, onProfile: _openProfile, focusNodeFor: _navNode),
                  ),
          ),
        if (isDesktopNative) Positioned(top: 0, left: 0, right: 0, child: DpadRegion(node: _windowRegion, child: const WindowBar())),
      ]),
    );
  }
}

class _AmbientGlow extends StatelessWidget {
  const _AmbientGlow();

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: ListenableBuilder(
          listenable: Listenable.merge([AppSettings.themeId, AppSettings.themeStyle]),
          builder: (context, _) {
            final t = AppSettings.theme;
            return AnimatedSwitcher(
              duration: const Duration(milliseconds: 500),
              // (not on the weakest TV boxes, core/lean.dart: a full-screen gradient blend every frame)
              child: !t.glow || tvLook || Lean.weak || AppSettings.solidStyle
                  ? const SizedBox.expand()
                  : GradientBox(
                      key: ValueKey(t.id),
                      gradient: RadialGradient(
                        center: const Alignment(.7, -1.15),
                        radius: 1.25,
                        colors: [t.color.withValues(alpha: .16), t.color.withValues(alpha: .05), t.color.withValues(alpha: 0)],
                        stops: const [0, .45, 1],
                      ),
                      child: const SizedBox.expand(),
                    ),
            );
          },
        ),
      );
}

class _TabNavigator extends StatefulWidget {
  const _TabNavigator({super.key, required this.id, required this.current, required this.navigatorKey, required this.root, required this.onSettings});

  final String id;
  final ValueListenable<String> current;
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget root;

  final ValueChanged<bool> onSettings;

  @override
  State<_TabNavigator> createState() => _TabNavigatorState();
}

class _TabNavigatorState extends State<_TabNavigator> {
  // Nested navigators need their own HeroController for poster flights.
  final _heroes = HeroController(createRectTween: (b, e) => MaterialRectArcTween(begin: b, end: e));
  late final _settings = _SettingsWatch((opened) => widget.onSettings(opened));

  @override
  void dispose() {
    _heroes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
        valueListenable: widget.current,
        builder: (context, now, child) => ExcludeFocus(excluding: now != widget.id, child: child!),
        child: Navigator(
          key: widget.navigatorKey,
          observers: [_heroes, _settings],
          onGenerateInitialRoutes: (_, _) => [ShellRoute(child: widget.root)],
        ),
      );
}

class _SettingsWatch extends NavigatorObserver {
  _SettingsWatch(this.onChange);
  final ValueChanged<bool> onChange;

  void _report(Route<dynamic>? route, bool opened) {
    if (route?.settings.name == ProfilePage.route) onChange(opened);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _report(route, true);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _report(route, false);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _report(route, false);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _report(oldRoute, false);
    _report(newRoute, true);
  }
}

class _PlaceholderPage extends StatelessWidget {
  const _PlaceholderPage({required this.item});
  final NavItem item;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(left: Layout.isPhone(context) ? 0 : Layout.railCollapsed),
        child: Center(
          child: FadeSlideIn(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              NavIcon(item: item, active: true, color: VyseColors.textDim, size: 40),
              const SizedBox(height: 18),
              Text(item.label, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -.6)),
              const SizedBox(height: 6),
              Text('Coming soon.', style: TextStyle(color: VyseColors.textDim)),
            ]),
          ),
        ),
      );
}
