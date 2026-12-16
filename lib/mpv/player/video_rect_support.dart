import 'player_base.dart';

/// `Video` keys its layout reporting off this type. On [PlayerBase] because the webOS player has a video plane too
/// and overrides [setVideoRect].
mixin VideoRectSupport on PlayerBase {
  Future<void> setVideoRect({
    required int left,
    required int top,
    required int right,
    required int bottom,
    required double devicePixelRatio,
  }) async {
    await invoke('setVideoRect', {
      'left': left,
      'top': top,
      'right': right,
      'bottom': bottom,
      'devicePixelRatio': devicePixelRatio,
    });
  }
}
