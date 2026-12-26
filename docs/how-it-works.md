# How Maestro works

[Back to the README](../README.md)

## The parts

| File | What it does |
|---|---|
| `NowPlayingReader` | Asks Spotify and Music what is playing, over AppleScript |
| `PlaybackClock` | Turns those late, uneven answers into a smooth clock |
| `AudioOutputLatency` | Reads how late the speakers or headphones are, from CoreAudio |
| `LyricsProvider`, `LrcLib` | Ask both lyric sources at once and check that the song is right |
| `LyricsParser` | Reads the two formats, `yrc` (each word) and `lrc` (each line), and drops the credits |
| `WordInterpolator` | Works out word timings when a source only has lines |
| `Romanizer` | Other scripts to Latin letters |
| `SyncEngine` | Ties it together: the song, its lyrics, the line and the moment |
| `OverlayController` | The windows: one for each display, or the floating player |
| `SkyLightOperator` | Lifts a window above the lock screen |
| `OverlayRoot`, `KineticCollage`, `RansomView` | The styles |
| `FloatingPlayerView`, `GlassStyle` | The floating player |
| `ArtworkColorSync` | Colors from the album cover |

## The clock

Everything a script reads from a player is a separate message, and each takes time. Reading seven things at once took 103 to 152 ms, with the position somewhere near the start, so lyrics ran 50 to 90 ms late.

- **The position is read alone,** which takes 19 to 57 ms, and is stamped with the middle of that time. Everything else is a second script.
- **The quickest answers win.** The clock keeps the last eight and uses the middle one of the three fastest. Those can be wrong by the least.
- **It drifts, it doesn't jump.** Corrections are spread out at 0.15 seconds a second. Only a real jump, such as a seek, is followed at once.
- **Then the speaker's delay comes off:** about 40 ms on a Mac's own speakers, and 150 to 250 ms on Bluetooth.

In a simulation with the measured jitter the clock is 3 to 5 ms off, and 95% of the time within 18 ms.

## Finding the right lyrics

LRCLIB is dependable but has a time for each line only. NetEase often has one for each word. Both are asked at once, and real word timings win.

- **Titles are cleaned first.** "(feat. …)" and "- Remastered 2011" send a search the wrong way.
- **The title and the length must both fit.** An exact title may be up to 20 seconds off. A title that only contains the right one must be within 5 seconds.
- **Other recordings are refused:** cover, remix, live, karaoke, sped up, and the Chinese words for them.
- **No cookies for NetEase.** Its first answer sets one, and every search that sends it back returns ten unrelated songs.
- **It waits 0.8 seconds after a track changes.** For a moment players report the new title with the old length. A failed search is tried three more times.

## Word timings for lines

Singing speed differs too much between songs for one number: the middle value runs from about 98 to 193 ms a letter. So each song sets its own. Its median is the usual pace, and its upper quartile is the slowest it really sings. A line slower than that has a pause in it, and its words are not stretched over the pause.

An empty timestamp in the lyrics marks where a line ends, so words don't stretch into an instrumental.

## Above the lock screen

A normal window can't do it, whatever its level. Maestro makes a space with SkyLight, a private framework, sets it above the lock screen and moves its window there:

`SLSSpaceCreate` → `SLSSpaceSetAbsoluteLevel` → `SLSSpaceAddWindowsAndRemoveFromSpaces` → `SLSShowSpaces`

Each is looked up while running. If one is missing the window stays an ordinary one and nothing crashes.

The clock and password field are drawn on the same level as the wallpaper, so darkening the wallpaper covers them too. That is why there are three ways to do it, and why it is off at first.

## Things that will catch you

- **`st` is a reserved word in AppleScript.** `set st to …` doesn't compile, and the error is easy to miss.
- **`swift build` doesn't change the app you are running.** `build-app.sh` does; quit Maestro and open it again.
- **Turning a view doesn't change its size.** Tilted paper letters need extra room, or they overlap.
- **A display link stops with its view.** After a change of windows it has to be attached again, or the lyrics freeze.

## The pictures

They are recorded from the app's own views, singing made-up words. This writes a folder of frames for each, which `img2webp` joins:

```bash
./fetch-assets.sh
MAESTRO_PICTURES=pictures swift test --filter PictureTests
img2webp -loop 0 -lossy -q 72 -d 50 pictures/fisheye/*.png -o docs/styles/fisheye.webp
```
