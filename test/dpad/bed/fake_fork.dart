// Made-up radio stations for the pages that came with WizardOfXerox's fork: SomaFM's and Radio
// Browser's answers (as fake network replies).
//
// Never opens lib/services or lib/models: stations are made by the data layer's own parsers.
import 'package:vyse_tv/data/radio/radio_player.dart';
import 'package:vyse_tv/data/radio/radio_service.dart';

import 'fake_net.dart';

/// SomaFM's channels and Radio Browser's stations, for [Bed.boot]'s `route`.
FakeReply? fakeRadio(String method, Uri uri) {
  if (uri.host == 'api.somafm.com') {
    return FakeReply.json({
      'channels': [
        for (final (i, name) in const ['Groove Salad', 'Drone Zone', 'DEF CON Radio', 'Space Station Soma', 'Secret Agent', 'Lush'].indexed)
          {
            'id': name.toLowerCase().replaceAll(' ', ''),
            'title': name,
            'description': 'A nicely chilled plate of ambient beats and grooves, number ${i + 1}.',
            'genre': i.isEven ? 'ambient|electronica' : 'lounge',
            'image': 'https://somafm.test/img/$i.png',
            'lastPlaying': 'Artist $i - Song title $i',
            'playlists': [
              {'url': 'https://somafm.com/$i.pls', 'format': 'mp3', 'quality': 'highest'},
            ],
          },
      ],
    });
  }
  if (uri.host.endsWith('api.radio-browser.info')) {
    return FakeReply.json([
      for (var i = 0; i < 14; i++)
        {
          'stationuuid': 'uuid-$i',
          'name': i == 3 ? 'Radio with a Very Long Name That Will Not Fit in Its Tile at All' : 'Station $i FM',
          'url_resolved': 'https://streams.test/$i.mp3',
          'url': 'https://streams.test/$i.mp3',
          'favicon': 'https://favicons.test/$i.png',
          'tags': 'jazz,lofi,chill',
          'country': i.isEven ? 'Japan' : 'Germany',
          'countrycode': i.isEven ? 'JP' : 'DE',
          'codec': 'MP3',
          'bitrate': 128,
          'votes': 1000 - i,
          'lastcheckok': 1,
        },
    ]);
  }
  return null;
}

/// A station on show as playing (nothing is sent to the audio engine).
void showFakeStation() {
  final stations = RadioService.parseRadioBrowserJson('[{"stationuuid":"uuid-0","name":"Station 0 FM","url_resolved":"https://streams.test/0.mp3","favicon":"https://favicons.test/0.png","tags":"jazz,lofi","country":"Japan","countrycode":"JP","lastcheckok":1}]');
  RadioPlayer.instance.debugShow(stations.first);
}
