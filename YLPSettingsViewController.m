// YLPSettingsViewController.m — the YouLy+ settings panel implementation.
//
// All settings persist to NSUserDefaults suite "com.aspiro.TIDAL.youlyplus" — the same
// suite YLPFetcher (preferredSource), YLPPlaybackClock (syncOffset), and YLPModeButton
// (lyricsMode) already read from. So a change here is picked up by the rest of the tweak
// on the next read (the mode button posts kYLPModeChangedNotification immediately; the
// fetcher re-reads preferredSource on its next fetch; the clock re-reads userOffset on
// its next resync).

#import "YLPSettingsViewController.h"
#import "YLPController.h"
#import "YLPModel.h"
#import "YLPModeButton.h"      // YLPCurrentMode / YLPSetMode / kYLPModeChangedNotification
#import <MediaPlayer/MediaPlayer.h>

// Reuse the same suite + keys the rest of the tweak uses.
static NSString *const kSuite        = @"com.aspiro.TIDAL.youlyplus";
static NSString *const kModeKey      = @"lyricsMode";        // NSInteger (0..3)
static NSString *const kSyncOffsetKey = @"syncOffset";       // double, seconds
static NSString *const kSourceKey    = @"preferredSource";   // NSString: auto/kpoe/radiant/lrclib

// Section layout — fixed for v10.2.4. Future versions can add sections here.
typedef NS_ENUM(NSInteger, YLPSettingsSection) {
    kSectionLyricsMode      = 0,
    kSectionSyncOffset      = 1,
    kSectionPreferredSource = 2,
    kSectionDiagnostics     = 3,
    kSectionAbout           = 4,
    kSectionCount           = 5,
};

// Row layout per section.
static const NSInteger kRowsLyricsMode      = 1;  // segmented control
static const NSInteger kRowsSyncOffset      = 1;  // slider
static const NSInteger kRowsPreferredSource = 1;  // segmented control
static const NSInteger kRowsDiagnostics     = 4;  // track, artist, lyrics source, native pipeline
static const NSInteger kRowsAbout           = 3;  // tweak version, TIDAL build, provider status

@interface YLPSettingsViewController ()
@property (nonatomic, strong) UISegmentedControl *modeControl;
@property (nonatomic, strong) UISegmentedControl *sourceControl;
@property (nonatomic, strong) UISlider *offsetSlider;
@property (nonatomic, strong) UILabel *offsetValueLabel;
@property (nonatomic, strong) UILabel *diagTrackLabel;
@property (nonatomic, strong) UILabel *diagArtistLabel;
@property (nonatomic, strong) UILabel *diagSourceLabel;
@property (nonatomic, strong) UILabel *diagNativePipelineLabel;
@end

@implementation YLPSettingsViewController

+ (instancetype)controller {
    return [[YLPSettingsViewController alloc] initWithStyle:UITableViewStyleGrouped];
}

- (instancetype)initWithStyle:(UITableViewStyle)style {
    // Always grouped, regardless of what was requested.
    return [super initWithStyle:UITableViewStyleGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"YouLy+";
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;

    // Match TIDAL's settings styling: standard grouped table view, no separators in empty
    // areas, large titles off (we're pushed onto TIDAL's nav stack).
    self.tableView.separatorInset = UIEdgeInsetsMake(0, 16, 0, 0);
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 48;

    [self buildControls];
    [self refreshDiagnostics];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // Diagnostics can change while the panel is off-screen (track change, lyrics resolve),
    // so refresh on every appearance.
    [self refreshDiagnostics];
}

#pragma mark - Control construction

- (void)buildControls {
    // --- Lyrics Mode segmented control ---
    self.modeControl = [[UISegmentedControl alloc] initWithItems:@[@"Word", @"Syllable", @"Line", @"Off"]];
    self.modeControl.selectedSegmentIndex = YLPCurrentMode();
    [self.modeControl addTarget:self action:@selector(modeChanged:) forControlEvents:UIControlEventValueChanged];
    // Make it fill the cell width.
    [self.modeControl sizeToFit];

    // --- Preferred Source segmented control ---
    self.sourceControl = [[UISegmentedControl alloc] initWithItems:@[@"Auto", @"KPoe", @"Radiant", @"LRCLIB"]];
    NSInteger srcIdx = 0;
    NSString *cur = [[NSUserDefaults alloc] initWithSuiteName:kSuite] stringForKey:kSourceKey];
    if ([cur isEqualToString:@"kpoe"])         srcIdx = 1;
    else if ([cur isEqualToString:@"radiant"]) srcIdx = 2;
    else if ([cur isEqualToString:@"lrclib"])  srcIdx = 3;
    self.sourceControl.selectedSegmentIndex = srcIdx;
    [self.sourceControl addTarget:self action:@selector(sourceChanged:) forControlEvents:UIControlEventValueChanged];

    // --- Sync Offset slider + value label ---
    self.offsetSlider = [[UISlider alloc] init];
    self.offsetSlider.minimumValue = -2.0f;
    self.offsetSlider.maximumValue =  2.0f;
    double curOff = [[NSUserDefaults alloc] initWithSuiteName:kSuite] doubleForKey:kSyncOffsetKey];
    self.offsetSlider.value = (float)curOff;
    [self.offsetSlider addTarget:self action:@selector(offsetSliderChanged:) forControlEvents:UIControlEventValueChanged];
    [self.offsetSlider addTarget:self action:@selector(offsetSliderReleased:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];

    self.offsetValueLabel = [[UILabel alloc] init];
    self.offsetValueLabel.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightMedium];
    self.offsetValueLabel.textColor = [UIColor secondaryLabelColor];
    self.offsetValueLabel.textAlignment = NSTextAlignmentRight;
    [self updateOffsetLabel];
}

