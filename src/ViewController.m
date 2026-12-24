#import "ViewController.h"
#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>

static NSString *const kMenuOrderKey = @"iPodEQ_MenuOrder";
static NSString *const kEQProfilesKey = @"iPodEQ_Profiles";
static NSString *const kActiveProfileKey = @"iPodEQ_ActiveProfile";

typedef NS_ENUM(NSInteger, ScreenMode) {
    ScreenModeHome,
    ScreenModeMusic,
    ScreenModePlaylists,
    ScreenModePlaylistDetail,
    ScreenModeEQProfiles,
    ScreenModeEQEditor,
    ScreenModeNowPlaying,
    ScreenModeSettings,
    ScreenModeFiles
};

@interface ViewController () <UITableViewDataSource, UITableViewDelegate>

// Audio Engine & 10-Band EQ
@property (nonatomic, strong) AVAudioEngine *audioEngine;
@property (nonatomic, strong) AVAudioPlayerNode *playerNode;
@property (nonatomic, strong) AVAudioUnitEQ *eqUnit;
@property (nonatomic, strong) AVAudioFile *currentAudioFile;
@property (nonatomic, strong) NSArray<NSNumber *> *frequencies;
@property (nonatomic, assign) BOOL isPlaying;
@property (nonatomic, assign) NSInteger currentTrackIndex;
@property (nonatomic, strong) NSArray<MPMediaItem *> *allSongs;
@property (nonatomic, strong) NSArray<MPMediaPlaylist *> *playlists;
@property (nonatomic, strong) MPMediaPlaylist *selectedPlaylist;

// Data & State
@property (nonatomic, assign) ScreenMode currentScreen;
@property (nonatomic, strong) NSMutableArray<ScreenModeObject *> *dummy;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *navStack;
@property (nonatomic, strong) NSMutableArray<NSString *> *menuOrder;
@property (nonatomic, assign) BOOL isEditingMenu;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSArray<NSNumber *> *> *eqProfiles;
@property (nonatomic, strong) NSString *activeProfileName;
@property (nonatomic, strong) NSString *editingProfileName;

// UI
@property (nonatomic, strong) UIView *screenContainer;
@property (nonatomic, strong) UIView *statusBarView;
@property (nonatomic, strong) UILabel *statusTitleLabel;
@property (nonatomic, strong) UIButton *headerActionButton;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIView *nowPlayingView;
@property (nonatomic, strong) UILabel *npTitleLabel;
@property (nonatomic, strong) UILabel *npArtistLabel;
@property (nonatomic, strong) UIView *eqEditorView;
@property (nonatomic, strong) NSMutableArray<UISlider *> *eqSliders;
@property (nonatomic, strong) NSMutableArray<UILabel *> *eqValueLabels;

// Deck Controls
@property (nonatomic, strong) UIView *deckView;
@property (nonatomic, strong) UIView *wheelView;
@property (nonatomic, strong) UIButton *centerPlayBtn;
@property (nonatomic, strong) UILabel *npCornerLabel;
@property (nonatomic, strong) UIButton *npCornerBtn;

@end

@implementation ViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.06 green:0.06 blue:0.07 alpha:1.0];

    self.frequencies = @[@32, @64, @125, @250, @500, @1000, @2000, @4000, @8000, @16000];
    self.navStack = [NSMutableArray array];
    self.currentScreen = ScreenModeHome;
    self.currentTrackIndex = 0;

    [self loadState];
    [self setupAudioEngine];
    [self setupRemoteCommands];
    [self loadMusicLibrary];
    [self buildUI];
    [self applyEQProfile:self.activeProfileName];
    [self refreshScreen];
}

#pragma mark - State & Profiles

