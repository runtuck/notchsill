# Changelog

## 1.3.3

- **Smoother music bars.** The bars beside the notch now move at up to 60 frames a second. They ran at 12 before to save power, and it showed. They still stand still in Low Power Mode and with Reduce Motion, and you can turn them off in Settings > Contents > Animate the bars.
- **Smoother switches.** The switches in Settings and the welcome window no longer stutter as they slide.

## 1.3.2

- **Stays with you in full screen.** A running timer, the next event's countdown and music now show over full-screen apps, where the notch used to be empty until you pointed at it. Music stays hidden over the app that is playing it, so nothing sits on top of a film. Prefer it empty? Settings > Behavior > Over full-screen apps > Only when you point at it. If you had picked that yourself, please pick it again: it was also the old default, so Notchsill can't tell the two apart.
- **More room on displays without a notch.** The two sides now sit about as far apart as they do beside a real notch.

## 1.3.1

- Fixed: on a display without a notch, the notch lit up when you pointed at it but a click on it could do nothing. macOS was still using the smaller area from before it lit up, so the click went to what was behind. Notchsill now tells macOS exactly where it takes clicks.

## 1.3.0

- **Timer.** Pick one of three lengths on the new Timer tab and the time left sits beside the notch. Pause it, add a minute or stop it. When it runs out it rings softly and the notch says so. The lengths are yours to choose, and a running timer survives an update.
- **Power and headphones.** Plug in, drop to 20 or 10 percent, or connect AirPods or other headphones, and the notch says so for a moment.
- **Clipboard history**, off until you turn it on in Settings > Contents. The last things you copied, text, pictures and files, one click to copy again. It is kept in memory only and gone when Notchsill quits. It skips what apps mark as secret and what you copy in the password apps it knows.

## 1.2.2

- Fixed: a double click on the notch opened the panel and closed it again, so it looked as if the click had done nothing. It now stays open, however slow the second click is.

## 1.2.1

- Fixed: clicks at the very top edge of the screen did nothing, on the notch and on an open panel's tabs. That is where the pointer lands when you throw it up there.
- Fixed: on a display without a notch, clicks near the ends of the lit strip were ignored.
- Fixed: clicking the notch again right after opening or closing it was ignored.

## 1.2.0

Smoother everywhere, and a glass look.

- **Liquid Glass** (macOS 26 or later): Settings > Look > Material turns the open panel into glass, frosted or clear, with a slider for how much shows through. The black of the notch turns into glass as the panel opens.
- **Every click answers.** Buttons give under a press and spring back, highlights fade in and out, play turns into pause, and skip buttons jump the way they skip. Play and pause react at once instead of waiting for the player.
- **Tabs glide.** One highlight slides to the tab you pick, and the contents melt into each other.
- **Opening and closing** come into focus as they grow out of the notch. Pull with two fingers and the notch follows them before it lets go.
- **Music:** the cover sits back while paused, new songs and covers fade in, and the position moves evenly instead of ticking.
- **Shelf:** files pop in and out, and the rest make room.
- Corners curve like the hardware's.
- **Open the Notch** in Settings > Look keeps it open while you choose.
- Fixed: a click that just missed a button could close the panel.

## 1.1.0

The notch moves the way it should, and you can make it yours.

- **Grows out of the notch.** The panel opens from the notch and shrinks back into it. Before, it could slide in from the side and stutter, because its window changed size in the middle of the motion.
- **Point, then click.** Pointing at the notch makes it swell a little and light up. A click opens it, and clicking the notch again closes it. Prefer opening by pointing? Settings > Behavior > Open it.
- **Works over full-screen apps.** Nothing shows until you point at the notch, then click. Settings can show everything there, or nothing.
- **Swipe** with two fingers: down opens, up closes, sideways changes tabs.
- **Look:** eight accent colors, three widths, square to round corners, a soft glow from the song's cover, and smooth, snappy or bouncy motion.
- **Behavior:** choose when it closes and how long it waits, and record your own keyboard shortcut.
- **Beside the notch:** add the song's title, or show the time, the date or the battery when nothing else is going on.
- **Tabs:** put them in your order and choose which one it opens on. Calendar countdowns can start 2 to 60 minutes before an event.
- Settings is split into four pages, with a preview of your choices.

## 1.0.0

First release.

- Point at the notch (or the middle of the top edge on displays without one) to open it, or press ⌃⌥N.
- Music: what's playing in any app that shares it with macOS, with cover, play, pause, skip, seek and a sound output switch. Cover and moving bars beside the notch while it plays.
- File shelf: drop files on the notch, drag them out later, or AirDrop them. Remembers them across restarts.
- Calendar (optional): what's left today, a countdown before the next event and one-click Join.
- Volume and brightness (optional): in the notch instead of macOS's pop-up.
- Mirror: your camera, on only while the tab is open.
- Works on several displays at once, leaves a display while a full-screen app has it, and puts itself back after sleep or display changes.
- Signed in-app updates from GitHub Releases, daily check optional.
