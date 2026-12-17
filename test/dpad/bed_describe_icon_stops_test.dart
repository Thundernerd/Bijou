import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/sources/addons.dart';
import 'package:vyse_tv/widgets/tv.dart';

import 'bed/fake_addons.dart';
import 'bed/phase8_pages.dart' show openSettings;
import 'harness.dart';

/// The bed names an icon-only control by its label (the tooltip or TalkBack label it carries),
/// not by the widget it sits in, so a walk or [Bed.focused] says which button it is.
void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await Bed.withContent();
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  testWidgets('a TvIconButton is named by its label', (t) async {
    await Bed.pumpShell(t);
    await Bed.dpadMode(t);
    final myList = find.byWidgetPredicate((w) => w is TvIconButton && w.label.contains('My List')).first;
    final label = t.widget<TvIconButton>(myList).label;
    await Bed.focus(t, myList);
    expect(Bed.focused(), contains("'$label'"));
  }, variant: tv);

  testWidgets('a Sources addon action is named by its label', (t) async {
    final lantern = Addon.fromManifest(lanternUrl, lanternManifest);
    final kite = Addon.fromManifest(kiteUrl, kiteManifest);
    AppSettings.addons.set(json.encode([lantern.toJson(), kite.toJson()]));
    Addons.list.value = Addons.withBuiltIns([lantern, kite]);
    addTearDown(() {
      Addons.list.value = const [];
      AppSettings.addons.set('[]');
    });
    await openSettings(t, 'Addons');
    await Bed.dpadMode(t);
    final kiteRow = find.ancestor(of: find.text('Kite'), matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == '_AddonRow')).first;
    for (final label in ['Move up', 'Remove']) {
      await Bed.focus(t, find.descendant(of: kiteRow, matching: find.byKey(ValueKey('addon-action:$label'))).first);
      expect(Bed.focused(), allOf(contains('_TvAddonActions'), contains("'$label'")));
    }
  }, variant: tv);
}
