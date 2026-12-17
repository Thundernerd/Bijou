import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/widgets/common.dart';
import 'package:vyse_tv/widgets/tv.dart';

import 'harness.dart';

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
  });

  // As the Anime and Movies/TV sort rows lay it out: scrolled sideways, the Filters button after it, and
  // more tabs than fit (the scroller only clips once they overflow, as on a 1080p TV).
  Widget page() => Bed.app(Scaffold(
    body: Padding(
      padding: const EdgeInsets.all(80),
      child: SizedBox(width: 400, child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: TvTabRow(
            tabs: const ['Trending', 'Popular', 'Top rated', 'Most favourited'],
            selected: 0,
            onSelect: (_) {},
            selectOnFocus: false,
            scroll: true,
          ),
        ),
        const SizedBox(width: 10),
        const Text('Filters'),
      ])),
    ),
  ));

  /// The parts of [rect] (in [box]'s coordinates) that some ancestor's clip cuts away.
  List<String> cuts(RenderBox box, Rect rect) {
    final found = <String>[];
    RenderObject child = box;
    var parent = box.parent;
    while (parent != null) {
      final clip = parent.describeApproximatePaintClip(child);
      if (clip != null) {
        final r = MatrixUtils.transformRect(box.getTransformTo(parent), rect);
        if (!clip.inflate(.5).contains(r.topLeft) || !clip.inflate(.5).contains(r.bottomRight)) {
          found.add('${parent.runtimeType} clips to $clip, the tab draws $r');
        }
      }
      child = parent;
      parent = parent.parent;
    }
    return found;
  }

  testWidgets('the focused first tab grows without its ends cut square by the scroller', (t) async {
    await t.pumpWidget(page());
    await Bed.settle(t, rounds: 2);
    await Bed.dpadMode(t);
    final first = find.byType(Pressable).first;
    await Bed.focus(t, first);
    await Bed.settle(t, rounds: 4);
    final box = t.renderObject<RenderBox>(first);
    final grown = Offset.zero & box.size;
    final drawn = grown.inflate(box.size.width * .05).copyWith(
      top: -box.size.height * .05,
      bottom: box.size.height * 1.05,
    );
    expect(cuts(box, drawn), isEmpty);
  });
}

extension on Rect {
  Rect copyWith({double? top, double? bottom}) => Rect.fromLTRB(left, top ?? this.top, right, bottom ?? this.bottom);
}
