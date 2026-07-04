// Tweak+Settings.xm — hooks TIDAL's SettingsScene to inject a "YouLy+" section.
//
// SettingsScene (_TtC4WiMP13SettingsScene) is the root settings view controller. Its
// viewDidLoad (imp=0x1005588e0) builds the table view and wires up its tableConfigurer
// (a Swift class that acts as the data source + delegate). After %orig runs, the lazy
// $__lazy_storage_$_tableView ivar is initialized and we can swizzle the data source
// to prepend our section.
//
// The actual injection logic lives in YLPSettingsInjector. This file just provides the
// Logos %hook entry point and forwards to the injector.

#import <UIKit/UIKit.h>
#import "YLPSettingsInjector.h"

%hook _TtC4WiMP13SettingsScene

- (void)viewDidLoad {
    %orig;
    // Inject after %orig so the tableView ivar is initialized.
    @try {
        [YLPSettingsInjector injectIntoSettingsScene:self];
    } @catch (NSException *e) {
        NSLog(@"[YouLy+] settings injection failed: %@", e);
    }
}

%end
