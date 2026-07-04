# 10.2.5 — Radiant/Atomix API: new credentials, platform param, critical time-unit fix

Three changes to the Radiant/Atomix provider. The first two are configuration; the third
is a critical bug fix that was preventing Radiant lyrics from syncing at all.

## 1. Updated credentials

The old tokens (`kRadiantTokenId = "58hy4s86"`, `kRadiantToken = "xjehy2lfg5h5mjwotoxrcqugam"`)
were for a now-revoked access grant. The API was returning `403 "Service State = Offline"`
for the entire atomix.one endpoint.

New credentials (provided by the user):
```
P-Access-Token-Id: n0dljcpl
P-Access-Token:    rlriifcvxdscpez4x2dnh2bdhm
```

Verified live: `HTTP 200` with full word-level syllable data for both *The Weeknd — Blinding
Lights* (35 lines, source: Apple) and *Post Malone — Sunflower* (48 lines, source: Deezer).

## 2. Platform query param

Changed `kRadiantPlatform` from `"YouLy+ TIDAL"` to `"rl-mobile-ios"`. The request URL now
reads:

```
https://api.atomix.one/rl-api?title=...&artist=...&platform=rl-mobile-ios&isrc=...&duration=...
```

Also added the `duration` query param (rounded to seconds) for better track matching — the
API uses it to disambiguate when multiple tracks share the same title.

## 3. Critical time-unit bug fix in `parseRadiant:`

### The bug

The old parser treated line-level `startTime` as **milliseconds** and divided by 1000:

```objc
double stMs = [(i[@"startTime"] ?: i[@"time"] ?: @0) doubleValue];
double st = stMs / 1000.0;   // ← WRONG
```

But the Radiant API returns `startTime` in **seconds** (e.g. `27.395`), not milliseconds.
Dividing by 1000 produced `0.027395` instead of `27.395` — every line appeared to start
at ~0 seconds.

### Impact

- **Native line sync completely broken for Radiant lyrics.** TIDAL's `LyricsScene` reads
  `lyricsSubtitleArray[i].duration` (which is the line start time in seconds) to decide
  which line to center and highlight. With all start times at ~0, the active-line resolver
  (`timeElapsedDidChangeWithScrolledToInitialPosition:`) would jump to the last line
  immediately and stay there.
- **Karaoke sweep partially broken.** The `YLPKaraokeDriver`'s `activeIndexForTime:`
  uses `lines[i].startTime` to pick the swept line. With wrong start times, the sweep
  would land on the wrong line. The syllable-level timing happened to work (because
  `YLPBuildSyllables`'s absolute-detection logic compensated), but the line-level
  activation was wrong.
- **The bug was invisible in the logs** — lyrics would load and display, they just
  wouldn't sync. This made it look like the provider was returning data but TIDAL's
  native sync was broken, when in fact the start times were just wrong.

### The fix

```objc
double st;
if (i[@"startTime"]) {
    st = [i[@"startTime"] doubleValue];      // already seconds
} else if (i[@"time"]) {
    st = [i[@"time"] doubleValue] / 1000.0;  // ms -> seconds (fallback for old API variants)
} else {
    st = 0;
}
```

`startTime` (the field the live API actually returns) is used directly without division.
The `time` fallback (used by some older API variants) is still divided by 1000 for
backward compatibility.

### Verification

Simulated both old and new parser against the live API response for *Blinding Lights*:

| Line | `startTime` (API) | Old parser | New parser |
|------|-------------------|------------|------------|
| 0    | `27.395`          | `0.027395` | `27.395`   |
| 1    | `30.189`          | `0.030189` | `30.189`   |
| 2    | `32.873`          | `0.032873` | `32.873`   |
| 3    | `38.466`          | `0.038466` | `38.466`   |
| 4    | `41.419`          | `0.041419` | `41.419`   |

Also verified that the syllable absolute-detection in `YLPBuildSyllables` now works
correctly: with the fixed `lineStartSec = 27.395`, the check
`syllable.time/1000 >= lineStartSec - 0.05` evaluates to `27.395 >= 27.345` → `YES`
(absolute), which is correct — Radiant syllable times are absolute milliseconds.

## 4. Removed dead kineticsand.net fallback

The `rl-api.kineticsand.net/lyrics` no-auth endpoint has been permanently returning
`503 "no available server"` since the original analysis. Keeping it in the endpoint list
added 8 seconds of wasted timeout per Radiant fetch attempt (the semaphore blocks until
the timeout expires). Removed it — atomix.one is now the sole Radiant endpoint, and the
KPoe + LRCLIB providers remain as higher-level fallbacks in the waterfall if atomix is
unreachable.

## API response format (documented for future reference)

Verified live against `api.atomix.one/rl-api` with the new token:

```json
{
  "type": "Word",
  "data": [
    {
      "text": "I been tryna call",
      "startTime": 27.395,          ← SECONDS (line-level)
      "duration": 1.565,             ← SECONDS
      "endTime": 28.96,              ← SECONDS
      "syllabus": [                  ← MILLISECONDS (syllable-level)
        { "text": "I ", "time": 27395, "duration": 154, "isBackground": false },
        { "text": "been ", "time": 27549, "duration": 191, "isBackground": false },
        ...
      ],
      "element": { "key": "L1", "singer": "v1", "songPartIndex": 0 },
      "translation": null
    }
  ],
  "metadata": {
    "source": "Apple",
    "language": "en",
    "songWriters": ["Abel Tesfaye", ...],
    "songParts": [
      { "name": "Verse", "time": 27395, "duration": 21226 },
      { "name": "Chorus", "time": 60964, "duration": 23371 },
      ...
    ],
    "totalDuration": "3:20.046"
  }
}
```

Key observations:
- Line-level times are **seconds** (Float).
- Syllable-level times are **milliseconds** (Int).
- `metadata.source` varies: "Apple", "Deezer", etc. — the provider's upstream source.
- `element.songPartIndex` identifies verse/chorus/bridge sections.
- `translation` is `null` for English tracks but may be non-null for translated lyrics
  (future feature opportunity).
- `metadata.songParts` gives the song structure with timestamps (future feature
  opportunity for a song-map view).

## Files changed

- `YLPFetcher.m` — updated `kRadiantTokenId`, `kRadiantToken`, `kRadiantPlatform`;
  removed kineticsand endpoint; added `duration` query param; fixed `parseRadiant:`
  time-unit bug; documented the API response format in comments.
- `control` — version bumped to 10.2.5; description updated.
- `Tweak.xm` — constructor log bumped to v10.2.5.

## Not changed (deliberately)

- The `x-client-ip` header is still sent on authenticated requests. Testing showed the
  new token works without it, but it's kept for rate-limit compliance — the API silently
  ignores it if not needed.
- The KPoe and LRCLIB providers are unchanged.
- The Swift bridge, karaoke overlay, playback clock, settings tab, and all hooks are
  unchanged.
