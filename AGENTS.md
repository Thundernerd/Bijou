# Working on Bijou

**Taking screenshots for a Showcase:** run `./scripts/capture.sh -- <journey files>`; see [Screenshots](#screenshots-loveseat-captures) below.

## Loveseat

Loveseat's Agents work on this repository. What it can declare for them is in https://github.com/Couchworks/Loveseat/blob/main/docs/repository.md; inside a Loveseat Run, read it with the `read_repository_guide` tool.

Bijou declares two things for Loveseat:

- `.loveseat/captures.json`, which runs `./scripts/capture.sh` to make screenshots (below).
- `.loveseat/Dockerfile`, which adds Flutter and `unzip` to every Run of a Work Item. Loveseat reads it from `mine` only, so a change to it takes effect once it is merged. If it ever fails to build, every Run of the Project fails: a User then fixes or deletes it on `mine`.

## Screenshots (Loveseat captures)

Bijou has no web build, because `dart:ffi` doesn't exist on the web, so there is no Preview. Instead, `.loveseat/captures.json` runs `./scripts/capture.sh`, and the pictures it leaves in `captures/` are what the Showcaser judges.

The script runs `test/dpad` journeys. These are ordinary `flutter test` files that draw the real app, with no device or emulator, against a made-up TMDB, AniList and addons. Every journey that calls `Bed.picture` writes a PNG of the app's screen. The script moves those PNGs into `captures/`.

What is made up: titles, descriptions and numbers come from a fake catalogue, and **posters and backdrops are plain colour gradients on purpose**. Judge layout, text, focus and states, not artwork.

### Arguments

```
./scripts/capture.sh [--] [--changed] [--name <text>] [<test file> ...]
```

- `<test file>`: a `test/dpad/*_test.dart` journey to run, as a path from the repository root. Give one or more. A path that doesn't exist, isn't under `test/dpad/` or doesn't end in `_test.dart` is an error.
- `--name <text>`: run only the tests whose name contains `<text>` (like `flutter test --plain-name`). A test that runs on several screens has one test per screen, named `<test name> (variant: <screen tag>)`, so a screen tag such as `phone_390x844` picks just that screen. Files with no matching test are skipped; it fails when no file has one.
- `--changed`: run the journeys this branch adds or changes compared with `mine`, including uncommitted ones. This is the default when no file is given. With files given, it adds the changed journeys to them, and when it finds none (or can't compare with `mine`) it says so and runs just the named files. Changes to `test/dpad/harness.dart` or `test/dpad/bed/` don't count.
- A leading `--` is skipped, so `./scripts/capture.sh -- <args>` works as Loveseat calls it. `-h` prints the usage.

Exit codes: **0** means pictures were written and listed; **1** means it failed, and the last line says why; **2** means a wrong argument.

Examples:

```sh
# Home on the desktop and laptop screens
./scripts/capture.sh -- test/dpad/harness_test.dart

# Only the player's tools on a 320-wide phone
./scripts/capture.sh -- test/dpad/t4_journeys_picture_test.dart --name "320-wide"

# Only the phone screen of each test
./scripts/capture.sh -- test/dpad/t4_journeys_picture_test.dart --name "phone_390x844"

# Several journeys in one call
./scripts/capture.sh -- test/dpad/harness_test.dart test/dpad/t4_journeys_picture_test.dart

# The journeys this branch changed
./scripts/capture.sh --
```

To find the journey that shows a screen:

```sh
grep -l "Bed.picture\|bed/look_pages.dart" test/dpad/*_test.dart  # the 75 journeys that draw pictures
grep -n "testWidgets(\|Bed.picture\|lookAt" test/dpad/<file>          # which test draws what
```

The `look_*` journeys draw through the `lookAt…` functions in `test/dpad/bed/look_pages.dart`; read those for their picture names.

### File names

Each picture is `captures/<name given to Bed.picture>_<screen>_<width>x<height>.png`, with the name's folders kept. For example, `Bed.picture(t, 'picture/phone_1_tools')` on a phone gives `captures/picture/phone_1_tools_phone_390x844.png`.

The common screens:

| Screen tag         | Layout                  |
| ------------------ | ----------------------- |
| `desktop_1440x900` | Windows, a desktop      |
| `laptop_1280x720`  | Windows, a laptop       |
| `tv_960x540`       | Android, a TV           |
| `phone_390x844`    | Android, a phone        |

Some journeys use their own screens: `small_320x568`, `narrow_680x700`, `narrow_720x700`, `narrow_900x700`, `narrow_desktop_500x720` and `ring_1100x300`. A test draws only on the screens its `variant:` lists: `harness_test.dart`, for example, draws `desktop_1440x900` and `laptop_1280x720` only.

On success the script prints every file it wrote, with its size, so you can pick by screen tag without opening folders.

### How long it takes

- With Loveseat's Bijou image (Flutter already installed): about 20 s of setup, plus 15–40 s per journey file.
- Without Flutter (before the image is on `mine`, in Runs started by hand, or on a new machine): the first run also downloads Flutter, about 1.5–2 minutes more. Later runs on the same machine reuse it.

**Pass every file in one call**, and name only the journeys an acceptance criterion needs. Never run all of `test/dpad` (142 files).

### When it fails

The last line says why, and `captures/` is left empty: it never holds a half-finished or stale set. Every run deletes `docs/dpad/pictures/` (git-ignored) and `captures/` before it starts. It never touches `docs/dpad/baseline/` or an existing `lib/data/server_config.dart`.

## Build, test and lint

These are the steps `.github/workflows/test.yml` runs:

```sh
[ -f lib/data/server_config.dart ] || cp lib/data/server_config.example.dart lib/data/server_config.dart
flutter pub get
flutter analyze --no-fatal-infos
flutter test                          # or one file: flutter test test/dpad/<file>
```

Flutter must be 3.47.1, exactly. In Loveseat Runs it is at `/opt/flutter/bin`, from the Project image. Without the image, a run of `./scripts/capture.sh` leaves one at `${XDG_CACHE_HOME:-~/.cache}/bijou-capture/flutter-3.47.1/bin`, which you can put on `PATH`. For building the app itself, see `BUILDING.md`.

Commits follow the existing style: `chore: …`, `ci: …`, `fix: …`, and `BIJO-<n>: …` on Loveseat Work Items.

## For Builders: keep changes capturable

- A change people can see comes with a `test/dpad` journey, new or extended, that calls `Bed.picture(t, '<area>/<what>')` on the changed screen, on the layouts it affects (its `variant:`). Put it in a `*_test.dart` file the branch adds or changes, so `./scripts/capture.sh --` finds it.
- Use a picture name no other file uses, so two journeys never write the same file.
- Check it with `./scripts/capture.sh -- <file>` and look at the pictures it lists.

## Bumping Flutter

Change `FLUTTER_VERSION` in `.github/workflows/test.yml`, `.github/workflows/build.yml` and `.loveseat/Dockerfile`, and the version in `BUILDING.md`. `scripts/capture.sh` reads it from `test.yml`. The Dockerfile takes effect only once it is on `mine`; until then, the script fetches the new version itself, more slowly.
