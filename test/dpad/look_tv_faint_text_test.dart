import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/core/theme.dart';
import 'package:vyse_tv/data/app_settings.dart';

import 'harness.dart';

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await Bed.withContent();
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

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

}
