import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/theme.dart';
import '../../data/catalog/tmdb.dart';
import 'shell.dart';
import '../../data/account/account_server.dart';
import '../../data/profiles/profiles.dart';
import '../profile/server_setup.dart' show ServerSetupPage;
import '../profiles/profiles_page.dart' show WhoIsWatchingPage;

class IntroScreen extends StatefulWidget {
  const IntroScreen({super.key});

  @override
  State<IntroScreen> createState() => _IntroScreenState();
}

class _IntroScreenState extends State<IntroScreen> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));
  bool _leaving = false;

  Animation<double> _seg(double a, double b, [Curve curve = Curves.easeOutCubic]) => CurvedAnimation(
    parent: _c,
    curve: Interval(a, b, curve: curve),
  );

  late final _arrival = _seg(0, .39, Curves.easeOutBack);
  late final _fade = _seg(0, .2);
  late final _sweep = _seg(.26, .55, Curves.easeInOut);
  late final _spark = _seg(.44, .7, Curves.elasticOut);
  late final _exit = _seg(.92, 1, Curves.easeInCubic);

  @override
  void initState() {
    super.initState();
    HomeFeed.instance.warmUp();
    _c.forward().whenComplete(_goHome);
  }

  void _goHome() {
    if (_leaving || !mounted) return;
    _leaving = true;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 650),
        // The first start of a build without a server: which one, if any. Then Who's watching?,
        // with two profiles or more (and asking on).
        pageBuilder: (_, _, _) {
          Widget next() => Profiles.askNow ? WhoIsWatchingPage(atStart: true, then: () => const AppShell()) : const AppShell();
          return AccountServer.needsSetup ? ServerSetupPage(then: next) : next();
        },
        transitionsBuilder: (_, a, _, child) {
          final t = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: t,
            child: ScaleTransition(scale: Tween(begin: 1.03, end: 1.0).animate(t), child: child),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shortest = MediaQuery.sizeOf(context).shortestSide;
    final markSize = (shortest * .34).clamp(140.0, 240.0);
    final wordSize = (markSize * .24).clamp(30.0, 50.0);

    return Scaffold(
      backgroundColor: VyseColors.bg,
      // A tap skips the intro; so does OK, Space or Back on a keyboard, a remote or a controller.
      body: CallbackShortcuts(
        bindings: {
          for (final key in [
            LogicalKeyboardKey.enter,
            LogicalKeyboardKey.numpadEnter,
            LogicalKeyboardKey.select,
            LogicalKeyboardKey.gameButtonA,
            LogicalKeyboardKey.space,
            LogicalKeyboardKey.escape,
            LogicalKeyboardKey.goBack,
            LogicalKeyboardKey.browserBack,
            LogicalKeyboardKey.gameButtonB,
          ])
            SingleActivator(key, includeRepeats: false): _goHome,
        },
        child: Focus(
          autofocus: true,
          skipTraversal: true, // it only listens for those keys: nothing to put a ring on
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _goHome,
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                final exit = _exit.value;
                return Opacity(
                  opacity: 1 - exit,
                  child: Transform.scale(
                    scale: 1 + exit * .06,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Opacity(
                            opacity: _fade.value,
                            child: Transform.translate(
                              offset: Offset(-markSize * .65, markSize * .22) * (1 - _arrival.value),
                              child: Transform.rotate(
                                angle: .38 * (1 - _arrival.value),
                                child: _Ticket(size: markSize, sweep: _sweep.value, spark: _spark.value),
                              ),
                            ),
                          ),
                          SizedBox(height: markSize * .12),
                          _RisingWordmark(progress: _c.value, fontSize: wordSize),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _Ticket extends StatelessWidget {
  const _Ticket({required this.size, required this.sweep, required this.spark});
  final double size;
  final double sweep;
  final double spark;

  @override
  Widget build(BuildContext context) {
    Widget ticket = SvgPicture.asset('assets/brand/ticket.svg');
    if (sweep > 0 && sweep < 1) {
      ticket = ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (r) => LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: const [Color(0x00FFFFFF), Color(0x99FFFFFF), Color(0x00FFFFFF)],
          stops: const [.42, .5, .58],
          transform: _Shift((sweep - .5) * r.width * 2.4),
        ).createShader(Offset.zero & r.size),
        child: ticket,
      );
    }
    return SizedBox(
      width: size,
      height: size * 732 / 884,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ticket,
          // Both SVGs share a viewBox. Pivot at the centre of the gold glint.
          Transform.scale(scale: spark, alignment: const Alignment(.82, -.8), child: SvgPicture.asset('assets/brand/spark.svg')),
        ],
      ),
    );
  }
}

class _Shift extends GradientTransform {
  const _Shift(this.dx);
  final double dx;
  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) => Matrix4.translationValues(dx, 0, 0);
}

class _RisingWordmark extends StatelessWidget {
  const _RisingWordmark({required this.progress, required this.fontSize});
  final double progress;
  final double fontSize;

  static const _letters = 'Bijou';

  @override
  Widget build(BuildContext context) => Row(
    textDirection: TextDirection.ltr,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < _letters.length; i++)
        Builder(
          builder: (_) {
            final start = .38 + i * .045;
            final t = Curves.easeOutCubic.transform(((progress - start) / .14).clamp(0.0, 1.0));
            return Opacity(
              opacity: t,
              child: Transform.translate(
                offset: Offset(0, fontSize * .45 * (1 - t)),
                child: Text(
                  _letters[i],
                  style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w800, letterSpacing: -.5, height: 1, color: VyseColors.text),
                ),
              ),
            );
          },
        ),
    ],
  );
}
