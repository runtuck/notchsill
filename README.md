# Notchsill

**Your music, files and next meeting, in the notch.** Click the notch and it opens: play controls, today's events with a Join button, a shelf for files, a timer, clipboard history and a mirror. Move away and it's gone. No notch? It works at the top of any display.

Free, open source, no account, nothing leaves your Mac.

![Notchsill open: a song with its cover and controls on the left, today's events with a Join button on the right](docs/screenshot-home.png)

## Download

Get the latest `Notchsill-x.y.z.zip` from [Releases](https://github.com/runtuck/notchsill/releases). It is a universal app for Apple silicon and Intel Macs and needs **macOS 14 Sonoma or later**.

To check the download, compare its checksum with the `.sha256` file on the release page:

```sh
shasum -a 256 ~/Downloads/Notchsill-*.zip
```

## Install

1. Unzip it and drag **Notchsill.app** into your **Applications** folder.
2. Open it. The first time, macOS says it "can't be verified". That is expected: Notchsill is free and is not notarized by Apple. Click **Done**.
3. Open **System Settings > Privacy & Security**, scroll down to the message about Notchsill, and click **Open Anyway**. Confirm with your password or Touch ID, then click **Open**.

You only do this once per download. Prefer Terminal? This removes the download quarantine flag instead:

```sh
xattr -dr com.apple.quarantine /Applications/Notchsill.app
```

## Using it

Point at the notch and it lights up. **Click** and the panel grows out of it. On a display without a notch, use the middle of the top edge. Move away, press Esc, or click the notch again to close it.

![The notch, slightly larger, with a small amber light under it](docs/screenshot-hover.png)

On a trackpad, swipe down with two fingers on the notch to open it, up to close it, and sideways to change tabs.

With the keyboard: ⌃⌥N opens it on the display your pointer is on, ← and → switch tabs, Space plays or pauses, Esc closes.

## Make it yours

Everything here is in Settings, and changes show in the notch right away. **Open the Notch** on the Look page keeps it open while you choose.

- **Motion:** smooth, snappy or bouncy.
- **Material:** black, or Liquid Glass on macOS 26 or later: frosted or clear, as see-through as you like.
- **Color:** eight accents. The music can take its color from the cover, with a soft glow behind it.
- **Shape:** compact, regular or wide, with square to round corners.
- **Opening:** click or just point. The light, the trackpad tap and swipes can each be turned off, and the shortcut can be any you like.
- **Closing:** when the pointer leaves, after as long as you want, or only when you click elsewhere.
- **Beside the notch:** the song's cover, with its title if you want it. When nothing is going on: nothing, or the time, the date or the battery on either side.
- **Tabs:** your order, opening on the last one you used or always the first.
- **Countdown:** from 2 to 60 minutes before an event.

![The Look page of Settings, with a small preview of the notch, colors, width and corners](docs/settings-look.png)

## What's in it

### Music

Shows what's playing in Music, Spotify, a browser or any other app that appears in macOS's own Now Playing. Play, pause, skip, drag the bar to seek, click the cover to open the player, and pick where the sound goes (speakers, headphones, AirPods). While something plays, its cover and a small set of bars sit beside the notch.

![A small album cover and moving bars on either side of the notch](docs/screenshot-music.png)

### File shelf

Start dragging a file and the notch offers itself. Drop it there, go wherever you were going, and drag it back out. Drop it on **AirDrop** to send it instead.

- The shelf **points at your files; it doesn't copy or move them**. It finds them again after you rename or move them, and after a restart. Clearing the shelf never touches the files.
- Dragging out works like dragging from Finder: Finder moves a file within the same disk and copies it to another. Hold ⌥ to copy.
- A photo dragged from Photos or a browser has no file to point to, so Notchsill saves that one in its own folder and deletes it after it leaves the shelf (at the next launch).
- It holds up to 60 files.

![Four files on the shelf, with an AirDrop tile beside them](docs/screenshot-shelf.png)

### Calendar (off until you turn it on)

What's left today, or tomorrow once today is done. From 10 minutes before an event (or as long as you choose), its name and a countdown sit beside the notch, with one-click **Join** for Zoom, Google Meet, Teams, Webex, FaceTime and other common call links. Join only opens links on those services' own https addresses. Pick which calendars show in Settings.

![Design review on the left of the notch and a 4 minute countdown on the right](docs/screenshot-event.png)

### Volume and brightness (off until you turn it on)

Shows the volume and brightness keys in the notch instead of macOS's pop-up. ⇧⌥ still gives you quarter steps and ⌥ alone still opens Sound or Displays settings.

![A volume level beside the notch](docs/screenshot-volume.png)

### Timer

One click starts 5, 15 or 25 minutes, or whichever three lengths you set. The time left sits beside the notch. Pause it, add a minute or stop it on the Timer tab. When it runs out it rings three times (you can turn that off) and the notch says so until you open it, for up to a minute. A running timer keeps its end time through sleep and through an update.

![A small ring on the left of the notch and the time left on the right](docs/screenshot-timer.png)

### Power and headphones

The notch says so for a moment when you plug in, when the battery drops to 20 or 10 percent, and when AirPods, other Bluetooth audio or wired headphones connect.

![AirPods Pro on the left of the notch, Connected on the right](docs/screenshot-headphones.png)

### Clipboard history (off until you turn it on)

The last 10, 20 or 50 things you copied: text with its formatting, pictures and files. Click one to copy it again, or forget one or all of them.

- **Kept in memory only.** Nothing is written to disk or sent, and it is gone when Notchsill quits or you switch it off.
- **Skips what apps mark as secret**, as most password managers do, and anything copied while a password app it knows is in front (Apple Passwords, 1Password, Bitwarden, KeePassXC and others). A password copied somewhere else, such as from a note or a web page, looks like any other text and is kept.
- Copies over 10 MB are skipped.

![Copied things in the open notch: two texts, a picture and a file, each with the app it came from](docs/screenshot-clipboard.png)

### Mirror

Check your hair before a call. The camera is on only while that tab is open: it stops when the panel closes, the display sleeps or the Mac locks. Nothing is recorded.

## Displays and full screen

- Shows on **every display** by default, or only the one with the notch (with the lid closed, your main display).
- **Works over full-screen apps.** A running timer, the next event and music stay beside the notch, and a click opens it as usual. Music hides over the app that is playing it, so nothing covers a film. Prefer it empty until you point at it, or never there at all? **Settings > Behavior > Over full-screen apps**.
- After sleep, or when displays are plugged in or out, it checks its own windows and puts them back if macOS lost one.

## Battery

Every module you switch off stops completely. Nothing polls, except clipboard history if you turn it on: macOS doesn't tell apps about a new copy, so it compares one number about twice a second. Music waits for macOS to say something changed. Measured on an M5 MacBook Pro with music playing and the notch closed: under 0.1% CPU over 20 seconds, for Notchsill and its music helper together. The moving bars are drawn by macOS's window server, which that number doesn't include. They stop in Low Power Mode and with Reduce Motion, and you can turn them off.

## Permissions

| Feature | Asks for | When |
| --- | --- | --- |
| Music, shelf, AirDrop, timer, power and headphones, shortcut | Nothing | |
| Clipboard history | Usually nothing | macOS has a per-app switch for reading the clipboard. If it is off for Notchsill, the tab says so |
| Mirror | Camera | The first time you open the Mirror tab |
| Calendar | Calendar | When you turn it on |
| Volume and brightness | Accessibility | When you turn it on. macOS only lets apps replace its pop-up with this. Notchsill listens for the special top-row keys only, never your typing |

Say no and everything else keeps working.

## Updates

Notchsill checks GitHub for a newer release once a day. When one is out, the menu shows **Update to Notchsill x.y.z** and Settings shows an **Update** button: one click and it installs and reopens. **Check for Updates** is in the menu and in Settings. A background check never opens a window, and Return never starts an update.

Updating downloads the release zip from GitHub and only installs it if it matches the release's SHA-256 checksum **and** that checksum carries the maintainer's Ed25519 signature (the public key is built into Notchsill), so a file swapped on GitHub by someone else is refused. It then checks the bundle id, version, hardened runtime and that the new app is signed with the same certificate, swaps it in and reopens. If any check fails nothing is changed. Switch off **Check for updates automatically** in Settings to stop the daily check.

## Uninstall

1. If you turned on **Open Notchsill at login**, turn it off first (or remove Notchsill in **System Settings > General > Login Items**).
2. Choose **Quit Notchsill** from its menu bar icon.
3. Drag Notchsill.app from Applications to the Trash.
4. Optional: delete its settings, the shelf list and any photos it saved:

```sh
rm -r ~/Library/Application\ Support/Notchsill
```

## Privacy

- **The update check is the only network access.** Once a day (or when you click **Check for Updates**), Notchsill asks `api.github.com` for the latest release of `runtuck/notchsill`. Nothing about you or your Mac is sent beyond the request itself. Updates are only downloaded when you click **Update**.
- No account, no analytics, no telemetry.
- What you play, your events, your camera picture and what you copy are never saved and never sent.
- `~/Library/Application Support/Notchsill` holds your settings (with the end time of a running timer), the shelf's list and photos dropped as data. The folder is readable only by you.
- Built with the hardened runtime. Its only entitlements are Camera and Calendars.

## Limitations

- **Now Playing is not a public macOS feature.** Since macOS 15.4 only Apple's own programs may ask what's playing, so Notchsill runs one of them (`/usr/bin/osascript`) with a short script you can read in [NowPlaying.swift](Source/NowPlaying.swift). A future macOS could close that door. If it does, Notchsill says so and everything else keeps working.
- Players that don't show up in macOS's Now Playing (Control Center) don't show up here either.
- Displays without a volume macOS can change (many HDMI and DisplayPort ones) keep macOS's own behavior for the volume keys. Brightness is for the built-in display.
- Two apps can't share the notch. If you use another notch app, quit one of them.
- Tested on macOS 26 with a notched MacBook Pro and an external display. macOS 14 and 15 and Intel Macs are supported by the build but have not been tested on real machines: please [open an issue](https://github.com/runtuck/notchsill/issues) if something is off.

## Build from source

You need Xcode 16 or later (or its Command Line Tools). From the repository root:

```sh
./build.sh            # build/Notchsill.app for this Mac
./build.sh test       # unit tests (layout, motion, timer, clipboard rules, now playing, agenda, Join links, keys, shelf, settings, updates)
./build.sh install    # build and copy to ~/Applications
```

Releases are built locally with `./build.sh release` (universal zip, checksum and signature).

## Thanks

The idea of asking for Now Playing through one of Apple's own programs comes from [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter). Notchsill uses its own script and none of that project's code.

## License

MIT. See [LICENSE](LICENSE).
