// SPDX-License-Identifier: GPL-3.0-or-later
#import "LEMAutoReply.h"
#import "MSGPPrefs.h"
#import <objc/runtime.h>
#import <stdlib.h>
#import <QuartzCore/QuartzCore.h>

static NSString *const Enabled = @"lemAutoReplyEnabled";
static NSString *const Message = @"lemAutoReplyMessage";
static BOOL scanning;
static NSString *report;

// Inspect declarations only, never instance data or message contents.
static BOOL LEMRelevantClass(NSString *name) {
    return [name containsString:@"MSGThreadMessageSendTextHelper"] ||
           [name containsString:@"MSGThreadMessageSendUtils"] ||
           [name containsString:@"MSGSendMessageText"] ||
           [name containsString:@"MSGSendMessageRequiredInput"] ||
           [name containsString:@"MSGSendMessageOptionalInput"] ||
           [name containsString:@"MSGInboxMailboxLoader"] ||
           [name containsString:@"MSGThreadViewMessageSendManager"] ||
           [name containsString:@"MSGThreadManagerRowAdapter"] ||
           [name containsString:@"MCSSThreadListRowData"] ||
           [name isEqualToString:@"MSGThreadListDataSource"];
}

static NSString *LEMDiagnostic(void) {
    NSMutableString *out = [NSMutableString stringWithFormat:@"LEM Auto Reply Targeted Diagnostic v5\nApp: %@\niOS: %@\n", [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"], NSProcessInfo.processInfo.operatingSystemVersionString];
    unsigned count = 0;
    Class *classes = objc_copyClassList(&count);
    NSUInteger matched = 0, methodsTotal = 0;
    CFTimeInterval deadline = CACurrentMediaTime() + 4.0;
    BOOL truncated = NO;
    for (unsigned i = 0; i < count; i++) {
        if ((i % 128) == 0 && CACurrentMediaTime() >= deadline) { truncated = YES; break; }
        @autoreleasepool {
            Class cls = classes[i];
            const char *raw = class_getName(cls);
            if (!raw) continue;
            NSString *name = [NSString stringWithUTF8String:raw];
            if (!LEMRelevantClass(name)) continue;
            matched++;
            Class parent = class_getSuperclass(cls);
            [out appendFormat:@"\nCLASS %@ : %@\n", name, parent ? NSStringFromClass(parent) : @"(none)"];
            unsigned pc = 0;
            objc_property_t *props = class_copyPropertyList(cls, &pc);
            for (unsigned j=0; j<pc; j++) {
                [out appendFormat:@"P %s %s\n", property_getName(props[j]), property_getAttributes(props[j]) ?: "?"];
            }
            free(props);
            for (int kind=0; kind<2; kind++) {
                Class target = kind ? object_getClass(cls) : cls;
                if (!target) continue;
                unsigned n=0;
                Method *methods=class_copyMethodList(target, &n);
                for (unsigned j=0; j<n; j++) {
                    [out appendFormat:@"%@ %@ %s\n", kind ? @"+" : @"-", NSStringFromSelector(method_getName(methods[j])), method_getTypeEncoding(methods[j]) ?: "?"];
                    methodsTotal++;
                    if (methodsTotal >= 4000) { truncated=YES; break; }
                }
                free(methods);
                if (truncated) break;
            }
            if (truncated) break;
        }
    }
    free(classes);
    [out appendFormat:@"\nClasses in runtime: %u\nTarget classes: %lu\nMethods: %lu\nTruncated: %@\nNo messages read or sent.\n", count, (unsigned long)matched, (unsigned long)methodsTotal, truncated ? @"YES" : @"NO"];
    return out;
}
static void LEMScan(void (^completion)(NSString *)) {
    if (scanning) return;
    scanning=YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSString *result=LEMDiagnostic();
        dispatch_async(dispatch_get_main_queue(), ^{
            report=result;
            scanning=NO;
            if (completion) completion(report);
        });
    });
}
void LEMAutoReplyInstall(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *n) {
            if (!MSGPEnabled(Enabled)) return;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3*NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive && MSGPEnabled(Enabled)) LEMScan(nil);
            });
        }];
    });
}
void LEMAutoReplyEdit(UIViewController *controller) {
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Nội dung Auto Reply" message:@"Chỉ lưu cấu hình, chưa tự gửi." preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text=[MSGPPrefs.shared stringForKey:Message];
        field.placeholder=@"Nhập nội dung phản hồi";
    }];
    [a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *weakAlert=a;
    [a addAction:[UIAlertAction actionWithTitle:@"Lưu" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSString *value=[weakAlert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (value.length>1000) value=[value substringToIndex:1000];
        [MSGPPrefs.shared setString:value forKey:Message];
        [MSGPPrefs.shared commit];
    }]];
    [controller presentViewController:a animated:YES completion:nil];
}
static void LEMPresentExport(UIViewController *vc, NSString *result) {
    if (!vc || !vc.viewIfLoaded.window) return;
    UIViewController *host = vc;
    while (host.presentedViewController && !host.presentedViewController.isBeingDismissed) host = host.presentedViewController;
    if (host.isBeingDismissed) return;
    UIAlertController *menu = [UIAlertController alertControllerWithTitle:@"Nhật ký đã tạo" message:@"Chọn sao chép nội dung hoặc chia sẻ file TXT." preferredStyle:UIAlertControllerStyleAlert];
    [menu addAction:[UIAlertAction actionWithTitle:@"Sao chép nhật ký" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        UIPasteboard.generalPasteboard.string = result;
    }]];
    __weak UIViewController *weakHost = host;
    [menu addAction:[UIAlertAction actionWithTitle:@"Chia sẻ file TXT" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        UIViewController *presenter = weakHost;
        if (!presenter.viewIfLoaded.window) return;
        NSURL *file = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"LEM-AutoReply-Diagnostic-V5.txt"]];
        NSError *error = nil;
        BOOL wrote = [result writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:&error];
        NSArray *items = wrote ? @[file] : @[result];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIViewController *target = presenter;
            while (target.presentedViewController && !target.presentedViewController.isBeingDismissed) target = target.presentedViewController;
            if (!target.viewIfLoaded.window || target.isBeingDismissed) return;
            UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:items applicationActivities:nil];
            share.popoverPresentationController.sourceView = target.view;
            share.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(target.view.bounds), CGRectGetMidY(target.view.bounds), 1, 1);
            [target presentViewController:share animated:YES completion:nil];
        });
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    [host presentViewController:menu animated:YES completion:nil];
}
void LEMAutoReplyExport(UIViewController *controller) {
    if (!controller.viewIfLoaded.window) return;
    if (scanning) {
        if (report.length) LEMPresentExport(controller, report);
        else {
            UIAlertController *busy = [UIAlertController alertControllerWithTitle:@"Đang tạo nhật ký" message:@"Bộ dò đang chạy. Chọn lại mục xuất nhật ký khi hoàn tất." preferredStyle:UIAlertControllerStyleAlert];
            [busy addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
            [controller presentViewController:busy animated:YES completion:nil];
        }
        return;
    }
    __weak UIViewController *weakController = controller;
    UIAlertController *progress = [UIAlertController alertControllerWithTitle:@"Đang tạo nhật ký" message:@"Kiểm tra thông tin kỹ thuật của ứng dụng…" preferredStyle:UIAlertControllerStyleAlert];
    [controller presentViewController:progress animated:YES completion:^{
        LEMScan(^(NSString *result) {
            UIViewController *vc = weakController;
            [progress dismissViewControllerAnimated:YES completion:^{
                LEMPresentExport(vc, result);
            }];
        });
    }];
}
