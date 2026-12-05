// SPDX-License-Identifier: GPL-3.0-or-later
#import "LEMAutoReply.h"
#import "MSGPPrefs.h"
#import <objc/runtime.h>
#import <stdlib.h>

static NSString *const Enabled = @"lemAutoReplyEnabled";
static NSString *const Message = @"lemAutoReplyMessage";
static BOOL scanning;
static NSString *report;

// Metadata only; do not invoke any discovered methods or access chat records.
static NSString *LEMDiagnostic(void) {
    NSMutableString *out = [NSMutableString stringWithFormat:@"LEM Auto Reply Beta 2 Preview\nApp: %@\niOS: %@\n", [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"], NSProcessInfo.processInfo.operatingSystemVersionString];
    unsigned count = 0;
    Class *classes = objc_copyClassList(&count);
    NSUInteger lines = 0;
    NSString *prefix = [NSBundle.mainBundle.bundlePath stringByAppendingString:@"/"];
    for (unsigned i=0; i<count && lines<1500; i++) {
        Class c = classes[i];
        NSString *name = NSStringFromClass(c);
        NSString *lower = name.lowercaseString;
        if (![lower containsString:@"messag"] && ![lower containsString:@"thread"] && ![lower containsString:@"conversation"] && ![lower containsString:@"inbox"]) continue;
        const char *image = class_getImageName(c);
        if (!image || ![[@(image) stringByStandardizingPath] hasPrefix:prefix]) continue;
        for (int kind=0; kind<2 && lines<1500; kind++) {
            unsigned n=0;
            Method *methods=class_copyMethodList(kind ? object_getClass(c) : c, &n);
            for (unsigned j=0; j<n && lines<1500; j++) {
                NSString *sel=NSStringFromSelector(method_getName(methods[j]));
                NSString *s=sel.lowercaseString;
                if (![s containsString:@"send"] && ![s containsString:@"unread"] && ![s containsString:@"incoming"] && ![s containsString:@"latestmessage"] && ![s containsString:@"lastmessage"] && ![s containsString:@"threadlist"]) continue;
                [out appendFormat:@"%@ %@ %@ %s\n", kind ? @"+" : @"-", name, sel, method_getTypeEncoding(methods[j]) ?: "?"];
                lines++;
            }
            free(methods);
        }
    }
    free(classes);
    [out appendFormat:@"\nMatches: %lu\nNo messages sent.\n", (unsigned long)lines];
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
void LEMAutoReplyExport(UIViewController *controller) {
    __weak UIViewController *weakController=controller;
    LEMScan(^(NSString *result) {
        UIViewController *vc=weakController;
        if (!vc.viewIfLoaded.window || vc.presentedViewController) return;
        NSURL *file=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"LEM-AutoReply-Diagnostic.txt"]];
        if (![result writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:NULL]) return;
        UIActivityViewController *share=[[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
        share.popoverPresentationController.sourceView=vc.view;
        share.popoverPresentationController.sourceRect=CGRectMake(CGRectGetMidX(vc.view.bounds), CGRectGetMidY(vc.view.bounds), 1, 1);
        [vc presentViewController:share animated:YES completion:nil];
    });
}
