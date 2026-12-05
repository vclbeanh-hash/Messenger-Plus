// Resource-bundle location and the image, tint, and font helper implementations.

#import "MSGPResources.h"
#import "MSGPPrefs.h"

#if __has_include(<rootless.h>)
#import <rootless.h>
#endif

static NSString *const kBundleName = @"MessengerPlus.bundle";

@implementation NSBundle (MSGPlus)

+ (NSBundle *)msgp_resourceBundle {
    static NSBundle *bundle;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSMutableArray<NSString *> *candidates = [NSMutableArray array];

#if __has_include(<rootless.h>)
        // Rootless / roothide: the real path is prefixed at build time.
        [candidates addObject:ROOT_PATH_NS(@"/Library/Application Support/MessengerPlus.bundle")];
#endif
        [candidates addObject:@"/var/jb/Library/Application Support/MessengerPlus.bundle"];
        [candidates addObject:@"/Library/Application Support/MessengerPlus.bundle"];

        for (NSString *path in candidates) {
            if ([NSFileManager.defaultManager fileExistsAtPath:path]) {
                bundle = [NSBundle bundleWithPath:path];
                if (bundle) break;
            }
        }

        if (!bundle) {
            // Embedded-in-IPA layout: the bundle sits next to the executable.
            NSString *embedded = [NSBundle.mainBundle.bundlePath
                stringByAppendingPathComponent:kBundleName];
            bundle = [NSBundle bundleWithPath:embedded];
        }

        if (!bundle) {
            MSGPLog(@"resource bundle not found - falling back to main bundle");
            bundle = NSBundle.mainBundle;
        }
    });
    return bundle;
}

@end

@implementation UIImage (MSGPlus)

+ (UIImage *)msgp_imageNamed:(NSString *)name {
    UIImage *image = [UIImage imageNamed:name
                                inBundle:NSBundle.msgp_resourceBundle
           compatibleWithTraitCollection:nil];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

+ (UIImage *)msgp_symbolNamed:(NSString *)name size:(CGFloat)size {
    return [self msgp_symbolNamed:name size:size weight:UIImageSymbolWeightRegular];
}

+ (UIImage *)msgp_symbolNamed:(NSString *)name
                          size:(CGFloat)size
                        weight:(UIImageSymbolWeight)weight {
    UIImageSymbolConfiguration *config =
        [UIImageSymbolConfiguration configurationWithPointSize:size weight:weight];
    UIImage *image = [UIImage systemImageNamed:name withConfiguration:config];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

@end

UIColor *MSGPTintColor(void) {
    static UIColor *tint;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        tint = [UIColor colorWithRed:0.545 green:0.769 blue:0.988 alpha:1.0]; // #8BC4FC
    });
    return tint;
}

UIColor *MSGPPanelColor(void) { return UIColor.blackColor; }

UIColor *MSGPCardColor(void) {
    static UIColor *card;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        card = [UIColor colorWithRed:28.0/255.0 green:28.0/255.0 blue:30.0/255.0 alpha:1.0]; // #1C1C1E
    });
    return card;
}

UIColor *MSGPIconColor(void) { return UIColor.whiteColor; }

UIFont *MSGPFont(CGFloat size, UIFontWeight weight) {
    UIFont *base = [UIFont systemFontOfSize:size weight:weight];
    if (@available(iOS 13.0, *)) {
        UIFontDescriptor *rounded = [base.fontDescriptor
            fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
        if (rounded) return [UIFont fontWithDescriptor:rounded size:size];
    }
    return base;
}

#pragma mark - Localization

// Loads <lang>.lproj/Localizable.strings from the resource bundle for the
// language picked inside the tweak (not the system language) and caches the two
// dictionaries currently in play: the chosen language and Base (the fallback).

static NSDictionary<NSString *, NSString *> *MSGPStringsForLanguage(NSString *language) {
    static NSMutableDictionary<NSString *, NSDictionary *> *cache;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ cache = [NSMutableDictionary dictionary]; });

    if (language.length == 0) language = @"Base";

    @synchronized(cache) {
        NSDictionary *strings = cache[language];
        if (strings) return strings;

        NSString *path = [NSBundle.msgp_resourceBundle pathForResource:@"Localizable"
                                                                ofType:@"strings"
                                                           inDirectory:nil
                                                       forLocalization:language];
        strings = path ? [NSDictionary dictionaryWithContentsOfFile:path] : nil;
        if (!strings) strings = @{};   // negative-cache so a missing file is not re-probed
        cache[language] = strings;
        return strings;
    }
}