- (void)loadState {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSArray *savedOrder = [ud arrayForKey:kMenuOrderKey];
    if (savedOrder.count == 3) {
        self.menuOrder = [savedOrder mutableCopy];
    } else {
        self.menuOrder = [@[@"Music", @"Equalizer", @"Playlists"] mutableCopy];
    }

    NSDictionary *savedProfiles = [ud dictionaryForKey:kEQProfilesKey];
    if (savedProfiles) {
        self.eqProfiles = [savedProfiles mutableCopy];
    } else {
        self.eqProfiles = [@{
            @"Crinacle Zero Blue": @[@-2.5, @-3.0, @-1.5, @-0.5, @0.0, @0.5, @1.0, @0.0, @1.5, @-1.0],
            @"Flat":               @[@0.0, @0.0, @0.0, @0.0, @0.0, @0.0, @0.0, @0.0, @0.0, @0.0],
            @"Bass Boost":         @[@5.0, @4.0, @2.5, @1.0, @0.0, @0.0, @0.5, @1.0, @1.5, @1.0],
            @"Vocal / Gaming":     @[@-4.0, @-3.0, @-1.0, @0.0, @1.5, @2.5, @3.5, @2.0, @1.0, @0.0]
        } mutableCopy];
    }

    self.activeProfileName = [ud stringForKey:kActiveProfileKey] ?: @"Crinacle Zero Blue";
    if (!self.eqProfiles[self.activeProfileName]) {
        self.activeProfileName = @"Crinacle Zero Blue";
    }
}

- (void)saveState {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setObject:self.menuOrder forKey:kMenuOrderKey];
    [ud setObject:self.eqProfiles forKey:kEQProfilesKey];
    [ud setObject:self.activeProfileName forKey:kActiveProfileKey];
    [ud synchronize];
}

#pragma mark - Audio Engine (10-Band EQ)

- (void)setupAudioEngine {
    self.audioEngine = [[AVAudioEngine alloc] init];
    self.playerNode = [[AVAudioPlayerNode alloc] init];
    self.eqUnit = [[AVAudioUnitEQ alloc] initWithNumberOfBands:10];
    self.eqUnit.globalGain = 0.0f;

    for (NSInteger i = 0; i < 10; i++) {
        AVAudioUnitEQFilterParameters *band = self.eqUnit.bands[i];
        band.filterType = AVAudioUnitEQFilterTypeParametric;
        band.frequency = [self.frequencies[i] floatValue];
        band.bandwidth = 1.0f;
        band.gain = 0.0f;
        band.bypass = NO;
    }

    [self.audioEngine attachNode:self.playerNode];
    [self.audioEngine attachNode:self.eqUnit];
    [self.audioEngine connect:self.playerNode to:self.eqUnit format:nil];
    [self.audioEngine connect:self.eqUnit to:self.audioEngine.mainMixerNode format:nil];

    NSError *error = nil;
    [self.audioEngine startAndReturnError:&error];
}

- (void)applyEQProfile:(NSString *)name {
    NSArray<NSNumber *> *gains = self.eqProfiles[name];
    if (!gains || gains.count < 10) return;
    self.activeProfileName = name;
    for (NSInteger i = 0; i < 10; i++) {
        self.eqUnit.bands[i].gain = [gains[i] floatValue];
    }
    [self saveState];
}

#pragma mark - Remote Commands (Activator / Pocket Control)

- (void)setupRemoteCommands {
    MPRemoteCommandCenter *rcc = [MPRemoteCommandCenter sharedCommandCenter];
    [rcc.playCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        if (!self.isPlaying) [self togglePlayPause];
        return MPRemoteCommandHandlerStatusSuccess;
    }];
    [rcc.pauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        if (self.isPlaying) [self togglePlayPause];
        return MPRemoteCommandHandlerStatusSuccess;
    }];
    [rcc.togglePlayPauseCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        [self togglePlayPause];
        return MPRemoteCommandHandlerStatusSuccess;
    }];
    [rcc.nextTrackCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        [self nextTrack];
        return MPRemoteCommandHandlerStatusSuccess;
    }];
    [rcc.previousTrackCommand addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *event) {
        [self prevTrack];
        return MPRemoteCommandHandlerStatusSuccess;
    }];
}

