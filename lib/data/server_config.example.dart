// Where this build's own servers are.
//
// Copy this file to `server_config.dart`, next to it (git ignores that name), and fill it in.
// The build needs the copy to exist, even if you leave both values as they are here.
//
// VyseTV's official builds talk to the author's server. Its address is not part of this
// repository: a build of your own needs a server of your own.

/// The account server this build comes with: PocketBase, as `https://accounts.example.com` (no
/// slash at the end). Left empty, the app asks for one on its first start, or goes on without
/// accounts; Settings > Account > Server changes it either way (lib/data/account/account_server.dart).
const accountServer = '';

/// Where your signed `latest.json` is published, asked in order (see scripts/make_update.py).
/// Left empty, the app never looks for an update. Bijou's releases publish it on GitHub, next to
/// the builds (the Release job in .github/workflows/build.yml); `latest` is the newest release
/// that is not a pre-release.
const updateListAddresses = <String>['https://github.com/Thundernerd/Bijou/releases/latest/download/latest.json'];
