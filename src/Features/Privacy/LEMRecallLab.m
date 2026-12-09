#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <stdlib.h>
#import <string.h>
#import "MSGPPrefs.h"
#import "MSGPlus.h"


// Decoration only: never alter the model's unsent flag, database, or synchronization.
static NSString *const RecallDecorKey=@"lem.recall.decorate";
static NSString *const RecallOpacityKey=@"lem.recall.opacity";
static char kRecallIcon,kRecallAlpha;
static NSHashTable<UIView *> *recallMarkers;
static NSMutableOrderedSet<NSString *> *recallViewProbes;
static BOOL recallHookInstalled;
static NSUInteger recallMarkerLayouts;
static CGFloat recallOpacity(void){return MAX(.1,MIN(1,[MSGPPrefs.shared doubleForKey:RecallOpacityKey]));}
static void restoreMarker(UIView *v){
    UIImageView *icon=objc_getAssociatedObject(v,&kRecallIcon);
    [icon removeFromSuperview];objc_setAssociatedObject(v,&kRecallIcon,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSNumber *original=objc_getAssociatedObject(v,&kRecallAlpha);
    if(original){v.alpha=original.doubleValue;objc_setAssociatedObject(v,&kRecallAlpha,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
}
static void markerProbe(UIView *v,NSUInteger depth){
    if(!v||depth>3||recallViewProbes.count>=48)return;
    [recallViewProbes addObject:[NSString stringWithFormat:@"%@ %.0fx%.0f | parent %@",NSStringFromClass(v.class),v.bounds.size.width,v.bounds.size.height,NSStringFromClass(v.superview.class)]];
    for(UIView *c in v.subviews)if(c!=objc_getAssociatedObject(v,&kRecallIcon))markerProbe(c,depth+1);
}
static void decorateMarker(UIView *v){
    if(!NSThread.isMainThread)return;
    if(!v.window||v.hidden||v.bounds.size.width<16||v.bounds.size.height<12){restoreMarker(v);return;}
    [recallMarkers addObject:v];recallMarkerLayouts++;
    markerProbe(v,0);
    if(![MSGPPrefs.shared boolForKey:RecallDecorKey]){restoreMarker(v);return;}
    NSNumber *saved=objc_getAssociatedObject(v,&kRecallAlpha);
    if(!saved){saved=@(v.alpha);objc_setAssociatedObject(v,&kRecallAlpha,saved,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
    v.alpha=saved.doubleValue*recallOpacity();
    // Place icon just outside the native marker when there is room, otherwise leave
    // native text unobstructed. Do not replace labels or their accessibility text.
    UIView *host=v.superview;if(!host)return;
    CGRect f=[v convertRect:v.bounds toView:host];
    CGFloat side=MIN(16,MAX(12,f.size.height*.7)),x=CGRectGetMaxX(f)+4;
    if(x+side>CGRectGetMaxX(host.bounds)-2)x=CGRectGetMinX(f)-side-4;
    CGRect frame=CGRectMake(x,CGRectGetMidY(f)-side*.5,side,side);
    BOOL fits=CGRectContainsRect(host.bounds,frame);
    if(fits)for(UIView *sibling in host.subviews){
        if(sibling==v||sibling==objc_getAssociatedObject(v,&kRecallIcon)||sibling.hidden||sibling.alpha<.02)continue;
        if(CGRectIntersectsRect(frame,[sibling convertRect:sibling.bounds toView:host])){fits=NO;break;}
    }
    UIImageView *icon=objc_getAssociatedObject(v,&kRecallIcon);
    if(!fits){[icon removeFromSuperview];return;}
    if(!icon){icon=[[UIImageView alloc]initWithImage:[UIImage systemImageNamed:@"trash"]];icon.tintColor=UIColor.secondaryLabelColor;icon.contentMode=UIViewContentModeScaleAspectFit;icon.userInteractionEnabled=NO;icon.accessibilityElementsHidden=YES;objc_setAssociatedObject(v,&kRecallIcon,icon,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
    if(icon.superview!=host){[icon removeFromSuperview];[host addSubview:icon];}
    icon.frame=frame;icon.alpha=.85;
}
static BOOL installRecallMethod(Class c,SEL sel,void(^after)(UIView *)){
    Method m=class_getInstanceMethod(c,sel);if(!m||method_getNumberOfArguments(m)!=2)return NO;
    char ret[8]={0};method_getReturnType(m,ret,sizeof(ret));if(ret[0]!='v')return NO;
    IMP old=method_getImplementation(m);
    IMP replacement=imp_implementationWithBlock(^(UIView *v){((void(*)(id,SEL))old)(v,sel);after(v);});
    if(!class_addMethod(c,sel,replacement,method_getTypeEncoding(m)))class_replaceMethod(c,sel,replacement,method_getTypeEncoding(m));
    return YES;
}
static void installRecallMarker(void){
    if(recallHookInstalled)return;
    Class c=NSClassFromString(@"HCHKitMessagesViews.HCHKitUnsentMarkerView");
    if(!c||![c isSubclassOfClass:UIView.class])return;
    recallHookInstalled=installRecallMethod(c,@selector(layoutSubviews),^(UIView *v){decorateMarker(v);});
    if(recallHookInstalled)installRecallMethod(c,@selector(didMoveToWindow),^(UIView *v){if(v.window)[v setNeedsLayout];else restoreMarker(v);});
}
extern NSString *LEMRecallRendererReport(void);
static NSString *markerStatus(void){
    return [NSString stringWithFormat:@"Marker hook: %@ | layouts %lu | visible candidates %lu | opacity %.0f%%\n%@",recallHookInstalled?@"YES":@"NO",(unsigned long)recallMarkerLayouts,(unsigned long)recallMarkers.count,recallOpacity()*100,[[recallViewProbes array] componentsJoinedByString:@"\n"]?:@""];
}
__attribute__((constructor)) static void recallBoot(void){
    dispatch_async(dispatch_get_main_queue(),^{
        recallMarkers=[NSHashTable weakObjectsHashTable];recallViewProbes=[NSMutableOrderedSet new];installRecallMarker();
        for(NSNumber *delay in @[@1,@4,@12,@30])dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay.doubleValue*NSEC_PER_SEC)),dispatch_get_main_queue(),^{installRecallMarker();});
        [NSNotificationCenter.defaultCenter addObserverForName:MSGPSettingsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){for(UIView *v in recallMarkers.allObjects){restoreMarker(v);if(v.window)[v setNeedsLayout];}}];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){installRecallMarker();}];
    });
}
@interface LEMRecallDecorController : UIViewController
@property(nonatomic,strong) UILabel *value;
@end
@implementation LEMRecallDecorController
- (void)viewDidLoad{
    [super viewDidLoad];self.title=@"Giao diện thu hồi";self.view.backgroundColor=UIColor.systemBackgroundColor;
    UIStackView *stack=[UIStackView new];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=16;stack.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:stack];
    UILayoutGuide *safe=self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:safe.topAnchor constant:24],[stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],[stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20]]];
    self.value=[UILabel new];self.value.text=[NSString stringWithFormat:@"Độ hiện marker: %.0f%%",recallOpacity()*100];[stack addArrangedSubview:self.value];
    UISlider *slider=[UISlider new];slider.minimumValue=.1;slider.maximumValue=1;slider.value=recallOpacity();
    [slider addTarget:self action:@selector(change:) forControlEvents:UIControlEventValueChanged];[slider addTarget:self action:@selector(save:) forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel];[stack addArrangedSubview:slider];
    UILabel *hint=[UILabel new];hint.numberOfLines=0;hint.textColor=UIColor.secondaryLabelColor;hint.text=@"Điều chỉnh độ hiện của tin thu hồi. Giữ tin văn bản cần bật công tắc riêng; chỉ RAM trong phiên đang mở.";[stack addArrangedSubview:hint];
}
- (void)change:(UISlider *)s{self.value.text=[NSString stringWithFormat:@"Độ hiện marker: %.0f%%",s.value*100];}
- (void)save:(UISlider *)s{[MSGPPrefs.shared setDouble:s.value forKey:RecallOpacityKey];[MSGPPrefs.shared commit];}
@end
UIViewController *LEMRecallDecorSettings(void){return [LEMRecallDecorController new];}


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
static void appendExactModelShape(NSMutableArray<NSString *> *lines){
    for(NSString *name in @[@"MSGTempMessageListItemModel",@"HCHKitMessagesViews.HCHKitUnsentMarkerView",@"MSGMessageTombstonesRendererThreadScopedPlugin",@"MSGMessageTombstonesSpectraRendererPlugin.MSGMessageRowTombstoneSpectraComponentProvider"]){
        Class c=NSClassFromString(name);if(!c)continue;
        [lines addObject:[NSString stringWithFormat:@"\nEXACT CLASS %@",name]];
        unsigned n=0;Method *methods=class_copyMethodList(c,&n);
        for(unsigned i=0;i<MIN(n,180);i++){Method m=methods[i];[lines addObject:[NSString stringWithFormat:@"- %@ | %s",NSStringFromSelector(method_getName(m)),method_getTypeEncoding(m)?:"?"]];}free(methods);
        unsigned p=0;objc_property_t *props=class_copyPropertyList(c,&p);
        for(unsigned j=0;j<MIN(p,100);j++){[lines addObject:[NSString stringWithFormat:@"P %s | %s",property_getName(props[j]),property_getAttributes(props[j])?:"?"]];}free(props);
    }
}
static NSString *recallInventory(void){
    unsigned count=0;Class *classes=objc_copyClassList(&count);
    if(!classes)return @"Không đọc được danh sách class.";
    NSMutableArray<NSString *> *lines=[NSMutableArray arrayWithArray:@[@"LEM Anti-Unsend Lab • Beta 9.7.3",@"Chẩn đoán renderer • giữ tin văn bản RAM thử nghiệm",@"Chỉ class/selector/type; không đọc nội dung tin nhắn.",[NSString stringWithFormat:@"Messenger %@ | %@",[NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]?:@"?",NSProcessInfo.processInfo.operatingSystemVersionString]]];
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
    appendExactModelShape(lines);
    return [lines componentsJoinedByString:@"\n"];
}
void LEMRecallLab(UIViewController *vc){
    if(!vc.viewIfLoaded.window||vc.presentedViewController)return;
    UIAlertController *progress=[UIAlertController alertControllerWithTitle:@"Anti-Unsend Lab" message:@"Đang quét tên phương thức, không đọc tin nhắn." preferredStyle:UIAlertControllerStyleAlert];
    [vc presentViewController:progress animated:YES completion:^{
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
            NSString *inventory=recallInventory();
            dispatch_async(dispatch_get_main_queue(),^{
                if(vc.presentedViewController!=progress)return;
                NSString *report=[NSString stringWithFormat:@"%@\n\nMARKER\n%@\n\nRENDERER\n%@",inventory,markerStatus(),LEMRecallRendererReport()];
                [progress dismissViewControllerAnimated:YES completion:^{
                    if(!vc.viewIfLoaded.window||vc.presentedViewController)return;
                    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Chẩn đoán thu hồi" message:@"Đã quét runtime. Bấm sao chép và gửi báo cáo. Báo cáo chỉ chứa tên class, chữ ký hàm và số đếm." preferredStyle:UIAlertControllerStyleAlert];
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
