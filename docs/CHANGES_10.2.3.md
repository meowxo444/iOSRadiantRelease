# 10.2.3 — landscape hook fix + native lyrics pipeline visibility

Two changes. The first is a real bug fix that has been silently broken since 10.2; the
second adds diagnostic visibility into TIDAL's own native lyrics pipeline.

## 1. NowPlayingMultiDirectionScene mangling fix (the bug)

### Symptom
Since 10.2 the lyrics button has not been made visible in landscape / carPlay mode. The
`%hook _TtC4WiMP30NowPlayingMultiDirectionScene` block in `Tweak.xm` was dead code — it
never installed at runtime.

### Root cause
The Swift name-mangling format is `_TtC<module-len><module><class-len><class>`. The class
name `NowPlayingMultiDirectionScene` is **29 characters** long, so the correct mangled name
is `_TtC4WiMP29NowPlayingMultiDirectionScene`. The tweak had `30` in the length prefix,
which produced a class name that doesn't exist in the binary. Logos's `%hook` resolves the
class at load time via `objc_getClass(...)`; when that returns `nil` the hook silently
no-ops — no warning, no crash, just nothing.

Verified against `__objc_classlist` for build 7555: the actual class record is
`_TtC4WiMP29NowPlayingMultiDirectionScene`, `cls_ptr` in `__DATA_CONST`, with 21 ivars /
7 @objc properties / 37 methods. The mis-mangled `30` variant does not appear anywhere in
the binary.

### Fix
Single character: `30` → `29` in the `%hook` directive. The hook body is unchanged — it
mirrors the portrait `NowPlayingPremiumScene` hook (observer for `kYLPLyricsReadyNotification`
that re-asserts the lyrics button on the embedded `playerScene`).

## 2. Native lyrics pipeline visibility (the new feature)

### Background
`NowPlayingPremiumScene` (portrait) and `NowPlayingMultiDirectionScene` (landscape/carPlay)
each own two ivars that the original tweak never touched:

| Ivar | Offset | Size | Role |
|------|--------|------|------|
| `lyricsDataSource` | `+0x188` | 64 B | Swift existential/struct; the data source feeding the native `LyricsScene` |
| `lyricsService`    | `+0x1f0` | 8 B  | Swift class ref; TIDAL's native `LyricsService` instance |

Both verified against `class_ro_t` for build 7555. These give us early visibility into
TIDAL's native lyrics pipeline **before** the `LyricsScene` is presented — useful for:

- Detecting when TIDAL has its OWN synced lyrics for the current track (so we can defer
  to native in Line mode instead of always overriding).
- Logging what native resolved for debugging.
- Serving as a future hook surface if we want to extract or rewrite the native lyric
  payload before it reaches `LyricsScene`.

### Implementation
- Added three `kNowPlayingPremiumScene*Offset` constants in `Tweak.xm` (`0x140` for
  `playerScene`, `0x188` for `lyricsDataSource`, `0x1f0` for `lyricsService`).
- Added two static helpers, `YLPNativeLyricsService(id)` and `YLPNativeLyricsDataSource(id)`,
  that read each ivar via the standard `YLPSafe` pattern (runtime ivar name → validated
  raw offset → `malloc_size` heap-object check → nil on garbage). The `lyricsDataSource`
  ivar is a 64-byte Swift existential; we treat the first word as the object pointer,
  which is enough to identify the type and retain it for inspection.
- Added `YLPLogNativeLyricsPipeline(id)` — a one-per-instance diagnostic logger (throttled
  by an associated-object flag) that prints the class names of the wired-up `lyricsService`
  and `lyricsDataSource`. Called from `viewDidLoad` on both `NowPlayingPremiumScene` and
  `NowPlayingMultiDirectionScene`.

### Net effect
On first launch of the now-playing screen (portrait or landscape), the log now contains a
line like:

```
[YouLy+] native lyrics pipeline on _TtC4WiMP22NowPlayingPremiumScene:
  lyricsService=<...> (cls:_TtC4WiMP13LyricsService)
  lyricsDataSource=<...> (cls:_TtC4WiMP19LyricsDataSourceImpl)
```

This is purely additive — no existing behavior changes. It lays the groundwork for a
future iteration that reads the native lyric payload directly (e.g. via
`[lyricsService valueForKey:@"currentLyrics"]`) and uses it to seed or validate the
third-party fetch.

## Not changed (deliberately)
- The Swift bridge (`YLPSubtitleBridge.swift`) is unchanged — ivar offsets are still
  resolved at runtime via `class_getInstanceVariable` first, with the `0x130/0x122/0x121/
  0xd8` constants as fallbacks.
- The karaoke overlay (`YLPKaraokeDriver.m`, `YLPKaraokeLineView.m`) is unchanged.
- The playback clock (`YLPPlaybackClock.m`) is unchanged — the nil-`delegate` existential
  guard from 10.2.1 still does its job.
- arm64-only build target (no arm64e slice) — unchanged, still flagged.