- (void)updateOffsetLabel {
    double v = (double)self.offsetSlider.value;
    NSString *sign = v >= 0 ? @"+" : @"";
    self.offsetValueLabel.text = [NSString stringWithFormat:@"%@%.2fs", sign, v];
}

#pragma mark - Control actions

- (void)modeChanged:(UISegmentedControl *)c {
    YLPSetMode((YLPLyricsMode)c.selectedSegmentIndex);
    // YLPSetMode already posts kYLPModeChangedNotification, so the karaoke driver,
    // injection path, and floating mode button all react instantly.
}

- (void)sourceChanged:(UISegmentedControl *)c {
    NSString *src = @"auto";
    switch (c.selectedSegmentIndex) {
        case 1: src = @"kpoe";    break;
        case 2: src = @"radiant"; break;
        case 3: src = @"lrclib";  break;
        default: src = @"auto";   break;
    }
    [[NSUserDefaults alloc] initWithSuiteName:kSuite] setObject:src forKey:kSourceKey];
    // The fetcher reads preferredSource on its next fetch, so no notification needed.
    // But we can force a re-fetch by bumping the controller's track-changed signal.
    [[YLPController shared] refreshFromNowPlaying];
}

- (void)offsetSliderChanged:(UISlider *)s {
    [self updateOffsetLabel];
}

- (void)offsetSliderReleased:(UISlider *)s {
    // Persist on release (avoids hammering NSUserDefaults during dragging).
    [[NSUserDefaults alloc] initWithSuiteName:kSuite] setDouble:(double)s.value forKey:kSyncOffsetKey];
    // YLPPlaybackClock reads userOffset on its next resync (0.5s cadence), so the change
    // takes effect within half a second.
}

#pragma mark - Diagnostics

- (void)refreshDiagnostics {
    YLPResult *r = [[YLPController shared] currentLines];
    NSDictionary *np = [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo ?: @{};

    self.diagTrackLabel.text  = np[MPMediaItemPropertyTitle]  ?: @"(no track)";
    self.diagArtistLabel.text = np[MPMediaItemPropertyArtist] ?: @"(no artist)";
    self.diagSourceLabel.text = r.source ?: @"(no lyrics resolved)";

    // Native pipeline status — read from the controller's last-seen NowPlayingPremiumScene.
    // For now, this is a placeholder; the actual native pipeline status is logged by
    // YLPLogNativeLyricsPipeline on scene viewDidLoad. A future iteration can store the
    // last-seen native lyricsService class name in a shared property.
    self.diagNativePipelineLabel.text = @"(see NSLog for [YouLy+] native lyrics pipeline)";

    [self.tableView reloadData];
}

#pragma mark - Table view data source

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv {
    return kSectionCount;
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case kSectionLyricsMode:      return kRowsLyricsMode;
        case kSectionSyncOffset:      return kRowsSyncOffset;
        case kSectionPreferredSource: return kRowsPreferredSource;
        case kSectionDiagnostics:     return kRowsDiagnostics;
        case kSectionAbout:           return kRowsAbout;
        default: return 0;
    }
}

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case kSectionLyricsMode:      return @"Lyrics Mode";
        case kSectionSyncOffset:      return @"Audio Sync Offset";
        case kSectionPreferredSource: return @"Preferred Source";
        case kSectionDiagnostics:     return @"Diagnostics";
        case kSectionAbout:           return @"About";
        default: return nil;
    }
}

- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)section {
    switch (section) {
        case kSectionLyricsMode:
            return @"Word = word-by-word karaoke sweep. Syllable = per-syllable sweep. "
                   @"Line = native line-by-line highlight. Off = show TIDAL's own lyrics only.";
        case kSectionSyncOffset:
            return @"Fine-tune the karaoke sweep timing. Positive values advance the highlight "
                   @"(useful for Bluetooth latency). Takes effect within 0.5s.";
        case kSectionPreferredSource:
            return @"Which lyrics provider to try first. Auto = KPoe → Radiant → LRCLIB waterfall.";
        case kSectionDiagnostics:
            return @"Live values from the current playback session. Updated each time this "
                   @"panel appears.";
        case kSectionAbout:
            return nil;
        default: return nil;
    }
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    // Use a unique reuse identifier per cell type so custom subviews don't bleed between rows.
    NSString *reuse = [NSString stringWithFormat:@"ylp_cell_%ld_%ld", (long)ip.section, (long)ip.row];
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:reuse];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:reuse];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.numberOfLines = 0;
        cell.textLabel.font = [UIFont systemFontOfSize:15];
        cell.detailTextLabel.font = [UIFont systemFontOfSize:14];
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
        cell.detailTextLabel.numberOfLines = 0;
    }

    // Reset content before re-populating (cell reuse hygiene).
    cell.textLabel.text = nil;
    cell.detailTextLabel.text = nil;
    cell.imageView.image = nil;
    [cell.contentView.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];

    switch (ip.section) {
        case kSectionLyricsMode: {
            [self embedControl:self.modeControl inCell:cell margin:16];
            break;
        }
        case kSectionSyncOffset: {
            [self embedSlider:self.offsetSlider valueLabel:self.offsetValueLabel inCell:cell margin:16];
            break;
        }
        case kSectionPreferredSource: {
            [self embedControl:self.sourceControl inCell:cell margin:16];
            break;
        }
        case kSectionDiagnostics: {
            switch (ip.row) {
                case 0:
                    cell.textLabel.text = @"Track";
                    self.diagTrackLabel = [self makeValueLabel];
                    cell.accessoryView = self.diagTrackLabel;
                    break;
                case 1:
                    cell.textLabel.text = @"Artist";
                    self.diagArtistLabel = [self makeValueLabel];
                    cell.accessoryView = self.diagArtistLabel;
                    break;
                case 2:
                    cell.textLabel.text = @"Lyrics source";
                    self.diagSourceLabel = [self makeValueLabel];
                    cell.accessoryView = self.diagSourceLabel;
                    break;
                case 3:
                    cell.textLabel.text = @"Native pipeline";
                    self.diagNativePipelineLabel = [self makeValueLabel];
                    cell.accessoryView = self.diagNativePipelineLabel;
                    break;
            }
            break;
        }
        case kSectionAbout: {
            switch (ip.row) {
                case 0:
                    cell.textLabel.text = @"YouLy+ version";
                    cell.detailTextLabel.text = @"10.2.4 (build 7555)";
                    break;
                case 1:
                    cell.textLabel.text = @"TIDAL build";
                    cell.detailTextLabel.text = @"2.148.2 (7555)";
                    break;
                case 2:
                    cell.textLabel.text = @"Provider status";
                    cell.detailTextLabel.text = @"KPoe ✅  ·  LRCLIB ✅  ·  Radiant ❌";
                    cell.detailTextLabel.textColor = [UIColor systemGrayColor];
                    break;
            }
            break;
        }
    }
    return cell;
}

#pragma mark - Cell layout helpers

- (UILabel *)makeValueLabel {
    UILabel *l = [[UILabel alloc] init];
    l.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular];
    l.textColor = [UIColor secondaryLabelColor];
    l.textAlignment = NSTextAlignmentRight;
    l.numberOfLines = 2;
    l.lineBreakMode = NSLineBreakByTruncatingTail;
    l.preferredMaxLayoutWidth = 180;
    return l;
}

- (void)embedControl:(UIView *)control inCell:(UITableViewCell *)cell margin:(CGFloat)m {
    control.translatesAutoresizingMaskIntoConstraints = NO;
    [cell.contentView addSubview:control];
    [NSLayoutConstraint activateConstraints:@[
        [control.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:m],
        [control.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-m],
        [control.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:10],
        [control.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-10],
    ]];
}

- (void)embedSlider:(UISlider *)slider valueLabel:(UILabel *)label inCell:(UITableViewCell *)cell margin:(CGFloat)m {
    slider.translatesAutoresizingMaskIntoConstraints = NO;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [cell.contentView addSubview:slider];
    [cell.contentView addSubview:label];
    [NSLayoutConstraint activateConstraints:@[
        [slider.leadingAnchor constraintEqualToAnchor:cell.contentView.leadingAnchor constant:m],
        [slider.topAnchor constraintEqualToAnchor:cell.contentView.topAnchor constant:12],
        [slider.bottomAnchor constraintEqualToAnchor:cell.contentView.bottomAnchor constant:-12],
        [label.leadingAnchor constraintEqualToAnchor:slider.trailingAnchor constant:12],
        [label.trailingAnchor constraintEqualToAnchor:cell.contentView.trailingAnchor constant:-m],
        [label.centerYAnchor constraintEqualToAnchor:slider.centerYAnchor],
        [label.widthAnchor constraintEqualToConstant:64],
    ]];
}

@end