- (void)updateNowPlayingInfo:(MPMediaItem *)item {
    if (!item) return;
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    info[MPMediaItemPropertyTitle] = item.title ?: @"Unknown Track";
    info[MPMediaItemPropertyArtist] = item.artist ?: @"Unknown Artist";
    info[MPNowPlayingInfoPropertyPlaybackRate] = self.isPlaying ? @1.0 : @0.0;
    [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = info;
    self.npCornerLabel.text = item.title ?: @"Playing";
}

#pragma mark - Music Library

- (void)loadMusicLibrary {
    MPMediaQuery *songsQuery = [MPMediaQuery songsQuery];
    self.allSongs = songsQuery.items ?: @[];

    MPMediaQuery *plQuery = [MPMediaQuery playlistsQuery];
    NSMutableArray *pls = [NSMutableArray array];
    for (MPMediaItemCollection *col in plQuery.collections) {
        if ([col isKindOfClass:[MPMediaPlaylist class]]) {
            [pls addObject:(MPMediaPlaylist *)col];
        }
    }
    self.playlists = pls;
}

- (void)playItemAtIndex:(NSInteger)index inList:(NSArray<MPMediaItem *> *)list {
    if (list.count == 0) return;
    self.currentTrackIndex = (index + list.count) % list.count;
    MPMediaItem *item = list[self.currentTrackIndex];
    NSURL *assetURL = [item valueForProperty:MPMediaItemPropertyAssetURL];
    if (!assetURL) return;

    [self.playerNode stop];
    NSError *err = nil;
    self.currentAudioFile = [[AVAudioFile alloc] initForReading:assetURL error:&err];
    if (err || !self.currentAudioFile) return;

    if (!self.audioEngine.isRunning) {
        [self.audioEngine startAndReturnError:nil];
    }

    __weak typeof(self) weakSelf = self;
    [self.playerNode scheduleFile:self.currentAudioFile atTime:nil completionHandler:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            if (weakSelf.isPlaying) {
                [weakSelf nextTrack];
            }
        });
    }];
    [self.playerNode play];
    self.isPlaying = YES;
    [self.centerPlayBtn setTitle:@"❚❚" forState:UIControlStateNormal];
    self.npTitleLabel.text = item.title ?: @"Unknown Track";
    self.npArtistLabel.text = item.artist ?: @"Unknown Artist";
    [self updateNowPlayingInfo:item];
}

- (void)togglePlayPause {
    if (!self.currentAudioFile && self.allSongs.count > 0) {
        [self playItemAtIndex:self.currentTrackIndex inList:self.allSongs];
        return;
    }
    if (self.isPlaying) {
        [self.playerNode pause];
        self.isPlaying = NO;
        [self.centerPlayBtn setTitle:@"▶" forState:UIControlStateNormal];
    } else {
        if (!self.audioEngine.isRunning) [self.audioEngine startAndReturnError:nil];
        [self.playerNode play];
        self.isPlaying = YES;
        [self.centerPlayBtn setTitle:@"❚❚" forState:UIControlStateNormal];
    }
    if (self.currentTrackIndex < self.allSongs.count) {
        [self updateNowPlayingInfo:self.allSongs[self.currentTrackIndex]];
    }
}

- (void)nextTrack {
    NSArray *list = self.selectedPlaylist ? self.selectedPlaylist.items : self.allSongs;
    if (list.count > 0) [self playItemAtIndex:self.currentTrackIndex + 1 inList:list];
}

- (void)prevTrack {
    NSArray *list = self.selectedPlaylist ? self.selectedPlaylist.items : self.allSongs;
    if (list.count > 0) [self playItemAtIndex:self.currentTrackIndex - 1 inList:list];
}

#pragma mark - UI Construction

