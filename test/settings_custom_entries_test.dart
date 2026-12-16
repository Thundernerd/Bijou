// The settings catalogue's custom entries (data/settings_catalogue.dart): each one owns what its
// value is, what it refuses (in the words shown) and what taking a value does. The TV's sections
// and Edit on your phone only collect what was typed and hand it to the entry, so the rules are
// driven here through the catalogue.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:vyse_tv/core/nav_sections.dart';
import 'package:vyse_tv/core/platform/tizen_tv.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/net.dart' show EncryptedDns;
import 'package:vyse_tv/data/phone_edit/phone_settings.dart';
import 'package:vyse_tv/data/playback/player_engine.dart';
import 'package:vyse_tv/data/settings_catalogue.dart';
import 'package:vyse_tv/data/sources/debrid/debrid.dart';
import 'package:vyse_tv/data/subtitles/subtitle_style.dart';

typedef C = SettingsCatalogue;

Map<String, PhoneItem> _phoneItems() => {
  for (final s in phoneSections(fonts: const [SubtitleStyle.defaultFont])) for (final i in s.items) i.id: i,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Encrypted DNS', () {
    tearDown(() {
      C.dnsAddress.debugCheck = null;
      AppSettings.dns.value = EncryptedDns.off;
      AppSettings.dnsUrl.value = '';
    });

    test('Custom needs an address that parses first; a preset is taken at once', () {
      AppSettings.dnsUrl.value = 'http://plain.example/dns-query';
      expect(C.dns.needsAddress(EncryptedDns.custom), isTrue, reason: 'plain http is no address');
      expect(C.dns.validate(EncryptedDns.custom), 'Type your server\'s address in "Custom DNS server" below first');
      expect(C.dns.take(EncryptedDns.custom), isFalse);
      expect(AppSettings.dns.value, EncryptedDns.off);

      expect(C.dns.take(EncryptedDns.quad9), isTrue);
      expect(C.dns.value, EncryptedDns.quad9);
      expect(C.dns.take('nonsense'), isFalse);
      expect(C.dns.value, EncryptedDns.quad9);

      AppSettings.dnsUrl.value = '9.9.9.9';
      expect(C.dns.needsAddress(EncryptedDns.custom), isFalse, reason: 'an IP address alone is one');
      expect(C.dns.take(EncryptedDns.custom), isTrue);
      expect(C.dns.value, EncryptedDns.custom);
    });

    test('a bad address is refused with its message, and nothing is asked or saved', () async {
      var asked = 0;
      C.dnsAddress.debugCheck = (_) async {
        asked++;
        return null;
      };
      const words = "That isn't a DNS-over-HTTPS address. It looks like https://dns.example.com/dns-query";
      expect(C.dnsAddress.validate('http://dns.example.com/dns-query'), words);
      expect(await C.dnsAddress.take('http://dns.example.com/dns-query'), words);
      expect(await C.dnsAddress.take('two words'), words);
      expect(asked, 0);
      expect((AppSettings.dns.value, AppSettings.dnsUrl.value), (EncryptedDns.off, ''));
    });

    test('a server that does not answer is refused with why; one that does is saved and used', () async {
      final checked = <Uri>[];
      C.dnsAddress.debugCheck = (u) async {
        checked.add(u);
        return u.host == 'down.example' ? "Couldn't reach that server" : null;
      };
      expect(await C.dnsAddress.take('down.example'), "Couldn't reach that server");
      expect((AppSettings.dns.value, AppSettings.dnsUrl.value), (EncryptedDns.off, ''));

      expect(await C.dnsAddress.take(' dns.example '), isNull);
      expect(checked.last, Uri.parse('https://dns.example/dns-query'));
      expect((AppSettings.dns.value, C.dnsAddress.value), (EncryptedDns.custom, 'https://dns.example/dns-query'));
      expect(C.dnsAddress.server, Uri.parse('https://dns.example/dns-query'));
    });

    test('the phone says the same refusals, as sentences', () async {
      C.dnsAddress.debugCheck = (_) async => null;
      final items = _phoneItems();
      final dns = items[C.dns.id]!;
      final address = items[C.dnsAddress.id]!;

      final early = await dns.take({'v': EncryptedDns.custom});
      expect((early?.what, early?.note?.text, early?.note?.bad), (null, 'Type your server\'s address in "Custom DNS server" below first.', true));
      expect(await dns.take({'v': 'nonsense'}), isNull, reason: 'not one of the choices sent');

      final bad = await address.take({'v': 'http://x.example'});
      expect(bad?.note?.text, "That isn't a DNS-over-HTTPS address. It looks like https://dns.example.com/dns-query.");
      final ok = await address.take({'v': 'https://dns.example/q'});
      expect((ok?.what, ok?.note?.text), ('Encrypted DNS: your server', 'Saved. Names are looked up with https://dns.example/q now.'));
      expect(AppSettings.dns.value, EncryptedDns.custom);
    });
  });

  group('Your trackers', () {
    tearDown(() => AppSettings.torrentTrackers.value = '');

    test('are parsed: trackers kept, anything else left out and counted', () {
      final r = C.trackers.take('udp://tracker.example.org:1337/announce, nonsense\nhttps://t.example/announce udp://tracker.example.org:1337/announce');
      expect(r, (saved: 2, leftOut: 1));
      expect(C.trackers.value, ['udp://tracker.example.org:1337/announce', 'https://t.example/announce']);
      expect(AppSettings.torrentTrackers.value, 'udp://tracker.example.org:1337/announce\nhttps://t.example/announce');

      expect(C.trackers.take(''), (saved: 0, leftOut: 0));
      expect(C.trackers.value, isEmpty);
    });

    test('the phone hands them over the same way', () async {
      final items = _phoneItems();
      final item = items[C.trackers.id];
      if (item == null) return; // (no torrents on this test host)
      expect((await item.take({'v': 'udp://a.example:1/announce b'}))?.what, 'Your trackers: 1');
      expect(C.trackers.value, ['udp://a.example:1/announce']);
      expect(await item.take({'v': 'x' * (TrackersEntry.max + 1)}), isNull);
    });
  });

  group('the debrid key', () {
    // TorBox, asked for the account behind a key: only "good-key" is one.
    final torbox = MockClient((req) async {
      if (req.url.path.endsWith('/user/me') && req.headers['Authorization'] == 'Bearer good-key') {
        return http.Response(jsonEncode({'success': true, 'data': {'email': 'ann@example.org', 'plan': 2}}), 200);
      }
      return http.Response(jsonEncode({'success': false}), 401);
    });
    Future<T> asked<T>(Future<T> Function() f) => http.runWithClient(f, () => torbox);

    tearDown(() async {
      AppSettings.debridProvider.value = DebridProvider.torBox.id;
      await Debrid.saveKey(DebridProvider.torBox, '');
      AppSettings.debridProvider.value = '';
    });

    test('with no service picked, there is nothing to save it for', () async {
      AppSettings.debridProvider.value = '';
      expect(await C.debridKey.take('good-key'), (problem: 'Pick a service first', account: null));
    });

    test('is checked with the service and saved, then cleared', () async {
      AppSettings.debridProvider.value = DebridProvider.torBox.id;
      expect(C.debridKey.saved, isFalse);

      expect(await asked(() => C.debridKey.take('wrong')), (problem: "TorBox didn't accept that key. Check you copied all of it", account: null));
      expect(C.debridKey.saved, isFalse);

      expect(await asked(() => C.debridKey.take('  good-key ')), (problem: null, account: 'ann@example.org · Premium'));
      expect(C.debridKey.saved, isTrue);
      expect(Debrid.keyed.value, contains(DebridProvider.torBox));
      expect(await C.debridKey.keyOf(DebridProvider.torBox), 'good-key', reason: 'saved trimmed');

      expect(await C.debridKey.take(''), (problem: null, account: null), reason: 'empty removes it');
      expect(C.debridKey.saved, isFalse);
      expect(await C.debridKey.keyOf(DebridProvider.torBox), '');
    });

    test('the phone saves it the same way, and never clears it', () async {
      AppSettings.debridProvider.value = DebridProvider.torBox.id;
      final item = _phoneItems()[C.debridKey.id]!;
      expect(item.title, 'TorBox key');

      final bad = await asked(() => item.take({'v': 'wrong'}));
      expect((bad?.what, bad?.note?.text, bad?.note?.bad), (null, "TorBox didn't accept that key. Check you copied all of it.", true));

      final ok = await asked(() => item.take({'v': 'good-key'}));
      expect((ok?.what, ok?.note?.text), ('Connected to TorBox', 'Connected to TorBox. ann@example.org · Premium'));
      expect(item.toJson()['value'], 'saved');

      expect(await item.take({'v': '  '}), isNull);
      expect(C.debridKey.saved, isTrue);
    });
  });

  group('the subtitle font', () {
    tearDown(() => AppSettings.subtitleFont.value = '');

    test('the bundled default is saved as empty, any other by its family', () {
      C.subtitleFont.take(SubtitleStyle.defaultFamily);
      expect(C.subtitleFont.value, '');
      C.subtitleFont.take('Fira Sans');
      expect(C.subtitleFont.value, 'Fira Sans');
    });

    test('as a choice of the fonts there are', () {
      final choice = C.subtitleFont.choiceOf(const [SubtitleStyle.defaultFont]);
      expect(choice.options, ['']);
      expect(choice.label(''), SubtitleStyle.defaultFont.name);
      choice.write('');
      expect(choice.read(), '');
    });
  });

  group('the navbar', () {
    tearDown(NavLayout.reset);

    test('a layout is taken whole, or not at all', () {
      final ids = [for (final s in C.navOrder.value) s.id];
      expect(ids.length, greaterThan(1));
      final reversed = ids.reversed.toList();

      expect(C.navOrder.take(reversed.skip(1).toList(), const {}), isFalse, reason: 'a section lost');
      expect(C.navOrder.take([...reversed, reversed.first], const {}), isFalse, reason: 'one twice');
      expect(C.navOrder.take(reversed, ids.toSet()), isFalse, reason: 'none left showing');
      expect([for (final s in C.navOrder.value) s.id], ids);

      expect(C.navOrder.take(reversed, {reversed.first}), isTrue);
      expect([for (final s in C.navOrder.value) s.id], reversed);
      expect(C.navOrder.isOn(C.navOrder.value.first), isFalse);
      expect(C.navOrder.isOn(C.navOrder.value.last), isTrue);

      C.navOrder.reset();
      expect([for (final s in C.navOrder.value) s.id], ids);
    });
  });

  group('what this device offers', () {
    tearDown(() {
      TizenTv.debugIs = null;
      PlayerEngine.debugOffered = null;
      AppSettings.playerEngine.value = '';
    });

    test('a Samsung TV offers Convert films for the TV on the phone, and no Sound and picture', () {
      TizenTv.debugIs = true;
      final sections = {for (final s in phoneSections(fonts: const [SubtitleStyle.defaultFont])) s.id: s};
      expect(sections.containsKey(CatalogueSection.player.name), isFalse);
      expect([for (final i in sections[CatalogueSection.playback.name]!.items) i.id], contains(C.tvConverter.id));

      TizenTv.debugIs = false;
      expect(_phoneItems().containsKey(C.tvConverter.id), isFalse, reason: 'only a Samsung TV converts');
    });

    test('with Media3 the subtitle font is not offered, on either page', () {
      PlayerEngine.debugOffered = true;
      AppSettings.playerEngine.value = PlayerEngine.media3;
      expect(C.subtitleFont.available, isFalse);
      expect(_phoneItems().containsKey(C.subtitleFont.id), isFalse);
      AppSettings.playerEngine.value = PlayerEngine.mpv;
      expect(C.subtitleFont.available, isTrue);
      expect(_phoneItems()[C.subtitleFont.id]?.kind, 'select');
    });
  });
}
