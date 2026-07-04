// YLPSettingsInjector.m — swizzle-based section injection into TIDAL's SettingsScene.
//
// The swizzle intercepts 5 UITableViewDataSource methods + 1 UITableViewDelegate method.
// For each, we check whether the indexPath/section is OURS (section 0, the prepended one).
// If ours, return our value. If not, offset the indexPath down by 1 section and forward
// to the original implementation.
//
// All swizzled methods are stored as IMPs in a static dict keyed by the dataSource object's
// class, so we only swizzle once per class. A per-tableView associated-object flag prevents
// double-injection if viewDidLoad fires twice (e.g. after a memory warning).

#import "YLPSettingsInjector.h"
#import "YLPSettingsViewController.h"
#import <objc/runtime.h>
#import <objc/message.h>

static const void *kYLPInjectedKey = &kYLPInjectedKey;

// Per-class cache of original IMPs (so we don't swizzle the same class twice).
// Key: Class (the dataSource's class). Value: NSDictionary mapping selector -> original IMP.
static NSMutableDictionary<NSValue *, NSDictionary<NSString *, NSValue *> *> *sOrigIMPs;
static dispatch_once_t sSwizzleOnce;

// Selectors we intercept on the dataSource.
static NSString *const kSelNumberOfSections   = @"numberOfSectionsInTableView:";
static NSString *const kSelNumberOfRows       = @"tableView:numberOfRowsInSection:";
static NSString *const kSelCellForRowAtIndexPath = @"tableView:cellForRowAtIndexPath:";
static NSString *const kSelTitleForHeader     = @"tableView:titleForHeaderInSection:";
static NSString *const kSelTitleForFooter     = @"tableView:titleForFooterInSection:";
static NSString *const kSelHeightForHeader    = @"tableView:heightForHeaderInSection:";
// Selectors we intercept on the delegate.
static NSString *const kSelDidSelect          = @"tableView:didSelectRowAtIndexPath:";

// Our injected section sits at index 0; TIDAL's original sections are shifted down by 1.
static const NSInteger kOurSection = 0;

#pragma mark - Original-IMP lookup

static IMP orig_imp(id dataSource, NSString *selName) {
    @synchronized(sOrigIMPs) {
        NSValue *clsKey = [NSValue valueWithNonretainedObject:object_getClass(dataSource)];
        NSDictionary *d = sOrigIMPs[clsKey];
        NSValue *v = d[selName];
        return v ? [v pointerValue] : NULL;
    }
}

#pragma mark - Swizzled UITableViewDataSource implementations

// numberOfSectionsInTableView: → original + 1
static NSInteger swiz_numberOfSections(id self, SEL _cmd, UITableView *tv) {
    IMP orig = orig_imp(self, kSelNumberOfSections);
    if (!orig) return 1;
    NSInteger n = ((NSInteger (*)(id, SEL, UITableView *))orig)(self, _cmd, tv);
    return n + 1;
}

// tableView:numberOfRowsInSection: → our section has 1 row; else forward with adjusted section
static NSInteger swiz_numberOfRows(id self, SEL _cmd, UITableView *tv, NSInteger section) {
    if (section == kOurSection) return 1;
    IMP orig = orig_imp(self, kSelNumberOfRows);
    if (!orig) return 0;
    return ((NSInteger (*)(id, SEL, UITableView *, NSInteger))orig)(self, _cmd, tv, section - 1);
}

// tableView:cellForRowAtIndexPath: → our section returns our cell; else forward with adjusted path
static UITableViewCell *swiz_cellForRow(id self, SEL _cmd, UITableView *tv, NSIndexPath *ip) {
    if (ip.section == kOurSection) {
        // Build our cell — "YouLy+ Lyrics" with a chevron and a small subtitle.
        NSString *reuse = @"ylp_settings_entry_cell";
        UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:reuse];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:reuse];
        }
        cell.textLabel.text = @"YouLy+ Lyrics";
        cell.textLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        cell.detailTextLabel.text = @"Synced lyrics & karaoke";
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
        cell.detailTextLabel.font = [UIFont systemFontOfSize:13];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        // Use a music-note icon if available; else leave the default image well empty.
        // We deliberately avoid SF Symbols here for iOS 15 compatibility — the system image
        // "music.note" requires iOS 13+ which is fine, but we fall back gracefully.
        @try {
            UIImage *icon = [UIImage systemImageNamed:@"music.note.list"];
            if (icon) {
                // Tint to match TIDAL's accent.
                cell.imageView.image = [icon imageWithTintColor:[UIColor systemBlueColor]
                                                  renderingMode:UIImageRenderingModeAlwaysOriginal];
            }
        } @catch (__unused NSException *e) {}
        return cell;
    }
    IMP orig = orig_imp(self, kSelCellForRowAtIndexPath);
    if (!orig) return [UITableViewCell new];
    NSIndexPath *adj = [NSIndexPath indexPathForRow:ip.row inSection:ip.section - 1];
    return ((UITableViewCell *(*)(id, SEL, UITableView *, NSIndexPath *))orig)(self, _cmd, tv, adj);
}

