// LEM: narrow native-glass surfaces for the inbox header and message action overlay.
// No tab bar, search field, message contents, or gesture changes.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <stdlib.h>
#import "MSGPPrefs.h"
#import "MSGPlus.h"

static char kHeaderFX,kMenuFX,kOriginalFill,kOriginalBorder,kSaved;
static NSHashTable<UIView *> *headerHosts,*menuHosts;
static NSMutableSet<NSString *> *menuCandidates,*menuSeen;
static NSMutableDictionary<NSString *,NSString *> *menuProbe;
static BOOL enabled(void){return [MSGPPrefs.shared boolForKey:@"lem.chat.nativeGlass"];}
static BOOL usable(UIView *v){return v.window && !v.hidden && v.alpha>.01;}
static UIVisualEffectView *makeGlass(BOOL capsule, CGFloat radius) {
    Class c=NSClassFromString(@"UIGlassEffect");
    SEL style=NSSelectorFromString(@"effectWithStyle:");
    if(!c || ![c respondsToSelector:style])return nil;
    id effect=((id(*)(id,SEL,NSInteger))objc_msgSend)(c,style,0);
    if(![effect isKindOfClass:UIVisualEffect.class])return nil;
    UIVisualEffectView *v=[[UIVisualEffectView alloc]initWithEffect:effect];
    v.userInteractionEnabled=NO;v.accessibilityElementsHidden=YES;
    Class corners=NSClassFromString(@"UICornerConfiguration");
    SEL make=NSSelectorFromString(@"capsuleConfiguration"),set=NSSelectorFromString(@"setCornerConfiguration:");
    if(capsule && [corners respondsToSelector:make] && [v respondsToSelector:set]){
        id conf=((id(*)(id,SEL))objc_msgSend)(corners,make);
        ((void(*)(id,SEL,id))objc_msgSend)(v,set,conf);
    }
    v.layer.cornerRadius=radius;v.clipsToBounds=YES;
    return v;
}
static void removeHeader(UIView *host){
    [objc_getAssociatedObject(host,&kHeaderFX) removeFromSuperview];
    objc_setAssociatedObject(host,&kHeaderFX,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void removeMenu(UIView *host){
    UIVisualEffectView *fx=objc_getAssociatedObject(host,&kMenuFX);
    if(!fx)return;
    [fx removeFromSuperview];
    if(objc_getAssociatedObject(host,&kSaved)){
        id old=objc_getAssociatedObject(host,&kOriginalFill);
        if([host.backgroundColor isEqual:UIColor.clearColor])host.backgroundColor=old==NSNull.null?nil:old;
        host.layer.borderWidth=[objc_getAssociatedObject(host,&kOriginalBorder) doubleValue];
    }
    objc_setAssociatedObject(host,&kMenuFX,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(host,&kSaved,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(host,&kOriginalFill,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(host,&kOriginalBorder,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
// Collect compact tappable views in the same horizontal band as the inbox wordmark.
// Stop at an eligible outer control so its icon and inner views cannot count twice.
static void collectButtons(UIView *root,UIView *v,CGRect logo,NSMutableArray<UIView *> *out,NSUInteger depth){
    if(depth>8 || out.count>8 || v.hidden || v.alpha<.01 || [v isKindOfClass:UIVisualEffectView.class])return;
    CGRect r=[v convertRect:v.bounds toView:root];
    if(!CGRectIntersectsRect(CGRectInset(logo,-root.bounds.size.width,-16),r))return;
    BOOL isButton=[v isKindOfClass:UIControl.class] ||
        ((v.accessibilityTraits & UIAccessibilityTraitButton)!=0 && v.isAccessibilityElement);
    if(isButton && v.userInteractionEnabled && CGRectGetMinX(r)>=CGRectGetMaxX(logo)-2 &&
       r.size.width>=18 && r.size.width<=64 && r.size.height>=18 && r.size.height<=64 &&
       fabs(CGRectGetMidY(r)-CGRectGetMidY(logo))<=16){
        [out addObject:v];return;
    }
    for(UIView *c in v.subviews)collectButtons(root,c,logo,out,depth+1);
}
void LEMApplyInboxHeaderGlass(UIView *wordmark){
    if(!NSThread.isMainThread || !headerHosts || !usable(wordmark))return;
    if(!enabled()){for(UIView *h in headerHosts.allObjects)removeHeader(h);return;}
    for(UIView *root=wordmark.superview;root && root!=wordmark.window;root=root.superview){
        if(root.bounds.size.height>112)break;
        if(root.bounds.size.width<240)continue;
        CGRect logo=[wordmark convertRect:wordmark.bounds toView:root];
        if(logo.size.width<70 || logo.size.width>root.bounds.size.width*.72)continue;
        NSMutableArray<UIView *> *buttons=[NSMutableArray new];
        collectButtons(root,root,logo,buttons,0);
        if(buttons.count!=2)continue;
        [buttons sortUsingComparator:^NSComparisonResult(UIView *a,UIView *b){
            CGFloat ax=CGRectGetMidX([a convertRect:a.bounds toView:root]),bx=CGRectGetMidX([b convertRect:b.bounds toView:root]);
            return ax<bx?NSOrderedAscending:ax>bx?NSOrderedDescending:NSOrderedSame;
        }];
        CGRect a=[buttons[0] convertRect:buttons[0].bounds toView:root],b=[buttons[1] convertRect:buttons[1].bounds toView:root];
        CGFloat gap=CGRectGetMinX(b)-CGRectGetMaxX(a);
        if(gap < -3 || gap>36 || CGRectGetMaxX(b)<root.bounds.size.width-42)continue;
        CGRect frame=CGRectIntersection(CGRectInset(CGRectUnion(a,b),-5,-4),root.bounds);
        if(frame.size.width>150 || frame.size.height>72 || CGRectGetMinX(frame)<CGRectGetMaxX(logo))continue;
        for(UIView *h in headerHosts.allObjects)if(h!=root)removeHeader(h);
        UIVisualEffectView *fx=objc_getAssociatedObject(root,&kHeaderFX);
        if(!fx){fx=makeGlass(YES,frame.size.height/2);if(!fx)return;
            objc_setAssociatedObject(root,&kHeaderFX,fx,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [root insertSubview:fx atIndex:0];[headerHosts addObject:root];
            NSLog(@"[LEM Glass] inbox header %@, %@ + %@",NSStringFromClass(root.class),NSStringFromClass(buttons[0].class),NSStringFromClass(buttons[1].class));
        }
        fx.frame=frame;return;
    }
    for(UIView *h in headerHosts.allObjects)removeHeader(h);
}
// Match only Messenger/Meta message reaction and action menu surface classes.
// Skip full-screen overlays, menu rows, system context menus and existing glass.
static NSInteger menuKind(NSString *name){
    NSString *n=name.lowercaseString;
    if(!([n containsString:@"msg"]||[n containsString:@"hchkit"]||[n containsString:@"lightspeed"]||[n containsString:@"mds"]||[n containsString:@"messenger"]))return 0;
    if([n containsString:@"button"]||[n containsString:@"cell"]||[n containsString:@"item"]||[n containsString:@"controller"]||[n containsString:@"row"]||[n containsString:@"icon"])return 0;
    if([n containsString:@"reaction"]&&([n containsString:@"picker"]||[n containsString:@"bar"]||[n containsString:@"tray"]||[n containsString:@"strip"]))return 1;
    if(([n containsString:@"message"]||[n containsString:@"thread"]||[n containsString:@"context"])&&([n containsString:@"actionmenu"]||[n containsString:@"contextmenu"]||[n containsString:@"actionlist"]||[n containsString:@"actionpanel"]))return 2;
    return 0;
}
static void probeMenu(UIView *v,NSString *reason){
    NSString *name=NSStringFromClass(v.class);
    if(menuProbe.count>=30&&!menuProbe[name])return;
    UIColor *fill=v.backgroundColor;
    menuProbe[name]=[NSString stringWithFormat:@"%@ %.0fx%.0f r%.0f fill%.2f : %@",name,v.bounds.size.width,v.bounds.size.height,v.layer.cornerRadius,fill?CGColorGetAlpha(fill.CGColor):0,reason];
}
static void applyMenu(UIView *v,NSInteger kind){
    if(!NSThread.isMainThread)return;
    if(!enabled()||!usable(v)){removeMenu(v);return;}
    CGFloat w=v.bounds.size.width,h=v.bounds.size.height,sw=v.window.bounds.size.width;
    NSString *name=NSStringFromClass(v.class);
    BOOL tray=[name isEqualToString:@"MSGThreadReactionTrayView"]||[name hasSuffix:@".MSGFacebookReactionTrayView"];
    if(w<120||w>sw+1 || (kind==1?(h<32||h>(tray?100:76)):(h<72||h>360))){probeMenu(v,@"size");removeMenu(v);return;}
    if(!tray&&v.layer.cornerRadius<6 && !objc_getAssociatedObject(v,&kMenuFX)){probeMenu(v,@"radius");return;}
    UIColor *fill=v.backgroundColor;
    if(!objc_getAssociatedObject(v,&kMenuFX) && (!fill || CGColorGetAlpha(fill.CGColor)<.15)){probeMenu(v,@"transparent");return;}
    for(UIView *p=v.superview;p;p=p.superview)if(objc_getAssociatedObject(p,&kMenuFX)||[p isKindOfClass:UIVisualEffectView.class]){removeMenu(v);return;}
    for(UIView *c in v.subviews)if([c isKindOfClass:UIVisualEffectView.class]&&c!=objc_getAssociatedObject(v,&kMenuFX))return;
    for(UIView *c in menuHosts.allObjects)if(c!=v && [c isDescendantOfView:v] && objc_getAssociatedObject(c,&kMenuFX))return;
    UIVisualEffectView *fx=objc_getAssociatedObject(v,&kMenuFX);
    if(!fx){
        fx=makeGlass(kind==1,kind==1?h/2:MAX(12,v.layer.cornerRadius));if(!fx)return;
        objc_setAssociatedObject(v,&kMenuFX,fx,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(v,&kOriginalFill,fill?:NSNull.null,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(v,&kOriginalBorder,@(v.layer.borderWidth),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(v,&kSaved,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [v insertSubview:fx atIndex:0];[menuHosts addObject:v];[menuSeen addObject:NSStringFromClass(v.class)];
        NSLog(@"[LEM Glass] message menu %ld %@",(long)kind,NSStringFromClass(v.class));
    }
    fx.frame=v.bounds;fx.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    v.backgroundColor=UIColor.clearColor;v.layer.borderWidth=0;
    probeMenu(v,@"applied");
}
static void installMenus(void){
    if(!NSClassFromString(@"UIGlassEffect"))return;
    static NSMutableSet<NSString *> *installed;if(!installed)installed=[NSMutableSet new];
    unsigned count=0;Class *classes=objc_copyClassList(&count);if(!classes)return;
    for(unsigned i=0;i<count;i++){
        Class cls=classes[i];NSString *name=NSStringFromClass(cls);NSInteger kind=menuKind(name);
        if(!kind || [installed containsObject:name] || ![cls isSubclassOfClass:UIView.class])continue;
        SEL sel=@selector(layoutSubviews);Method m=class_getInstanceMethod(cls,sel);if(!m)continue;
        IMP orig=method_getImplementation(m);
        IMP imp=imp_implementationWithBlock(^(UIView *v){((void(*)(id,SEL))orig)(v,sel);applyMenu(v,kind);});
        if(!class_addMethod(cls,sel,imp,method_getTypeEncoding(m)))class_replaceMethod(cls,sel,imp,method_getTypeEncoding(m));
        [installed addObject:name];[menuCandidates addObject:name];
        NSLog(@"[LEM Glass] menu candidate %@",name);
    }
    free(classes);
}
__attribute__((constructor)) static void start(void){
    dispatch_async(dispatch_get_main_queue(), ^{
        headerHosts=[NSHashTable weakObjectsHashTable];menuHosts=[NSHashTable weakObjectsHashTable];menuCandidates=[NSMutableSet new];menuSeen=[NSMutableSet new];menuProbe=[NSMutableDictionary new];
        installMenus();
        for(NSNumber *delay in @[@2,@8,@20,@45])dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay.doubleValue*NSEC_PER_SEC)),dispatch_get_main_queue(),^{installMenus();});
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){installMenus();}];
        [NSNotificationCenter.defaultCenter addObserverForName:MSGPSettingsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
            for(UIView *v in headerHosts.allObjects)if(!enabled())removeHeader(v);
            for(UIView *v in menuHosts.allObjects)if(!enabled())removeMenu(v);
        }];
    });
}

NSString *LEMHeaderMenuReport(void){
 NSMutableArray *hits=[NSMutableArray new];
 for(UIView *v in menuHosts.allObjects)if(objc_getAssociatedObject(v,&kMenuFX))[hits addObject:NSStringFromClass(v.class)];
 NSUInteger header=0;for(UIView *v in headerHosts.allObjects)if(objc_getAssociatedObject(v,&kHeaderFX))header++;
 return [NSString stringWithFormat:@"Header glass: %lu\nMenu glass: %@\nMenu seen: %@\nMenu candidates: %@\nMenu probes: %@",(unsigned long)header,[hits componentsJoinedByString:@", "],[[[menuSeen allObjects] sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@", "],[[[menuCandidates allObjects] sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@", "]?:@"none",[[menuProbe allValues] componentsJoinedByString:@" | "]];
}


// LEM UI inspector: explicitly armed, one tap, structural metadata only.
// No text, accessibility labels, images, account identifiers, or network export.
static NSString *const LEMHideInstantKey=@"lem.instant.hide";
static char kInstantSaved;
static NSHashTable<UIView *> *instantHidden;
static NSMutableOrderedSet<NSString *> *instantSeen;
static NSString *lastUIPick;
static BOOL pickArmed;
static NSMutableArray<UITapGestureRecognizer *> *pickGestures;
static NSUInteger pickGeneration;
static BOOL instantClass(UIView *v){
    NSString *n=NSStringFromClass(v.class);
    return [n isEqualToString:@"MSGInstantsPileView"]||
           [n hasSuffix:@".MSGInstantsPileView"]||
           [n hasSuffix:@"MSGInstantsFabPileView"]||
           [n hasSuffix:@"MSGInstantsFabPileContainerView"]||
           [n hasSuffix:@"MSGInstantsPileCreationCardView"]||
           [n hasSuffix:@"MSGInstantsFabPileBadgeView"];
}
static BOOL instantGeometry(UIView *v){
    UIWindow *w=v.window;if(!w)return NO;
    CGRect b=[v convertRect:v.bounds toView:w];
    return b.size.width>=12 && b.size.width<=w.bounds.size.width*.58 &&
      b.size.height>=12 && b.size.height<=w.bounds.size.height*.48 &&
      CGRectGetMidX(b)>w.bounds.size.width*.65 &&
      CGRectGetMidY(b)>w.bounds.size.height*.50;
}
static void instantRestore(UIView *v){
    NSArray *saved=objc_getAssociatedObject(v,&kInstantSaved);
    if(!saved)return;
    v.hidden=[saved[0] boolValue];v.userInteractionEnabled=[saved[1] boolValue];
    objc_setAssociatedObject(v,&kInstantSaved,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void instantApply(UIView *v){
    if(!NSThread.isMainThread||!instantHidden||!instantClass(v))return;
    if(![MSGPPrefs.shared boolForKey:LEMHideInstantKey]){instantRestore(v);return;}
    if(!instantGeometry(v))return;
    for(UIView *p=v.superview;p;p=p.superview)if(objc_getAssociatedObject(p,&kInstantSaved))return;
    if(instantSeen.count<24)[instantSeen addObject:NSStringFromClass(v.class)];
    if(!objc_getAssociatedObject(v,&kInstantSaved)){
        if(v.hidden)return;
        objc_setAssociatedObject(v,&kInstantSaved,@[@(v.hidden),@(v.userInteractionEnabled)],OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [instantHidden addObject:v];
    }
    if(!v.hidden)v.hidden=YES;
    if(v.userInteractionEnabled)v.userInteractionEnabled=NO;
}
static void instantScan(UIView *v,NSUInteger depth,NSUInteger *budget){
    if(!v||!*budget||depth>24)return;(*budget)--;
    if(instantClass(v))instantApply(v);
    if(v.hidden||[v isKindOfClass:UIVisualEffectView.class])return;
    for(UIView *sub in v.subviews)instantScan(sub,depth+1,budget);
}
static NSArray<UIWindow *> *lemWindows(void){
    NSMutableArray<UIWindow *> *out=[NSMutableArray new];
    for(UIScene *s in UIApplication.sharedApplication.connectedScenes)
      if([s isKindOfClass:UIWindowScene.class]&&s.activationState==UISceneActivationStateForegroundActive)
        for(UIWindow *w in ((UIWindowScene *)s).windows)if(!w.hidden&&w.alpha>.01&&w.windowLevel==UIWindowLevelNormal)[out addObject:w];
    return out;
}
static void instantRefresh(void){
    if(![MSGPPrefs.shared boolForKey:LEMHideInstantKey]){
        for(UIView *v in instantHidden.allObjects)instantRestore(v);
        [instantHidden removeAllObjects];return;
    }
    for(UIWindow *w in lemWindows()){NSUInteger budget=3000;instantScan(w,0,&budget);}
}
void LEMInstantRefreshFromInbox(UIView *wordmark){
    if(!NSThread.isMainThread||!wordmark.window||![MSGPPrefs.shared boolForKey:LEMHideInstantKey])return;
    static NSTimeInterval last=0;NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    if(now-last<.65)return;last=now;
    NSUInteger budget=3000;instantScan(wordmark.window,0,&budget);
}
static void pickStop(void){
    pickArmed=NO;pickGeneration++;
    for(UITapGestureRecognizer *g in [pickGestures copy])[g.view removeGestureRecognizer:g];
    [pickGestures removeAllObjects];
}
@interface LEMUIPickTarget : NSObject
- (void)pick:(UITapGestureRecognizer *)g;
@end
@implementation LEMUIPickTarget
- (void)pick:(UITapGestureRecognizer *)g{
    if(!pickArmed||g.state!=UIGestureRecognizerStateRecognized)return;
    UIWindow *w=(UIWindow *)g.view;if(![w isKindOfClass:UIWindow.class]){pickStop();return;}
    CGPoint pt=[g locationInView:w];
    UIView *hit=[w hitTest:pt withEvent:nil];
    NSMutableArray<NSString *> *lines=[NSMutableArray new];
    [lines addObject:[NSString stringWithFormat:@"Tap %.0f,%.0f | window %.0fx%.0f",pt.x,pt.y,w.bounds.size.width,w.bounds.size.height]];
    NSUInteger i=0;for(UIView *v=hit;v&&i<12;v=v.superview,i++){
        CGRect f=[v convertRect:v.bounds toView:w];
        [lines addObject:[NSString stringWithFormat:@"%lu %@ | %.0f,%.0f %.0fx%.0f | hidden %d alpha %.2f | interaction %d | subviews %lu",(unsigned long)i,NSStringFromClass(v.class),f.origin.x,f.origin.y,f.size.width,f.size.height,v.hidden,v.alpha,v.userInteractionEnabled,(unsigned long)v.subviews.count]];
    }
    if(!hit)[lines addObject:@"No hit view"];
    lastUIPick=[lines componentsJoinedByString:@"\n"];
    pickStop();
    UIView *outline=[[UIView alloc]initWithFrame:hit?[hit convertRect:hit.bounds toView:w]:CGRectZero];
    outline.userInteractionEnabled=NO;outline.accessibilityElementsHidden=YES;outline.layer.borderWidth=2;outline.layer.borderColor=UIColor.systemPinkColor.CGColor;
    [w addSubview:outline];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.8*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[outline removeFromSuperview];});
}
@end
void LEMArmUIPick(void){
    if(!NSThread.isMainThread)return;
    pickStop();pickArmed=YES;NSUInteger generation=pickGeneration;
    static LEMUIPickTarget *target; if(!target)target=[LEMUIPickTarget new];
    if(!pickGestures)pickGestures=[NSMutableArray new];
    for(UIWindow *w in lemWindows()){
        UITapGestureRecognizer *g=[[UITapGestureRecognizer alloc]initWithTarget:target action:@selector(pick:)];
        g.cancelsTouchesInView=YES;g.delaysTouchesBegan=YES;[w addGestureRecognizer:g];[pickGestures addObject:g];
    }
    if(!pickGestures.count){pickStop();return;}
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,30*NSEC_PER_SEC),dispatch_get_main_queue(),^{if(pickArmed&&generation==pickGeneration)pickStop();});
}
void LEMClearUIPick(void){pickStop();lastUIPick=nil;}
NSString *LEMUIPickReport(void){
    return [NSString stringWithFormat:@"Ẩn Ảnh tức thì: %@ | active %lu | classes %@\nChạm UI: %@\n%@",[MSGPPrefs.shared boolForKey:LEMHideInstantKey]?@"ON":@"OFF",(unsigned long)instantHidden.count,[[instantSeen array] componentsJoinedByString:@", "]?:@"",pickArmed?@"armed":@"idle",lastUIPick?:@"Chưa có mẫu chạm"];
}
__attribute__((constructor)) static void LEMInspectorBoot(void){
    dispatch_async(dispatch_get_main_queue(),^{
        instantHidden=[NSHashTable weakObjectsHashTable];instantSeen=[NSMutableOrderedSet new];
        [NSNotificationCenter.defaultCenter addObserverForName:MSGPSettingsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){instantRefresh();}];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){instantRefresh();}];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){pickStop();}];
    });
}
