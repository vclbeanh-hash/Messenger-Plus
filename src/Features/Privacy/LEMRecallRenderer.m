#import <float.h>
#import <string.h>
#import <stdlib.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <math.h>
#import "MSGPPrefs.h"
#import "MSGPlus.h"

// Local presentation only. No mutation of isUnsent, no DB/network hooks.
// The optional cache holds ordinary incoming text in RAM in the foreground only.
// Keys include viewer, mailbox, thread, sender and authoritative message identity.
static NSString *const KeepKey=@"lem.recall.keepText";
static NSString *const DecorKey=@"lem.recall.decorate";
static NSString *const OpacityKey=@"lem.recall.opacity";
static NSMutableDictionary<NSArray *,NSDictionary *> *textCache;
static NSMapTable *viewModels;
static NSHashTable<UIView *> *rendererViews;
static NSMutableOrderedSet<NSString *> *shapeLog;
static BOOL captureActive,modelHook,providerBuildHook,providerBindHook;
static NSUInteger captured,cacheHits,generated,bound,confirmed,shown,markerOnly,unmapped,noLabel;
static NSUInteger textReads,eligibleReads,blockedShape,blockedIdentity,blockedOrdinary,providerNonNil,providerUnsentInput;
static BOOL threadProviderHook;
static NSUInteger createdViews,bindWithKey,bindCacheAvailable;
static NSMutableDictionary<NSString *,NSNumber *> *recallRejects;
static void countRecallReason(NSString *reason){@synchronized(recallRejects){recallRejects[reason]=@([recallRejects[reason] unsignedIntegerValue]+1);}}
static NSString *rendererClassName=@"MSGMessageRowTombstoneComponentProvider";
static NSMutableSet<NSString *> *seenShapeRoles;
static NSString *modelShapeFailure=@"Chưa kiểm tra";
static NSMutableOrderedSet<NSString *> *actualProviders;
static char kBinding,kPresentation;
static Class modelClass;
static _Thread_local BOOL readingModelText;
static const NSTimeInterval cacheTTL=1200;
static const NSUInteger cacheMax=300;

