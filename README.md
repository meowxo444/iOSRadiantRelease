# YouLy+ for TIDAL iOS — v10.2.4

A Theos-based iOS Substrate tweak that injects third-party synced lyrics + word-by-word
karaoke into TIDAL's native lyrics screen, plus a settings tab inside TIDAL's own Settings
scene. Targets **TIDAL 2.148.2 (build 7555)**, arm64, iOS 15+.

## What it does

- **Line-synced lyrics** from four providers (KPoe/LyricsPlus mirrors → Radiant/Atomix →
  LRCLIB → KPoe catalog-normalize), rendered in TIDAL's own `LyricsScene` so native sync,
  scroll, haptics, blur, and RTL all work unchanged.
- **Word-by-word karaoke sweep** overlaid on each native `LyricsCollectionViewCell` for
  providers that return syllable timing (KPoe `musixmatch-word`, Radiant `type:Word`).
  Lines without word data fall back to native line-only highlight.
- **Floating mode button** (top-right of the lyrics view) cycles Word → Syllable → Line → Off.
- **Settings tab** prepended to the top of TIDAL's Settings scene — lyrics mode, sync offset,
  preferred source, live diagnostics, and about info.
- **Crash-safe ivar access** throughout — runtime name lookup first, validated hardcoded
  offset fallback, `malloc_size` heap-object validation before every dereference.

## Current version: 10.2.4

### Recent changes

| Version | Summary |
|---------|---------|
| **10.2.4** | **YouLy+ settings tab** inside TIDAL's native Settings scene. New "YouLy+" section prepended via dataSource swizzle; tapping pushes `YLPSettingsViewController` with 5 sections (lyrics mode, sync offset, preferred source, diagnostics, about). |
| **10.2.3** | Fixed `NowPlayingMultiDirectionScene` mangling bug (length prefix `30` → `29`) so the landscape/carPlay lyrics-button hook actually installs. Added safe readers for `NowPlayingPremiumScene.lyricsService` (+0x1f0) and `.lyricsDataSource` (+0x188) with diagnostic logging. |
| **10.2.2** | Fixed the "lyrics override" overlap (auto-sync): shared de-dupe keys, forced re-inject path, per-cell desync guard with self-heal. |
| **10.2.1** | Lyrics-view polish: sync-coverage fix (alphanumeric syllable matcher), latent track-start crash fix (nil-existential guard on `timeElapsed`), per-frame overhead reduction, RTL active-line highlight. |

See [`docs/CHANGES_*.md`](docs/) for full details per version.

## File inventory

### Build configuration
| File | Role |
|------|------|
| `Makefile` | Theos build rules. Compiles the Swift bridge out-of-band (stdlib-only) and links it as an object file. |
| `control` | Debian package metadata. Version, dependencies (`mobilesubstrate`, `org.swift.libswift`). |
| `YLPTIDAL.plist` | MobileSubstrate filter — injects only into `com.aspiro.TIDAL`. |
| `YouLyPlusTidal.plist` | Duplicate filter plist (Theos naming convention). |

### Logos hooks (`.xm`)
| File | Lines | Hooks | Role |
|------|------:|------:|------|
| `Tweak.xm` | 569 | 5 | Core hooks: `LyricsScene`, `PlayerScene`, `PlayQueueManager`, `NowPlayingPremiumScene`, `NowPlayingMultiDirectionScene`. Track detection, lyrics injection, lyrics-button visibility, native-pipeline diagnostics. |
| `Tweak+Karaoke.xm` | 49 | 1 | `LyricsScene` karaoke hooks: `cellForItemAtIndexPath:`, `viewDidAppear:`, `viewDidDisappear:`. Wires the display-link sweep loop. |
| `Tweak+Settings.xm` | 28 | 1 | `SettingsScene.viewDidLoad` — entry point for the settings-tab injection. |

