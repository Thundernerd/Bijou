import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyse_tv/core/layout.dart';
import 'package:vyse_tv/data/live_tv/live_favorites.dart';
import 'package:vyse_tv/data/live_tv/live_smart_channels.dart';
import 'package:vyse_tv/models/iptv/m3u_models.dart';
import 'package:vyse_tv/services/iptv/hardcoded_channels.dart';

void main() {
  testWidgets('Layout.of distinguishes rotated phones from unfolded foldables', (tester) async {
    FormFactor? got;
    Widget probe(Size size) => MediaQuery(
          data: MediaQueryData(size: size),
          child: Builder(
            builder: (ctx) {
              got = Layout.of(ctx);
              return const SizedBox.shrink();
            },
          ),
        );

    await tester.pumpWidget(probe(const Size(360, 800)));
    expect(got, FormFactor.phone);

    await tester.pumpWidget(probe(const Size(820, 380)));
    expect(got, FormFactor.phone);

    await tester.pumpWidget(probe(const Size(674, 841)));
    expect(got, FormFactor.tablet);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  test('LiveSmartChannels persists rules and aggregates deduplicated M3U + favorite matches', () async {
    SharedPreferences.setMockInitialValues({});
    await LiveSmartChannels.load();
    LiveSmartChannels.addRule('Motorsports', ['F1', 'MotoGP']);
    expect(LiveSmartChannels.rules.value.length, 1);
    final rule = LiveSmartChannels.rules.value.single;

    final matches = LiveSmartChannels.matchingItems(
      rule,
      favorites: const [
        FavoriteChannel(key: 'k1', title: 'Sky Sports F1 UHD', url: 'https://stream.test/f1.ts', from: 'Portal A'),
      ],
      playlists: const [
        M3uPlaylist(
          id: 'p1',
          name: 'Sports M3U',
          sourceUrl: null,
          addedAt: 0,
          updatedAt: 0,
          channels: [
            M3uChannel(name: 'Sky Sports F1 HD', url: 'https://stream.test/f1.ts', group: 'Sports'),
            M3uChannel(name: 'MotoGP Live 1', url: 'https://stream.test/motogp.ts', group: 'Racing'),
            M3uChannel(name: 'Cooking Channel', url: 'https://stream.test/cook.ts', group: 'Lifestyle'),
          ],
        ),
      ],
    );
    expect(matches.map((e) => e.url).toList(), [
      'https://stream.test/f1.ts',
      'https://stream.test/motogp.ts',
    ]);
    expect(
      LiveSmartChannels.matchesFeatured(
        rule,
        const HardcodedChannel(
          id: 'sky_f1',
          name: 'Sky Sports F1',
          short: 'F1',
          category: 'Sports',
          keywords: ['sky sports f1', 'f1'],
          gradient: [Color(0xFF000000), Color(0xFF111111)],
        ),
      ),
      isTrue,
    );

    LiveSmartChannels.removeRule(rule.id);
    expect(LiveSmartChannels.rules.value, isEmpty);
  });
}
