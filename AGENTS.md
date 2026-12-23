# AGENTS.md

Notes for AI coding agents (and humans) working on Notchsill. Start with `README.md` and `docs/spec.md`.

- Stack: Swift 6 + AppKit/SwiftUI, macOS 14+, no Xcode project and no dependencies. `./build.sh` (build), `./build.sh test`, `./build.sh uitest`, `./build.sh release`, `./build.sh snapshot`.
- Keep the rules pure and tested: display layout and what the closed notch shows in `Source/Layout.swift`; now playing messages, agenda, Join links, key decoding and shelf rules in `Source/Core.swift`; files in `Source/Store.swift`.
- `Source/Islands.swift` owns the panels. `reconcile()` compares what should be on screen with what is. Panel frames must be on whole points, or a panel looks misplaced forever.
- The music helper (`PlayerScript` in `Source/NowPlaying.swift`) must stay event driven, do all its work on the main thread (callbacks arrive on others) and quit when its input closes. `python3 tools/helper_check.py next` runs it alone.
- A module that is off runs nothing: no timer, no observer, no process, no camera.
- Ask for a permission only from a click. Join opens only links `JoinLink.accepts`.
- The shelf never copies, moves or deletes your files. Only its own saved copies in `Dropped/` are deleted, at launch.
- The update check in `Source/Updater.swift` is the only network code.
- No window may open by itself over a full-screen app: see `Source/Windows.swift`. The notch panel is the exception; what it draws there is decided in `Layout.activity`.
- Buttons use `PressStyle`, swaps use `melts()`, and timings come from `Move`, all in `Source/Touch.swift`. The focus blur is the private `CAFilter`, guarded: without it content only fades.
- Motion: `Source/Motion.swift` works out every frame, and `IslandContainer` draws it on a canvas that stays still on the screen. Never animate the window's frame or resize it during a SwiftUI animation: that made 1.0 slide in from the side.
- `./build.sh uitest` + `tools/uitest.sh` drive the real app with commands and take pictures of its own windows. It and `-D SNAPSHOT` builds are never shipped.
- Release zips are signed (Ed25519) by `tools/sign_release.swift`; the private key lives at `~/.config/runtuck/notchsill-signing.key`. The code-signing identity lives in `~/.config/runtuck/notchsill-codesign` (made by `tools/make_codesign_identity.sh`). Never commit either.
- Version lives in `build.sh` (`VERSION`, `BUILD`) and `CHANGELOG.md`.
