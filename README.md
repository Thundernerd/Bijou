<h1 align="center">Bijou</h1>

<p align="center">
  Debrid streaming for movies, TV and anime.
</p>

<p align="center">
  <a href="https://github.com/Thundernerd/Bijou/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/Thundernerd/Bijou?label=release&color=ffa53a"></a>
  <a href="LICENSE"><img alt="Licence: GPL-3.0" src="https://img.shields.io/badge/licence-GPL--3.0-ffa53a"></a>
</p>

<p align="center">
  <img alt="Bijou's home screen on a TV: a spotlight with the film's logo, Play, add to My List and info buttons" src=".github/screenshots/home.jpg" width="900">
</p>

Bijou is a free app for Windows, Android (phones, tablets and TV), macOS, Linux and iOS. It is a fork of [VyseTV](https://vysetv.cc/) that keeps only debrid and torrent streaming for movies, TV and anime: no books, music, radio, live TV, media servers or built-in film sources. It is not affiliated with VyseTV, so please don't ask the VyseTV author for help with it.

## Download

These links always point at the newest version. Once installed, Bijou updates itself.

| Platform | File | Notes |
| --- | --- | --- |
| **Windows** 10 and 11 | [Installer](https://github.com/Thundernerd/Bijou/releases/latest/download/Bijou-Windows-Setup.exe) · [portable zip](https://github.com/Thundernerd/Bijou/releases/latest/download/Bijou-Windows.zip) | The installer needs no administrator prompt. |
| **Android** 7.1+ | [arm64](https://github.com/Thundernerd/Bijou/releases/latest/download/Bijou-Android-arm64.apk) · [armv7](https://github.com/Thundernerd/Bijou/releases/latest/download/Bijou-Android-armv7.apk) · [x86-64](https://github.com/Thundernerd/Bijou/releases/latest/download/Bijou-Android-x86_64.apk) | arm64 fits almost every device; armv7 only if that one won't install. |
| **Android TV / Fire TV** | Downloader code **9658494** | **7952187** if the TV says the app can't be installed. |
| **macOS** 14+ | [Disk image](https://github.com/Thundernerd/Bijou/releases/latest/download/Bijou-macOS.dmg) | Apple silicon only. |
| **Linux** | [AppImage x86-64](https://github.com/Thundernerd/Bijou/releases/latest/download/Bijou-x86_64.AppImage) · [ARM64](https://github.com/Thundernerd/Bijou/releases/latest/download/Bijou-aarch64.AppImage) | |
| **iOS** 15.5+ | [Unsigned IPA](https://github.com/Thundernerd/Bijou/releases/latest/download/Bijou-iOS-unsigned.ipa) | For AltStore, SideStore or Sideloadly. |

Every version is on the [releases page](https://github.com/Thundernerd/Bijou/releases).

<details>
<summary><b>The first time you open it</b></summary>

- **Windows.** A "Windows protected your PC" box may come up: choose **More info**, then **Run anyway**. It appears because the installer isn't signed with a paid certificate. The portable zip runs `vyse_tv.exe`.
- **Android.** Your browser or file manager asks once for permission to install apps. If you had VyseTV or an early Bijou build, uninstall it first: Android refuses an app signed with a different key.
- **Android TV and Fire TV.** Install Downloader from the TV's app store, type the code and press **Go**. The codes lead to the newest release, so they don't change between versions.
- **macOS.** Drag Bijou to Applications. If macOS says it can't check the app, right-click Bijou, choose **Open**, then **Open** again.
- **Linux.** `chmod +x Bijou-*.AppImage && ./Bijou-*.AppImage`. If nothing happens, install FUSE (`libfuse2`) or start it with `--appimage-extract-and-run`.

</details>

## Screenshots

<table>
  <tr>
    <td><img alt="Movies: a grid of posters with sort tabs, search and filters" src=".github/screenshots/movies.jpg"></td>
    <td><img alt="A film's details page with Play, Save, Mark watched, and tabs for cast, trailers and more" src=".github/screenshots/details.jpg"></td>
    <td><img alt="Anime from AniList: trending titles with the next episode's countdown" src=".github/screenshots/anime.jpg"></td>
  </tr>
</table>

## What it does

- **Browse and search.** The catalogue comes from TMDB: a home spotlight, Continue watching, a filterable Discover wall, and details pages for every film, show and person. Paste a stream link or magnet into search and it plays.
- **Anime.** Its own section, browsed from AniList with its filters, playing from the same sources as everything else.
- **Sources.** Stremio addons, JavaScript scraper plugins ([how to write one](lib/data/sources/plugins/README.md)), debrid (Real-Debrid, AllDebrid, Premiumize, Debrid-Link, TorBox) and P2P torrents through a built-in TorrServer. The app asks before the first torrent plays, because P2P shows your address to other peers.
- **The player.** Built on mpv, for the files other players stutter on: real HDR, TrueHD/DTS-HD/Atmos passthrough up to 7.1, hardware decoding, Anime4K/ArtCNN/NVScaler upscaling, refresh-rate matching, full ASS subtitles with a style menu and sync panel, skip intro/recap/credits buttons, picture-in-picture and a mini player.
- **Downloads.** Save what's playing and watch it offline: direct files, HLS with its tracks, and torrents.
- **Tracking.** AniList, Simkl and Trakt: scrobbling, watchlist sync and imports. Updates that can't be sent wait in an outbox.
- **Remote and controller.** Everything works with arrows, Enter and Escape, so a TV remote, keyboard or game controller can do what a mouse does.
- **Accounts (optional).** Sign in to an account server of your own and your list, progress and settings follow you between devices. Everything else works without one.
- **Signed updates.** Each copy checks for a new version on start and only trusts an update list signed with the release key, then checks every download's SHA-256.

## What stays on your device

- **Debrid keys** stay in the system keychain and never reach the account server.
- **Tracker sign-ins** stay on the device that signed in.
- **Links, files and magnets you paste** don't reach history or the trackers.

If you make an account, the server you chose holds your email, profile, list and progress. Bijou has no server of its own.

The app also tells that server it is open (at start, and every 15 minutes while in front): a random device number, the kind of device and the app's version. Nothing about you or what you watch, and nothing at all when no server is set. **Settings > About > Count this device** turns it off.

## Building and contributing

- [BUILDING.md](BUILDING.md): building from source, the server side, forking, how the code is laid out, and finding problems.
- [RELEASING.md](RELEASING.md): how releases and signed updates are made.

Bugs and requests go in [the issues](https://github.com/Thundernerd/Bijou/issues). For a bug, say which platform, which version (Settings > About) and what you were playing from: an addon, a torrent or a debrid link. Pull requests are welcome; small, focused ones get looked at soonest.

## Credits

Bijou stands on a lot of other people's work.

- **[VyseTV](https://vysetv.cc/)** (GPL-3.0), by Aymanx06: Bijou is a fork of it, and almost everything here is its work. The rest of this list is VyseTV's own credits.
- **[Plezy](https://github.com/edde746/plezy)** (GPL-3.0), by edde746. VyseTV's player and the base of its TV remote navigation are adapted from Plezy: the Dart player in `lib/mpv`, the native players for every platform, and the files in `lib/dpad` that say they come from upstream. VyseTV is not affiliated with Plezy and doesn't use its name or logo.
- **[flutter-plezy](https://github.com/edde746/flutter-plezy)**, the patched Flutter engine for Windows, and **[mpv-build](https://github.com/edde746/mpv-build)**, the libmpv builds the players link against.
- **[mpv](https://mpv.io/)**, **FFmpeg** and **libass**, which do the actual playing.
- **[TorrServer](https://github.com/YouROK/TorrServer)** (GPL-3.0), by YouROK: the torrent engine.
- **PlayTorrio** (GPL-3.0): the built-in torrent search and the debrid providers were ported from it.
- **[nextlib](https://github.com/anilbeesetti/nextlib)** (GPL-3.0), by Anil Beesetti: the FFmpeg video decoder inside Media3 on Android TV.
- **The Vyla SDK** provided shared plugin and metadata helpers.
- **Anime4K**, **ArtCNN** and **NVIDIA Image Scaling**: the upscaling shaders.
- **[TMDB](https://www.themoviedb.org/)**: the catalogue. This product uses the TMDB API but is not endorsed or certified by TMDB.
- **[AniList](https://anilist.co/)**: the anime catalogue and lists. **TheIntroDB**: intro and segment timings. **[PocketBase](https://pocketbase.io/)**: the account server.
- **Flutter**, and every package in `pubspec.yaml`.

If something of yours is in here and isn't credited properly, open an issue and it will be fixed.

## Disclaimer

Bijou is a player and a browser. It doesn't host, store or distribute any video or streams. What it plays comes from sources on the internet, and from the addons and playlists you add yourself. What you open with it, and whether that is allowed where you live, is up to you.

## Licence

Bijou, like VyseTV, is free software, released under the [GNU General Public License, version 3](LICENSE). Copyright (C) 2026 the VyseTV authors and the Bijou contributors.

This program is distributed in the hope that it will be useful, but without any warranty; without even the implied warranty of merchantability or fitness for a particular purpose. The parts that come from other projects keep their own copyright notices and licences; Plezy, TorrServer and PlayTorrio are GPL-3.0 as well, and `packages/torrserver_flutter` carries its own licence files and notice.
