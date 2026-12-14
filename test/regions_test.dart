// "Servers in your language" (lib/data/sources/regions.dart).
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/sources/regions.dart';

void main() {
  test('languages as sources write them, as one name', () {
    expect(languageOf('Hindi Dubbed'), 'Hindi');
    expect(languageOf('Malayalam'), 'Malayalam');
    expect(languageOf('Malay'), 'Malay');
    expect(languageOf('Castellano'), 'Spanish');
    expect(languageOf('ko'), 'Korean');
    expect(languageOf('cn'), 'Chinese');
    expect(languageOf('English sub'), isNull); // subtitles aren't the sound
    expect(languageOf('Original'), isNull);
    expect(languageOf('Swahili'), isNull); // not one it knows
  });

  test('the same language, whatever way it is written; Hindi is not Tamil', () {
    expect(sameLanguage('Hindi Dubbed', 'Hindi'), isTrue);
    expect(sameLanguage('hi', 'Hindi'), isTrue);
    expect(sameLanguage('Tamil', 'Hindi'), isFalse);
    expect(sameLanguage(null, 'Hindi'), isFalse);
  });
}
