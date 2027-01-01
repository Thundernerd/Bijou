# Making a release

Bijou's releases are made by GitHub Actions from a tag:

1. Bump `version:` in `pubspec.yaml`, both parts. The part after `+` becomes Android's version code, and Android refuses a lower one.
2. Commit it to `mine`, then tag and push:

   ```sh
   git tag -a v1.2.0 -m "Bijou 1.2.0"
   git push github v1.2.0
   ```

   The release notes, shown in the app's update box and on the GitHub release, are written from the pull requests merged since the last release (`scripts/release_notes.py`). They are grouped by the type in each title: New (`feat`), Fixes (`fix`), Faster (`perf`) and Behind the scenes (the rest). Version bumps are left out. A tag message that says more than "Bijou 1.2.0" goes above the list, as an introduction. To see the notes before tagging, tag locally and run `python3 scripts/release_notes.py v1.2.0`.

3. The Build workflow builds Linux (x64 and arm64), macOS, iOS (unsigned), Android and Windows. Its release job puts each one on a GitHub release as soon as it is built, with a signed `latest.json`. Installed copies find it at `https://github.com/Thundernerd/Bijou/releases/latest/download/latest.json` (`updateListAddresses` in `lib/data/server_config.example.dart`).

The tag must match the version in `pubspec.yaml`, or nothing is published.

A slow or failed platform doesn't hold up the others:

- The release starts as a pre-release and becomes the Latest one when the Android files are on it. The TV install codes download from the Latest release, so it can't be Latest without them.
- Copies on a platform that isn't ready aren't offered the version until its file is there (`pending` in `latest.json`). Bijou 1.6.0 and older don't know about `pending`: they offer the version early and open the release page. Until the file is there, the README's download link for that platform doesn't work either.
- If a platform fails, the release job fails too, naming it. Choose **Re-run failed jobs** on the run: it builds only what is missing and adds it to the same release.

It needs these repository secrets (Settings > Secrets and variables > Actions):

| Secret | What it is |
| --- | --- |
| `UPDATE_SIGNING_KEY` | The private half of the update key (ECDSA P-256, PEM). Its public half is `updatePublicKey` in `lib/data/updates/update_signature.dart`. |
| `ANDROID_KEYSTORE` | The Android release keystore, in base64. Android only installs an update signed with the same key as the installed copy. |
| `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` | Its password and key alias (`ANDROID_KEY_PASSWORD` too, if the key's password differs). |
| `SERVER_CONFIG` | Optional: a whole `lib/data/server_config.dart` in base64. Without it the builds use the example file. |

Keep a copy of both keys outside GitHub: a secret can't be read back. If you lose the update key, installed copies can't be told about updates any more. If you lose the keystore, Android users have to uninstall before they can install the next version.

`scripts/make_release.py` and `scripts/make_update.py` still work by hand, for a release made on a PC.

