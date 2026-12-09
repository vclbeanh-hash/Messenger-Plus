#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <stdlib.h>
#import <string.h>

// Read-only discovery. No hooks into send/delete/sync, no message content,
// no account identifiers, no file access and no network traffic.
static BOOL containsRecall(NSString *s){
    NSString *n=s.lowercaseString;
    for(NSString *key in @[@"unsend",@"unsent",@"retract",@"recall",@"revoke",@"deleteforeveryone",@"removeforeveryone",@"deletedforeveryone",@"removedforeveryone",@"messagetombstone"]){
        if([n containsString:key])return YES;
    }
    return NO;
}
static BOOL messageClass(NSString *s){
    NSString *n=s.lowercaseString;
    BOOL app=[n containsString:@"msg"]||[n containsString:@"messenger"]||[n containsString:@"lightspeed"]||[n containsString:@"hchkit"]||[n containsString:@"mbq"]||[n hasPrefix:@"ls"]||[n containsString:@"mcss"]||[n containsString:@"msys"];
    BOOL scope=[n containsString:@"message"]||[n containsString:@"thread"]||[n containsString:@"sync"]||[n containsString:@"mailbox"]||[n containsString:@"action"]||containsRecall(n);
    return app&&scope;
}
static void appendMethodNames(Class cls,BOOL meta,NSMutableOrderedSet<NSString *> *out,NSUInteger limit){
    unsigned count=0;
    Method *methods=class_copyMethodList(meta?object_getClass(cls):cls,&count);
    for(unsigned i=0;i<count&&out.count<limit;i++){
        Method m=methods[i];NSString *name=NSStringFromSelector(method_getName(m));
        if(!containsRecall(name))continue;
        const char *types=method_getTypeEncoding(m);
        [out addObject:[NSString stringWithFormat:@"%@ %@ | %s",meta?@"+":@"-",name,types?:"?"]];
    }
    free(methods);
}
static NSString *recallInventory(void){
    unsigned count=0;Class *classes=objc_copyClassList(&count);
    if(!classes)return @"Không đọc được danh sách class.";
    NSMutableArray<NSString *> *lines=[NSMutableArray arrayWithArray:@[@"LEM Anti-Unsend Lab • Beta 9.7",@"Chẩn đoán chỉ đọc • chưa chặn thu hồi",@"Chỉ class/selector/type; không đọc nội dung tin nhắn.",[NSString stringWithFormat:@"Messenger %@ | %@",[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]?:@"?",NSProcessInfo.processInfo.operatingSystemVersionString]]];
    NSUInteger checked=0,matched=0,total=0;
    for(unsigned i=0;i<count;i++){
        Class c=classes[i];NSString *name=NSStringFromClass(c);
        if(!messageClass(name))continue;checked++;
        NSMutableOrderedSet<NSString *> *methods=[NSMutableOrderedSet new];
        appendMethodNames(c,NO,methods,24);appendMethodNames(c,YES,methods,32);
        BOOL named=containsRecall(name);
        if(!named&&!methods.count)continue;
        matched++;
        if(total>=200)continue;
        [lines addObject:[NSString stringWithFormat:@"\nCLASS %@ : %@",name,NSStringFromClass(class_getSuperclass(c))?:@"none"]];
        total++;
        for(NSString *m in methods){if(total>=200)break;[lines addObject:m];total++;}
        unsigned propsCount=0;objc_property_t *props=class_copyPropertyList(c,&propsCount);
        for(unsigned j=0;j<propsCount&&total<200;j++){
            NSString *p=@(property_getName(props[j]));if(!containsRecall(p))continue;
            [lines addObject:[NSString stringWithFormat:@"P %@ | %s",p,property_getAttributes(props[j])?:"?"]];total++;
        }
        free(props);
    }
    free(classes);
    [lines insertObject:[NSString stringWithFormat:@"Class kiểm tra: %lu | ứng viên: %lu | giới hạn 200 dòng",(unsigned long)checked,(unsigned long)matched] atIndex:4];
    if(!matched)[lines addObject:@"Chưa thấy selector rõ ràng. Có thể phần đồng bộ sử dụng C/C++ hoặc Swift không lộ ObjC runtime."];
    return [lines componentsJoinedByString:@"\n"];
}
void LEMRecallLab(UIViewController *vc){
    if(!vc.viewIfLoaded.window||vc.presentedViewController)return;
    UIAlertController *progress=[UIAlertController alertControllerWithTitle:@"Anti-Unsend Lab" message:@"Đang quét tên phương thức, không đọc tin nhắn." preferredStyle:UIAlertControllerStyleAlert];
    [vc presentViewController:progress animated:YES completion:^{
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
            NSString *report=recallInventory();
            dispatch_async(dispatch_get_main_queue(),^{
                if(vc.presentedViewController!=progress)return;
                [progress dismissViewControllerAnimated:YES completion:^{
                    if(!vc.viewIfLoaded.window||vc.presentedViewController)return;
                    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Chẩn đoán thu hồi" message:@"Đã quét runtime. Bấm sao chép và gửi báo cáo. Đây là bước xác minh, chưa có chức năng chống thu hồi." preferredStyle:UIAlertControllerStyleAlert];
                    [a addAction:[UIAlertAction actionWithTitle:@"Sao chép báo cáo" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){UIPasteboard.generalPasteboard.string=report;}]];
                    [a addAction:[UIAlertAction actionWithTitle:@"Xuất TXT" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){
                        NSURL *url=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"LEM-RecallLab-%@.txt",NSUUID.UUID.UUIDString]]];
                        if(![report writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:nil])return;
                        UIActivityViewController *share=[[UIActivityViewController alloc]initWithActivityItems:@[url] applicationActivities:nil];
                        share.popoverPresentationController.sourceView=vc.view;share.popoverPresentationController.sourceRect=CGRectMake(CGRectGetMidX(vc.view.bounds),CGRectGetMidY(vc.view.bounds),1,1);
                        share.completionWithItemsHandler=^(UIActivityType type,BOOL done,NSArray *items,NSError *error){[NSFileManager.defaultManager removeItemAtURL:url error:nil];};
                        dispatch_async(dispatch_get_main_queue(),^{[vc presentViewController:share animated:YES completion:nil];});
                    }]];
                    [a addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];[vc presentViewController:a animated:YES completion:nil];
                }];
            });
        });
    }];
}
