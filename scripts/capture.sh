#!/usr/bin/env bash
# Takes screenshots of Bijou for Loveseat's Showcaser. Bijou has no web build, so instead of a Preview
# the Showcaser runs this command (.loveseat/captures.json points to it) and judges the pictures it
# leaves in captures/. AGENTS.md documents its arguments, which is where the Showcaser looks them up.
#
# It runs test/dpad journeys, the ordinary flutter tests that draw the real app against a made-up
# TMDB, AniList and addons. The ones that call Bed.picture write PNGs under docs/dpad/pictures/; this
# script moves those into captures/, keeping their folders. Files are left in captures/ only when it
# exits 0, so a failed run never leaves a half-finished or stale set behind.
#
# It is bash, not Python, because Loveseat's Run machines have no python3. It starts from a fresh
# clone and does its own install: the Flutter version is read from .github/workflows/test.yml, as CI
# uses it. Loveseat's Project image (.loveseat/Dockerfile) normally provides Flutter and unzip. When a
# machine has neither, this script fetches them into ${XDG_CACHE_HOME:-~/.cache}/bijou-capture. That
# cache lasts as long as the machine, so inside Loveseat it only helps repeated calls within one Run.
set -euo pipefail

# Debian's own unzip, for machines that have none: Flutter unpacks its Dart SDK and engine files with
# it. The hashes are Debian's, from bookworm's dists/bookworm/main/binary-<arch>/Packages.gz. The
# snapshot archive keeps the same file for good, should the pool drop this version.
UNZIP_DEB_VERSION=6.0-28
UNZIP_SHA256_amd64=b3d9529c34382cc8d2e6cc8299a18536504edbc284b9133ffbe522704865068e
UNZIP_SHA256_arm64=2ab1b850b61f4c5666903827f04e6c6297363868354d0a6c1ff2f5edb106d243
UNZIP_URL_POOL=https://deb.debian.org/debian/pool/main/u/unzip/
UNZIP_URL_SNAPSHOT=https://snapshot.debian.org/archive/debian/20240101T000000Z/pool/main/u/unzip/

PICTURES=docs/dpad/pictures
OUT=captures
MAX_BYTES=20971520 # Loveseat takes files of 20 MB at most

