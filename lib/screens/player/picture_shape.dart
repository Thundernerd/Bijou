import 'dart:ui' show Size;

/// mpv crops with `panscan` and reshapes with `video-aspect-override`; Media3 crops and stretches its frame
/// (`setBoxFitMode`) and takes the forced shape from the same mpv property via its plugin.
enum PictureShape {
  fit('fit', 'Fit'),
  fill('fill', 'Fill'),
  stretch('stretch', 'Stretch'),
  wide('16:9', '16:9'),
  square('4:3', '4:3'),
  cinema('21:9', '21:9');

  const PictureShape(this.id, this.label);

  final String id;
  final String label;

  /// Fit, Fill and Stretch are about this device's screen and are remembered; a forced shape lasts until the player closes.
  bool get kept => index <= PictureShape.stretch.index;

  static PictureShape remembered(String id) => values.firstWhere((s) => s.kept && s.id == id, orElse: () => fit);

  PictureShape get next => switch (this) {
    fit => fill,
    fill => stretch,
    _ => fit,
  };

  /// 0 shows it whole, 1 crops it to the screen, 2 stretches it.
  int get boxFit => switch (this) {
    fill => 1,
    stretch => 2,
    _ => 0,
  };

  String get panscan => this == fill ? '1.0' : '0';

  String aspectOverride(Size? box) {
    switch (this) {
      case wide || square || cinema:
        return id;
      case stretch when box != null && box.width > 0 && box.height > 0:
        return (box.width / box.height).toStringAsFixed(4);
      default:
        return 'no';
    }
  }

  bool forceMargins({required int zoomPercent}) => this == fill || zoomPercent > 100;
}