### Objective-C implementation (`.m`)
| File | Lines | Role |
|------|------:|------|
| `YLPController.m` | 235 | Track detection (MPNowPlayingInfoCenter + PlayerScene hooks), metadata cleaning, 2-confirmation debounce, NSCache, provider-fetch orchestration. |
| `YLPFetcher.m` | 560 | Provider waterfall: KPoe (4 mirrors) → Radiant/Atomix (2 endpoints) → LRCLIB (exact + search) → KPoe catalog-normalize. Abort-on-change, featuring-stripped retry, syllable builder. |
| `YLPKaraokeDriver.m` | 526 | Owns the `CADisplayLink` loop. Decorates native cells with `YLPKaraokeLineView`, drives the per-frame sweep, reconciles with native `focusedPosition`, self-heals override desync. |
| `YLPKaraokeLineView.m` | 441 | Per-line karaoke renderer. Two `CALayer`s + `CAShapeLayer` mask, `NSLayoutManager`-based text layout, precomputed geometry, monotonic sweep guard, RTL detection, alphanumeric syllable-to-text mapping. |
| `YLPPlaybackClock.m` | 236 | Frame-accurate playback position. Primary: `MediaController.timeElapsed` (with nil-existential guard). Fallback: `MPNowPlayingInfoCenter` + extrapolation. Anchor + host-clock interpolation, output-latency compensation. |
| `YLPModeButton.m` | 184 | Floating pill button (top-right of lyrics view). Cycles Word → Syllable → Line → Off. Persists to `NSUserDefaults`, posts `kYLPModeChangedNotification`. |
| `YLPSettingsViewController.m` | 345 | The settings panel — 5-section grouped `UITableViewController` (lyrics mode, sync offset, preferred source, diagnostics, about). |
| `YLPSettingsInjector.m` | 251 | Swizzles the `SettingsScene` tableView's dataSource/delegate to prepend the "YouLy+" section. Per-class IMP cache, per-tableView idempotency flag, `@try/@catch` everywhere. |
| `YLPModel.m` | 19 | `YLPLine`, `YLPResult`, `YLPSongInfo` (with `cacheKey` that buckets duration to 2s steps). |
| `YLPModel+Words.m` | 29 | `YLPWord` class + `YLPLine (Words)` category via associated objects. |
| `YLPRefresh.m` | 38 | UIKit refresh helper (`reloadData` + `invalidateLayout` + `layoutIfNeeded`) called from the Swift bridge via `@_silgen_name`. |