// tableView:titleForHeaderInSection: → our section returns "YouLy+"; else forward
static NSString *swiz_titleForHeader(id self, SEL _cmd, UITableView *tv, NSInteger section) {
    if (section == kOurSection) return @"YouLy+";
    IMP orig = orig_imp(self, kSelTitleForHeader);
    if (!orig) return nil;
    return ((NSString *(*)(id, SEL, UITableView *, NSInteger))orig)(self, _cmd, tv, section - 1);
}

// tableView:titleForFooterInSection: → our section returns nil; else forward
static NSString *swiz_titleForFooter(id self, SEL _cmd, UITableView *tv, NSInteger section) {
    if (section == kOurSection) return nil;
    IMP orig = orig_imp(self, kSelTitleForFooter);
    if (!orig) return nil;
    return ((NSString *(*)(id, SEL, UITableView *, NSInteger))orig)(self, _cmd, tv, section - 1);
}

// tableView:heightForHeaderInSection: → our section uses the system default; else forward
static CGFloat swiz_heightForHeader(id self, SEL _cmd, UITableView *tv, NSInteger section) {
    if (section == kOurSection) return UITableViewAutomaticDimension;
    IMP orig = orig_imp(self, kSelHeightForHeader);
    if (!orig) return UITableViewAutomaticDimension;
    return ((CGFloat (*)(id, SEL, UITableView *, NSInteger))orig)(self, _cmd, tv, section - 1);
}

#pragma mark - Swizzled UITableViewDelegate implementation

// tableView:didSelectRowAtIndexPath: → our section pushes YLPSettingsViewController; else forward
static void swiz_didSelect(id self, SEL _cmd, UITableView *tv, NSIndexPath *ip) {
    if (ip.section == kOurSection) {
        // Find the nearest UIViewController by walking the responder chain from the tableView.
        // (SettingsScene is a UIViewController; the tableView's delegate is the tableConfigurer,
        // not the scene — so we can't just use `self` here.)
        UIResponder *r = tv;
        while (r && ![r isKindOfClass:[UIViewController class]]) r = r.nextResponder;
        UIViewController *host = (UIViewController *)r;
        if (host && host.navigationController) {
            YLPSettingsViewController *vc = [YLPSettingsViewController controller];
            [host.navigationController pushViewController:vc animated:YES];
        }
        [tv deselectRowAtIndexPath:ip animated:YES];
        return;
    }
    IMP orig = orig_imp(self, kSelDidSelect);
    if (orig) {
        NSIndexPath *adj = [NSIndexPath indexPathForRow:ip.row inSection:ip.section - 1];
        ((void (*)(id, SEL, UITableView *, NSIndexPath *))orig)(self, _cmd, tv, adj);
    }
}

#pragma mark - Swizzle helper

/// Swizzle a single selector on `cls` with `newImp`, saving the original IMP.
/// `types` is the ObjC type encoding string for the method.
static void ylp_swizzle(Class cls, SEL sel, IMP newImp, NSString *cacheKey, const char *types) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    IMP orig = method_getImplementation(m);
    // Save the original IMP BEFORE replacing.
    @synchronized(sOrigIMPs) {
        NSValue *clsKey = [NSValue valueWithNonretainedObject:cls];
        NSMutableDictionary *d = [sOrigIMPs[clsKey] mutableCopy] ?: [NSMutableDictionary dictionary];
        d[cacheKey] = [NSValue valueWithPointer:orig];
        sOrigIMPs[clsKey] = d;
    }
    // Replace the implementation. Use method_setImplementation to avoid creating a
    // category-method conflict if the class already implements the selector.
    method_setImplementation(m, newImp);
}

#pragma mark - Public entry point

