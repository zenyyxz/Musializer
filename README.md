# Musializer

A local music player I made for my iPhone using SwiftUI and xtool (no Xcode, built straight from Linux). It plays audio files stored locally on the phone and has most of the stuff I actually wanted in a music app.

## What it does

- plays local audio files (mp3, m4a, aac, wav, flac, alac, aiff, caf, m4b, opus)
- lets you import songs from the Files app or drop them straight into `On My iPhone > Musializer > Music`
- optional sync for non-DRM local songs from the iPhone Music library
- reads song title, artist, album, duration, and cover art (falls back to a simple icon if there's no art)
- full screen now playing view with blurred cover art background, lyrics, queue, song info card, and artist profile all inside the same screen
- swipe left/right on album art to skip songs, drag down to close
- lyrics support: checks embedded tags first, then local `.lrc`/`.txt` files, then fetches from lrclib.net and caches them offline
- long press a lyric line to make a shareable lyric card
- real-time FFT visualizer bars (no fake animation) and a 5-band equalizer in settings
- smooth draggable progress bar and matching volume bar (drag to move, tapping doesn't jump)
- background audio, lock screen controls, sleep timer, playback speed, crossfade, shuffle, repeat
- automatic Favorites playlist plus custom playlists
- remembers your last song and position when you reopen the app
- tracks actual listening time (skips don't count) in the "Your Replay" page
- customizable accent color, theme, visualizer style, haptics, and settings
- home screen and lock screen widgets

## Building it

I built this on Linux using `xtool` and Swift 6. You'll need:

- [xtool](https://github.com/xtool-org/xtool)
- Darwin Swift SDK installed via `xtool sdk install`
- an Apple ID logged in with `xtool auth login`
- an iPhone plugged in over USB

Then:

```bash
APPIMAGE_EXTRACT_AND_RUN=1 xtool dev
```

If you just want to check if it compiles without installing:

```bash
APPIMAGE_EXTRACT_AND_RUN=1 xtool dev build
```

## Notes

- I'm still learning iOS dev, so some parts of the code are probably messy.
- Free Apple IDs don't support App Groups, so the widgets won't sync live track updates between processes unless you add an App Group entitlement with a paid developer account.
- Because of an xtool bug where WidgetKit extensions get dead-stripped under `_NSExtensionMain`, `Package.swift` passes `-Xlinker -e -Xlinker _main` to keep the widget symbols alive.
- Online lyrics come from the public [LRCLIB](https://lrclib.net) API.

## License

MIT — see [LICENSE](LICENSE).
