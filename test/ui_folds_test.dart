import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/layout.dart';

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
}