USAGE='usage: ./scripts/capture.sh [--] [--changed] [--name <text>] [<test file> ...]
  <test file>     a test/dpad/*_test.dart journey to run (one or more)
  --name <text>   run only the tests whose name contains <text>
  --changed       run the journeys this branch adds or changes compared with mine
                  (the default when no file is given; with files, runs both)
Pictures land in captures/. See AGENTS.md.'

say() { echo "capture: $*" >&2; }
die() { echo "capture: error: $*" >&2; exit 1; }
usage_error() { echo "capture: error: $*" >&2; echo "$USAGE" >&2; exit 2; }
need() { command -v "$1" >/dev/null 2>&1 || die "'$1' is needed and isn't installed"; }

cd "$(dirname "${BASH_SOURCE[0]}")/.."
CACHE_ROOT="${XDG_CACHE_HOME:-$HOME/.cache}/bijou-capture"
TMP=$(mktemp -d)
RESTORE_LOCK=false

# Empty the output first, and again on any failure: files in captures/ only after exit 0.
rm -rf "$OUT" && mkdir -p "$OUT"
on_exit() {
  local rc=$?
  if [ -n "$TMP" ]; then rm -rf "$TMP"; fi
  if $RESTORE_LOCK; then git checkout --quiet -- pubspec.lock 2>/dev/null || true; fi
  if [ "$rc" -ne 0 ]; then rm -rf "$OUT"; mkdir -p "$OUT"; fi
}
trap on_exit EXIT

# --- Arguments ---------------------------------------------------------------------------------------

files=()
changed=false
name=''
have_name=false

add_file() {
  local f
  for f in "${files[@]+"${files[@]}"}"; do [ "$f" = "$1" ] && return 0; done
  files+=("$1")
}

[ "${1-}" = "--" ] && shift
while (($#)); do
  case "$1" in
    --) ;;
    -h | --help) echo "$USAGE"; exit 0 ;;
    --changed) changed=true ;;
    --name)
      [ $# -ge 2 ] && [ -n "$2" ] || usage_error "--name needs the text to look for in test names"
      name=$2; have_name=true; shift ;;
    -*) usage_error "unknown option '$1'" ;;
    *)
      path=${1#./}
      case "$path" in test/dpad/*) ;; *) usage_error "$1: not under test/dpad/" ;; esac
      case "$path" in *_test.dart) ;; *) usage_error "$1: not a test file (must end in _test.dart)" ;; esac
      case "/$path/" in */../*) usage_error "$1: not under test/dpad/" ;; esac
      [ -f "$path" ] || usage_error "$1: no such file"
      add_file "$path" ;;
  esac
  shift
done
[ ${#files[@]} -eq 0 ] && changed=true

# --- The journeys this branch changed ----------------------------------------------------------------

# Prints the journeys this branch changed. When it can't tell, it prints nothing and puts the reason in
# changed_error instead of dying, so the caller decides: with no named files that fails the run, and with
# named files it only warns. It returns 0 either way, so set -e still stops it on an unexpected error.
changed_error=''
changed_journeys() {
  local ref='' base f
  if ! git rev-parse --verify --quiet refs/remotes/origin/mine >/dev/null; then
    git fetch --quiet --no-tags origin +refs/heads/mine:refs/remotes/origin/mine 2>/dev/null || true
  fi
  if git rev-parse --verify --quiet refs/remotes/origin/mine >/dev/null; then
    ref=refs/remotes/origin/mine
  elif git rev-parse --verify --quiet refs/heads/mine >/dev/null; then
    ref=refs/heads/mine
  else
    changed_error="can't find the main branch 'mine' to compare with (tried origin/mine and mine)"
    return 0
  fi
  if ! base=$(git merge-base HEAD "$ref" 2>/dev/null); then
    if [ "$(git rev-parse --is-shallow-repository)" = true ]; then
      say "this clone is shallow: fetching the history to compare with mine"
      git fetch --quiet --unshallow --no-tags origin 2>/dev/null || true
    fi
    if ! base=$(git merge-base HEAD "$ref" 2>/dev/null); then
      changed_error="can't find where this branch left mine, to see which journeys it changed"
      return 0
    fi
  fi
  # Against the working tree, so uncommitted edits count too.
  {
    git diff --name-only --diff-filter=AMR "$base" -- 'test/dpad/*_test.dart'
    git ls-files --others --exclude-standard -- 'test/dpad/*_test.dart'
  } | sort -u | while IFS= read -r f; do
    if [ -f "$f" ]; then echo "$f"; fi
  done
}

need git
if $changed; then
  # Named files plus --changed mean both, so only an empty final list is an error.
  changed_journeys >"$TMP/changed"
  found=()
  while IFS= read -r f; do found+=("$f"); done <"$TMP/changed"
  if [ -n "$changed_error" ]; then
    [ ${#files[@]} -gt 0 ] || die "$changed_error. Name the journeys to capture instead."
    say "$changed_error; running the named journeys only"
  elif [ ${#found[@]} -eq 0 ]; then
    [ ${#files[@]} -gt 0 ] || die "no test/dpad journey was added or changed on this branch compared with mine (changes to test/dpad/bed/ or harness.dart don't count). Name the journeys to capture, for example: ./scripts/capture.sh -- test/dpad/harness_test.dart"
    say "no journey changed on this branch compared with mine; running the named ones"
  else
    say "changed journeys: ${found[*]}"
  fi
  for f in "${found[@]+"${found[@]}"}"; do add_file "$f"; done
fi

# --- Tools -------------------------------------------------------------------------------------------

for tool in curl tar gzip; do need "$tool"; done
mkdir -p "$CACHE_ROOT"

ensure_unzip() {
  command -v unzip >/dev/null 2>&1 && return 0
  local dir="$CACHE_ROOT/unzip-$UNZIP_DEB_VERSION" arch sha deb
  if [ ! -x "$dir/usr/bin/unzip" ]; then
    local cant="'unzip' is needed to unpack Flutter and isn't installed (and this machine can't use Debian's:"
    command -v dpkg-deb >/dev/null 2>&1 || die "$cant it has no dpkg-deb)"
    command -v sha256sum >/dev/null 2>&1 || die "$cant it has no sha256sum)"
    arch=$(dpkg --print-architecture 2>/dev/null) || die "$cant 'dpkg --print-architecture' failed)"
    case "$arch" in
      amd64) sha=$UNZIP_SHA256_amd64 ;;
      arm64) sha=$UNZIP_SHA256_arm64 ;;
      *) die "$cant it is $arch, and only amd64 and arm64 are pinned)" ;;
    esac
    say "this machine has no unzip: getting Debian's (unzip $UNZIP_DEB_VERSION)"
    deb="$TMP/unzip_${UNZIP_DEB_VERSION}_$arch.deb"
    curl -fsSL -o "$deb" "$UNZIP_URL_POOL${deb##*/}" \
      || curl -fsSL -o "$deb" "$UNZIP_URL_SNAPSHOT${deb##*/}" \
      || die "couldn't download Debian's unzip from deb.debian.org or snapshot.debian.org"
    echo "$sha  $deb" | sha256sum -c --quiet - >/dev/null 2>&1 \
      || die "the downloaded unzip package doesn't match its checksum, so it wasn't used"
    rm -rf "$dir.partial"
    dpkg-deb -x "$deb" "$dir.partial" || die "couldn't unpack Debian's unzip"
    rm -rf "$dir" && mv "$dir.partial" "$dir"
  fi
  # For the whole run: flutter also unzips engine files during pub get and test, not only at bootstrap.
  export PATH="$dir/usr/bin:$PATH"
}
ensure_unzip

# --- Flutter -----------------------------------------------------------------------------------------

version=$(sed -n 's/^  FLUTTER_VERSION: *//p' .github/workflows/test.yml | head -n1 | tr -d '\r')
[ -n "$version" ] || die "could not read FLUTTER_VERSION from .github/workflows/test.yml"

