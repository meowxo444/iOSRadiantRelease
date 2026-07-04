# 10.2.4 — YouLy+ settings tab inside TIDAL's native Settings scene

Adds a polished, native-feeling "YouLy+" section to TIDAL's Settings scene. Tapping it
pushes a `YLPSettingsViewController` with grouped sections for every tweakable knob the
user might want to adjust — and the surface is designed to grow as we add more features.

## What the user sees

Open TIDAL → Settings. At the **top** of the settings list (above TIDAL's own sections)
there's now a "YouLy+" section with a single row:

```
YouLy+
┌─────────────────────────────────────────┐
│ ♪  YouLy+ Lyrics                    >   │
│    Synced lyrics & karaoke               │
└─────────────────────────────────────────┘
```

Tapping the row pushes a grouped-style `YLPSettingsViewController` titled "YouLy+" with
five sections:

### 0. Lyrics Mode
A 4-segment control: **Word / Syllable / Line / Off**. This is the same mode the floating
lyrics-button cycles through, now exposed as a discoverable settings entry. Changes take
effect immediately (the mode button posts `kYLPModeChangedNotification`, which the karaoke
driver, injection path, and floating button all observe).

### 1. Audio Sync Offset
A slider from **-2.0s to +2.0s** with a live value label (`+0.30s`, `-1.20s`, etc.). The
value persists to `NSUserDefaults.syncOffset` and is picked up by `YLPPlaybackClock` on
its next 0.5s resync. Positive values advance the highlight (useful for Bluetooth latency
where the audible signal lags the decode position).

### 2. Preferred Source
A 4-segment control: **Auto / KPoe / Radiant / LRCLIB**. Persists to
`NSUserDefaults.preferredSource` and triggers an immediate `refreshFromNowPlaying` on the
controller so the next fetch uses the new provider priority.

### 3. Diagnostics
Four read-only rows showing the current playback session state:
- **Track** — from `MPNowPlayingInfoCenter`
- **Artist** — from `MPNowPlayingInfoCenter`
- **Lyrics source** — from `YLPController.currentLines.source` (e.g. "LyricsPlus (KPoe)", "LRCLIB", etc.)
- **Native pipeline** — pointer to the NSLog output from `YLPLogNativeLyricsPipeline`

Refreshed on every `viewWillAppear` so the values stay current.

### 4. About
Three static rows:
- **YouLy+ version** — `10.2.4 (build 7555)`
- **TIDAL build** — `2.148.2 (7555)`
- **Provider status** — `KPoe ✅ · LRCLIB ✅ · Radiant ❌`

## How it works (the interesting engineering)

### The problem: SettingsScene isn't its own data source

`SettingsScene` (`_TtC4WiMP13SettingsScene`, superclass `AbstractScene`) owns two lazy
ivars:
- `$__lazy_storage_$_tableView` at `+0x160`
- `$__lazy_storage_$_tableConfigurer` at `+0x168`

The `tableConfigurer` is a Swift class that wraps the `UITableViewDataSource` /
`UITableViewDelegate` protocols. So SettingsScene's class record has **zero**
`numberOfSectionsInTableView:` / `tableView:cellForRowAtIndexPath:` / etc. methods —
they live on the configurer, not the scene.

This means the standard tweak pattern (`%hook SettingsScene` + `numberOfSectionsInTableView:`
returning `orig + 1`) doesn't work. We'd be hooking methods that SettingsScene doesn't
implement.

### The solution: swizzle the tableConfigurer after it's wired up

`Tweak+Settings.xm` hooks `SettingsScene.viewDidLoad`. After `%orig` runs:
1. The lazy `$__lazy_storage_$_tableView` ivar is initialized.
2. We grab the tableView via KVC (`[scene valueForKey:@"tableView"]`), with a view-hierarchy
   search as fallback.
3. We read `tableView.dataSource` (the tableConfigurer) and `tableView.delegate` (often the
   same object).
4. We swizzle 6 `UITableViewDataSource` methods + 1 `UITableViewDelegate` method on the
   configurer's **class**:
   - `numberOfSectionsInTableView:` → return `orig + 1`
   - `tableView:numberOfRowsInSection:` → if section 0 (ours), return 1; else forward with `section - 1`
   - `tableView:cellForRowAtIndexPath:` → if section 0, return our "YouLy+ Lyrics" cell; else forward with adjusted indexPath
   - `tableView:titleForHeaderInSection:` → if section 0, return `@"YouLy+"`; else forward with `section - 1`
   - `tableView:titleForFooterInSection:` → if section 0, return nil; else forward
   - `tableView:heightForHeaderInSection:` → if section 0, return `UITableViewAutomaticDimension`; else forward
   - `tableView:didSelectRowAtIndexPath:` → if section 0, push `YLPSettingsViewController`; else forward with adjusted indexPath
5. Reload the tableView so the swizzled data source is queried.

### Crash-safety + idempotency

- **Per-tableView flag:** An associated-object flag on the tableView prevents double-injection
  if `viewDidLoad` fires twice (e.g. after a memory warning).
- **Per-class IMP cache:** The original IMPs are saved in a thread-safe `@synchronized` dict
  keyed by the configurer's class. We only swizzle each class once. If the same configurer
  class is reused across multiple settings sub-scenes (which it is — `AudioAndPlaybackScene`,
  `AccountScene`, etc. all use the same Swift `TableConfigurer` class), the cache hit means
  we don't double-replace.
- **dataSource-vs-delegate aliasing:** If `dataSource` and `delegate` are the same object
  (common in TIDAL's pattern), we don't overwrite the saved `didSelect` IMP on the second
  swizzle — the per-class cache key prevents it.
- **@try/@catch everywhere:** KVC failures, missing methods, and unexpected class layouts
  all degrade gracefully — the worst case is the section doesn't appear, not a crash.

### Forwarding pattern

For non-our sections, we adjust the indexPath (`section - 1`) before forwarding to the
original IMP. This is the standard "prepend a section" technique and works correctly with
TIDAL's existing data source — every original section is shifted down by one, every original
row keeps its row index, and the table view's internal indexPath tracking remains consistent.

## Why this is the right architecture for future expansion

The settings tab is designed to be the **single surface** for tweak configuration going
forward. Right now it exposes the 4 knobs that already existed as `NSUserDefaults` keys
plus diagnostics. Future iterations can add:

- **Per-provider toggles** (enable/disable KPoe mirrors, Radiant, LRCLIB individually)
- **Cache management** (clear cache, show cache size)
- **Karaoke styling** (sweep color, inactive opacity, font scale)
- **Native-lyrics-override policy** (always override / only when native has none / never override)
- **Force-refresh button** (re-fetch lyrics for current track)
- **Debug logging toggle** (enable verbose NSLog for the fetcher/driver/clock)
- **Direct provider testing** (paste a track URL, hit each provider, see which returned lyrics)

All of these fit naturally into the existing 5-section layout (or new sections can be
added by incrementing `kSectionCount` and adding rows). The `YLPSettingsViewController` is
a plain `UITableViewController`, so adding new cells is standard UIKit work — no Swift
ABI concerns, no ivar-offset juggling, no Logos `%hook` acrobatics.

## Files added

- `YLPSettingsViewController.h/m` — the settings panel (5 sections, grouped style)
- `YLPSettingsInjector.h/m` — the dataSource/delegate swizzle that prepends the entry section
- `Tweak+Settings.xm` — the Logos `%hook` on `SettingsScene.viewDidLoad`

## Makefile

Added `Tweak+Settings.xm`, `YLPSettingsViewController.m`, `YLPSettingsInjector.m` to
`YouLyPlusTidal_FILES`. No new frameworks needed — uses only UIKit + Foundation + MediaPlayer
(already linked).

## Not changed (deliberately)

- The floating mode button on the lyrics view is unchanged — it still cycles Word →
  Syllable → Line → Off. The settings tab is a *discoverable* alternative, not a replacement.
- The lyrics pipeline, karaoke overlay, playback clock, fetcher, and controller are unchanged.
- The Swift bridge is unchanged.
- arm64-only build target (no arm64e slice) — unchanged.
