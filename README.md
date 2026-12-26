<img src="docs/maestro.svg" width="88" alt="" />

# Maestro Lyrics

Puts the lyrics on your Mac's screen, one word at a time, as they're sung. Works with Spotify and Apple Music, and it keeps going when the Mac is locked.

<img src="docs/louder.webp" width="100%" alt="Turn it up louder, nobody is asleep: each word lands as cut-out paper letters" />

That's the app drawing, not a mockup. The colours come from the album cover, or you pick them.

## Install

Needs macOS 14 and Xcode's command line tools.

```bash
git clone https://github.com/Maestro2903/maestro-lyrics.git
cd maestro-lyrics
./build-app.sh
open Maestro.app
```

Play something. macOS will ask if Maestro can control Spotify or Music. Say yes, or it has no idea what's playing.

It sits in the menu bar, no Dock icon. Words early or late? **Timing**, in the menu.

## Styles

<img src="docs/styles/fisheye.webp" width="49%" alt="Fisheye: the word being sung is the biggest" /> <img src="docs/styles/visual.webp" width="49%" alt="Visual: the words dance, moon and tonight each get a symbol" />
<img src="docs/styles/ransom-note.webp" width="49%" alt="Ransom Note: letters cut from magazines" /> <img src="docs/styles/kinetic.webp" width="49%" alt="Kinetic Motion: the line spreads out like a poster" />

Fisheye, Visual, Ransom Note, and Kinetic Motion, which goes on top of any of the others. There's also Ship, which leans the words back in 3D, and a Fisheye with symbols.

If you're trying to work, switch to the floating window. It has the album art, play and skip, and the current line.

Tamil, Hindi, Japanese and the rest can be shown in Latin letters, so you can sing along to things you can't read.

## Getting the timing right

Spotify answers "where are you in the song?" 10 to 60 ms late, and never by the same amount twice. So Maestro keeps the last eight answers, trusts the fastest ones, and drifts towards them instead of jumping. Then it takes off the delay of whatever you're listening on: about 40 ms on a MacBook's speakers, up to 250 on Bluetooth.

Lyrics come from [LRCLIB](https://lrclib.net) and NetEase, asked at the same time. Some songs have a time for every word. The others only have one per line, so the words are spaced using that song's own speed.

If it can't find the right song it shows nothing. You won't get the karaoke version's lyrics.

Measurements and a map of the code are in [how it works](docs/how-it-works.md).

## Before you build on it

The lock screen part uses SkyLight, a private macOS framework. That rules out the App Store, and any macOS update could break it. If it goes missing you just get a normal window.

The build is only signed for your own Mac. To hand it to someone else you need an Apple Developer ID.

```bash
swift test
tail -f ~/Library/Logs/Maestro.log   # what it found, and where
```

## Credits

The paper letters are from Resource Boy's free ransom note pack, by way of [this experiment](https://anishfn.vercel.app/experiments/ransom-note). The build script downloads them; they aren't in this repo, and neither are any lyrics. The lines in the pictures are made up.

[MIT](LICENSE), for the code.
