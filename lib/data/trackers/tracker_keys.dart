/// Client ids are public by design. Never put a client secret here: anything in the app can be read out of it.
class TrackerKeys {
  /// Register the redirect addresses below exactly as written (127.0.0.1, not localhost).
  static const loopbackPort = 47853;

  /// AniList: anilist.co/settings/developer → Create New Application.
  /// Redirect URL: http://127.0.0.1:47853/anilist
  static const anilistClientId = '56650';

  /// Optional second AniList app with Redirect URL https://anilist.co/api/v2/oauth/pin, for pasting a token.
  static const anilistPinClientId = '';

  /// Simkl: AUTH V2 app, "Mobile, desktop & browser apps" (no secret); it requires a redirect URI though unused: http://127.0.0.1/auth/simkl
  static const simklClientId = 'dd879ec360556ef209462ba66f18703747bbedb8160f371c4131e9449249398a';

  /// The redirect is never visited, but must match the app's setting: Trakt checks it when a sign-in is renewed.
  static const traktClientId = '80854d1799a6a7e160a458857982867b119230ff49c502e0241e283897b1c0f6';
  static const traktRedirectUri = 'urn:ietf:wg:oauth:2.0:oob';

  static const appName = 'vysetv';
  static const appVersion = '1.0.0'; // keep in step with pubspec.yaml
}
