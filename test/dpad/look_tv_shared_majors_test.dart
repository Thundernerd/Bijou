import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/core/theme.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/screens/details/person_page.dart';
import 'package:vyse_tv/screens/shell/side_rail.dart';
import 'package:vyse_tv/widgets/common.dart' show BijouMark;
import 'package:vyse_tv/widgets/media_rows.dart';
import 'package:vyse_tv/widgets/tv.dart';

import 'bed/fake_tmdb.dart' show shortBioPerson;
import 'harness.dart';

/// The shared TV look's pictures for the majors round: `--dart-define=SHOT=before` names them as
/// the look before a change.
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
  final playButton = find.byWidgetPredicate((w) => w is TvButton && w.label == 'Play');
  final myListButton = find.byWidgetPredicate((w) => w is TvIconButton && w.label.contains('My List'));

  testWidgets('pictures: Home, the rail, the spotlight, a Person page and posterless tiles', (t) async {
    await Bed.pumpShell(t);
    await Bed.dpadMode(t);
    await Bed.focus(t, playButton);
    await Bed.picture(t, _name('1_home_play_focused'));
    await Bed.focus(t, myListButton);
    await Bed.picture(t, _name('2_home_play_at_rest'));
    await Bed.left(t, times: 2);
    await Bed.picture(t, _name('3_rail_open'));
    await Bed.right(t);
    await Bed.focus(t, myListButton);
    await t.pump(const Duration(seconds: 11));
    await Bed.settle(t, rounds: 4);
    await Bed.picture(t, _name('4_spotlight'));
    await Bed.down(t);
    await Bed.settle(t, rounds: 4);

    await Bed.push(t, const PersonPage(id: 500, name: 'Mara Ellison', profilePath: '/f500.jpg'));
    await Bed.realIo(t);
    await Bed.settle(t, rounds: 6);
    debugPrint('person landing: ${Bed.focused()} inView=${Bed.focusInView()}');
    await Bed.picture(t, _name('5_person_landing'));
    await Bed.back(t);

    await Bed.push(t, const PosterlessRow());
    await Bed.picture(t, _name('6_posterless_tiles'));
  }, variant: tv);

  testWidgets('a Person page starts on Read more with the name in view, not on Back; Down reaches Known for; Back still leaves', (t) async {
    await Bed.pumpShell(t);
    await Bed.dpadMode(t);
    await Bed.push(t, const PersonPage(id: 500, name: 'Mara Ellison', profilePath: '/f500.jpg'));
    await Bed.realIo(t, until: () => find.text('Known for').evaluate().isNotEmpty);
    await Bed.settle(t, rounds: 6);
    expect(Bed.focused(), isNot(contains("'Back'")), reason: 'one OK on landing must not leave the page');
    expect(Bed.focused(), contains('Read more'), reason: 'a long biography’s Read more is where the page starts');
    expect(Bed.focusInView(), isTrue);
    final name = t.getRect(find.text('Mara Ellison').first);
    expect(name.top, greaterThanOrEqualTo(0), reason: 'the name is on screen at landing: $name');
    expect(name.bottom, lessThanOrEqualTo(540), reason: 'the name is on screen at landing: $name');
    final page = t.state<ScrollableState>(find.descendant(of: find.byType(PersonPage), matching: find.byType(Scrollable)).first).position;
    expect(page.pixels, 0, reason: 'the page stays at its top on landing');
    for (final dead in ['IMDb', 'Instagram', 'Share']) {
      expect(find.text(dead), findsNothing, reason: '$dead opens nothing on a TV');
    }
    await Bed.picture(t, _name('5_person_landing'));
    await Bed.down(t);
    await Bed.settle(t, rounds: 4);
    expect(Bed.focused(), contains('Known for'), reason: 'Down from Read more reaches Known for');
    expect(Bed.focusInView(), isTrue);
    await Bed.picture(t, _name('5c_person_down_to_known_for'));
    await Bed.back(t);
    expect(find.byType(PersonPage), findsNothing, reason: 'Back leaves the page');
  }, variant: tv);

  testWidgets('a Person page with a short biography starts on Known for, with the name still on screen', (t) async {
    await Bed.pumpShell(t);
    await Bed.dpadMode(t);
    await Bed.push(t, const PersonPage(id: shortBioPerson, name: 'Clara Voss', profilePath: '/f571.jpg'));
    await Bed.realIo(t, until: () => find.text('Known for').evaluate().isNotEmpty);
    await Bed.settle(t, rounds: 6);
    await Bed.picture(t, _name('5d_person_short_bio_landing'));
    expect(find.text('Read more'), findsNothing, reason: 'the biography is short');
    expect(Bed.focused(), contains('Known for'), reason: 'without Read more the page starts on Known for');
    expect(Bed.focusInView(), isTrue, reason: 'the first card is fully in view');
    final name = t.getRect(find.text('Clara Voss').first);
    final card = FocusManager.instance.primaryFocus!.rect;
    debugPrint('short bio landing: name $name, card $card');
    expect(name.top, greaterThanOrEqualTo(0), reason: 'the name is on screen at landing: $name');
    expect(name.bottom, lessThanOrEqualTo(540));
    expect(card.bottom, lessThanOrEqualTo(540));
    await Bed.down(t);
    await Bed.settle(t, rounds: 4);
    await Bed.picture(t, _name('5e_person_short_bio_down'));
    await Bed.back(t);
    expect(find.byType(PersonPage), findsNothing, reason: 'Back leaves the page');
  }, variant: tv);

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

  testWidgets('the TV rail keeps its icons, pill and mark inside the overscan margin, clear of the page', (t) async {
    await Bed.pumpShell(t);
    await Bed.dpadMode(t);
    final rail = find.byType(SideRail);
    final icons = find.descendant(of: rail, matching: find.byType(NavIcon));
    expect(icons, findsWidgets);
    for (final e in icons.evaluate()) {
      final r = t.getRect(find.byWidget(e.widget));
      expect(r.left, greaterThanOrEqualTo(48), reason: 'icon at $r is inside the 48 px margin');
      expect(r.right, lessThan(96), reason: 'icon at $r runs into the page');
    }
    final mark = t.getRect(find.descendant(of: rail, matching: find.byType(BijouMark)));
    expect(mark.left, greaterThanOrEqualTo(48));
    expect(mark.top, greaterThanOrEqualTo(27));
    expect(t.getSize(rail).width, lessThanOrEqualTo(96), reason: 'the collapsed rail ends before the page content');
    // the focus pill of the first entry
    await Bed.left(t, times: 2);
    await Bed.settle(t, rounds: 4);
    expect(Bed.focused(), contains('_RailItem'));
    final pill = find.descendant(of: rail, matching: find.byType(DecoratedBox)).evaluate().map((e) => t.getRect(find.byWidget(e.widget))).where((r) => r.height == 40);
    expect(pill, isNotEmpty);
    for (final r in pill) {
      expect(r.left, greaterThanOrEqualTo(48), reason: 'pill at $r is inside the 48 px margin');
    }
    await Bed.picture(t, _name('3_rail_open'));
  }, variant: tv);

  testWidgets('a filled button’s focus is a full inversion, not a shade lighter', (t) async {
    await Bed.pumpShell(t);
    await Bed.dpadMode(t);
    Color fill() => (t.widget<AnimatedContainer>(find.descendant(of: playButton, matching: find.byType(AnimatedContainer)).first).decoration! as BoxDecoration).color!;
    Color label() => t.widget<DefaultTextStyle>(find.descendant(of: playButton, matching: find.byType(DefaultTextStyle)).last).style.color!;
    await Bed.focus(t, myListButton);
    final rest = fill(), restLabel = label();
    await Bed.focus(t, playButton);
    final lit = fill(), litLabel = label();
    expect(VyseColors.contrast(rest, lit), greaterThanOrEqualTo(3), reason: 'focused Play stands out from Play at rest');
    expect(VyseColors.contrast(restLabel, rest), greaterThanOrEqualTo(4.5));
    expect(VyseColors.contrast(litLabel, lit), greaterThanOrEqualTo(4.5));
    expect(VyseColors.contrast(rest, VyseColors.bg), greaterThan(1.5), reason: 'Play at rest is still a filled button');
  }, variant: tv);

  testWidgets('faint text is ≥ 4.5:1 on the page and on a surface, in every theme', (t) async {
    final was = (AppSettings.themeId.value, AppSettings.themeStyle.value);
    addTearDown(() {
      AppSettings.themeId.set(was.$1);
      AppSettings.themeStyle.set(was.$2);
      VyseColors.use(buildVyseTheme().colorScheme);
    });
    for (final style in ['glow', 'solid']) {
      for (final theme in appThemes) {
        AppSettings.themeStyle.set(style);
        AppSettings.themeId.set(theme.id);
        VyseColors.use(buildVyseTheme().colorScheme);
        final onBg = VyseColors.contrast(VyseColors.textFaint, VyseColors.bg);
        final onSurface = VyseColors.contrast(VyseColors.textFaint, VyseColors.surface);
        final outline = VyseColors.contrast(VyseColors.scheme.outline, VyseColors.bg);
        debugPrint('$style/${theme.id}: textFaint ${onBg.toStringAsFixed(2)}:1 on bg, ${onSurface.toStringAsFixed(2)}:1 on surface (outline ${outline.toStringAsFixed(2)}:1)');
        expect(onBg, greaterThanOrEqualTo(4.5), reason: '$style/${theme.id} on bg');
        expect(onSurface, greaterThanOrEqualTo(4.5), reason: '$style/${theme.id} on surface');
      }
    }
  }, variant: tv);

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