flutter_version_of() { # prints the framework version a flutter reports, or nothing
  "$1" --version --machine 2>/dev/null | sed -n 's/.*"frameworkVersion": *"\([^"]*\)".*/\1/p' | head -n1
}

use_flutter() {
  local cand found
  for cand in "$(command -v flutter 2>/dev/null || true)" /opt/flutter/bin/flutter; do
    [ -n "$cand" ] && [ -x "$cand" ] || continue
    found=$(flutter_version_of "$cand")
    if [ "$found" = "$version" ]; then
      say "using flutter $version from $cand"
      export PATH="$(dirname "$cand"):$PATH"
      return 0
    fi
    say "flutter at $cand is ${found:-an unknown version}, but test.yml pins $version: getting $version (update FLUTTER_VERSION in .loveseat/Dockerfile to skip this)"
  done
  local sdk="$CACHE_ROOT/flutter-$version"
  if [ ! -x "$sdk/bin/flutter" ]; then
    say "getting Flutter $version into $sdk (about 600 MB; 1–2 minutes, once per machine)"
    rm -rf "$sdk.partial"
    git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$version" \
      https://github.com/flutter/flutter.git "$sdk.partial" || die "couldn't get Flutter $version (see above)"
    rm -rf "$sdk" && mv "$sdk.partial" "$sdk"
  else
    say "using flutter $version from $sdk"
  fi
  export PATH="$sdk/bin:$PATH"
  flutter --version >/dev/null || die "couldn't get Flutter $version (see above)"
}
export FLUTTER_SUPPRESS_ANALYTICS=true
use_flutter
# Flutter's own output goes to stderr with ours, so stdout holds only the final list of pictures.
fl() { flutter --suppress-analytics "$@" >&2; }

# --- The project -------------------------------------------------------------------------------------

# The app doesn't compile without its server settings; the tests use the example, as CI does.
[ -f lib/data/server_config.dart ] || cp lib/data/server_config.example.dart lib/data/server_config.dart
# pub get can rewrite pubspec.lock (Flutter pins some packages itself). A lock that was clean is put
# back at the end, so a capture never leaves a change to commit by accident.
if git diff --quiet -- pubspec.lock 2>/dev/null; then RESTORE_LOCK=true; fi
say "flutter pub get"
fl pub get || die "flutter pub get failed (see above)"

# --- The journeys, one file at a time ----------------------------------------------------------------
# One at a time because files share build/dpad_bed, and two files can draw a picture of the same name.

if $have_name; then
  say "running ${#files[@]} journey file$([ ${#files[@]} -eq 1 ] || echo s), only tests named like \"$name\""
else
  say "running ${#files[@]} journey file$([ ${#files[@]} -eq 1 ] || echo s)"
fi

: >"$TMP/from" # each picture and the journey file that drew it
ran=0
for file in "${files[@]}"; do
  rm -rf "$PICTURES"
  say "flutter test $file"
  args=(test --concurrency=1)
  if $have_name; then args+=(--plain-name "$name"); fi
  rc=0
  fl "${args[@]}" "$file" || rc=$?
  if [ "$rc" -eq 79 ] && $have_name; then
    say "no test in $file is named like \"$name\": skipped"
    continue
  fi
  [ "$rc" -eq 0 ] || die "a journey failed in $file (see the test output above), so nothing was captured"
  ran=$((ran + 1))
  [ -d "$PICTURES" ] || continue
  while IFS= read -r -d '' png; do
    rel=${png#"$PICTURES"/}
    if [ -e "$OUT/$rel" ]; then
      prev=$(awk -F "\t" -v r="$rel" '$1 == r { p = $2 } END { print p }' "$TMP/from")
      say "warning: $rel was written by both $prev and $file; keeping $file's"
    fi
    printf '%s\t%s\n' "$rel" "$file" >>"$TMP/from"
    mkdir -p "$OUT/$(dirname "$rel")"
    mv -f "$png" "$OUT/$rel"
  done < <(find "$PICTURES" -type f -name '*.png' -print0)
done

if [ "$ran" -eq 0 ]; then
  die "no test in ${files[*]} has a name containing \"$name\""
fi

# --- Check and report --------------------------------------------------------------------------------

written=()
while IFS= read -r f; do written+=("$f"); done < <(find "$OUT" -type f -name '*.png' | LC_ALL=C sort)
[ ${#written[@]} -gt 0 ] || die "the journeys passed but drew no pictures. Only tests that call Bed.picture make captures."

lines=()
for f in "${written[@]}"; do
  bytes=$(wc -c <"$f" | tr -d ' ')
  [ "$bytes" -le "$MAX_BYTES" ] || die "${f#"$OUT"/} is $((bytes / 1048576)) MB, over Loveseat's 20 MB limit"
  lines+=("$f  ($(((bytes + 1023) / 1024)) KB)")
done
if [ ${#written[@]} -eq 1 ]; then say "wrote 1 picture to $OUT/:"; else say "wrote ${#written[@]} pictures to $OUT/:"; fi
printf '%s\n' "${lines[@]}"