static BOOL typeIs(const char *type,char expected){
    if(!type)return NO;
    while(*type&&strchr("rnNoORV",*type))type++;
    return *type==expected;
}
static BOOL signature(Method m,char ret,NSUInteger argc,const char *args){
    if(!m||method_getNumberOfArguments(m)!=argc+2)return NO;
    char t[64]={0};method_getReturnType(m,t,sizeof(t));if(!typeIs(t,ret))return NO;
    for(NSUInteger i=0;i<argc;i++){memset(t,0,sizeof(t));method_getArgumentType(m,(unsigned)i+2,t,sizeof(t));if(!typeIs(t,args[i]))return NO;}
    return YES;
}
static BOOL getter(Class c,NSString *name,char kind){
    return signature(class_getInstanceMethod(c,NSSelectorFromString(name)),kind,0,"");
}
static BOOL isExactModel(id value){
    if(!value||!modelClass)return NO;
    return object_getClass(value)==modelClass;
}
static id readObject(id o,NSString *name){return ((id(*)(id,SEL))objc_msgSend)(o,NSSelectorFromString(name));}
static BOOL readBool(id o,NSString *name){return ((BOOL(*)(id,SEL))objc_msgSend)(o,NSSelectorFromString(name));}
static int readInt(id o,NSString *name){return ((int(*)(id,SEL))objc_msgSend)(o,NSSelectorFromString(name));}
static long long readLong(id o,NSString *name){return ((long long(*)(id,SEL))objc_msgSend)(o,NSSelectorFromString(name));}
static BOOL checkedGetter(Class c,NSString *name,char expected){
    if(getter(c,name,expected))return YES;
    Method m=class_getInstanceMethod(c,NSSelectorFromString(name));
    modelShapeFailure=[NSString stringWithFormat:@"%@ expected %c | actual %s",name,expected,m?method_getTypeEncoding(m):"missing"];
    return NO;
}
static BOOL modelShapeOK(Class c){
    for(NSString *n in @[@"text",@"messageId",@"authoritativeMessageId"])if(!checkedGetter(c,n,'@'))return NO;
    for(NSString *n in @[@"viewerId",@"threadKey",@"senderId",@"unsentTimestampMs",@"messageExpireTimestampMs",@"messageDeleteTimestampMs"])if(!checkedGetter(c,n,'q'))return NO;
    for(NSString *n in @[@"mailboxType",@"messageVisibleTimespanSec",@"messageEphemeralStatus",@"messageRemainingVisibleTimespanMs"])if(!checkedGetter(c,n,'i'))return NO;
    for(NSString *n in @[@"isUnsent",@"isSentByViewer",@"hasAttachment",@"isAdminMessage",@"isFiltered",@"isPlaceholder",@"shouldHideMessageForViewer",@"hasXmaAttachment"])if(!checkedGetter(c,n,'B'))return NO;
    modelShapeFailure=@"OK";return YES;
}
static BOOL ordinary(id m,BOOL afterRecall){
    if(!isExactModel(m))return NO;
    if(readBool(m,@"isSentByViewer")||readBool(m,@"hasAttachment")||readBool(m,@"hasXmaAttachment")||readBool(m,@"isAdminMessage")||readBool(m,@"isFiltered")||readBool(m,@"isPlaceholder")||readBool(m,@"shouldHideMessageForViewer"))return NO;
    if(readInt(m,@"messageVisibleTimespanSec")>0||readInt(m,@"messageEphemeralStatus")!=0||readLong(m,@"messageExpireTimestampMs")>0||readInt(m,@"messageRemainingVisibleTimespanMs")>0)return NO;
    if(getter(modelClass,@"isUnreadablePlaceholder",'B')&&readBool(m,@"isUnreadablePlaceholder"))return NO;
    if(!afterRecall&&readLong(m,@"messageDeleteTimestampMs")>0)return NO;
    return YES;
}
static NSArray *messageKey(id m){
    if(!isExactModel(m))return nil;
    long long viewer=readLong(m,@"viewerId"),thread=readLong(m,@"threadKey"),sender=readLong(m,@"senderId");
    if(viewer<=0||thread==0||sender<=0||viewer==sender)return nil;
    id mid=readObject(m,@"authoritativeMessageId");
    if(![mid isKindOfClass:NSString.class]||![mid length])mid=readObject(m,@"messageId");
    if(![mid isKindOfClass:NSString.class]||![mid length]||[mid length]>256)return nil;
    return @[@(viewer),@(readInt(m,@"mailboxType")),@(thread),@(sender),[mid copy]];
}
static void pruneLocked(NSTimeInterval now){
    for(NSArray *key in textCache.allKeys)if(now-[textCache[key][@"time"] doubleValue]>cacheTTL)[textCache removeObjectForKey:key];
    while(textCache.count>=cacheMax){
        NSArray *oldest=nil;NSTimeInterval time=DBL_MAX;
        for(NSArray *k in textCache){NSTimeInterval t=[textCache[k][@"time"] doubleValue];if(t<time){time=t;oldest=k;}}
        if(!oldest)break;[textCache removeObjectForKey:oldest];
    }
}
static BOOL canCapture(void){@synchronized(textCache){return captureActive;}}
static void rememberText(id m,id value){
    @synchronized(textCache){textReads++;}
    if(!canCapture())return;
    if(![value isKindOfClass:NSString.class]||![value length]||[value length]>4096){@synchronized(textCache){blockedShape++;}return;}
    @try{
        if(!ordinary(m,NO)||readBool(m,@"isUnsent")||readLong(m,@"unsentTimestampMs")>0){@synchronized(textCache){blockedOrdinary++;}return;}
        NSArray *key=messageKey(m);if(!key){@synchronized(textCache){blockedIdentity++;}return;}
        @synchronized(textCache){eligibleReads++;}
        NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
        @synchronized(textCache){
            if(!captureActive)return;
            NSDictionary *old=textCache[key];if([old[@"text"] isEqual:value]&&now-[old[@"time"] doubleValue]<=cacheTTL)return;
            pruneLocked(now);textCache[key]=@{@"text":[value copy],@"time":@(now)};captured++;
        }
    }@catch(__unused NSException *e){}
}
static NSString *cachedText(NSArray *key){
    if(!key)return nil;
    @synchronized(textCache){
        if(!captureActive)return nil;
        NSDictionary *entry=textCache[key];if(!entry)return nil;
        if(NSProcessInfo.processInfo.systemUptime-[entry[@"time"] doubleValue]>cacheTTL){[textCache removeObjectForKey:key];return nil;}
        cacheHits++;return entry[@"text"];
    }
}
static void logShape(NSString *role,id obj){
    if(!obj)return;Class c=object_getClass(obj);
    NSString *line=[NSString stringWithFormat:@"%@: %@",role,NSStringFromClass(c)];
    @synchronized(shapeLog){
        if(seenShapeRoles.count>=12||[seenShapeRoles containsObject:line])return;
        [seenShapeRoles addObject:line];[shapeLog addObject:line];unsigned n=0;objc_property_t *p=class_copyPropertyList(c,&n);
        for(unsigned i=0;i<MIN(n,18);i++){
            if(shapeLog.count>=180)break;
            [shapeLog addObject:[NSString stringWithFormat:@"  P %s | %s",property_getName(p[i]),property_getAttributes(p[i])?:"?"]];
        }
        free(p);
        // Structural getter names only, never their return values.
        unsigned mcount=0;Method *methods=class_copyMethodList(c,&mcount);
        for(unsigned i=0;i<mcount&&shapeLog.count<180;i++){
            Method m=methods[i];if(!signature(m,'@',0,""))continue;
            NSString *n=NSStringFromSelector(method_getName(m)),*l=n.lowercaseString;
            if([l containsString:@"model"]||[l containsString:@"message"]||[l containsString:@"item"]||[l containsString:@"input"]||[l containsString:@"row"])[shapeLog addObject:[NSString stringWithFormat:@"  - %@ | %s",n,method_getTypeEncoding(m)?:"?"]];
        }
        free(methods);
    }
}
static NSArray<NSString *> *wrapperGetters(void){
    return @[@"model",@"messageModel",@"message",@"messageListItemModel",@"itemModel",@"item",@"listItemModel",@"messageListItem",@"messageItem",@"messageRowModel",@"rowModel",@"input",@"viewModel",@"data"];
}
static BOOL wrapperClass(Class c){
    NSString *n=NSStringFromClass(c).lowercaseString;
    return [n containsString:@"message"]||[n containsString:@"tombstone"]||[n containsString:@"spectra"]||[n containsString:@"model"]||[n containsString:@"component"]||[n containsString:@"input"];
}
static id findModel(id o,NSUInteger depth,NSUInteger *budget){
    if(!o||!*budget||depth>3)return nil;(*budget)--;
    if(isExactModel(o))return o;
    Class c=object_getClass(o);if(!wrapperClass(c))return nil;
    id found=nil;NSArray *foundKey=nil;
    for(NSString *name in wrapperGetters()){
        if(!*budget||!getter(c,name,'@'))continue;
        // Only invoke an explicit zero-argument structural getter, never KVC or ivars.
        id child=nil;@try{child=readObject(o,name);}@catch(__unused NSException *e){continue;}
        if(!child||child==o)continue;
        id m=findModel(child,depth+1,budget);if(!m)continue;
        NSArray *key=messageKey(m);
        if(found&&m!=found&&(!key||!foundKey||![key isEqual:foundKey]))return nil;
        found=m;foundKey=key;
    }
    return found;
}
static NSDictionary *bindingFor(id value){
    if(!modelHook||!value)return nil;
    @try{
        id m=nil;
        if([NSStringFromClass(object_getClass(value)) isEqualToString:@"MSGMessageRowComponentInput"]&&getter(object_getClass(value),@"message",'@')){id message=readObject(value,@"message");if(isExactModel(message))m=message;}
        else if(isExactModel(value))m=value;
        else {NSUInteger budget=20;m=findModel(value,0,&budget);}
        if(!m)return nil;
        BOOL flag=readBool(m,@"isUnsent");
        BOOL stamp=readLong(m,@"unsentTimestampMs")>0;
        // Record state combinations, without logging message text, IDs or timestamps.
        NSString *state=flag?(stamp?@"flag1_stamp1":@"flag1_stamp0"):(stamp?@"flag0_stamp1":@"flag0_stamp0");
        BOOL unsent=flag&&stamp;
        if(!unsent)return @{@"confirmed":@NO,@"state":state};
        // Report exact eligibility failures without exporting any message text or identifiers.
        NSMutableArray<NSString *> *reasons=[NSMutableArray new];
        for(NSString *flag in @[@"isSentByViewer",@"hasAttachment",@"hasXmaAttachment",@"isAdminMessage",@"isFiltered",@"isPlaceholder",@"shouldHideMessageForViewer"])if(readBool(m,flag))[reasons addObject:flag];
        if(readInt(m,@"messageVisibleTimespanSec")>0)[reasons addObject:@"visibleTimespan"];
        if(readInt(m,@"messageEphemeralStatus")!=0)[reasons addObject:@"ephemeralStatus"];
        if(readLong(m,@"messageExpireTimestampMs")>0)[reasons addObject:@"expireTimestamp"];
        if(readInt(m,@"messageRemainingVisibleTimespanMs")>0)[reasons addObject:@"remainingTimespan"];
        if(getter(modelClass,@"isUnreadablePlaceholder",'B')&&readBool(m,@"isUnreadablePlaceholder"))[reasons addObject:@"unreadablePlaceholder"];
        if(reasons.count){for(NSString *reason in reasons)countRecallReason(reason);return @{@"confirmed":@YES,@"state":state};}
        NSArray *key=messageKey(m);
        if(!key){countRecallReason(@"invalidIdentity");return @{@"confirmed":@YES,@"state":state};}
        countRecallReason(@"eligibleIdentity");
        return @{@"confirmed":@YES,@"key":key,@"state":state};
    }@catch(__unused NSException *e){return nil;}
}

