// YLPSettingsInjector.h — prepends a "YouLy+" section to TIDAL's SettingsScene table view.
//
// PROBLEM: SettingsScene (_TtC4WiMP13SettingsScene) doesn't implement UITableViewDataSource
// itself. It owns a `$__lazy_storage_$_tableConfigurer` (a Swift class that wraps the data
// source/delegate). So we can't %hook UITableViewDataSource methods on SettingsScene directly.
//
// SOLUTION: Hook SettingsScene.viewDidLoad. After %orig runs, the lazy tableView ivar is
// initialized. We grab the tableView via KVC, read its `dataSource` object, and SWIZZLE
// that object's UITableViewDataSource methods to prepend our section. The swizzle uses
// original-imp forwarding (we call the original implementation for sections/rows that
// aren't ours, with the original indexPath) so TIDAL's settings remain fully functional.
//
// The injected section has ONE row: "YouLy+ Lyrics" with a chevron. Tapping it pushes
// YLPSettingsViewController onto the same UINavigationController that SettingsScene uses.

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface YLPSettingsInjector : NSObject

/// Call from -[SettingsScene viewDidLoad] (after %orig). Locates the tableView, swizzles
/// its dataSource to prepend our section, and swizzles the delegate to handle taps.
/// Safe to call multiple times — uses a flag on the tableView to avoid double-swizzling.
+ (void)injectIntoSettingsScene:(id)settingsScene;

@end

NS_ASSUME_NONNULL_END
