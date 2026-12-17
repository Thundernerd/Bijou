import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/widgets/media_rows.dart';
import 'package:vyse_tv/widgets/tv.dart';

import 'harness.dart';

/// `--dart-define=SHOT=before` names the pictures as the look before the change.
const _shot = String.fromEnvironment('SHOT', defaultValue: 'after');

String _name(String what) => 'majors/shared/${_shot}_$what';

const _cjkTitle = '千と千尋の神隠し スピリテッド・アウェイ';
const _starDetail = '★ 8.6  ·  Movie  ·  2001';

/// The words under cards with glyphs the app's fonts lack, at two text sizes.
class FallbackGlyphCards extends StatelessWidget {
  const FallbackGlyphCards({super.key});

  Widget _cards(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 120, height: CardName.heightOf(context), child: const CardName(title: _cjkTitle, detail: _starDetail)),
        const SizedBox(width: 20),
        SizedBox(
          width: 120,
          height: 120 * 1.5 + TvCard.textHeight(context, subtitle: true),
          child: TvCard(image: const SizedBox.expand(), onTap: () {}, title: _cjkTitle, subtitle: _starDetail, aspectRatio: 2 / 3),
        ),
      ]);

  @override
  Widget build(BuildContext context) => Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(96, 40, 48, 0),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Builder(builder: _cards),
            const SizedBox(width: 40),
            MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: Builder(builder: _cards),
            ),
          ]),
        ),
      );
}

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await Bed.withContent();
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  testWidgets('a CJK title and a ★ under a card never grow its lines past the room TvCard.textHeight gives', (t) async {
    await Bed.pumpShell(t);
    final problems = await Bed.overflows(() async {
      await Bed.push(t, const FallbackGlyphCards());
    });
    expect(problems, isEmpty);
    final lines = find.byWidgetPredicate((w) => w is Text && (w.data == _cjkTitle || w.data == _starDetail));
    expect(lines, findsNWidgets(8));
    for (final e in lines.evaluate()) {
      final text = e.widget as Text;
      expect(text.strutStyle?.forceStrutHeight, isTrue, reason: 'a fallback font’s taller glyphs cannot grow "${text.data}"');
      // with the strut forced, the line is exactly the height textHeight counts, whatever font draws it
      final scaler = MediaQuery.textScalerOf(e);
      final expected = (scaler.scale(text.strutStyle!.fontSize!) * text.strutStyle!.height!).ceilToDouble();
      final h = t.getSize(find.byWidget(text)).height;
      expect(h, lessThanOrEqualTo(expected + .01), reason: '"${text.data}" is $h tall, the room counted is $expected');
      expect(h, greaterThanOrEqualTo(expected - 1));
    }
    await Bed.picture(t, _name('7_fallback_glyph_cards'));
  }, variant: tv);
}