### Swift bridge
| File | Lines | Role |
|------|------:|------|
| `YLPSubtitleBridge.swift` | 222 | The only Swift file. Declares `YLPSubtitle { duration: Double; text: String }` (layout-identical to TIDAL's `LyricsSubtitle`), exports 3 C functions via `@_cdecl` (`ylp_apply_lyrics`, `ylp_native_line_count`, `ylp_clear_lyrics`). Stdlib-only — compiles out-of-band on Linux. |

### Headers (`.h`)
| File | Role |
|------|------|
| `YLPSafe.h` | Crash-safe raw-offset memory access: `YLPIsHeapObject`, `YLPSafeIvarObject`, `YLPFindCollectionView`, `YLPFindCellLabel`. The cross-cutting safety layer. |
| `YLPBridge.h` | C declarations for the Swift `@_cdecl` bridge. |
| `YLPController.h` | Track-detection + cache orchestration API. |
| `YLPFetcher.h` | Provider-waterfall API. |
| `YLPKaraokeDriver.h` | Display-link loop + cell decoration API. |
| `YLPKaraokeLineView.h` | Per-line karaoke renderer API. |
| `YLPModeButton.h` | Mode system (`YLPLyricsMode` enum, `YLPCurrentMode`/`YLPSetMode` C functions, `kYLPModeChangedNotification`). |
| `YLPModel.h` | Line-only lyrics model (`YLPLine`, `YLPResult`, `YLPSongInfo`, `YLPSyncType`). |
| `YLPModel+Words.h` | Syllable-timing extension (`YLPWord`, `YLPLine (Words)`). |
| `YLPPlaybackClock.h` | Frame-accurate playback clock API. |
| `YLPSettingsInjector.h` | Settings-tab injection API. |
| `YLPSettingsViewController.h` | Settings panel API. |

### Documentation (`docs/`)
| File | Role |
|------|------|
| `CHANGES_10.2.1.md` | Lyrics-view polish (sync coverage, track-start crash, per-frame overhead, RTL). |
| `CHANGES_10.2.2.md` | Override-overlap fix (shared de-dupe keys, forced re-inject, per-cell desync guard). |
| `CHANGES_10.2.3.md` | Landscape hook mangling fix + native lyrics pipeline visibility. |
| `CHANGES_10.2.4.md` | YouLy+ settings tab (dataSource swizzle injection, 5-section settings panel). |

## Architecture (4 layers)

```
┌──────────────────────────────────────────────────────────────────┐
│  Layer 4: SETTINGS TAB                                           │
│  Tweak+Settings.xm + YLPSettingsInjector + YLPSettingsViewController │
│  → prepends "YouLy+" section to TIDAL's Settings scene           │
├──────────────────────────────────────────────────────────────────┤
│  Layer 3: WORD-BY-WORD KARAOKE OVERLAY                           │
│  Tweak+Karaoke.xm + YLPKaraokeDriver + YLPKaraokeLineView        │
│  + YLPPlaybackClock + YLPModeButton                              │
│  → draws per-syllable CAShapeLayer sweep over native cells       │
├──────────────────────────────────────────────────────────────────┤
│  Layer 2: NATIVE LINE INJECTION                                  │
│  Tweak.xm + YLPSubtitleBridge.swift (stdlib-only) + YLPRefresh.m │
│  → materializes real Swift [LyricsSubtitle], writes ivars        │
├──────────────────────────────────────────────────────────────────┤
│  Layer 1: ORCHESTRATION + PROVIDER WATERFALL                     │
│  YLPController + YLPFetcher + YLPModel(+Words)                   │
│  → KPoe → Radiant → LRCLIB → KPoe-catalog-normalize             │
└──────────────────────────────────────────────────────────────────┘
```

## Build requirements

- **Theos** (rootless scheme, `THEOS_PACKAGE_SCHEME = rootless`)
- **iPhoneOS 16.5 SDK** (set as `SYSROOT` by Theos target makefiles)
- **Swift 5.8.1+** toolchain (for the stdlib-only bridge; the Makefile hardcodes the path
  at `SWIFTC` — adjust to match your install)
- **Target:** `arm64`, iOS 15.0+ (no arm64e slice)

```bash
# Build
make package FINALPACKAGE=1

# Install to device (adjust THEOS_DEVICE_IP / THEOS_DEVICE_PORT)
make install
```

## Verified ivar offsets (build 7555)

All offsets cross-verified against `class_ro_t` in the decrypted TIDAL binary:

| Class | Ivar | Offset | Size | Access |
|-------|------|--------|------|--------|
| `LyricsScene` | `lyricsSubtitleArray` | `0x130` | 8 B | Write (Swift bridge) |
| `LyricsScene` | `lyricsMode` | `0x122` | 1 B | Write (0=timeSynced, 1=manual) |
| `LyricsScene` | `isRightToLeft` | `0x121` | 1 B | Write |
| `LyricsScene` | `$__lazy_storage_$_collectionView` | `0xd8` | 8 B | Read + reloadData |
| `LyricsScene` | `focusedPosition` | `0x128` | 8 B | Read (karaoke driver) |
| `LyricsCollectionViewCell` | `label` | `0x8` | 8 B | Read + hide during sweep |
| `PlayerScene` | `lyricsButton` | `0x270` | 8 B | Read + make visible |
| `NowPlayingPremiumScene` | `playerScene` | `0x140` | 8 B | Read (find embedded PlayerScene) |
| `NowPlayingPremiumScene` | `lyricsDataSource` | `0x188` | 64 B | Read (v10.2.3+ diagnostic) |
| `NowPlayingPremiumScene` | `lyricsService` | `0x1f0` | 8 B | Read (v10.2.3+ diagnostic) |

> The Swift bridge resolves these by ObjC ivar **name** first (via
> `class_getInstanceVariable`), only falling back to the hardcoded constants. This means
> the tweak survives TIDAL updates that change offsets, as long as the property names stay
> the same.

## Known limitations

- **arm64 only** (no arm64e slice). Won't load on A12+ devices in their native arm64e mode
  without a separate arm64e build.
- **Hardcoded provider credentials.** The Radiant/Atomix `P-Access-Token-Id` and
  `P-Access-Token` are plaintext in `YLPFetcher.m`. Radiant is currently offline anyway.
- **Hardcoded ivar offsets** pinned to build 7555. Mitigated by runtime name lookup +
  `malloc_size` validation, but a TIDAL update that shifts fields could silently break
  injection.
- **Memory-unsafe Swift injection.** Writing a Swift array into a raw ivar slot is
  technically undefined behavior. Works under Swift 5's stable ABI but is fragile.
- **Synchronous network** on a background queue (semaphore-blocking). Functional but not
  idiomatic.

## License

Tweak source is provided as-is for personal use. The third-party lyric providers
(KPoe/LyricsPlus, Radiant/Atomix, LRCLIB) have their own terms of service — using this
tweak to fetch from them is at your own discretion.