+ (void)injectIntoSettingsScene:(id)settingsScene {
    if (!settingsScene) return;

    // Get the tableView via KVC. SettingsScene's ivar is `$__lazy_storage_$_tableView`.
    // KVC on Swift lazy-storage ivars works if the property is @objc; otherwise we fall
    // back to walking the view hierarchy for a UITableView.
    UITableView *tv = nil;
    @try {
        id v = [settingsScene valueForKey:@"tableView"];
        if ([v isKindOfClass:[UITableView class]]) tv = v;
    } @catch (__unused NSException *e) {}
    if (!tv) {
        // Walk the view hierarchy.
        if ([settingsScene isKindOfClass:[UIViewController class]]) {
            tv = [self findTableViewInView:((UIViewController *)settingsScene).view];
        }
    }
    if (!tv) return;

    // Don't double-inject.
    if (objc_getAssociatedObject(tv, kYLPInjectedKey)) return;
    objc_setAssociatedObject(tv, kYLPInjectedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    dispatch_once(&sSwizzleOnce, ^{
        sOrigIMPs = [NSMutableDictionary dictionary];
    });

    // Swizzle the dataSource (for section/row/cell/title methods).
    id<UITableViewDataSource> ds = tv.dataSource;
    if (ds) {
        Class dsCls = object_getClass(ds);
        // Swizzle each UITableViewDataSource method we need.
        ylp_swizzle(dsCls, @selector(numberOfSectionsInTableView:),     (IMP)swiz_numberOfSections,   kSelNumberOfSections,   "q@:@");
        ylp_swizzle(dsCls, @selector(tableView:numberOfRowsInSection:), (IMP)swiz_numberOfRows,       kSelNumberOfRows,       "q@:@@q");
        ylp_swizzle(dsCls, @selector(tableView:cellForRowAtIndexPath:), (IMP)swiz_cellForRow,         kSelCellForRowAtIndexPath, "@@:@@");
        ylp_swizzle(dsCls, @selector(tableView:titleForHeaderInSection:), (IMP)swiz_titleForHeader,  kSelTitleForHeader,     "@@:@q");
        ylp_swizzle(dsCls, @selector(tableView:titleForFooterInSection:), (IMP)swiz_titleForFooter,  kSelTitleForFooter,     "@@:@q");
        // heightForHeaderInSection is optional — only swizzle if the class implements it.
        if (class_getInstanceMethod(dsCls, @selector(tableView:heightForHeaderInSection:))) {
            ylp_swizzle(dsCls, @selector(tableView:heightForHeaderInSection:), (IMP)swiz_heightForHeader, kSelHeightForHeader, "d@:@q");
        }
    }

    // Swizzle the delegate (for didSelect). The delegate is often the same object as the
    // dataSource in TIDAL's tableConfigurer pattern, but we check both.
    id<UITableViewDelegate> dl = tv.delegate;
    if (dl && class_getInstanceMethod(object_getClass(dl), @selector(tableView:didSelectRowAtIndexPath:))) {
        // If dataSource and delegate are the same object, we don't want to overwrite the
        // original didSelect IMP that we may have already saved under kSelDidSelect.
        // The per-class cache handles this correctly because the key is the class, not the
        // object — and method_getImplementation returns the current IMP, which after the
        // dataSource swizzle is already our swizzled version if they're the same class.
        // To avoid that pitfall, we only swizzle didSelect if the delegate class is
        // different from the dataSource class, OR if the dataSource class doesn't have a
        // saved kSelDidSelect yet.
        Class dlCls = object_getClass(dl);
        NSValue *dlKey = [NSValue valueWithNonretainedObject:dlCls];
        @synchronized(sOrigIMPs) {
            if (!sOrigIMPs[dlKey][kSelDidSelect]) {
                ylp_swizzle(dlCls, @selector(tableView:didSelectRowAtIndexPath:), (IMP)swiz_didSelect, kSelDidSelect, "v@:@@");
            }
        }
    }

    // Reload so our swizzled data source is queried and our section appears.
    [tv reloadData];
    NSLog(@"[YouLy+] injected YouLy+ section into SettingsScene tableView (dataSource class: %@)",
          NSStringFromClass(object_getClass(ds)));
}

+ (UITableView *)findTableViewInView:(UIView *)view {
    if ([view isKindOfClass:[UITableView class]]) return (UITableView *)view;
    for (UIView *sub in view.subviews) {
        UITableView *t = [self findTableViewInView:sub];
        if (t) return t;
    }
    return nil;
}

@end
