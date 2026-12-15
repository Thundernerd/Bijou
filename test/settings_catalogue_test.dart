// The settings catalogue (data/settings_catalogue.dart): every setting said once, and the two
// adapters that draw it, Settings on the TV (CatalogueRow) and Edit on your phone
// (phoneSections).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/phone_edit/phone_settings.dart';
import 'package:vyse_tv/data/playback/player_engine.dart';
import 'package:vyse_tv/data/settings_catalogue.dart';
import 'package:vyse_tv/data/subtitles/subtitle_style.dart';
import 'package:vyse_tv/screens/profile/settings/catalogue_rows.dart';
import 'package:vyse_tv/screens/profile/settings/settings_kit.dart';

typedef C = SettingsCatalogue;

/// What only mpv does: none of it is offered while Media3 is the engine.
final _mpvOnly = <CatalogueEntry>[
  C.upscaler,
  C.ambientLight,
  C.subtitleFont,
  C.subtitleSpacing,
  C.subtitleShadow,
  C.subtitleShadowColor,
  C.subtitleBlur,
  C.styledSubtitles,
  C.subtitleAss,
];

/// Settings whose stored default (0) means "pick for this device": the value they read as is one
/// of their options instead.
final _pickedForTheDevice = <CatalogueEntry>[C.torrentMemory, C.torrentPreload, C.torrentConnections];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() {
    PlayerEngine.debugOffered = null;
    AppSettings.playerEngine.value = '';
  });

  group('the catalogue', () {
    test('with Media3, no mpv-only entry is available; with mpv they all are', () {
      PlayerEngine.debugOffered = true;
      AppSettings.playerEngine.value = PlayerEngine.media3;
      expect(PlayerEngine.isMedia3, isTrue);
      for (final e in _mpvOnly) {
        expect(e.available, isFalse, reason: '${e.id} is mpv only');
      }
      expect(C.audioChannels.options, isNot(contains('surround51')), reason: 'Media3 has no 5.1 limit');
      expect(C.mpvHandOver.available, isTrue);

      AppSettings.playerEngine.value = PlayerEngine.mpv;
      for (final e in _mpvOnly) {
        expect(e.available, isTrue, reason: '${e.id} is back with mpv (not an LG or a Samsung TV here)');
      }
      expect(C.audioChannels.options, contains('surround51'));
      expect(C.mpvHandOver.available, isFalse, reason: 'only Media3 hands a video over');
    });

    test('every setting appears in exactly one section, and ids are unique', () {
      final ids = [for (final e in C.all) e.id];
      expect(ids.toSet(), hasLength(ids.length));
      for (final e in C.all) {
        final homes = [for (final s in CatalogueSection.values) if (s.entries.contains(e)) s];
        expect(homes, [e.section], reason: e.id);
      }
      expect(CatalogueSection.values.expand((s) => s.entries), hasLength(C.all.length));
    });

    test("each choice's options include the setting's default", () {
      for (final e in C.all.whereType<ChoiceEntry>()) {
        if (!e.available) continue;
        expect(e.options, contains(e.read()), reason: '${e.id} reads as one of its options');
        if (e.fallback == null || _pickedForTheDevice.contains(e)) continue;
        expect(e.options, contains(e.fallback), reason: '${e.id}: its default is an option');
      }
    });

    test('ranges contain their default, on one of their steps', () {
      for (final e in C.all.whereType<RangeEntry>()) {
        expect(e.holds(e.fallback), isTrue, reason: '${e.id}: ${e.fallback} in ${e.min}..${e.max} step ${e.step}');
        expect(e.min, lessThan(e.max));
      }
    });

    test('Convert films for the TV is in a section a Samsung TV shows', () {
      expect(C.tvConverter.section, CatalogueSection.playback);
      expect(C.tvConverter.section.available, isTrue, reason: 'not hidden with Sound and picture on LG and Samsung TVs');
    });

    test('ranges say their values the way both pages did', () {
      expect(C.subtitleLift.label(0), 'Edge');
      expect(C.subtitleLift.label(12), '12%');
      expect(C.subtitleSpacing.label(25), '2.5');
      expect(C.subtitleSpacing.label(0), 'Normal');
      expect(C.subtitleSize.label(30), '30px');
      expect(C.audioDelay.label(-250), '−0.25 s');
      expect(C.audioDelay.label(0), 'In sync');
    });

    test('the drifted words are one text now', () {
      expect(C.hideCamStreams.subtitle, 'Hide camera and telesync releases from addon source lists and autoplay');
      expect(C.preferSeasonGroups.subtitle, startsWith("Splits a show's episodes by its Seasons group on TMDB"));
    });
  });

  group('the phone adapter', () {
    test('draws every kind of control', () {
      final items = {for (final s in phoneSections(fonts: const [SubtitleStyle.defaultFont])) for (final i in s.items) i.id: i};
      String kindOf(CatalogueEntry e) => items[e.id]!.kind;
      expect(kindOf(C.autoNext), 'toggle');
      expect(kindOf(C.autoNextSeconds), 'choice');
      expect(kindOf(C.preferredQuality), 'select');
      expect(kindOf(C.subtitleColor), 'colors');
      expect(kindOf(C.subtitleLift), 'stepper');
      expect(kindOf(C.displayName), 'text');
      expect(kindOf(C.resetCaption), 'action');
      expect(items['group.${C.captionStyle.title}']?.kind, 'group');
      expect(kindOf(C.dns), 'select', reason: 'a custom entry, drawn its own way');
      expect(kindOf(C.navOrder), 'order');
      expect(items.containsKey(C.brightness.id), isFalse, reason: 'only on the device in your hand');
    });

    test('a change goes through the catalogue entry', () async {
      final items = {for (final s in phoneSections(fonts: const [SubtitleStyle.defaultFont])) for (final i in s.items) i.id: i};
      final lift = items[C.subtitleLift.id]!;
      expect(lift.toJson()['fmt'], 'percent');
      expect((await lift.take({'v': 7}))?.what, 'Distance from the edge: 7%');
      expect(AppSettings.subtitleLift.value, 7);
      expect(await lift.take({'v': 99}), isNull, reason: 'outside the range');
      AppSettings.subtitleLift.value = 0;

      final skip = items[C.skipIntro.id]!;
      expect((await skip.take({'v': false}))?.what, 'Skip intro: off');
      expect(C.skipIntro.read(), isFalse);
      await skip.take({'v': true});
      expect(AppSettings.skipButtonsOff.value, '');
    });
  });

  group('the TV adapter', () {
    Future<void> draw(WidgetTester t, CatalogueEntry e) => t.pumpWidget(
      MaterialApp(home: Material(child: SingleChildScrollView(child: CatalogueRow(e)))),
    );

    testWidgets('draws every kind of control, in the catalogue entry\'s words', (t) async {
      await draw(t, C.autoNext);
      expect(find.text(C.autoNext.title), findsOneWidget);
      expect(find.byType(SettingsSwitch), findsOneWidget);

      await draw(t, C.autoNextSeconds);
      expect(find.byType(SettingsChoice<int>), findsOneWidget);
      expect(find.text(C.autoNextSeconds.subtitle!), findsOneWidget);

      await draw(t, C.preferredQuality);
      expect(find.byType(SettingsDropdown<String>), findsOneWidget);

      await draw(t, C.subtitleColor);
      expect(find.byType(CatalogueSwatches), findsOneWidget);

      await draw(t, C.subtitleLift);
      expect(find.byType(CatalogueStepper), findsOneWidget);
      expect(find.text('Edge'), findsOneWidget);

      await draw(t, C.displayName);
      expect(find.widgetWithText(SettingsSmallButton, 'Edit'), findsOneWidget);

      await draw(t, C.resetCaption);
      expect(find.widgetWithText(SettingsSmallButton, 'Reset'), findsOneWidget);
    });

    testWidgets('a change follows the setting at once', (t) async {
      await draw(t, C.seekSeconds);
      expect(find.text('10s per skip (← → in the player)'), findsOneWidget);
      AppSettings.seekSeconds.value = 30;
      await t.pump();
      expect(find.text('30s per skip (← → in the player)'), findsOneWidget);
      AppSettings.seekSeconds.value = 10;
    });
  });
}
