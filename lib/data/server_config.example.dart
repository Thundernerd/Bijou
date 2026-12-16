// Copy this file to `server_config.dart` (git-ignored) and fill it in; the build needs the copy to exist.

/// PocketBase URL, no trailing slash. Empty: the app asks for one on first start.
const accountServer = '';

/// Where the signed `latest.json` is published (see scripts/make_update.py). Empty: no update checks.
const updateListAddresses = <String>['https://github.com/Thundernerd/Bijou/releases/latest/download/latest.json'];