// Compiled strings keep settings legible even if a sideload injector omits resources.
static NSDictionary *LEMEmbeddedStrings(BOOL vietnamese) {
    static NSDictionary *english, *vi;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        english = @{
            @"alert.metaplus.confirm": @"Enable",
            @"alert.metaplus.message": @"This unlocks paid features for preview only. If you use a feature that interacts with Meta's servers, your account may be suspended.",
            @"alert.metaplus.title": @"Enable Subscriber Features?",
            @"appicon.error.failed": @"Could not change the app icon.",
            @"appicon.error.unsupported": @"This device does not support alternate icons.",
            @"cat.appearance.summary": @"Alternate app icons",
            @"cat.appearance.title": @"Appearance",
            @"cat.chrome.summary": @"Hide tabs and the Meta AI button",
            @"cat.chrome.title": @"Navigation",
            @"cat.general.summary": @"Language, links, cache and reset",
            @"cat.general.title": @"General",
            @"cat.media.summary": @"HD uploads and view-once media",
            @"cat.media.title": @"Media",
            @"cat.privacy.summary": @"What Messenger reports about you",
            @"cat.privacy.title": @"Privacy",
            @"cat.stories.summary": @"View anonymously and clean up the viewer",
            @"cat.stories.title": @"Stories",
            @"cat.subscriber.summary": @"Preview Meta's paid features",
            @"cat.subscriber.title": @"Subscriber Features",
            @"common.cancel": @"Cancel",
            @"common.ok": @"OK",
            @"footer.hidetabs": @"Takes effect the next time Messenger lays out the tab bar; force quit to apply now.",
            @"footer.metaplus": @"Preview only. Server-side features will not work.",
            @"info.appVersion": @"Messenger",
            @"info.developer": @"Developer",
            @"info.deviceName": @"Device",
            @"info.github": @"GitHub",
            @"info.iosVersion": @"iOS",
            @"info.plusVersion": @"Messenger Plus",
            @"info.telegram": @"Telegram",
            @"nav.settings": @"Settings",
            @"reset.confirm": @"Reset",
            @"reset.message": @"Every option goes back to its default.",
            @"reset.title": @"Reset Settings?",
            @"row.allowcapture.desc": @"Show “view once” media in screenshots and recordings",
            @"row.allowcapture.title": @"Capture View-Once Media",
            @"row.appicon.desc": @"Choose an alternate app icon",
            @"row.appicon.title": @"App Icon",
            @"row.autoclear.title": @"Clear Cache on Launch",
            @"row.cacheschedule.12h": @"12 hours",
            @"row.cacheschedule.24h": @"24 hours",
            @"row.cacheschedule.desc": @"Clears the cache on the first launch after each scheduled time.",
            @"row.cacheschedule.off": @"Off",
            @"row.cacheschedule.title": @"Scheduled Cleanup Every",
            @"row.checkupdate.desc": @"See if a newer version is available.",
            @"row.checkupdate.title": @"Check for Update",
            @"row.clearcache.title": @"Clear Cache",
            @"row.hidealsofrommeta.desc": @"Remove the cross-promotion section from the menu",
            @"row.hidealsofrommeta.title": @"Hide “Also from Meta”",
            @"row.hidemetaai.desc": @"Remove the floating Meta AI button",
            @"row.hidemetaai.title": @"Hide Meta AI",
            @"row.hidenotificationstab.desc": @"Remove the Notifications tab from the tab bar",
            @"row.hidenotificationstab.title": @"Hide Notifications Tab",
            @"row.hidepeopletab.desc": @"Remove the People tab from the tab bar",
            @"row.hidepeopletab.title": @"Hide People Tab",
            @"row.hidereplybar.desc": @"Remove the reply bar from the Stories viewer",
            @"row.hidereplybar.title": @"Hide Reply Bar",
            @"row.language.title": @"Language",
            @"row.linksinsafari.desc": @"Open external links in Safari instead of the in-app browser",
            @"row.linksinsafari.title": @"Open Links in Safari",
            @"row.loopstories.desc": @"Automatically loop videos inside Stories",
            @"row.loopstories.title": @"Loop Stories",
            @"row.metaplus.desc": @"Preview the paid features without subscribing",
            @"row.metaplus.title": @"Enable Subscriber Features",
            @"row.noautoadvance.desc": @"Stay on a story instead of advancing to the next one",
            @"row.noautoadvance.title": @"Disable Auto-Advance",
            @"row.noscreenshot.desc": @"Keep your screenshots from being reported in chats",
            @"row.noscreenshot.title": @"No Screenshot Detection",
            @"row.notifyupdates.desc": @"Check for a new version on launch",
            @"row.notifyupdates.title": @"Update Notifications",
            @"row.reset.title": @"Reset to Defaults",
            @"row.savelongpress.desc": @"Hold a photo or video to save it to your camera roll",
            @"row.savelongpress.title": @"Long-Press to Save",
            @"row.suspend.desc": @"Restart to apply options that need a fresh launch",
            @"row.suspend.title": @"Force Quit Messenger",
            @"row.tabbarstyle.black": @"Black",
            @"row.tabbarstyle.desc": @"Liquid Glass needs iOS 26 or later; below that it stays black.",
            @"row.tabbarstyle.glass": @"Liquid Glass",
            @"row.tabbarstyle.grey": @"Messenger's own",
            @"row.tabbarstyle.title": @"Tab Bar",
            @"row.unlimitedviewonce.desc": @"Open “view once” photos and videos as often as you like",
            @"row.unlimitedviewonce.title": @"Unlimited View Once",
            @"row.uploadhd.desc": @"Always send photos at HD quality in chats",
            @"row.uploadhd.title": @"Upload Photos in HD",
            @"row.watchstories.desc": @"View stories without being marked as seen",
            @"row.watchstories.title": @"Watch Stories Anonymously",
            @"row.welcome.title": @"Welcome Screen",
            @"story.markseen.message": @"Send the read receipt for this story now?",
            @"story.markseen.title": @"Mark as Seen",
            @"toast.cacheCleared": @"Freed %@",
            @"toast.markSeenFailed": @"Could not mark this story as seen",
            @"toast.markedSeen": @"Marked as seen",
            @"toast.mediaSaveFailed": @"Could not save this media",
            @"toast.mediaSaved": @"Saved to Photos",
            @"toast.mediaSaving": @"Saving to Photos…",
            @"toast.settingsReset": @"Settings reset",
            @"update.failed": @"Couldn't check for updates.",
            @"update.github": @"Download from GitHub",
            @"update.later": @"Later",
            @"update.nochangelog": @"No changelog provided for this release.",
            @"update.subtitle": @"Version %@ is now available.",
            @"update.telegram": @"Download from Telegram",
            @"update.title": @"Update Available",
            @"update.uptodate": @"You're on the latest version.",
            @"update.whatsnew": @"What's New",
        };
        vi = @{
            @"nav.settings": @"Cài đặt",
            @"cat.appearance.title": @"Giao diện",
            @"cat.appearance.summary": @"Icon ứng dụng và thanh tab kính lỏng",
            @"cat.chrome.title": @"Điều hướng",
            @"cat.chrome.summary": @"Ẩn thanh tab và nút Meta AI",
            @"cat.general.title": @"Cài đặt chung",
            @"cat.general.summary": @"Ngôn ngữ, liên kết, bộ nhớ đệm",
            @"cat.media.title": @"Ảnh và video",
            @"cat.media.summary": @"Chất lượng ảnh và nội dung đa phương tiện",
            @"cat.privacy.title": @"Quyền riêng tư",
            @"cat.privacy.summary": @"Tùy chọn quyền riêng tư",
            @"cat.stories.title": @"Tin (Story)",
            @"cat.stories.summary": @"Tùy chỉnh trình xem tin",
            @"cat.subscriber.title": @"Tính năng thuê bao",
            @"cat.subscriber.summary": @"Xem trước tính năng thuê bao",
            @"common.cancel": @"Hủy",
            @"common.ok": @"OK",
            @"reset.confirm": @"Đặt lại",
            @"reset.message": @"Mọi tùy chọn sẽ trở về mặc định.",
            @"reset.title": @"Đặt lại cài đặt?",
            @"row.appicon.title": @"Icon ứng dụng",
            @"row.appicon.desc": @"Chọn icon thay thế",
            @"row.autoclear.title": @"Tự dọn bộ nhớ đệm",
            @"row.cacheschedule.12h": @"12 giờ",
            @"row.cacheschedule.24h": @"24 giờ",
            @"row.cacheschedule.off": @"Tắt",
            @"row.cacheschedule.title": @"Chu kỳ dọn bộ nhớ",
            @"row.cacheschedule.desc": @"Dọn bộ nhớ đệm ở lần mở app đầu tiên sau thời điểm đã đặt.",
            @"row.clearcache.title": @"Dọn bộ nhớ đệm",
            @"row.checkupdate.title": @"Kiểm tra cập nhật",
            @"row.checkupdate.desc": @"Kiểm tra phiên bản mới.",
            @"row.hidealsofrommeta.title": @"Ẩn ứng dụng khác từ Meta",
            @"row.hidealsofrommeta.desc": @"Ẩn khu vực quảng bá ứng dụng",
            @"row.hidemetaai.title": @"Ẩn Meta AI",
            @"row.hidemetaai.desc": @"Ẩn nút Meta AI nổi",
            @"row.hidenotificationstab.title": @"Ẩn tab thông báo",
            @"row.hidenotificationstab.desc": @"Bỏ tab thông báo khỏi thanh điều hướng",
            @"row.hidepeopletab.title": @"Ẩn tab mọi người",
            @"row.hidepeopletab.desc": @"Bỏ tab mọi người khỏi thanh điều hướng",
            @"row.hidereplybar.title": @"Ẩn ô trả lời Story",
            @"row.hidereplybar.desc": @"Ẩn ô nhập phản hồi trong trình xem tin",
            @"row.language.title": @"Ngôn ngữ",
            @"row.linksinsafari.title": @"Mở liên kết bằng Safari",
            @"row.linksinsafari.desc": @"Dùng Safari thay trình duyệt trong app",
            @"row.loopstories.title": @"Lặp video Story",
            @"row.loopstories.desc": @"Tự động lặp video trong tin",
            @"row.noautoadvance.title": @"Tắt tự chuyển Story",
            @"row.noautoadvance.desc": @"Giữ nguyên tin đang xem",
            @"row.notifyupdates.title": @"Thông báo cập nhật",
            @"row.notifyupdates.desc": @"Kiểm tra cập nhật khi mở app",
            @"row.reset.title": @"Khôi phục mặc định",
            @"row.suspend.title": @"Thoát Messenger",
            @"row.suspend.desc": @"Mở lại app để áp dụng tùy chọn",
            @"row.tabbarstyle.black": @"Đen",
            @"row.tabbarstyle.grey": @"Mặc định Messenger",
            @"row.tabbarstyle.glass": @"Liquid Glass",
            @"row.tabbarstyle.title": @"Thanh điều hướng",
            @"row.tabbarstyle.desc": @"Kính lỏng cần iOS 26 trở lên; bản cũ dùng nền đen.",
            @"row.uploadhd.title": @"Gửi ảnh HD",
            @"row.uploadhd.desc": @"Ưu tiên chất lượng HD khi gửi ảnh",
            @"row.welcome.title": @"Màn hình chào mừng",
            @"row.watchstories.title": @"Xem Story ẩn danh",
            @"row.watchstories.desc": @"Xem tin không đánh dấu đã xem",
            @"row.unlimitedviewonce.title": @"Xem lại nội dung một lần",
            @"row.unlimitedviewonce.desc": @"Tùy chọn xem lại nội dung một lần",
            @"row.savelongpress.title": @"Nhấn giữ để lưu",
            @"row.savelongpress.desc": @"Nhấn giữ ảnh hoặc video để lưu",
            @"row.noscreenshot.title": @"Ẩn phát hiện chụp màn hình",
            @"row.noscreenshot.desc": @"Tùy chọn báo cáo chụp màn hình",
            @"row.allowcapture.title": @"Chụp nội dung một lần",
            @"row.allowcapture.desc": @"Tùy chọn chụp và quay màn hình",
            @"row.metaplus.title": @"Xem trước tính năng thuê bao",
            @"row.metaplus.desc": @"Chỉ xem trước giao diện",
            @"alert.metaplus.confirm": @"Bật",
            @"alert.metaplus.title": @"Bật tính năng thuê bao?",
            @"alert.metaplus.message": @"Chỉ để xem trước. Tính năng tương tác máy chủ có thể khiến tài khoản bị hạn chế.",
            @"footer.metaplus": @"Chỉ xem trước. Các chức năng cần máy chủ sẽ không hoạt động.",
            @"footer.hidetabs": @"Có hiệu lực khi thanh điều hướng được bố trí lại hoặc sau khi mở lại ứng dụng.",
            @"toast.settingsReset": @"Đã đặt lại cài đặt",
            @"toast.cacheCleared": @"Đã giải phóng %@",
            @"toast.mediaSaved": @"Đã lưu vào Ảnh",
            @"toast.mediaSaveFailed": @"Không thể lưu nội dung",
            @"toast.mediaSaving": @"Đang lưu vào Ảnh…",
            @"toast.markedSeen": @"Đã đánh dấu đã xem",
            @"toast.markSeenFailed": @"Không thể đánh dấu tin",
            @"story.markseen.title": @"Đánh dấu đã xem",
            @"story.markseen.message": @"Gửi trạng thái đã xem cho tin này?",
            @"appicon.error.failed": @"Không thể đổi icon.",
            @"appicon.error.unsupported": @"Thiết bị không hỗ trợ đổi icon.",
            @"update.failed": @"Không thể kiểm tra cập nhật.",
            @"update.github": @"Tải từ GitHub",
            @"update.later": @"Để sau",
            @"update.nochangelog": @"Không có ghi chú thay đổi.",
            @"update.subtitle": @"Đã có phiên bản %@.",
            @"update.telegram": @"Tải từ Telegram",
            @"update.title": @"Có bản cập nhật",
            @"update.uptodate": @"Bạn đang dùng bản mới nhất.",
            @"update.whatsnew": @"Có gì mới",
            @"info.appVersion": @"Messenger",
            @"info.developer": @"Nhà phát triển",
            @"info.deviceName": @"Thiết bị",
            @"info.github": @"GitHub",
            @"info.iosVersion": @"iOS",
            @"info.plusVersion": @"Messenger Plus",
            @"info.telegram": @"Telegram",
        };
    });
    return vietnamese ? vi : english;
}

NSString *MSGPLocalizedString(NSString *key) {
    if (key.length == 0) return key;
    NSString *language = [MSGPPrefs.shared stringForKey:MSGPKeyLanguage];

    BOOL vietnamese = [language isEqualToString:@"vi"] || language == nil;
    if (vietnamese) {
        NSString *translated = LEMEmbeddedStrings(YES)[key];
        if (translated) return translated;
    }
    NSString *value = MSGPStringsForLanguage(language)[key];
    if (value) return value;

    value = MSGPStringsForLanguage(@"Base")[key];
    return value ?: LEMEmbeddedStrings(vietnamese)[key] ?: LEMEmbeddedStrings(NO)[key] ?: key;
}
