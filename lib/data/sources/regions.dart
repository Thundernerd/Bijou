// The language a stream or a title's sound is in, however its source writes it.

/// The language [language] is: a name as sources write it ('Hindi', 'Latino', 'Hindi Dubbed',
/// 'English sub') or TMDB's code ('hi', 'ko'), as one name ('Hindi'). Null when it says nothing
/// about the sound (subtitles, "Original", "Multi") or isn't one this knows.
String? languageOf(String? language) {
  final raw = (language ?? '').trim().toLowerCase();
  if (raw.isEmpty) return null;
  if (_codes[raw] case final name?) return name;
  // subtitles in a language say nothing about the sound
  if (RegExp(r'\bsub(s|bed|titles?)?\b|vose|legendado').hasMatch(raw) && !RegExp(r'\bdub').hasMatch(raw)) return null;
  for (final (pattern, name) in _languages) {
    if (RegExp(pattern).hasMatch(raw)) return name;
  }
  return null;
}

/// Whether two languages are the same one as far as the sound goes ('Hindi Dubbed' and 'hi').
bool sameLanguage(String? a, String? b) {
  final x = languageOf(a);
  return x != null && x == languageOf(b);
}

/// TMDB's language codes, as names.
const _codes = {
  'en': 'English', 'hi': 'Hindi', 'ta': 'Tamil', 'te': 'Telugu', 'ml': 'Malayalam', 'kn': 'Kannada', 'bn': 'Bengali',
  'mr': 'Marathi', 'pa': 'Punjabi', 'gu': 'Gujarati', 'ur': 'Urdu', 'ar': 'Arabic', 'ko': 'Korean', 'ja': 'Japanese',
  'zh': 'Chinese', 'cn': 'Chinese', 'tr': 'Turkish', 'fr': 'French', 'es': 'Spanish', 'de': 'German', 'it': 'Italian',
  'pt': 'Portuguese', 'ru': 'Russian', 'uk': 'Ukrainian', 'pl': 'Polish', 'nl': 'Dutch', 'id': 'Indonesian', 'ms': 'Malay',
  'tl': 'Filipino', 'th': 'Thai', 'vi': 'Vietnamese', 'fa': 'Persian', 'he': 'Hebrew', 'el': 'Greek', 'sv': 'Swedish',
  'da': 'Danish', 'no': 'Norwegian', 'fi': 'Finnish', 'cs': 'Czech', 'hu': 'Hungarian', 'ro': 'Romanian', 'bg': 'Bulgarian',
};

/// Each language: how sources write it, its name.
const _languages = [
  (r'english|\beng\b', 'English'),
  (r'hindi', 'Hindi'),
  (r'tamil', 'Tamil'),
  (r'telugu', 'Telugu'),
  (r'malayalam', 'Malayalam'),
  (r'kannada', 'Kannada'),
  (r'bengali|bangla', 'Bengali'),
  (r'marathi', 'Marathi'),
  (r'punjabi', 'Punjabi'),
  (r'gujarati', 'Gujarati'),
  (r'urdu', 'Urdu'),
  (r'arabic|\barab', 'Arabic'),
  (r'korean', 'Korean'),
  (r'japanese', 'Japanese'),
  (r'chinese|mandarin|cantonese', 'Chinese'),
  (r'turkish|türkçe|turkce', 'Turkish'),
  (r'french|français|francais|\bvf\b', 'French'),
  (r'latino|latin american|mexican', 'Latino'),
  (r'spanish|español|espanol|castellano|castilian', 'Spanish'),
  (r'german|deutsch', 'German'),
  (r'italian|italiano', 'Italian'),
  (r'brazil|portuguese|português|portugues', 'Portuguese'),
  (r'russian', 'Russian'),
  (r'ukrainian', 'Ukrainian'),
  (r'polish', 'Polish'),
  (r'dutch', 'Dutch'),
  (r'indonesian', 'Indonesian'),
  (r'malay', 'Malay'),
  (r'filipino|tagalog', 'Filipino'),
  (r'thai', 'Thai'),
  (r'vietnamese', 'Vietnamese'),
  (r'persian|farsi', 'Persian'),
  (r'hebrew', 'Hebrew'),
  (r'greek', 'Greek'),
  (r'swedish', 'Swedish'),
  (r'danish', 'Danish'),
  (r'norwegian', 'Norwegian'),
  (r'finnish', 'Finnish'),
  (r'czech', 'Czech'),
  (r'hungarian', 'Hungarian'),
  (r'romanian', 'Romanian'),
  (r'bulgarian', 'Bulgarian'),
];
