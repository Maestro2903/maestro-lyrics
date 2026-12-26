<div align="center">

<img src="docs/maestro.svg" width="112" alt="Maestro icon" />

# Maestro Lyrics

Word-by-word lyrics on your Mac's screen, in time with Spotify and Apple Music. Lock screen included.

[![CI](https://github.com/Maestro2903/maestro-lyrics/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/Maestro2903/maestro-lyrics/actions/workflows/ci.yml) [![macOS 14+](https://img.shields.io/badge/macOS-14%2B-1b1a17?logo=apple&logoColor=white)](#requirements) [![Swift 5.9+](https://img.shields.io/badge/Swift-5.9%2B-F05138?logo=swift&logoColor=white)](Package.swift) [![Dependencies: none](https://img.shields.io/badge/dependencies-none-1d4b3a)](Package.swift) [![License: MIT](https://img.shields.io/github/license/Maestro2903/maestro-lyrics?color=e03c1f)](LICENSE) [![Last commit](https://img.shields.io/github/last-commit/Maestro2903/maestro-lyrics?color=efb92e)](https://github.com/Maestro2903/maestro-lyrics/commits/main)

[Install](#install) · [Styles](#styles) · [How it works](#how-it-works) · [Development](#development) · [Technical notes](docs/how-it-works.md)

</div>

<img src="docs/louder.webp" width="100%" alt="Turn it up louder, nobody is asleep: each word lands as cut-out paper letters" />

## Features

- Real per-word timing when the song has it, estimated from the song's own pace when it doesn't
- Draws above the lock screen, on every display
- Floating mini player with album art, controls and a scrubber
- Colours from the album cover, or your own
- Tamil, Hindi, Japanese and other scripts shown in Latin letters
- Corrects for speaker and Bluetooth delay
- Skips covers, remixes and karaoke versions, so you get the right lyrics or none

## Requirements

- macOS 14 Sonoma or later (Liquid Glass on 26 and up)
- The Spotify or Apple Music desktop app
- Xcode command line tools to build it: `xcode-select --install`

## Install

```bash
git clone https://github.com/Maestro2903/maestro-lyrics.git
cd maestro-lyrics
./build-app.sh
open Maestro.app
```

Play something, then allow Maestro to control Spotify or Music when macOS asks. It reads the track and position that way, and nothing shows up without it. If you said no, change it in **System Settings > Privacy & Security > Automation**.

Maestro lives in the menu bar. If the words run early or late, nudge them under **Timing**.

## Styles

<img src="docs/styles/fisheye.webp" width="49%" alt="Fisheye: the word being sung is the biggest" /> <img src="docs/styles/visual.webp" width="49%" alt="Visual: the words dance, moon and tonight each get a symbol" />
<img src="docs/styles/ransom-note.webp" width="49%" alt="Ransom Note: letters cut from magazines" /> <img src="docs/styles/kinetic.webp" width="49%" alt="Kinetic Motion: the line spreads out like a poster" />

| Style | What you get |
|---|---|
| Fisheye | The word being sung is biggest, the rest shrink away from it |
| Visual | Words with a matching SF Symbol get one |
| Fisheye Visual | Both of the above |
| Ransom Note | Letters cut out of magazines, reshuffled for each song |
| Ship | The column of words leans back in 3D |
| Kinetic Motion | A switch, not a style. Lays the line out like a poster, on top of any of these |

## How it works

```mermaid
flowchart LR
  P["Spotify / Music"] -- "AppleScript, every 0.4 s" --> R[NowPlayingReader]
  R --> C[PlaybackClock]
  R --> L[LyricsProvider]
  L <--> A[(LRCLIB)]
  L <--> B[(NetEase)]
  L --> W[WordInterpolator]
  D["CoreAudio delay"] --> S
  C --> S[SyncEngine]
  W --> S
  S --> O[OverlayController]
  O --> K["SkyLight space<br/>above the lock screen"]
  O --> F[Floating player]
```

The hard part is knowing where the song is. Spotify takes 10 to 60 ms to answer, and it varies. `PlaybackClock` keeps the last eight answers, trusts the ones that came back fastest, and drifts towards them so the words never jump. It's the same idea NTP uses. The output delay then comes off: about 40 ms on a MacBook's speakers, up to 250 ms on Bluetooth.

LRCLIB and NetEase are asked at the same time, and real word timings win. The numbers behind all this are in the [technical notes](docs/how-it-works.md).

## Development

```bash
swift build                          # compile check, doesn't touch Maestro.app
swift test                           # parser, song matching, clock, menu
./build-app.sh                       # release build of Maestro.app
tail -f ~/Library/Logs/Maestro.log   # track, lyric source, clock health
```

```
Sources/Maestro/
├── NowPlayingReader, PlaybackControl      talk to the player
├── PlaybackClock, AudioOutputLatency      where the song is right now
├── LyricsProvider, LrcLib, LyricsParser   find and read the lyrics
├── WordInterpolator, Romanizer            word timings, other scripts
├── SyncEngine                             ties it together
├── OverlayController, SkyLightOperator    windows and the lock screen
├── OverlayRoot, KineticCollage, Ransom*   the styles
├── FloatingPlayerView, GlassStyle         the mini player
└── AppDelegate, AppSettings               menu bar and preferences
Tests/MaestroTests/
```

SwiftUI and AppKit, no packages. Bugs and pull requests are welcome. For a wrong or missing song, include the matching lines from the log.

## Known limits

- The lock screen uses SkyLight, a private framework. That rules out the App Store, and a macOS update could break it. If it's missing, the overlay is a normal window.
- Builds are ad-hoc signed for your own Mac. Sharing one takes an Apple Developer ID and notarization.
- No browser or web player support, because there is nothing for AppleScript to ask.

## Credits

Lyrics from [LRCLIB](https://lrclib.net) and NetEase Cloud Music. Paper letters from Resource Boy's free ransom note pack, by way of [this experiment](https://anishfn.vercel.app/experiments/ransom-note). The build downloads them, and neither they nor any lyrics are kept in this repo. The lines in the pictures are made up.

## License

[MIT](LICENSE). Covers the code, not the lyrics or the letters.
