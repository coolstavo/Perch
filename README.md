<div align="center">

<img src="docs/icon.png" width="128" alt="Perch icon">

# Perch

**A little companion that lives in your MacBook's notch.**

Music, timers, a translator, your files and your Claude Code agents, one hover away.

![macOS 26+](https://img.shields.io/badge/macOS-26%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/Swift-SwiftUI-F05138?logo=swift&logoColor=white)

<img src="docs/nook.png" width="820" alt="Perch open: music player, timer and translator">

</div>

Perch is a personal project. Hover the notch (or the small handle on a Mac without one) and it opens into a panel of widgets and tools. When it is closed, it shows what is going on right now: the song that is playing, a running timer, how many agents are working.

## What it does

| | |
|---|---|
| 🎵 **Music** | Big album art with a glow in the cover's colours, scrubber, controls and synced lyrics. Works with Spotify and Apple Music |
| ⏱️ **Timer** | Progress ring, presets and a Pomodoro mode that cycles focus sessions and breaks |
| 🌐 **Translate** | Claude, Google or Apple on-device translation, with furigana and romaji for Japanese |
| 📅 **Calendar** | Today and the next seven days, with a countdown to your next event |
| ✅ **To-do and notes** | A quick task list with progress, and up to six pages of notes |
| 🪞 **Mirror** | Check your camera, flip it, take a snapshot |
| 📥 **Tray** | Drag files onto the notch to stash them, drag them back out, AirDrop them or convert them |
| 📋 **Clipboard** | Your recent copies, one click to copy again |
| 🖥️ **Terminal and prompter** | Run quick shell commands, or scroll a script while you record |
| ✨ **Claude Code agents** | See how many agents are working and what they are doing, and approve permission requests from the notch |

### Live activities

The closed notch stays quiet until something happens:

- **Now playing**, a **running timer** and **working agents** sit side by side when several are busy at once.
- **Volume, brightness, battery, Bluetooth** and finished tasks show up briefly as small icons.
- The agent count comes with a pixel buddy. Pick the Tokyo Tower, a bird, a little wyrm, or your own picture.

<div align="center">
<img src="docs/live.png" width="520" alt="The closed notch showing music, a timer and two working agents">
<br><sub>Music, a timer and two agents, all live at once</sub>
</div>

### Make it yours

Open Settings (the gear) to choose:

- **Material**: solid black, a dark frosted blur, or real Liquid Glass. The notch stays black unless you tint it.
- **Accent colour**: six colours, or match the album art.
- **Tint**: colour all of Perch (panel, cards, buttons and the closed notch) in your accent colour or any colour you like, as strong or as faint as you want.
- **Motion**: snappy, smooth or bouncy.
- **Size and corners**: three panel sizes and a roundness slider.
- **Widgets and tabs**: turn each one on or off and reorder the widgets.

<div align="center">
<img src="docs/settings.png" width="820" alt="Perch settings">
</div>

### Tint

Settings › Look › Notch tint colours all of Perch: the panel, the cards, the buttons, a soft glow around it and the closed notch. Follow your accent colour, or pick any colour with the hue slider and set how strong it is.

<div align="center">
<img src="docs/tint.png" width="820" alt="Perch tinted blue">
<br><sub>A custom blue tint</sub>
<br><br>
<img src="docs/tint-colours.png" width="620" alt="Perch tinted to match the album art, pink and green">
<br><sub>Following the album art, pink and green</sub>
<br><br>
<img src="docs/tint-closed.png" width="440" alt="The closed notch tinted three ways">
<br><sub>The closed notch, tinted too</sub>
<br><br>
<img src="docs/tint-settings.png" width="820" alt="The tint controls in Settings">
<br><sub>The tint controls in Settings</sub>
</div>

### Translate

The Translate tab is the full [TranslateBar](https://github.com/coolstavo/TranslateBar) translator, with readings above kanji and romaji underneath.

<div align="center">
<img src="docs/translate.png" width="820" alt="The Translate tab translating English to Japanese with furigana and romaji">
</div>

## Install

You need a Mac on **macOS 26 or later** (Apple silicon or Intel).

1. Download [**Perch.zip**](https://github.com/coolstavo/Perch/releases/latest/download/Perch.zip) and unzip it.
2. Drag **Perch.app** into your Applications folder and open it.
3. The first time, macOS says it cannot verify the app, because Perch is not signed with a paid Apple developer account. Open **System Settings › Privacy & Security**, scroll down and click **Open Anyway**.

Perch then lives in your notch. Turn on "Launch at login" in its Settings (the gear), and quit it from the bird icon in the menu bar.

### Build it yourself

With the Xcode command line tools installed (`xcode-select --install`):

```bash
git clone https://github.com/coolstavo/Perch.git
```

```bash
cd Perch && ./build.sh run
```

That builds `Perch.app` in the project folder and launches it. `./release.sh` builds the universal zip for a release.

GitHub also builds the zip on every push. To publish a release, add its notes under a new version heading in `CHANGELOG.md` and push a tag such as `v0.3.0`: the release is created with the zip attached.

## Permissions

macOS asks for each of these the first time the matching feature is used. Decline one and only that feature stays off.

| Permission | Used for |
|---|---|
| Automation (Spotify, Music) | Reading the current song and controlling playback |
| Calendar | Showing your events |
| Camera | The mirror |
| Bluetooth | Showing when a device connects |
| Downloads folder | The optional "Downloads activity" |
| Keychain | Reading translation API keys saved by TranslateBar |

If you build Perch yourself, macOS asks again after every rebuild.

## Claude Code agents

Turn on **Settings › Perch › Claude Code approvals** and Perch adds a few hooks to `~/.claude/settings.json` (a backup is saved next to it, and your other hooks are left alone). From then on:

- Every Claude Code session reports what it is doing to Perch on `127.0.0.1:47821`. Nothing leaves your Mac.
- Permission requests appear in the notch with **Allow**, **Deny** and **Ask me there**.
- If Perch is not running, Claude Code behaves exactly as before.

Turn the switch off to remove the hooks again.

## Good to know

- **Lyrics** are looked up on [lrclib.net](https://lrclib.net), so the song title and artist are sent there, and only while the lyrics button is on.
- **Clipboard history** is saved in Perch's preferences in plain text.
- **Translation with Claude or Google** needs your own API key. Add it in [TranslateBar](https://github.com/coolstavo/TranslateBar); Perch reads the same Keychain entry. Apple's on-device engine needs no key.
- **Brightness** uses a private macOS interface and may stop working after a system update.

## How it is built

A Swift package with SwiftUI and AppKit, no dependencies.

| File | What is in it |
|---|---|
| `Sources/Perch/App.swift` | Settings, the notch window, hover and click-through logic |
| `Sources/Perch/NotchView.swift` | The notch shape, live activities, tab bar and pixel buddies |
| `Sources/Perch/Widgets.swift` | Music, calendar, to-do, timer, notes and mirror |
| `Sources/Perch/Tabs.swift` | Tray, clipboard, prompter, terminal and Settings |
| `Sources/Perch/Services.swift` | Media, calendar, battery, volume, Bluetooth and stores |
| `Sources/Perch/Extras.swift` | Claude Code agents, lyrics, file conversion |
| `Sources/Perch/TranslateBar/` | The translator, shared with [TranslateBar](https://github.com/coolstavo/TranslateBar) |
| `Tools/make-icon.swift` | Draws the app icon |
| `Tools/screenshots.sh` | Captures the tint screenshots in demo mode (run by GitHub on a Mac) |

## Credits

Made by [Gustavo](https://github.com/coolstavo). Inspired by the notch companion apps that came before it; Perch is an independent project and is not affiliated with any of them.