- (void)buildUI {
    CGFloat W = self.view.bounds.size.width;
    CGFloat H = self.view.bounds.size.height;

    // 1. Display Screen (Top 48%)
    CGFloat pad = 12;
    CGFloat screenH = floor(H * 0.48);
    self.screenContainer = [[UIView alloc] initWithFrame:CGRectMake(pad, 24, W - pad * 2, screenH)];
    self.screenContainer.backgroundColor = [UIColor colorWithRed:0.05 green:0.05 blue:0.06 alpha:1.0];
    self.screenContainer.layer.cornerRadius = 14;
    self.screenContainer.layer.borderWidth = 2;
    self.screenContainer.layer.borderColor = [UIColor colorWithWhite:0.2 alpha:1.0].CGColor;
    self.screenContainer.clipsToBounds = YES;
    [self.view addSubview:self.screenContainer];

    // Status Bar
    self.statusBarView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.screenContainer.bounds.size.width, 32)];
    self.statusBarView.backgroundColor = [UIColor colorWithRed:0.09 green:0.09 blue:0.11 alpha:1.0];
    [self.screenContainer addSubview:self.statusBarView];

    self.statusTitleLabel = [[UILabel alloc] initWithFrame:CGRectMake(12, 0, 180, 32)];
    self.statusTitleLabel.textColor = [UIColor whiteColor];
    self.statusTitleLabel.font = [UIFont boldSystemFontOfSize:13];
    [self.statusBarView addSubview:self.statusTitleLabel];

    self.headerActionButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.headerActionButton.frame = CGRectMake(self.screenContainer.bounds.size.width - 74, 4, 66, 24);
    [self.headerActionButton setTitle:@"Edit" forState:UIControlStateNormal];
    [self.headerActionButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.headerActionButton.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    self.headerActionButton.backgroundColor = [UIColor colorWithRed:0.20 green:0.42 blue:0.85 alpha:1.0];
    self.headerActionButton.layer.cornerRadius = 6;
    [self.headerActionButton addTarget:self action:@selector(headerActionTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.statusBarView addSubview:self.headerActionButton];

    // Table View
    CGRect contentFrame = CGRectMake(0, 32, self.screenContainer.bounds.size.width, self.screenContainer.bounds.size.height - 32);
    self.tableView = [[UITableView alloc] initWithFrame:contentFrame style:UITableViewStylePlain];
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorColor = [UIColor colorWithWhite:0.18 alpha:1.0];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    [self.screenContainer addSubview:self.tableView];

    // Now Playing View
    self.nowPlayingView = [[UIView alloc] initWithFrame:contentFrame];
    self.nowPlayingView.hidden = YES;
    self.npTitleLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 40, contentFrame.size.width - 32, 28)];
    self.npTitleLabel.textColor = [UIColor whiteColor];
    self.npTitleLabel.font = [UIFont boldSystemFontOfSize:18];
    self.npTitleLabel.textAlignment = NSTextAlignmentCenter;
    self.npTitleLabel.text = @"No Track Loaded";
    [self.nowPlayingView addSubview:self.npTitleLabel];

    self.npArtistLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 72, contentFrame.size.width - 32, 22)];
    self.npArtistLabel.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
    self.npArtistLabel.font = [UIFont systemFontOfSize:14];
    self.npArtistLabel.textAlignment = NSTextAlignmentCenter;
    self.npArtistLabel.text = @"Select a song from Music";
    [self.nowPlayingView addSubview:self.npArtistLabel];
    [self.screenContainer addSubview:self.nowPlayingView];

    // EQ Editor View (10 Sliders)
    self.eqEditorView = [[UIView alloc] initWithFrame:contentFrame];
    self.eqEditorView.hidden = YES;
    self.eqSliders = [NSMutableArray array];
    self.eqValueLabels = [NSMutableArray array];
    CGFloat colW = (contentFrame.size.width - 12) / 10.0;
    NSArray *freqNames = @[@"32", @"64", @"125", @"250", @"500", @"1k", @"2k", @"4k", @"8k", @"16k"];
    for (NSInteger i = 0; i < 10; i++) {
        CGFloat cx = 6 + i * colW + colW * 0.5;
        UILabel *valLbl = [[UILabel alloc] initWithFrame:CGRectMake(cx - colW*0.5, 6, colW, 16)];
        valLbl.textColor = [UIColor colorWithRed:0.4 green:0.75 blue:1.0 alpha:1.0];
        valLbl.font = [UIFont systemFontOfSize:8];
        valLbl.textAlignment = NSTextAlignmentCenter;
        valLbl.text = @"0";
        [self.eqEditorView addSubview:valLbl];
        [self.eqValueLabels addObject:valLbl];

        UISlider *slider = [[UISlider alloc] initWithFrame:CGRectMake(0, 0, contentFrame.size.height - 62, 24)];
        slider.minimumValue = -12.0f;
        slider.maximumValue = 12.0f;
        slider.value = 0.0f;
        slider.tag = i;
        slider.transform = CGAffineTransformMakeRotation(-M_PI_2);
        slider.center = CGPointMake(cx, contentFrame.size.height * 0.5 + 2);
        [slider addTarget:self action:@selector(eqSliderChanged:) forControlEvents:UIControlEventValueChanged];
        [self.eqEditorView addSubview:slider];
        [self.eqSliders addObject:slider];

        UILabel *freqLbl = [[UILabel alloc] initWithFrame:CGRectMake(cx - colW*0.5, contentFrame.size.height - 20, colW, 16)];
        freqLbl.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
        freqLbl.font = [UIFont systemFontOfSize:8];
        freqLbl.textAlignment = NSTextAlignmentCenter;
        freqLbl.text = freqNames[i];
        [self.eqEditorView addSubview:freqLbl];
    }
    [self.screenContainer addSubview:self.eqEditorView];

    // 2. Lower Deck Area (Click Wheel + 4 Compact Corner Buttons)
    CGFloat deckTop = CGRectGetMaxY(self.screenContainer.frame) + 12;
    self.deckView = [[UIView alloc] initWithFrame:CGRectMake(0, deckTop, W, H - deckTop)];
    [self.view addSubview:self.deckView];

    CGFloat wheelSize = MIN(196, W - 110);
    self.wheelView = [[UIView alloc] initWithFrame:CGRectMake((W - wheelSize) * 0.5, (self.deckView.bounds.size.height - wheelSize) * 0.5, wheelSize, wheelSize)];
    self.wheelView.backgroundColor = [UIColor colorWithRed:0.13 green:0.13 blue:0.15 alpha:1.0];
    self.wheelView.layer.cornerRadius = wheelSize * 0.5;
    self.wheelView.layer.borderWidth = 1.5;
    self.wheelView.layer.borderColor = [UIColor colorWithWhite:0.25 alpha:1.0].CGColor;
    [self.deckView addSubview:self.wheelView];

    // Wheel Buttons
    UIButton *menuBtn = [self wheelTextBtn:@"MENU" frame:CGRectMake(wheelSize*0.25, 10, wheelSize*0.5, 34) action:@selector(goHome)];
    [self.wheelView addSubview:menuBtn];

    UIButton *okBtn = [self wheelTextBtn:@"OK" frame:CGRectMake(wheelSize*0.25, wheelSize - 44, wheelSize*0.5, 34) action:@selector(goNowPlaying)];
    [self.wheelView addSubview:okBtn];

    UIButton *prevBtn = [self wheelTextBtn:@"◀◀" frame:CGRectMake(6, wheelSize*0.35, 44, wheelSize*0.3) action:@selector(prevTrack)];
    [self.wheelView addSubview:prevBtn];

    UIButton *nextBtn = [self wheelTextBtn:@"▶▶" frame:CGRectMake(wheelSize - 50, wheelSize*0.35, 44, wheelSize*0.3) action:@selector(nextTrack)];
    [self.wheelView addSubview:nextBtn];

    CGFloat centerSize = wheelSize * 0.36;
    self.centerPlayBtn = [[UIButton alloc] initWithFrame:CGRectMake((wheelSize - centerSize)*0.5, (wheelSize - centerSize)*0.5, centerSize, centerSize)];
    self.centerPlayBtn.backgroundColor = [UIColor colorWithRed:0.08 green:0.08 blue:0.09 alpha:1.0];
    self.centerPlayBtn.layer.cornerRadius = centerSize * 0.5;
    self.centerPlayBtn.layer.borderWidth = 1.5;
    self.centerPlayBtn.layer.borderColor = [UIColor colorWithWhite:0.28 alpha:1.0].CGColor;
    [self.centerPlayBtn setTitle:@"▶" forState:UIControlStateNormal];
    [self.centerPlayBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.centerPlayBtn.titleLabel.font = [UIFont boldSystemFontOfSize:20];
    [self.centerPlayBtn addTarget:self action:@selector(togglePlayPause) forControlEvents:UIControlEventTouchUpInside];
    [self.wheelView addSubview:self.centerPlayBtn];

    // 4 Compact Corner Buttons (no overlap)
    CGFloat bSize = 36;
    CGFloat edge = 16;
    CGFloat topY = 8;
    CGFloat botY = self.deckView.bounds.size.height - bSize - 24;

    [self addCornerButton:@"⚙" label:@"Settings" x:edge y:topY size:bSize action:@selector(openSettings)];
    [self addCornerButton:@"📁" label:@"Files" x:W - edge - bSize y:topY size:bSize action:@selector(openFiles)];
    [self addCornerButton:@"‹" label:@"Back" x:edge y:botY size:bSize action:@selector(goBack)];
    self.npCornerBtn = [self addCornerButton:@"♪" label:@"Playing" x:W - edge - bSize y:botY size:bSize action:@selector(goNowPlaying)];
}

