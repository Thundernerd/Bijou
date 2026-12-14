# vyse_usenet

What is left of VyseTV's Usenet engine: the iPhone/iPad and Apple TV engine library. Usenet
itself is gone from the app (no Dart code, no settings, no source); this package stays only
because the torrent engine (TorrServer) is built into the same Go library.

An iPhone or Apple TV app may not start a program of its own, and it can hold only one Go
runtime (two crashed the 1.0.4 Apple TV app at launch). So `apple/main.go` builds the torrent
engine and the Usenet engine (`engine/`) as one static library:

| Platform | File (in `binaries/`) | Linked by |
| --- | --- | --- |
| iPhone/iPad | `vyse-usenet-ios-arm64.xcframework.zip` | this package's pod (`ios/`), which `torrserver_flutter`'s pod depends on |
| Apple TV | `vyse-usenet-tvos-arm64.xcframework.zip` | `tvos/` (unpacked into `tvos/Frameworks`) |

Only the torrent entry points (`TorrServerStart`, `TorrServerStop`, `TorrServerIsRunning`,
`TorrServerFree`, declared in `ios/Classes/VyseUsenetEngine.h`) are called. The Usenet code in
the library is never started. A torrent-only library can replace this package later.

## Building

    python3 tool/build_engine.py ios-arm64 <output folder>
    python3 tool/build_engine.py tvos-arm64 <output folder>

The GitHub workflow `.github/workflows/usenet-engine.yml` builds both; a push whose message has
`[usenet-engine-apple]` starts it. Its results are committed to `binaries/`, with
`binaries/manifest.json` naming the run and each file's SHA-256.

`NOTICE.md` has the licence and the open-source code the engine is built from.
