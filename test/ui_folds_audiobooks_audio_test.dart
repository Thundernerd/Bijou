import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/layout.dart';
import 'package:vyse_tv/models/audiobook/audiobook_model.dart';
import 'package:vyse_tv/services/audiobook/audiobook_scraper_service.dart';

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

  test('AudiobookScraperService extracts mixed HTML audio sources, cleans entities, and dedupes search hits', () {
    const html = '''
      <div>
        <source src="https://cdn.example/ch1.mp3">
        <audio src='/files/ch2.m4b'></audio>
        <div data-src="https://cdn.example/ch3.mp3?token=1"></div>
        <a href="https://cdn.example/ch1.mp3">Duplicate 1</a>
        <a href="https://cdn.example/ch4.m4a">Chapter 4</a>
      </div>
    ''';
    final urls = AudiobookScraperService.extractWpAudio(html, baseUrl: 'https://book.example/post');
    expect(urls, [
      'https://cdn.example/ch1.mp3',
      'https://book.example/files/ch2.m4b',
      'https://cdn.example/ch3.mp3?token=1',
      'https://cdn.example/ch4.m4a',
    ]);

    expect(
      AudiobookScraperService.cleanTitle('Dune &#8211; Frank Herbert&#8217;s Epic &#038; [Listen]'),
      "Dune - Frank Herbert's Epic &",
    );

    final deduped = AudiobookScraperService.deduplicateBooks([
      Audiobook(uuid: '1', audioBookId: '1', dynamicSlugId: '1', title: 'Project Hail Mary', coverImage: '', source: 'goldenaudiobooks', pageUrl: 'https://a/1'),
      Audiobook(uuid: '2', audioBookId: '2', dynamicSlugId: '2', title: 'Project Hail Mary', coverImage: 'https://img/cover.jpg', source: 'goldenaudiobooks', pageUrl: 'https://a/2'),
    ]);
    expect(deduped.length, 1);
    expect(deduped.single.coverImage, 'https://img/cover.jpg');
  });
}
