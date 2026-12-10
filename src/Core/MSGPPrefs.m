// Preference store implementation. Registers default values at launch and posts
// a change notification on commit.

#import "MSGPPrefs.h"

static NSString *const kSuiteName = @"com.shajon.msgplus";

@implementation MSGPPrefs {
    NSUserDefaults *_defaults;
}

+ (MSGPPrefs *)shared {
    static MSGPPrefs *shared;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ shared = [[self alloc] init]; });
    return shared;
}

- (instancetype)init {
    if ((self = [super init])) {
        _defaults = [[NSUserDefaults alloc] initWithSuiteName:kSuiteName];
        [_defaults registerDefaults:[self.class defaultValues]];
    }
    return self;
}

+ (NSDictionary<NSString *, id> *)defaultValues {
    // A fresh install arrives with the features already on, apart from those
    // whose effect reaches the account rather than this device.
    return @{
        MSGPKeyHideMetaAI : @YES,
        MSGPKeyHideAlsoFromMeta : @YES,
        // This turns on paid subscriber UI the servers have not granted, and
        // acting on such a perk can get the account flagged, so it stays a
        // deliberate opt-in behind its confirmation.
        MSGPKeyMetaPlus : @NO,
        MSGPKeyWatchStoriesAnonymously : @YES,
        MSGPKeyHideReplyBar : @YES,
        MSGPKeyNoAutoAdvance : @YES,
        MSGPKeyLoopStories : @YES,
        MSGPKeyLinksInSafari : @YES,
        MSGPKeyUploadHDPhotos : @YES,
        MSGPKeyUnlimitedViewOnce : @YES,
        MSGPKeySaveOnLongPress : @YES,
        MSGPKeyDownloadHDMedia : @YES,
        // A tap on a call button places a real call, so the guard that stops it
        // is the user's to switch on.
        MSGPKeyCallConfirmation : @NO,
        // Withholding a read receipt changes what other people are told, so it
        // is the user's call to make rather than a default.
        MSGPKeyReadChatsAnonymously : @NO,
        MSGPKeyNoScreenshotDetection : @YES,
        MSGPKeyAllowScreenCapture : @YES,
        // The automatic sweep is the schedule, not every launch: a launch sweep
        // makes the app re-download its caches on every cold start.
        MSGPKeyAutoClearCache : @NO,
        MSGPKeyCacheSchedule : @"24",
        MSGPKeyTabBarStyle : @"glass",
        @"lem.chat.nativeGlass" : @YES,
        @"lem.instant.hide" : @NO,
        @"lem.glass.pure" : @NO,
        @"lem.rainbow.enabled" : @YES,
        @"lem.rainbow.full" : @NO,
        @"lem.rainbow.neon" : @NO,
        @"lem.rainbow.search" : @YES,
        @"lem.rainbow.banner" : @YES,
        @"lem.rainbow.bannerGlass" : @YES,
        @"lem.rainbow.speed" : @0.40,
        @"lem.rainbow.intensity" : @0.55,
        @"lem.rainbow.transparency" : @0.85,
        @"lem.glass.chatHeader" : @YES,
        @"lem.glass.titleClarity" : @0.88,
        @"lem.glass.callsClarity" : @0.88,
        @"lem.glass.headerEdge" : @0.18,
        @"lem.glass.bubbleFill" : @0.56,
        @"lem.glass.inputFill" : @0.12,
        @"lem.glass.edge" : @0.0,
        @"lem.clean.suggestions" : @NO,
        @"lem.clean.storyTray" : @NO,
        @"lem.clean.notes" : @NO,
        @"lem.debug.multiple" : @NO,
        @"lem.debug.inChat" : @NO,
        @"lem.privacy.chatGesture" : @NO,
        @"lem.privacy.snapshot" : @NO,
        @"lem.privacy.notificationPreview" : @NO,
        @"lem.wallpaper.chat" : @NO,
        @"lem.glass.spring" : @NO,
        @"lem.voice9.enabled" : @NO,
        @"lem.voice9.style" : @1,
        @"lem.wallpaper.zoom" : @0.0,
        @"lem.wallpaper.x" : @0.5,
        @"lem.wallpaper.y" : @0.5,
        @"lem.wallpaper.autoShade" : @NO,
        @"lem.wallpaper.enabled" : @NO,
        @"lem.wallpaper.opacity" : @0.65,
        @"lem.wallpaper.blur" : @0.10,
        @"lem.wallpaper.dark" : @0.35,
        MSGPKeyHidePeopleTab : @NO,
        MSGPKeyHideNotificationsTab : @NO,
        MSGPKeyNotifyUpdates : @YES,
    };
}

- (BOOL)boolForKey:(NSString *)key {
    return [_defaults boolForKey:key];
}

- (void)setBool:(BOOL)value forKey:(NSString *)key {
    [_defaults setBool:value forKey:key];
}

- (double)doubleForKey:(NSString *)key {
    return [_defaults doubleForKey:key];
}

- (void)setDouble:(double)value forKey:(NSString *)key {
    [_defaults setDouble:value forKey:key];
}

- (NSString *)stringForKey:(NSString *)key {
    id value = [_defaults objectForKey:key];
    return [value isKindOfClass:NSString.class] ? value : nil;
}

- (void)setString:(NSString *)value forKey:(NSString *)key {
    if (value) {
        [_defaults setObject:value forKey:key];
    } else {
        [_defaults removeObjectForKey:key];
    }
}

- (void)commit {
    [_defaults synchronize];
    [NSNotificationCenter.defaultCenter
        postNotificationName:MSGPSettingsDidChangeNotification
                      object:nil];
}

- (void)resetToDefaults {
    // The welcome screen is not a setting: a reset must not bring it back for
    // someone who has already dismissed it for good.
    BOOL introduced = [_defaults boolForKey:MSGPKeyIntroduced];
    [_defaults removePersistentDomainForName:kSuiteName];
    [_defaults registerDefaults:[self.class defaultValues]];
    [_defaults setBool:introduced forKey:MSGPKeyIntroduced];
    [self commit];
}

@end
