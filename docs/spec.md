# Notchsill spec (v1.3)

**One line:** the notch as a small window sill: what's playing, a file shelf, today's events, volume and brightness, and a
mirror. Bundle id `io.github.runtuck.notchsill`, accent `#FFB23E`, macOS 14+, MIT.

Bar to beat: NotchNook (paid), boring.notch and Atoll (free, GPL; none of their code is used).

## The panel
- One borderless, non-activating panel per display, at the top edge, above the menu bar. Closed it is exactly the notch, or
  a 220 x 4 pt strip on displays without one; with something to show it grows wings beside the notch.
- Pointing swells it slightly and lights a short amber line; a click opens it (or pointing alone, if chosen: 120 ms on a
  notch, 220 ms without). Also ⌃⌥N or your own shortcut, a two-finger swipe down, or a file drag. Closes 0.4 s after the
  pointer leaves (adjustable, or only on a click elsewhere), or on a click on the notch;
  opened by keyboard it stays until Esc, a click elsewhere, or the pointer visits and leaves.
- Motion (`Motion.swift`): one shape on interruptible springs, stepped by the display's own clock and applied straight to
  layers. The content is laid out once on a canvas that stays still on the screen; the window grows before anything moves and
  shrinks after everything has stopped. Nothing is laid out during a motion. Reduce Motion: only fades.
- Closed priority: file drag, volume or brightness, timer that ran out, power or headphones, event soon, running timer, music, then time, date or battery if chosen.
- `reconcile()` runs on display changes, Space changes, wake and user switch, and rebuilds any panel the window server lost.
- Over a full-screen app a running timer, the next event and music show, except music from an app in that Space. Volume, drags and brief notices always do. Options: only when you point at it, everything, or never. No other window opens there.

## Modules (each fully stops when off)
- **Music** (on): `/usr/bin/osascript` helper with an embedded script, private MediaRemote through Apple's own program,
  notifications only, no polling, quits on EOF. Restarts back off and stop after 6 failures.
- **Shelf** (on): bookmarks, up to 60 files, never copies or moves. File promises are saved to `Dropped/<uuid>/` and purged
  at launch once off the shelf. AirDrop through NSSharingService.
- **Mirror** (on, camera only while the tab is open): stops on close, display sleep, lock and user switch.
- **Calendar** (off): EventKit, today and tomorrow, countdown from 10 min before (adjustable) to 5 min after, one timer for the next change.
  Join links: https, known hosts, no user info or port.
- **Timer** (on): three lengths, 1 to 180 minutes. Holds its end time, not a count; saved in the settings so it survives an update.
- **Power and headphones** (on): IOKit power source and CoreAudio device notifications, 3.2 s each.
- **Clipboard history** (off): memory only, 10 to 50 items, 10 MB each and 60 MB together. Compares the change count every
  0.6 s, the only polling in the app. Skips nspasteboard.org markers and known password apps.
- **Volume and brightness** (off): event tap for system-defined events only (needs Accessibility); a key it can't act on goes
  to macOS untouched. Brightness of the built-in display through DisplayServices.

## Updates and privacy
- GitHub Releases of runtuck/notchsill, daily check (on by default), Ed25519-signed zip hash, same-certificate requirement.
- Only network access: the update check. Files are owner-only.

## Not in it
Live Activities, weather, lyrics.
