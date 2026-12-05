// SPDX-License-Identifier: GPL-3.0-or-later
#import "LEMAutoReply.h"
#import "MSGPPrefs.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <stdlib.h>
#import <stdint.h>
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
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Nội dung Auto Reply" message:@"Nội dung dùng cho thử nghiệm Auto Reply một chat." preferredStyle:UIAlertControllerStyleAlert];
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


// Session-only, opt-in one-recipient auto reply experiment.
static void (*LEMOriginalSend)(id, SEL, id, id);
static id (*LEMOriginalRows)(id, SEL);
static __weak id LEMInboxSource;
static id LEMRequired;
static NSString *LEMTarget, *LEMSender;
static NSString *LEMStatus = @"Chưa cấu hình";
static CFTimeInterval LEMCaptureUntil, LEMEnabledUntil;
static int64_t LEMAfterMs;
static NSUInteger LEMGeneration;
static BOOL LEMActive;

static BOOL LEMSignature(id object, SEL selector, unsigned argc, char ret, const char *args) {
    if (!object || ![object respondsToSelector:selector]) return NO;
    Method method = class_getInstanceMethod(object_getClass(object), selector);
    if (!method || method_getNumberOfArguments(method) != argc + 2) return NO;
    char type[32] = {0};
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != ret) return NO;
    for (unsigned i = 0; i < argc; i++) {
        method_getArgumentType(method, i+2, type, sizeof(type));
        if (type[0] != args[i]) return NO;
    }
    return YES;
}
static id LEMGet(id o, NSString *key) {
    SEL s = NSSelectorFromString(key);
    return LEMSignature(o,s,0,'@',"") ? ((id(*)(id,SEL))objc_msgSend)(o,s) : nil;
}
static BOOL LEMBool(id o, NSString *key, BOOL fallback) {
    SEL s=NSSelectorFromString(key);
    return LEMSignature(o,s,0,'B',"") ? ((BOOL(*)(id,SEL))objc_msgSend)(o,s) : fallback;
}
static int64_t LEMInt64(id o, NSString *key, int64_t fallback) {
    SEL s=NSSelectorFromString(key);
    return LEMSignature(o,s,0,'q',"") ? ((int64_t(*)(id,SEL))objc_msgSend)(o,s) : fallback;
}
static NSString *LEMID(id o) {
    NSString *s=[o isKindOfClass:NSString.class] ? o : ([o isKindOfClass:NSNumber.class] ? [o stringValue] : nil);
    if (!s.length || s.length>25 || [s isEqualToString:@"0"]) return nil;
    if ([s rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound) return nil;
    return s;
}
static void LEMStop(NSString *status) {
    LEMActive=NO; LEMCaptureUntil=0; LEMEnabledUntil=0;
    LEMGeneration++; LEMRequired=nil; LEMTarget=nil; LEMSender=nil;
    LEMStatus=status;
}
static id LEMFindRow(void) {
    id source=LEMInboxSource;
    if (!source || !LEMTarget || !LEMOriginalRows) return nil;
    id rows=LEMOriginalRows(source,NSSelectorFromString(@"inboxRows"));
    if (![rows isKindOfClass:NSArray.class]) return nil;
    NSUInteger checked=0;
    for (id row in rows) {
        if (++checked>300) break;
        NSString *name=NSStringFromClass([row class]);
        if (![name isEqualToString:@"MCSSThreadListRowDataAsInboxRowAdapter"] &&
            ![name hasSuffix:@".MSGThreadManagerRowAdapter"] &&
            ![name isEqualToString:@"MSGThreadManagerRowAdapter"]) continue;
        if (![LEMID(LEMGet(row,@"consistentThreadFbid")) isEqualToString:LEMTarget]) continue;
        NSString *peer=LEMID(LEMGet(row,@"contactIdInt64"));
        if (!peer || [peer isEqualToString:LEMSender]) continue;
        // Require an affirmative one-to-one eligibility signal and no group.
        if (!LEMBool(row,@"isEligibleForDefaultE2eeOneToOneThread",NO) ||
            !LEMBool(row,@"canViewerMessage",NO) ||
            LEMBool(row,@"isSelfThread",YES) ||
            LEMBool(row,@"isDisappearingMode",YES) ||
            LEMInt64(row,@"groupId",-1)!=0) continue;
        id reason=LEMGet(row,@"cannotReplyReason");
        if (reason && !([reason isKindOfClass:NSString.class] && [reason length]==0)) continue;
        return row;
    }
    return nil;
}
static id LEMWithObject(id builder, NSString *key, id value) {
    SEL s=NSSelectorFromString(key);
    if (!value || !LEMSignature(builder,s,1,'@',"@")) return nil;
    return ((id(*)(id,SEL,id))objc_msgSend)(builder,s,value);
}
static id LEMWithInt64(id builder, NSString *key, int64_t value) {
    SEL s=NSSelectorFromString(key);
    if (!LEMSignature(builder,s,1,'@',"q")) return nil;
    return ((id(*)(id,SEL,int64_t))objc_msgSend)(builder,s,value);
}
static void LEMTryReply(void) {
    if (!LEMActive) return;
    if (CACurrentMediaTime()>=LEMEnabledUntil) { LEMStop(@"Hết thời hạn thử nghiệm"); return; }
    if (!MSGPEnabled(Enabled) || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
    @try {
        id row=LEMFindRow();
        if (!row || !LEMBool(row,@"isUnreadValid",NO) || !LEMBool(row,@"isUnread",NO)) return;
        if (LEMInt64(row,@"lastActivityTimestampMs",0)<=LEMAfterMs) return;
        NSString *peer=LEMID(LEMGet(row,@"contactIdInt64"));
        if (!peer || ![LEMID(LEMGet(row,@"snippetSenderContactId")) isEqualToString:peer]) return;
        if ([LEMGet(row,@"draftMessage") length] || [LEMGet(row,@"currentComposerUserInput") length]) return;
        NSString *message=[[MSGPPrefs.shared stringForKey:Message] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!message.length || message.length>1000 || !LEMRequired || !LEMOriginalSend) return;
        Class factory=NSClassFromString(@"MSGSendMessageTextOptionalInputBuilder");
        id b=LEMGet(factory,@"sendMessageTextOptionalInput");
        b=LEMWithObject(b,@"withText:",message);
        b=LEMWithObject(b,@"withThreadFbid:",LEMGet(row,@"consistentThreadFbid"));
        int64_t caps=LEMInt64(row,@"threadCapabilities",INT64_MIN);
        int64_t caps2=LEMInt64(row,@"threadCapabilities2",INT64_MIN);
        if (caps==INT64_MIN || caps2==INT64_MIN) { LEMStop(@"Không xác minh được tham số chat"); return; }
        b=LEMWithInt64(b,@"withThreadCapabilities:",caps);
        b=LEMWithInt64(b,@"withThreadCapabilities2:",caps2);
        id optional=LEMGet(b,@"build");
        if (![optional isKindOfClass:NSClassFromString(@"MSGSendMessageTextOptionalInput")]) {
            LEMStop(@"Không tạo được nội dung gửi"); return;
        }
        id required=LEMRequired;
        // Disarm BEFORE invoking the send method: never retry or send twice.
        LEMStop(@"Đã gọi hàm gửi một lần; kiểm tra chat để xác nhận");
        [MSGPPrefs.shared setBool:NO forKey:Enabled];
        [MSGPPrefs.shared commit];
        LEMOriginalSend(NSClassFromString(@"MSGThreadMessageSendTextHelper"),
                        NSSelectorFromString(@"sendMessageWithText:optionalInput:"),required,optional);
    } @catch (__unused NSException *exception) { LEMStop(@"API không tương thích; đã dừng"); }
}
static id LEMRowsHook(id self, SEL cmd) {
    id rows=LEMOriginalRows(self,cmd);
    if (NSThread.isMainThread) LEMInboxSource=self;
    return rows;
}
static void LEMSendHook(id self, SEL cmd, id required, id optional) {
    if (NSThread.isMainThread && LEMCaptureUntil>CACurrentMediaTime() &&
        UIApplication.sharedApplication.applicationState==UIApplicationStateActive) {
        @try {
            if ([required isKindOfClass:NSClassFromString(@"MSGSendMessageRequiredInput")] &&
                [optional isKindOfClass:NSClassFromString(@"MSGSendMessageTextOptionalInput")]) {
                NSString *sender=LEMID(LEMGet(required,@"senderId"));
                NSString *target=LEMID(LEMGet(optional,@"threadFbid"));
                if (sender && target && LEMGet(required,@"mailbox") && LEMGet(required,@"threadQueryKey")) {
                    LEMRequired=required; LEMSender=sender; LEMTarget=target;
                    LEMCaptureUntil=0; LEMStatus=@"Đã ghi nhận chat. Vào menu để xác nhận người nhận.";
                }
            }
        } @catch (__unused NSException *e) { LEMStop(@"Không xác minh được cấu hình gửi"); }
    }
    LEMOriginalSend(self,cmd,required,optional);
}
static BOOL LEMInstallSessionHooks(void) {
    if (LEMOriginalSend && LEMOriginalRows) return YES;
    Class send=NSClassFromString(@"MSGThreadMessageSendTextHelper");
    Class ds=NSClassFromString(@"MSGThreadListDataSource");
    SEL sendSel=NSSelectorFromString(@"sendMessageWithText:optionalInput:");
    SEL rowsSel=NSSelectorFromString(@"inboxRows");
    if (!LEMSignature(send,sendSel,2,'v',"@@")) return NO;
    Method m=class_getInstanceMethod(ds,rowsSel);
    if (!m || method_getNumberOfArguments(m)!=2) return NO;
    char ret[32]={0}; method_getReturnType(m,ret,sizeof(ret));
    if (ret[0]!='@') return NO;
    LEMOriginalRows=(id(*)(id,SEL))method_setImplementation(m,(IMP)LEMRowsHook);
    LEMOriginalSend=(void(*)(id,SEL,id,id))method_setImplementation(class_getClassMethod(send,sendSel),(IMP)LEMSendHook);
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *n) {
        NSUInteger gen=LEMGeneration;
        for (int i=0;i<4;i++) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((3+i*4)*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
                if (gen==LEMGeneration) LEMTryReply();
            });
        }
    }];
    return YES;
}
void LEMAutoReplyTest(UIViewController *controller) {
    if (LEMActive && CACurrentMediaTime()>=LEMEnabledUntil) LEMStop(@"Hết thời hạn thử nghiệm");
    id row=nil;
    @try { row=LEMFindRow(); } @catch (__unused NSException *e) {}
    NSString *name=LEMGet(row,@"threadName");
    if (![name isKindOfClass:NSString.class]) name=nil;
    NSString *details=[NSString stringWithFormat:@"%@\n\nThử nghiệm một chat riêng, một lần gửi, trong 10 phút. Chỉ phản hồi tin mới khi mở lại Messenger; không lưu đối tượng gửi qua lần tắt hẳn app.",LEMStatus];
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Auto Reply tự động V7" message:details preferredStyle:UIAlertControllerStyleAlert];
    if (!LEMActive && name.length && LEMRequired) {
        NSString *title=[NSString stringWithFormat:@"Bật cho %@",name];
        [a addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            @try {
                id current=LEMFindRow();
                if (!current || ![LEMGet(current,@"threadName") isEqualToString:name]) { LEMStop(@"Chat đã thay đổi; cần cấu hình lại"); return; }
                LEMAfterMs=(int64_t)(NSDate.date.timeIntervalSince1970*1000);
                LEMEnabledUntil=CACurrentMediaTime()+600; LEMGeneration++; LEMActive=YES;
                LEMStatus=@"Đang bật cho một chat đã xác nhận";
                [MSGPPrefs.shared setBool:YES forKey:Enabled]; [MSGPPrefs.shared commit];
            } @catch (__unused NSException *e) { LEMStop(@"Không xác minh được chat"); }
        }]];
    }
    if (!LEMActive) {
        __weak UIViewController *weak=controller;
        [a addAction:[UIAlertAction actionWithTitle:@"Chọn chat thử (gửi mẫu một lần)" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            LEMStop(@"Chưa cấu hình");
            [MSGPPrefs.shared setBool:NO forKey:Enabled]; [MSGPPrefs.shared commit];
            if (!LEMInstallSessionHooks()) { LEMStatus=@"Không tương thích API gửi"; return; }
            LEMCaptureUntil=CACurrentMediaTime()+90;
            LEMStatus=@"Mở chat riêng, gửi một tin bình thường, rồi quay lại menu để xác nhận.";
            [weak dismissViewControllerAnimated:YES completion:nil];
        }]];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"Tắt / xóa chat thử" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        LEMStop(@"Đã tắt"); [MSGPPrefs.shared setBool:NO forKey:Enabled]; [MSGPPrefs.shared commit];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    [controller presentViewController:a animated:YES completion:nil];
}
