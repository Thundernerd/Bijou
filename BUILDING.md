# Building Bijou

How to build Bijou from source, point it at a server, fork it, and find your way around the code. For making a release, see [RELEASING.md](RELEASING.md).

## Building from source

### What you need

- **Flutter 3.47.1, exactly.** Not newer, not older. Windows needs a patched engine that only matches this version, and the rest of the build is pinned to the same one.
- **Git** and **Python 3** (for the helper scripts).
- Then, per platform:
  - **Windows:** Visual Studio 2022 with the "Desktop development with C++" workload. Inno Setup 6.3 or newer if you want the installer.
  - **Android:** Android Studio or the command-line SDK, and Java 21.
  - **Linux:** clang, CMake, ninja and the libraries listed below.
  - **macOS and iOS:** a Mac with Xcode 26. The Swift code uses APIs from that SDK.

### Get the code

```bash
git clone https://github.com/Thundernerd/Bijou.git
```

```bash
cd Bijou
```

```bash
flutter pub get
```

Then give the build its server settings. This step is required, even if you leave the file as it comes:

```bash
cp lib/data/server_config.example.dart lib/data/server_config.dart
```

With the example, the app asks for an account server on its first start (or goes on without accounts) and checks this repository's GitHub releases for updates. See [The server side](#the-server-side).

The repository carries the torrent engine's binaries for every platform under `packages/torrserver_flutter/binaries`, so the clone is close to 300 MB.

### Keys

Nothing has to be set up for a first build.

- **TMDB.** A key is built in. Anyone can use their own instead in Settings > Addons > TMDB key (a v3 API key or a v4 API Read Access Token from themoviedb.org); it stays in that device's keychain, and the built-in key takes over if TMDB stops accepting it. To change the built-in one: `--dart-define=TMDB_API_KEY=yourkey` on any `flutter build` or `flutter run` line.
- **Trackers.** The client ids are in `lib/data/trackers/tracker_keys.dart`, with a note above each on how to register your own. They are client ids only. None of the sign-ins needs a secret, and none belongs in that file.

### Windows

The player puts the mpv video underneath the Flutter interface in one window. Stock Flutter can't do that, so the build uses the patched engine from [flutter-plezy](https://github.com/edde746/flutter-plezy). A script downloads it, checks its hash and puts it in your Flutter SDK's cache:

```powershell
flutter precache --windows
```

```powershell
./windows/tool/install-patched-engine.ps1
```

```powershell
flutter build windows --release
```

The result is in `build/windows/x64/runner/Release`.

Things that will bite you:

- `flutter upgrade` and `flutter precache --force` quietly put the stock engine back. The app then builds and runs, but the video is invisible. Run the script again.
- With a stock `flutter_windows.dll` the CMake step fails outright.
- libmpv is downloaded during the build, pinned by `mpv-build.lock.json`.

### Android

```bash
flutter build apk --release --split-per-abi
```

Three APKs come out under `build/app/outputs/flutter-apk`: arm64-v8a, armeabi-v7a and x86_64.

Without `android/key.properties`, release builds are signed with the debug keystore of the machine that builds them. A build you make can't be installed over a published one, and the other way round, because Android refuses an update signed with a different key. Uninstall first, or change the application id.

### Linux

The libraries, as the CI machine installs them on Ubuntu 24.04:

```bash
sudo apt-get install -y --no-install-recommends clang cmake ninja-build pkg-config zstd libgtk-3-dev liblzma-dev libstdc++-12-dev libepoxy-dev libegl-dev libgl-dev libwayland-dev wayland-protocols libxkbcommon-dev libasound2-dev libass-dev libfreetype-dev libfontconfig-dev libfribidi-dev libharfbuzz-dev libgnutls28-dev libpipewire-0.3-dev libva-dev libvdpau-dev libx11-dev libxext-dev libxrandr-dev libxss-dev libxpresent-dev libpulse-dev libdbus-1-dev libdrm-dev libgbm-dev liblcms2-dev libxcursor-dev libxi-dev libevdev-dev libdisplay-info-dev libmujs-dev liblua5.2-dev libsecret-1-dev libjsoncpp-dev libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev gstreamer1.0-plugins-base gstreamer1.0-plugins-good desktop-file-utils file
```

Then fetch the pinned libmpv and build:

```bash
python3 scripts/fetch_linux_libmpv.py --dest libmpv-prefix
```

```bash
flutter build linux --release
```

Turning the bundle into an AppImage takes a few more steps (bundling libmpv and its libraries, making the torrent engine executable, running `linux/packaging/build-appimage.sh`). The Linux job in `.github/workflows/build.yml` has them in order and is the reference.

### macOS and iOS

The Apple builds get mpv through MPVKit, a Swift package. `flutter build` skips package updates, so the packages have to be resolved first:

```bash
flutter build macos --config-only --release
```

```bash
flutter build macos --release
```

For iOS, without signing:

```bash
flutter build ios --config-only --release --no-codesign
```

```bash
flutter build ios --release --no-codesign
```