@interface LEMRecallPresentation : NSObject
@property(nonatomic,weak) UILabel *nativeLabel;
@property(nonatomic,strong) UIView *overlay;
@property(nonatomic,copy) NSString *nativeText;
@property(nonatomic,copy) NSString *renderedText;
@property(nonatomic) CGFloat originalAlpha;
@end
@implementation LEMRecallPresentation
@end

static void restoreRenderer(UIView *root){
    LEMRecallPresentation *p=objc_getAssociatedObject(root,&kPresentation);
    if(!p)return;
    UILabel *l=p.nativeLabel;
    if(l&&l.alpha<.001)l.alpha=p.originalAlpha;
    [p.overlay removeFromSuperview];objc_setAssociatedObject(root,&kPresentation,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static void collectLabels(UIView *v,UIView *root,NSMutableArray<UILabel *> *out,NSUInteger depth,NSUInteger *budget){
    if(!v||!*budget||depth>6||v.hidden||v.alpha<.01||out.count>2)return;
    (*budget)--;
    if([v isKindOfClass:UILabel.class]){
        UILabel *l=(UILabel *)v;CGRect r=[l convertRect:l.bounds toView:root];
        if(l.text.length&&r.size.width>=44&&r.size.height>=12&&r.size.height<=110&&CGRectIntersectsRect(r,root.bounds))[out addObject:l];
        return;
    }
    for(UIView *c in v.subviews)collectLabels(c,root,out,depth+1,budget);
}
static BOOL looksUnsent(NSString *s){
    NSString *l=s.lowercaseString;
    return [l containsString:@"đã xóa một tin nhắn"]||[l containsString:@"đã thu hồi một tin nhắn"]||[l containsString:@"unsent a message"]||[l containsString:@"removed a message"];
}
static void applyRenderer(UIView *root){
    if(!NSThread.isMainThread||!root)return;
    if(!root.window||root.hidden||root.bounds.size.width<44||root.bounds.size.height<12||root.bounds.size.height>180){restoreRenderer(root);return;}
    BOOL decorate=[MSGPPrefs.shared boolForKey:DecorKey],keep=[MSGPPrefs.shared boolForKey:KeepKey];
    if(!decorate&&!keep){restoreRenderer(root);return;}
    NSDictionary *binding=objc_getAssociatedObject(root,&kBinding);
    if(binding&&![binding[@"confirmed"] boolValue]){restoreRenderer(root);return;}
    LEMRecallPresentation *old=objc_getAssociatedObject(root,&kPresentation);
    UILabel *l=old.nativeLabel;
    if(old&&(!l||!(l==root||[l isDescendantOfView:root])||![l.text isEqual:old.nativeText])){
        // Reuse or native text changed: never show the old cached message.
        restoreRenderer(root);objc_setAssociatedObject(root,&kBinding,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);return;
    }
    if(!l&&[NSStringFromClass(object_getClass(root)) isEqualToString:@"MSGTombstoneView"]&&getter(object_getClass(root),@"titleLabel",'@')){
        @try{id title=readObject(root,@"titleLabel");if([title isKindOfClass:UILabel.class]&&[title isDescendantOfView:root])l=title;}@catch(__unused NSException *e){}
    }
    if(!l){
        NSMutableArray<UILabel *> *labels=[NSMutableArray new];NSUInteger budget=100;
        collectLabels(root,root,labels,0,&budget);
        if(labels.count!=1){noLabel++;return;}
        l=labels.firstObject;
    }
    if(!looksUnsent(l.text)&&![binding[@"confirmed"] boolValue]){restoreRenderer(root);return;}
    NSString *text=keep&&[binding[@"confirmed"] boolValue]?cachedText(binding[@"key"]):nil;
    BOOL hasText=text.length>0;
    if(!hasText&&!decorate){restoreRenderer(root);return;}
    NSString *display=hasText?text:l.text;
    UIView *host=l.superview;if(!host||!display.length){restoreRenderer(root);return;}
    CGRect frame=[l convertRect:l.bounds toView:host];
    if(frame.size.width<44||frame.size.height<12){restoreRenderer(root);return;}
    CGFloat opacity=MAX(.1,MIN(1,[MSGPPrefs.shared doubleForKey:OpacityKey]));
    LEMRecallPresentation *p=old;
    if(!p){
        p=[LEMRecallPresentation new];p.nativeLabel=l;p.nativeText=[l.text copy];p.originalAlpha=l.alpha;
        UIView *overlay=[UIView new];overlay.userInteractionEnabled=NO;overlay.clipsToBounds=YES;
        overlay.isAccessibilityElement=YES;
        UILabel *body=[UILabel new];body.tag=11;body.userInteractionEnabled=NO;body.isAccessibilityElement=NO;[overlay addSubview:body];
        UIImageView *trash=[[UIImageView alloc]initWithImage:[UIImage systemImageNamed:@"trash"]];trash.tag=12;trash.contentMode=UIViewContentModeScaleAspectFit;trash.userInteractionEnabled=NO;trash.isAccessibilityElement=NO;[overlay addSubview:trash];
        p.overlay=overlay;[host addSubview:overlay];objc_setAssociatedObject(root,&kPresentation,p,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if(hasText)shown++;else markerOnly++;
    }else if(p.overlay.superview!=host){restoreRenderer(root);return;}
    UILabel *body=(UILabel *)[p.overlay viewWithTag:11];UIImageView *trash=(UIImageView *)[p.overlay viewWithTag:12];
    CGFloat side=MIN(16,MAX(10,frame.size.height*.65));
    p.overlay.frame=frame;p.overlay.alpha=1;
    body.frame=CGRectMake(0,0,MAX(1,frame.size.width-side-5),frame.size.height);
    body.font=l.font?:[UIFont preferredFontForTextStyle:UIFontTextStyleBody];body.textColor=l.textColor?:UIColor.labelColor;
    body.textAlignment=l.textAlignment;body.numberOfLines=MAX(1,l.numberOfLines);body.lineBreakMode=NSLineBreakByTruncatingTail;
    body.alpha=opacity;body.text=display;
    trash.frame=CGRectMake(frame.size.width-side,(frame.size.height-side)*.5,side,side);trash.tintColor=l.textColor?:UIColor.secondaryLabelColor;trash.alpha=MAX(.6,opacity);
    p.overlay.accessibilityLabel=hasText?[NSString stringWithFormat:@"Tin nhắn đã thu hồi: %@",display]:display;
    p.renderedText=display;l.alpha=0;
}
static void refreshCaptureState(BOOL active){
    BOOL allow=active&&[MSGPPrefs.shared boolForKey:KeepKey];
    @synchronized(textCache){captureActive=allow;if(!allow)[textCache removeAllObjects];}
    if(!active)@synchronized(viewModels){[viewModels removeAllObjects];}
    for(UIView *v in rendererViews.allObjects){restoreRenderer(v);if(!active)objc_setAssociatedObject(v,&kBinding,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);else applyRenderer(v);}
}
static void replaceMethod(Class c,SEL sel,Method m,IMP replacement){
    if(!class_addMethod(c,sel,replacement,method_getTypeEncoding(m)))class_replaceMethod(c,sel,replacement,method_getTypeEncoding(m));
}
// The non-Spectra plugin's exact factory was present in the device log.
// Inspect only its returned class and method signatures, never its instance data.
static void logActualProvider(id provider){
    if(!provider)return;
    Class c=object_getClass(provider);NSString *name=NSStringFromClass(c);
    @synchronized(actualProviders){
        if([actualProviders containsObject:name]||actualProviders.count>=3)return;
        [actualProviders addObject:name];
    }
    NSMutableArray *lines=[NSMutableArray new];
    for(Class p=c;p&&p!=NSObject.class&&lines.count<80;p=class_getSuperclass(p)){
        [lines addObject:[NSString stringWithFormat:@"Actual provider class %@ : %@",NSStringFromClass(p),NSStringFromClass(class_getSuperclass(p))]];
        unsigned count=0;Method *methods=class_copyMethodList(p,&count);
        for(unsigned i=0;i<count&&lines.count<80;i++){
            Method m=methods[i];NSString *sel=NSStringFromSelector(method_getName(m));
            [lines addObject:[NSString stringWithFormat:@"- %@ | %s",sel,method_getTypeEncoding(m)?:"?"]];
        }
        free(methods);
    }
    @synchronized(actualProviders){[actualProviders addObjectsFromArray:lines];}
}
static void installThreadProviderProbe(void){
    if(threadProviderHook)return;
    Class c=NSClassFromString(@"MSGMessageTombstonesRendererThreadScopedPlugin");
    SEL sel=NSSelectorFromString(@"MSGMessageRowTombstonesPlugin_MSGMessageRowGetComponentProvider");
    Method m=class_getInstanceMethod(c,sel);
    if(!c||!signature(m,'@',0,""))return;
    IMP original=method_getImplementation(m);
    replaceMethod(c,sel,m,imp_implementationWithBlock(^id(id obj){
        id provider=((id(*)(id,SEL))original)(obj,sel);
        logActualProvider(provider);return provider;
    }));
    threadProviderHook=YES;
}
static void installRenderer(void){
    installThreadProviderProbe();
    if(!modelHook){
        Class c=NSClassFromString(@"MSGTempMessageListItemModel");
        if(c&&modelShapeOK(c)){
            modelClass=c;SEL sel=@selector(text);Method m=class_getInstanceMethod(c,sel);IMP original=method_getImplementation(m);
            replaceMethod(c,sel,m,imp_implementationWithBlock(^id(id obj){
                id value=((id(*)(id,SEL))original)(obj,sel);
                if(!readingModelText){readingModelText=YES;@try{rememberText(obj,value);}@finally{readingModelText=NO;}}return value;
            }));
            modelHook=YES;
        }
    }
    Class c=NSClassFromString(rendererClassName);
    if(!c)return;
    SEL make=NSSelectorFromString(@"viewModelForInput:listLevelData:");
    Method mm=class_getInstanceMethod(c,make);
    if(!providerBuildHook&&signature(mm,'@',2,"@@")){
        IMP original=method_getImplementation(mm);
        replaceMethod(c,make,mm,imp_implementationWithBlock(^id(id self,id input,id level){
            id vm=((id(*)(id,SEL,id,id))original)(self,make,input,level);
            NSDictionary *binding=bindingFor(input);if(!binding)binding=bindingFor(vm);
            @synchronized(viewModels){
                generated++;
                if(vm){providerNonNil++;countRecallReason([@"vm_" stringByAppendingString:binding[@"state"]?:@"no_model"]);}
                if([binding[@"confirmed"] boolValue])providerUnsentInput++;
                if(vm){@try{
                    NSDictionary *previous=[viewModels objectForKey:vm];
                    NSDictionary *next=binding?:@{@"unknown":@YES};
                    if(previous&&![previous isEqual:next])next=@{@"ambiguous":@YES};
                    [viewModels setObject:next forKey:vm];
                }@catch(__unused NSException *e){}}
            }
            logShape(@"Provider input",input);logShape(@"Provider VM",vm);
            return vm;
        }));
        providerBuildHook=YES;
    }
    static BOOL createHook;
    SEL create=NSSelectorFromString(@"createViewWithToolbox:");Method cm=class_getInstanceMethod(c,create);
    if(!createHook&&signature(cm,'@',1,"@")){
        IMP original=method_getImplementation(cm);
        replaceMethod(c,create,cm,imp_implementationWithBlock(^id(id self,id toolbox){
            id view=((id(*)(id,SEL,id))original)(self,create,toolbox);
            @synchronized(viewModels){if(view)createdViews++;}
            logShape(@"Created tombstone view",view);return view;
        }));createHook=YES;
    }
    SEL update=NSSelectorFromString(@"updateView:viewModel:bindingParams:");
    Method um=class_getInstanceMethod(c,update);
    if(!providerBindHook&&signature(um,'v',3,"@@@")){
        IMP original=method_getImplementation(um);
        replaceMethod(c,update,um,imp_implementationWithBlock(^(id self,id view,id vm,id params){
            BOOL onMain=NSThread.isMainThread;UIView *root=onMain&&[view isKindOfClass:UIView.class]?(UIView *)view:nil;
            if(root){restoreRenderer(root);objc_setAssociatedObject(root,&kBinding,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
            ((void(*)(id,SEL,id,id,id))original)(self,update,view,vm,params);
            NSDictionary *mapped=nil;@synchronized(viewModels){bound++;if(vm){@try{mapped=[viewModels objectForKey:vm];}@catch(__unused NSException *e){}}}
            NSDictionary *binding=bindingFor(vm);
            if(mapped[@"ambiguous"]||mapped[@"unknown"]){binding=nil;}
            else if(!binding&&mapped[@"confirmed"]!=nil)binding=mapped;
            if(binding&&mapped[@"confirmed"]!=nil&&![binding isEqual:mapped])binding=nil;
            logShape(@"Provider view",view);logShape(@"Binding params",params);
            if(!root)return;
            if([NSStringFromClass(object_getClass(root)) isEqualToString:@"MSGTombstoneView"]&&getter(object_getClass(root),@"titleLabel",'@')){
                @try{
                    id title=readObject(root,@"titleLabel");
                    if([title isKindOfClass:UILabel.class]){
                        BOOL nativeRecall=looksUnsent(((UILabel *)title).text);
                        if(nativeRecall)countRecallReason([@"native_recall_" stringByAppendingString:binding[@"state"]?:@"unmapped"]);
                        else countRecallReason(@"native_other_tombstone");
                    }
                }@catch(__unused NSException *e){countRecallReason(@"native_label_error");}
            }
            if([NSStringFromClass(object_getClass(root)) isEqualToString:@"MSGTombstoneView"]&&getter(object_getClass(root),@"isSelfSent",'B')){
                @try{if(readBool(root,@"isSelfSent")){countRecallReason(@"viewSelfSent");if([binding[@"confirmed"] boolValue])binding=@{@"confirmed":@YES};}}@catch(__unused NSException *e){binding=nil;}
            }
            if(binding&&[binding[@"confirmed"] boolValue]){
                confirmed++;
                NSArray *key=binding[@"key"];if(key){bindWithKey++;@synchronized(textCache){if(captureActive&&textCache[key])bindCacheAvailable++;}}
            }else if(!binding)unmapped++;
            objc_setAssociatedObject(root,&kBinding,binding,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [rendererViews addObject:root];applyRenderer(root);
        }));
        providerBindHook=YES;
    }
}
NSString *LEMRecallRendererReport(void){
    NSUInteger n=0,stored=0,hits=0,g=0,b=0;BOOL active=NO;
    @synchronized(textCache){n=textCache.count;stored=captured;hits=cacheHits;active=captureActive;}
    @synchronized(viewModels){g=generated;b=bound;}
    NSArray *shapes;@synchronized(shapeLog){shapes=[shapeLog array];}
    NSString *extra;@synchronized(textCache){extra=[NSString stringWithFormat:@"Text reads %lu | eligible %lu | rejected type/empty %lu | rejected nonordinary %lu | rejected identity %lu",(unsigned long)textReads,(unsigned long)eligibleReads,(unsigned long)blockedShape,(unsigned long)blockedOrdinary,(unsigned long)blockedIdentity];}
    NSString *providerStats;@synchronized(viewModels){providerStats=[NSString stringWithFormat:@"Provider %@ | VM nonnil %lu | unsent input %lu | created views %lu",rendererClassName,(unsigned long)providerNonNil,(unsigned long)providerUnsentInput,(unsigned long)createdViews];}
    providerStats=[providerStats stringByAppendingFormat:@"\nConfirmed with key %lu | cache available at bind %lu",(unsigned long)bindWithKey,(unsigned long)bindCacheAvailable];
    NSMutableArray<NSString *> *reasonLines=[NSMutableArray new];@synchronized(recallRejects){for(NSString *reason in [[recallRejects allKeys] sortedArrayUsingSelector:@selector(compare:)])[reasonLines addObject:[NSString stringWithFormat:@"%@=%@",reason,recallRejects[reason]]];}
    providerStats=[providerStats stringByAppendingFormat:@"\nRecall eligibility (counts only): %@",[reasonLines componentsJoinedByString:@" | "]];
    NSArray *providers;@synchronized(actualProviders){providers=[actualProviders array];}
    return [NSString stringWithFormat:@"Model text hook %@ | shape %@ | Provider VM %@ | Provider bind %@\nRAM cache %@ | entries %lu | captured %lu | hits %lu\n%@\nVM generated %lu | bind %lu | confirmed unsent %lu | unmapped %lu | retained rendered %lu | marker rendered %lu | no unique label %lu\n%@\nThread provider probe %@\n%@\n%@",modelHook?@"YES":@"NO",modelShapeFailure,providerBuildHook?@"YES":@"NO",providerBindHook?@"YES":@"NO",active?@"ON":@"OFF",(unsigned long)n,(unsigned long)stored,(unsigned long)hits,extra,(unsigned long)g,(unsigned long)b,(unsigned long)confirmed,(unsigned long)unmapped,(unsigned long)shown,(unsigned long)markerOnly,(unsigned long)noLabel,providerStats,threadProviderHook?@"YES":@"NO",[providers componentsJoinedByString:@"\n"]?:@"",[shapes componentsJoinedByString:@"\n"]?:@""];
}
__attribute__((constructor)) static void recallRendererBoot(void){
    dispatch_async(dispatch_get_main_queue(),^{
        textCache=[NSMutableDictionary new];
        viewModels=[[NSMapTable alloc]initWithKeyOptions:NSPointerFunctionsWeakMemory|NSPointerFunctionsObjectPointerPersonality valueOptions:NSPointerFunctionsStrongMemory capacity:64];
        rendererViews=[NSHashTable weakObjectsHashTable];shapeLog=[NSMutableOrderedSet new];seenShapeRoles=[NSMutableSet new];actualProviders=[NSMutableOrderedSet new];recallRejects=[NSMutableDictionary new];
        refreshCaptureState(UIApplication.sharedApplication.applicationState==UIApplicationStateActive);installRenderer();
        for(NSNumber *delay in @[@1,@4,@12,@30])dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay.doubleValue*NSEC_PER_SEC)),dispatch_get_main_queue(),^{installRenderer();});
        NSTimer *timer=[NSTimer timerWithTimeInterval:.6 repeats:YES block:^(NSTimer *t){
            if(UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;
            @synchronized(textCache){NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;for(NSArray *key in textCache.allKeys)if(now-[textCache[key][@"time"] doubleValue]>cacheTTL)[textCache removeObjectForKey:key];}
            for(UIView *v in rendererViews.allObjects)applyRenderer(v);
        }];
        [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
        [NSNotificationCenter.defaultCenter addObserverForName:MSGPSettingsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){refreshCaptureState(UIApplication.sharedApplication.applicationState==UIApplicationStateActive);}];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){refreshCaptureState(NO);}];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){refreshCaptureState(YES);installRenderer();}];
    });
}
