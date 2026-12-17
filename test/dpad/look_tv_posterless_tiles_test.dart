import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/widgets/media_rows.dart';
import 'package:vyse_tv/widgets/tv.dart';

import 'harness.dart';

/// `--dart-define=SHOT=before` names the pictures as the look before the change.
const _shot = String.fromEnvironment('SHOT', defaultValue: 'after');

String _name(String what) => 'majors/shared/${_shot}_$what';

const posterless = [
  Media(id: -901, title: 'The.Chosen.S06E01.Sermon.on.the.Mount.1080p.WEB-DL.DDP5.1.H.264-FLUX.mkv', isTv: false, addonId: 'torbox', addonType: 'other'),
  Media(id: -902, title: 'Mousehunt.1997.1080p.BluRay.x264-OFT.mkv', isTv: false, addonId: 'torbox', addonType: 'other'),
  Media(id: -903, title: 'Heat', isTv: false, addonId: 'torbox', addonType: 'other'),
];

class PosterlessRow extends StatelessWidget {
  const PosterlessRow({super.key});

  @override
  Widget build(BuildContext context) {
    const w = 120.0;
    final words = TvCard.textHeight(context);
    return Material(
      type: MaterialType.transparency,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(96, 60, 48, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            for (final (i, m) in posterless.indexed)
              Padding(
                padding: const EdgeInsets.only(right: 20),
                child: SizedBox(width: w, height: w * 1.5 + words, child: PosterCard(media: m, heroTag: 'posterless/$i', named: true)),
              ),
          ]),
          const SizedBox(height: 24),
          SizedBox(width: 213, height: 120 + words, child: LandscapeCard(media: posterless.first)),
        ]),
      ),
    );
  }
}

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await Bed.withContent();
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  testWidgets('a tile with no picture has its title written on it, up to four lines', (t) async {
    await Bed.pumpShell(t);
    await Bed.push(t, const PosterlessRow());
    for (final m in posterless) {
      final written = find.descendant(
        of: find.byType(TvCard),
        matching: find.byWidgetPredicate((w) => w is Text && w.data?.replaceAll('​', '') == m.title && w.maxLines == 4),
      );
      expect(written, findsWidgets, reason: '"${m.title}" is written inside its card');
      final style = t.widget<Text>(written.first).style!;
      expect(style.fontSize, greaterThanOrEqualTo(12));
      if (m.title.length > 20) expect(t.getSize(written.first).height, greaterThan(20), reason: 'a file name wraps onto more than one line');
    }
    expect(find.byIcon(Icons.image_not_supported_outlined), findsNothing, reason: 'the title replaces the broken-picture mark');
    await Bed.picture(t, _name('6_posterless_tiles'));
  }, variant: tv);

}
