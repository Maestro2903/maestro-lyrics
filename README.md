<p align="center">
  <img src="docs/icon.svg" width="104" height="104" alt="Maestro" />
</p>

<h1 align="center">Maestro Lyrics</h1>

<p align="center">
  Every word as it's sung, over your Mac. The lock screen too.<br />
  A menu bar app for Spotify and Apple Music.
</p>

<p align="center">
  <a href="#styles"><strong>Styles</strong></a> ·
  <a href="#install"><strong>Install</strong></a> ·
  <a href="#how-it-stays-in-time"><strong>How it stays in time</strong></a> ·
  <a href="docs/how-it-works.md"><strong>Technical guide</strong></a>
</p>

<p align="center">
  <a href="https://github.com/Maestro2903/maestro-lyrics/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/Maestro2903/maestro-lyrics/actions/workflows/ci.yml/badge.svg?branch=main" /></a>
  <img alt="macOS 14 or later" src="https://img.shields.io/badge/macOS-14+-000000?style=flat&logo=apple&logoColor=white" />
  <img alt="Swift" src="https://img.shields.io/badge/Swift-SwiftUI_+_AppKit-F05138?style=flat&logo=swift&logoColor=white" />
  <img alt="No dependencies" src="https://img.shields.io/badge/dependencies-none-2ea44f?style=flat" />
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/license-MIT-blue?style=flat" /></a>
</p>

<p align="center">
  <img src="docs/cover.webp" alt="The words of a line built up from cut-out paper letters, the last one large on a white strip" width="100%" />
</p>

## Styles

Pick one from the menu bar. It changes while the song plays.

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/fisheye.webp" alt="Five words in a column, the one being sung large on a blue strip" />
      <p><b>Fisheye</b><br />The word being sung is the biggest. The others get smaller as they move away.</p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/visual.webp" alt="The word moon with a moon beside it" />
      <p><b>Visual</b><br />Words that can be a picture get one. There is a Fisheye version too.</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/ransom-note.webp" alt="Words made of letters cut from magazines" />
      <p><b>Ransom Note</b><br />Every letter is a photo of a real paper cutting, chosen again for each song.</p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/kinetic.webp" alt="Words of different sizes spread out like a poster" />
      <p><b>Kinetic Motion</b><br />Works with any style. Each word lands in its own place until the line is a poster.</p>
    </td>
  </tr>
</table>

There is also **Ship**, a drifting 3D wall of words.

## What it does

- **On the lock screen:** full-screen lyrics while your Mac is locked, with an optional dark background
- **While you work:** a small floating player with the album art, the controls and the current line
- **Colors from the album:** taken from its cover, or pick your own
- **Any script:** Tamil, Hindi, Japanese and others can be shown in Latin letters
- **Every screen:** one overlay on each display, and each can be turned off
- **The right song or nothing:** covers, remixes and karaoke versions are refused, so you never get someone else's lyrics

## Install

You need macOS 14 or later and Xcode's command line tools. The floating player uses Liquid Glass on macOS 26 and a plain blur before that.

```bash
git clone https://github.com/Maestro2903/maestro-lyrics.git
cd maestro-lyrics
./build-app.sh
open Maestro.app
```

Play a song. macOS asks whether **Maestro may control Spotify or Music**: say yes, as that is how it knows what is playing. You can change it later in System Settings > Privacy & Security > Automation.

Maestro lives in the menu bar, with no Dock icon. If the words are early or late, use **Timing** in its menu.

## How it stays in time

```mermaid
flowchart LR
  player["Spotify or Music<br/>asked every 0.4 s"] --> clock["Clock<br/>filters out the jitter"]
  clock --> now(["The word<br/>being sung"])
  speaker["Speaker delay<br/>40 ms, or 250 on Bluetooth"] --> now
  song["Song title,<br/>artist, length"] --> find["LRCLIB and NetEase<br/>asked together"]
  find --> words["Real word timings,<br/>or worked out from<br/>the song's own pace"]
  words --> now
```

- **The clock is measured, not guessed.** Players answer 10 to 60 ms late and never by the same amount. Maestro trusts the quickest answers, as network time does, and drifts towards them so nothing twitches.
- **It counts the speaker.** Bluetooth can play a quarter of a second late. Maestro reads the delay from macOS and takes it off.
- **It learns how fast the song is.** Some lyrics only have a time for each line. The words are then spaced by that song's own speed.

The [technical guide](docs/how-it-works.md) has the measurements and the code map.

## Good to know

- **It uses a private part of macOS** (SkyLight) to draw above the lock screen, so it can't be on the App Store, and a macOS update could break that part. If it is missing, the lyrics simply stay off the lock screen.
- **The build is signed for your own Mac.** Giving it to others needs an Apple Developer ID.
- **Lyrics belong to their owners.** They are fetched when you play a song, and none are stored here.

## Development

```bash
swift test                           # parsing, song matching, the clock, the menu
tail -f ~/Library/Logs/Maestro.log   # what it found, and from where
```

## Credits

Lyrics from [LRCLIB](https://lrclib.net) and NetEase Cloud Music. The paper letters are from Resource Boy's royalty-free ransom note pack, through [this experiment](https://anishfn.vercel.app/experiments/ransom-note); the build downloads them, and they are not in the repository. The words in the pictures were written for this page.

[MIT](LICENSE), for the code only.
