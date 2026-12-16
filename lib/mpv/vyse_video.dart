// The native video surface sits behind the Flutter window, so this punches a transparent hole under the video
// (VyseTV shows video inside opaque screens, unlike upstream). An ancestor offscreen layer (Opacity, BackdropFilter,
// ShaderMask) hides the video while active. On Linux X11 mpv draws into a texture instead.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/platform/apple_tv.dart';
import '../core/platform/tizen_tv.dart';
import 'player/platform/player_linux.dart';
import 'player/player.dart';
import 'video.dart';

class VyseVideo extends StatefulWidget {
  const VyseVideo({super.key, required this.player, this.backgroundColor = const Color(0xFF000000)});

  final Player player;

  /// Painted until the first video frame arrives.
  final Color backgroundColor;

  @override
  State<VyseVideo> createState() => _VyseVideoState();
}

class _VyseVideoState extends State<VyseVideo> {
  StreamSubscription<bool>? _playing;
  StreamSubscription<bool>? _buffering;

  /// Media3 reports "not playing" on every rebuffer; dropping the wake lock then let TVs start their screen saver
  /// over the film.
  Timer? _sleep;
  static const _grace = Duration(seconds: 30);
  StreamSubscription<void>? _loaded;
  StreamSubscription<void>? _restart;
  StreamSubscription<void>? _started;

  /// Upstream's [Video] stays opaque until the next playback-restart, so one mounted mid-playback would stay black
  /// until a seek; start from what the player knows.
  final _firstFrame = ValueNotifier(false);
  bool _awake = false;
  int? _textureId;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(VyseVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.player, widget.player)) {
      _playing?.cancel();
      _buffering?.cancel();
      _loaded?.cancel();
      _restart?.cancel();
      _started?.cancel();
      _textureId = null;
      _listen();
    }
  }

  void _listen() {
    _wake();
    _playing = widget.player.streams.playing.listen((_) => _wake());
    _buffering = widget.player.streams.buffering.listen((_) => _wake());
    _firstFrame.value = widget.player.state.hasRenderedFrame;
    _restart = widget.player.streams.playbackRestart.listen((_) => _firstFrame.value = true);
    _started = widget.player.streams.fileStarted.listen((_) => _firstFrame.value = false);
    final player = widget.player;
    if (!kIsWeb && Platform.isLinux && player is PlayerLinux) {
      // The texture exists once the player has started; ask again with every file.
      _loaded = player.streams.fileLoaded.listen((_) => _checkTexture(player));
      _checkTexture(player);
    }
  }

  Future<void> _checkTexture(PlayerLinux player) async {
    final id = await player.vyseTextureId();
    if (mounted && id != _textureId) setState(() => _textureId = id);
  }

  void _wake() {
    final s = widget.player.state;
    if (s.playing || s.buffering) {
      _sleep?.cancel();
      _sleep = null;
      _setAwake(true);
    } else if (_awake) {
      _sleep ??= Timer(_grace, () {
        _sleep = null;
        if (mounted) _setAwake(false);
      });
    }
  }

  void _setAwake(bool on) {
    if (on == _awake) return;
    _awake = on;
    // LG and Samsung stay awake while their own player shows video, and wakelock's Linux side needs a session bus.
    if (LinuxTv.isTv) return;
    // wakelock_plus has no tvOS side.
    if (AppleTv.isTv) return unawaited(AppleTv.keepAwake(on));
    unawaited((on ? WakelockPlus.enable() : WakelockPlus.disable()).catchError((Object _) {}));
  }

  @override
  void dispose() {
    _playing?.cancel();
    _buffering?.cancel();
    _sleep?.cancel();
    _loaded?.cancel();
    _restart?.cancel();
    _started?.cancel();
    _firstFrame.dispose();
    _setAwake(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final texture = _textureId;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Own repaint boundary: a single small picture, never worth raster
        // caching, so the clear always reaches the window's pixels.
        if (texture == null) const RepaintBoundary(child: CustomPaint(painter: _VideoHolePainter(), child: SizedBox.expand())),
        // Still there with a texture: it reports the size mpv renders at.
        Video(player: widget.player, backgroundColor: widget.backgroundColor, hasFirstFrame: _firstFrame),
        if (texture != null) Positioned.fill(child: Texture(textureId: texture, filterQuality: FilterQuality.medium)),
      ],
    );
  }
}

class _VideoHolePainter extends CustomPainter {
  const _VideoHolePainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..blendMode = BlendMode.clear);
  }

  @override
  bool shouldRepaint(_VideoHolePainter oldDelegate) => false;
}