Before either build, the torrent engine has to be unpacked from `packages/torrserver_flutter/binaries`. The macOS and iOS jobs in the workflow file show how, and how the disk image and the unsigned IPA are packaged.

### The workflow file

`.github/workflows/build.yml` builds every platform on GitHub Actions: by hand from the Actions tab, or all of them for a release (see [Making a release](RELEASING.md)). It is also the most exact description there is of how each platform is built, checked and packaged.

## The server side

Accounts run on [PocketBase](https://pocketbase.io/). The server code is VyseTV's [vyseserver](https://gitlab.com/ayman707-ux/vyseserver) repository: the PocketBase hooks and migrations and the admin page.

Bijou doesn't come with a server. It asks for one on its first start, so each person points it at a server of their own; **Settings > Account > Server** changes it later, which signs every profile on that device out. A build can also bring an address of its own: put it in `lib/data/server_config.dart`, the file you made from the example next to it, and that build uses it without asking. Git ignores that file, so your address stays on your machine.

Everything except your account works without a server: browsing, playing, sources, downloads and trackers.

## If you fork it

You're welcome to. Three things to change first, so your build stands on its own:

1. **The update check.** Set `updateListAddresses` in `lib/data/server_config.example.dart` to where your own list is published, and replace the public key in `lib/data/updates/update_signature.dart` with the public half of your own ECDSA P-256 key. Otherwise your builds would offer Bijou's releases as updates.
2. **The signing keys.** Your own `UPDATE_SIGNING_KEY` and Android keystore, as described under [Making a release](RELEASING.md).
3. **The name and the icon.** The code is GPL, but give your fork its own name and icon, as Bijou did for VyseTV.

## How the code is laid out

```
lib/
  main.dart            start-up
  core/                theme, layout rules, navigation
    logs/                the trouble logs
    platform/            which device this is (TV, phone, desktop) and how strong it is
  data/                everything the screens ask for
    server_config.example.dart   where a build's own server addresses go
    app_settings.dart    the settings
    net.dart             the HTTP client that gets through blocked DNS
    account/             the account server client and what it keeps in step
    catalog/             TMDB and its genres
    sources/             a playable stream and where to ask for one: Stremio addons,
                         JavaScript plugins, torrents, the debrid providers
    playback/            watch progress, intro timings, the local relay, audio focus
    subtitles/           finding, decoding and styling subtitles
    anime/  downloads/
    trackers/            AniList, Simkl, Trakt, the outbox
    updates/             the update check and its signature
  dpad/                TV remote and keyboard navigation: where an arrow key goes, the focus ring
  mpv/                 the Dart side of the player
  screens/             one folder per section (home, details, player, ...),
                         with the widgets only that section uses
  widgets/             shared pieces of interface; dialogs/ holds the shared pop-ups
packages/
  torrserver_flutter/        the torrent engine and its binaries
  screen_brightness_windows/ an empty stand-in (see below)
shared/                C++ shared by the native players
windows/runner/mpv/    the Windows player
windows/installer/     the Inno Setup script
windows/tool/          the patched-engine installer
linux/runner/mpv/      the Linux player, with the texture fallback
linux/packaging/       AppImage scripts
android/.../com/vyse/player/   the Android player
android/libass/        the subtitle renderer for the Android fallback player
ios/, macos/           the Apple players (Runner/MpvPlayer)
scripts/               release helpers, and capture.sh (screenshots for Loveseat; see AGENTS.md)
assets/                fonts, shaders, sounds, logos
branding/              the icon and other artwork
```

Notes for anyone reading the code:

- Code adapted from Plezy (see Credits) is kept close to the original so it can be compared and updated. Comments call that project "upstream". What VyseTV added on top is marked with "VyseTV" in the file, such as the Linux texture fallback.
- `packages/screen_brightness_windows` is deliberately empty. The real plugin changes monitor brightness over DDC/CI, and on at least one monitor that restarted the screen. The stand-in keeps the dependency happy and does nothing.
- User-facing text is plain on purpose: short, specific, no exclamation marks. Keep it that way if you add any.
- On phones, sheets and pop-ups open on the root navigator. Otherwise the bottom bar covers them.

## Finding problems

- **Frame timing.** Build with `--dart-define=VYSE_PERF=true` and the app writes one summary line per second to `vyse_perf.log` in the temp folder.
- **Subtitles that vanish or drift.** `vyse_subs/subtitle-log.txt` in the temp folder, one section per player session.
- **Windows renderer.** The app runs on Skia on Windows. Impeller made the home spotlight stutter, and the opt-out is in `windows/runner/main.cpp`.


## Platform notes

Every platform is built and published by GitHub Actions with each release. macOS is the one tested most so far; if another misbehaves for you, [open an issue](https://github.com/Thundernerd/Bijou/issues).

On Linux under Wayland the video is its own surface under the interface; on X11 (or when a compositor refuses that surface) the app falls back to drawing the video into a texture. The video is a native mpv surface behind the Flutter interface on every platform, not a texture copied into it, which is why HDR and passthrough survive and why Windows needs the patched engine.
