/// Image links people paste for their avatar. They are loaded through wsrv.nl, so the image's
/// host never sees viewers' addresses, and huge files arrive resized.
class ImageLinks {
  static const maxLength = 500;

  /// Null when [url] can be used, otherwise a short reason.
  static String? problem(String url) {
    final u = url.trim();
    if (u.isEmpty) return null;
    if (u.length > maxLength) return 'That link is too long.';
    final uri = Uri.tryParse(u);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return 'Image links must start with https://';
    final host = uri.host.toLowerCase();
    if (host == 'localhost' || RegExp(r'^[0-9.]+$').hasMatch(host) || host.contains(':') || RegExp(r'\.(local|internal|lan)$').hasMatch(host)) {
      return "That link can't be used.";
    }
    return null;
  }

  /// A warning for links that work now but break later.
  static String? warning(String url) {
    final host = Uri.tryParse(url.trim())?.host.toLowerCase() ?? '';
    if (host.endsWith('discordapp.com') || host.endsWith('discordapp.net') || host.endsWith('discord.com')) {
      return 'Discord links expire after a while. Imgur or another image host lasts.';
    }
    return null;
  }

  /// Where to load [url] from at about [width]×[height] pixels.
  static String sized(String url, {int? width, int? height}) {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    // the app's own avatar sources need no proxy
    if (host == 'image.tmdb.org' || host.endsWith('.nflxso.net')) return url;
    return Uri.https('wsrv.nl', '/', {
      'url': url,
      if (width != null) 'w': '$width',
      if (height != null) 'h': '$height',
      if (width != null && height != null) 'fit': 'cover',
      'output': 'webp',
      'n': '-1', // keep GIFs animated
    }).toString();
  }
}
