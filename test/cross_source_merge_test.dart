import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyse_tv/data/merge/cross_source_merge.dart';
import 'package:vyse_tv/data/profiles/profiles.dart';
import 'package:vyse_tv/models/manga/manga.dart';
import 'package:vyse_tv/models/manga/manga_chapter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('normalizeTitleKey and titlesMatch canonicalize variant titles cleanly', () {
    expect(normalizeTitleKey('Shadow Slave (Official)'), 'shadowslave');
    expect(normalizeTitleKey('The Shadow Slave [Manhwa]'), 'shadowslave');
    expect(titlesMatch('Solo Leveling (Manhwa)', 'solo-leveling!'), isTrue);
    expect(titlesMatch('Overlord', 'Overgeared'), isFalse);
  });

  test('mergeByTitle groups duplicate titles across sources and prefers non-empty cover', () {
    const n1 = Manga(id: 'src1:1', title: 'Shadow Slave (Official)', url: '/1');
    const n2 = Manga(id: 'src2:2', title: 'Shadow Slave', url: '/2', coverNormal: 'https://img.example.com/ss.jpg');
    const n3 = Manga(id: 'src1:3', title: 'Lord of the Mysteries', url: '/3', coverNormal: 'https://img.example.com/lotm.jpg');

    final merged = mergeByTitle<Manga>(
      items: const [n1, n2, n3],
      titleOf: (n) => n.title,
      idOf: (n) => n.id,
      coverOf: (n) => n.coverNormal ?? '',
      sourceKeyOf: (n) => n.id.split(':').first,
    );

    expect(merged, hasLength(2));
    expect(merged.first.primary.id, n2.id);
    expect(merged.first.alternates.map((a) => a.id), [n1.id]);
    expect(merged.first.sourceCount, 2);
  });

  test('MergedMangaLinks persist and align chapters across mirrors', () async {
    SharedPreferences.setMockInitialValues({});
    await MergedMangaLinks.reload();

    const pManga = Manga(id: 'op1', title: 'One Piece', url: '/op1');
    const mManga = Manga(id: 'ms:mangadex.org:op', title: 'One Piece', url: '/op');
    await MergedMangaLinks.addLink(pManga.id, mManga);
    expect(MergedMangaLinks.linksFor(pManga.id), hasLength(1));

    final alignedMangaIdx = bestMatchingMangaChapterIndex(
      [
        MangaChapter.fromRaw('c1', 'Chapter 1', '/1'),
        MangaChapter.fromRaw('c102', 'Chapter 102 - Encounter', '/102'),
      ],
      previousLabel: 'Ch. 102',
    );
    expect(alignedMangaIdx, 1);

    expect(Profiles.mine('manga.merged'), isTrue);
  });
}
