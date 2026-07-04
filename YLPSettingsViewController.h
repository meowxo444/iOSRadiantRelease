// YLPSettingsViewController.h — the YouLy+ settings panel, pushed from TIDAL's SettingsScene.
//
// This is the tweak's user-facing configuration UI. It's a grouped-style UITableViewController
// that reads/writes the same NSUserDefaults suite the rest of the tweak uses
// (com.aspiro.TIDAL.youlyplus), so changes take effect immediately — the karaoke driver,
// playback clock, fetcher, and injection path all observe the same keys.
//
// Sections (v10.2.4):
//   0. Lyrics Mode          — Word / Syllable / Line / Off (segmented control)
//   1. Sync Offset          — slider -2.0s .. +2.0s (live value label)
//   2. Preferred Source     — Auto / KPoe / Radiant / LRCLIB (segmented control)
//   3. Diagnostics          — current track, current lyrics source, native pipeline status
//   4. About                — tweak version, TIDAL build, provider status
//
// The controller is designed to be pushed onto the same UINavigationController that
// SettingsScene uses, so it inherits TIDAL's navigation bar styling and back-button behavior.

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface YLPSettingsViewController : UITableViewController

/// Convenience constructor.
+ (instancetype)controller;

@end

NS_ASSUME_NONNULL_END