- (UIButton *)wheelTextBtn:(NSString *)title frame:(CGRect)frame action:(SEL)sel {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.frame = frame;
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor colorWithWhite:0.85 alpha:1.0] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [btn addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (UIButton *)addCornerButton:(NSString *)icon label:(NSString *)lbl x:(CGFloat)x y:(CGFloat)y size:(CGFloat)s action:(SEL)sel {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.frame = CGRectMake(x, y, s, s);
    btn.backgroundColor = [UIColor colorWithRed:0.14 green:0.14 blue:0.16 alpha:1.0];
    btn.layer.cornerRadius = s * 0.5;
    btn.layer.borderWidth = 1.0;
    btn.layer.borderColor = [UIColor colorWithWhite:0.28 alpha:1.0].CGColor;
    [btn setTitle:icon forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont systemFontOfSize:15];
    [btn addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    [self.deckView addSubview:btn];

    UILabel *cap = [[UILabel alloc] initWithFrame:CGRectMake(x - 10, y + s + 3, s + 20, 12)];
    cap.text = lbl;
    cap.textColor = [UIColor colorWithWhite:0.6 alpha:1.0];
    cap.font = [UIFont systemFontOfSize:9];
    cap.textAlignment = NSTextAlignmentCenter;
    [self.deckView addSubview:cap];
    if ([lbl isEqualToString:@"Playing"]) self.npCornerLabel = cap;
    return btn;
}

#pragma mark - Navigation

- (void)pushScreen:(ScreenMode)mode {
    [self.navStack addObject:@(self.currentScreen)];
    self.currentScreen = mode;
    self.isEditingMenu = NO;
    [self refreshScreen];
}

- (void)goBack {
    if (self.navStack.count > 0) {
        self.currentScreen = [[self.navStack lastObject] integerValue];
        [self.navStack removeLastObject];
        self.isEditingMenu = NO;
        [self refreshScreen];
    }
}

- (void)goHome {
    [self.navStack removeAllObjects];
    self.currentScreen = ScreenModeHome;
    self.isEditingMenu = NO;
    [self refreshScreen];
}

- (void)goNowPlaying { [self pushScreen:ScreenModeNowPlaying]; }
- (void)openSettings { [self pushScreen:ScreenModeSettings]; }
- (void)openFiles { [self pushScreen:ScreenModeFiles]; }

- (void)headerActionTapped {
    if (self.currentScreen == ScreenModeHome) {
        self.isEditingMenu = !self.isEditingMenu;
        [self.tableView setEditing:self.isEditingMenu animated:YES];
        [self.headerActionButton setTitle:self.isEditingMenu ? @"Done" : @"Edit" forState:UIControlStateNormal];
    } else if (self.currentScreen == ScreenModeEQProfiles) {
        [self promptNewEQProfile];
    }
}

- (void)promptNewEQProfile {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"New EQ Profile" message:@"Enter profile name:" preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.placeholder = @"Custom Profile"; }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Create" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *name = alert.textFields.firstObject.text;
        if (name.length > 0) {
            self.eqProfiles[name] = @[@0.0,@0.0,@0.0,@0.0,@0.0,@0.0,@0.0,@0.0,@0.0,@0.0];
            [self saveState];
            [self.tableView reloadData];
        }
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)refreshScreen {
    self.tableView.hidden = YES;
    self.nowPlayingView.hidden = YES;
    self.eqEditorView.hidden = YES;
    self.headerActionButton.hidden = YES;
    [self.tableView setEditing:NO animated:NO];

    switch (self.currentScreen) {
        case ScreenModeHome:
            self.statusTitleLabel.text = @"iPod EQ";
            self.headerActionButton.hidden = NO;
            [self.headerActionButton setTitle:self.isEditingMenu ? @"Done" : @"Edit" forState:UIControlStateNormal];
            self.tableView.hidden = NO;
            [self.tableView reloadData];
            break;
        case ScreenModeMusic:
            self.statusTitleLabel.text = @"Music";
            self.tableView.hidden = NO;
            [self.tableView reloadData];
            break;
        case ScreenModePlaylists:
            self.statusTitleLabel.text = @"Playlists";
            self.tableView.hidden = NO;
            [self.tableView reloadData];
            break;
        case ScreenModePlaylistDetail:
            self.statusTitleLabel.text = self.selectedPlaylist.name ?: @"Playlist";
            self.tableView.hidden = NO;
            [self.tableView reloadData];
            break;
        case ScreenModeEQProfiles:
            self.statusTitleLabel.text = @"EQ Profiles";
            self.headerActionButton.hidden = NO;
            [self.headerActionButton setTitle:@"+ New" forState:UIControlStateNormal];
            self.tableView.hidden = NO;
            [self.tableView reloadData];
            break;
        case ScreenModeEQEditor:
            self.statusTitleLabel.text = self.editingProfileName ?: @"EQ Editor";
            self.eqEditorView.hidden = NO;
            [self loadSlidersForProfile:self.editingProfileName];
            break;
        case ScreenModeNowPlaying:
            self.statusTitleLabel.text = @"Now Playing";
            self.nowPlayingView.hidden = NO;
            break;
        case ScreenModeSettings:
            self.statusTitleLabel.text = @"Settings";
            self.tableView.hidden = NO;
            [self.tableView reloadData];
            break;
        case ScreenModeFiles:
            self.statusTitleLabel.text = @"Files";
            self.tableView.hidden = NO;
            [self.tableView reloadData];
            break;
    }
}

- (void)loadSlidersForProfile:(NSString *)name {
    NSArray<NSNumber *> *gains = self.eqProfiles[name];
    if (!gains || gains.count < 10) return;
    for (NSInteger i = 0; i < 10; i++) {
        float g = [gains[i] floatValue];
        self.eqSliders[i].value = g;
        self.eqValueLabels[i].text = [NSString stringWithFormat:@"%.0f", g];
    }
}

- (void)eqSliderChanged:(UISlider *)sender {
    NSInteger idx = sender.tag;
    float val = roundf(sender.value * 2.0f) / 2.0f;
    self.eqValueLabels[idx].text = [NSString stringWithFormat:@"%.1f", val];
    self.eqUnit.bands[idx].gain = val;

    NSMutableArray *arr = [self.eqProfiles[self.editingProfileName] mutableCopy];
    if (arr.count == 10) {
        arr[idx] = @(val);
        self.eqProfiles[self.editingProfileName] = arr;
        self.activeProfileName = self.editingProfileName;
        [self saveState];
    }
}

#pragma mark - TableView DataSource & Delegate

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (self.currentScreen == ScreenModeHome) return self.menuOrder.count;
    if (self.currentScreen == ScreenModeMusic) return self.allSongs.count;
    if (self.currentScreen == ScreenModePlaylists) return self.playlists.count;
    if (self.currentScreen == ScreenModePlaylistDetail) return self.selectedPlaylist.items.count;
    if (self.currentScreen == ScreenModeEQProfiles) return self.eqProfiles.allKeys.count;
    if (self.currentScreen == ScreenModeSettings) return 2;
    if (self.currentScreen == ScreenModeFiles) return 1;
    return 0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.backgroundColor = [UIColor clearColor];
    cell.textLabel.textColor = [UIColor whiteColor];
    cell.detailTextLabel.textColor = [UIColor colorWithWhite:0.6 alpha:1.0];
    cell.selectionStyle = UITableViewCellSelectionStyleGray;

    if (self.currentScreen == ScreenModeHome) {
        cell.textLabel.text = self.menuOrder[indexPath.row];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (self.currentScreen == ScreenModeMusic) {
        MPMediaItem *item = self.allSongs[indexPath.row];
        cell.textLabel.text = item.title ?: @"Unknown";
        cell.detailTextLabel.text = item.artist ?: @"";
    } else if (self.currentScreen == ScreenModePlaylists) {
        MPMediaPlaylist *pl = self.playlists[indexPath.row];
        cell.textLabel.text = pl.name ?: @"Playlist";
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu tracks", (unsigned long)pl.items.count];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (self.currentScreen == ScreenModePlaylistDetail) {
        MPMediaItem *item = self.selectedPlaylist.items[indexPath.row];
        cell.textLabel.text = item.title ?: @"Unknown";
        cell.detailTextLabel.text = item.artist ?: @"";
    } else if (self.currentScreen == ScreenModeEQProfiles) {
        NSArray *keys = [self.eqProfiles.allKeys sortedArrayUsingSelector:@selector(compare:)];
        NSString *name = keys[indexPath.row];
        cell.textLabel.text = name;
        cell.detailTextLabel.text = [name isEqualToString:self.activeProfileName] ? @"Active" : @"Tap to edit & apply";
        cell.accessoryType = [name isEqualToString:self.activeProfileName] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryDisclosureIndicator;
    } else if (self.currentScreen == ScreenModeSettings) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"Active EQ";
            cell.detailTextLabel.text = self.activeProfileName;
        } else {
            cell.textLabel.text = @"Pocket Controls";
            cell.detailTextLabel.text = @"Use Cydia Activator for Volume Skip";
        }
    } else if (self.currentScreen == ScreenModeFiles) {
        cell.textLabel.text = @"Sync Music via iTunes / Filza";
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu local tracks detected", (unsigned long)self.allSongs.count];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.currentScreen == ScreenModeHome && !self.isEditingMenu) {
        NSString *item = self.menuOrder[indexPath.row];
        if ([item isEqualToString:@"Music"]) [self pushScreen:ScreenModeMusic];
        else if ([item isEqualToString:@"Equalizer"]) [self pushScreen:ScreenModeEQProfiles];
        else if ([item isEqualToString:@"Playlists"]) [self pushScreen:ScreenModePlaylists];
    } else if (self.currentScreen == ScreenModeMusic) {
        self.selectedPlaylist = nil;
        [self playItemAtIndex:indexPath.row inList:self.allSongs];
        [self pushScreen:ScreenModeNowPlaying];
    } else if (self.currentScreen == ScreenModePlaylists) {
        self.selectedPlaylist = self.playlists[indexPath.row];
        [self pushScreen:ScreenModePlaylistDetail];
    } else if (self.currentScreen == ScreenModePlaylistDetail) {
        [self playItemAtIndex:indexPath.row inList:self.selectedPlaylist.items];
        [self pushScreen:ScreenModeNowPlaying];
    } else if (self.currentScreen == ScreenModeEQProfiles) {
        NSArray *keys = [self.eqProfiles.allKeys sortedArrayUsingSelector:@selector(compare:)];
        NSString *name = keys[indexPath.row];
        self.editingProfileName = name;
        [self applyEQProfile:name];
        [self pushScreen:ScreenModeEQEditor];
    }
}

- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)indexPath {
    return (self.currentScreen == ScreenModeHome);
}

- (void)tableView:(UITableView *)tableView moveRowAtIndexPath:(NSIndexPath *)src toIndexPath:(NSIndexPath *)dst {
    NSString *moved = self.menuOrder[src.row];
    [self.menuOrder removeObjectAtIndex:src.row];
    [self.menuOrder insertObject:moved atIndex:dst.row];
    [self saveState];
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath {
    return UITableViewCellEditingStyleNone;
}

@end
