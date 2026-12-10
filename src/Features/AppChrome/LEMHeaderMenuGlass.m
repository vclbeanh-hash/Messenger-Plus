// LEM: narrow native-glass surfaces for the inbox header and message action overlay.
// Inbox search uses its existing capsule; no message content or gesture changes.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <stdlib.h>
#import <math.h>
#import "MSGPPrefs.h"
#import "LEMRainbowGlass.h"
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

// B3.4: non-destructive search decoration. Never clear native fill, replace
// background images, hide native subviews or insert a material behind a field.
static __weak UIView *rainbowSearchOwner;
static NSHashTable<UIView *> *searchDecorated;
static NSString *rainbowSearchProbe=@"waiting for inbox";
static NSString *nativeSearchProbe=@"waiting for editing";
static char kSafeSearchRim;
static BOOL searchEnabled(void){
    return enabled()&&[MSGPPrefs.shared boolForKey:@"lem.rainbow.enabled"]&&[MSGPPrefs.shared boolForKey:@"lem.rainbow.search"];
}
static void safeSearchRemove(UIView *v){
    CALayer *rim=objc_getAssociatedObject(v,&kSafeSearchRim);
    [rim removeAllAnimations];[rim removeFromSuperlayer];
    objc_setAssociatedObject(v,&kSafeSearchRim,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [searchDecorated removeObject:v];
}
static void safeSearchDraw(UIView *v,CGRect rect){
    if(!searchEnabled()||rect.size.height<32||rect.size.width<100){safeSearchRemove(v);return;}
    CGFloat strength=LEMRainbowValue(@"lem.rainbow.intensity");
    if(strength<=.001){safeSearchRemove(v);return;}
    CAGradientLayer *rim=objc_getAssociatedObject(v,&kSafeSearchRim);
    if(!rim){
        rim=[CAGradientLayer layer];rim.name=@"LEM.SafeSearch.Rim";
        rim.startPoint=CGPointMake(0,.15);rim.endPoint=CGPointMake(1,.85);
        rim.mask=[CAShapeLayer layer];rim.colors=LEMRainbowColors(0);
        rim.zPosition=100;
        objc_setAssociatedObject(v,&kSafeSearchRim,rim,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [v.layer addSublayer:rim];
    }
    BOOL neon=[MSGPPrefs.shared boolForKey:@"lem.rainbow.neon"];
    CGFloat width=neon?1.0+strength*1.15:.55+strength*.65;
    [CATransaction begin];[CATransaction setDisableActions:YES];
    if(rim.superlayer!=v.layer)[v.layer addSublayer:rim];
    rim.frame=rect;rim.opacity=(float)(neon?MIN(1,strength*1.45):strength);
    CAShapeLayer *mask=(CAShapeLayer *)rim.mask;mask.frame=rim.bounds;
    CGRect b=CGRectInset(rim.bounds,width*.5,width*.5);
    mask.path=[UIBezierPath bezierPathWithRoundedRect:b cornerRadius:b.size.height*.5].CGPath;
    mask.lineWidth=width;mask.strokeColor=UIColor.whiteColor.CGColor;
    mask.fillColor=UIColor.clearColor.CGColor;
    [CATransaction commit];
    CGFloat speed=LEMRainbowValue(@"lem.rainbow.speed");
    CFTimeInterval duration=18-14*speed;
    CAAnimation *old=[rim animationForKey:@"LEM.Rainbow.Flow"];
    if(speed<=.001||UIAccessibilityIsReduceMotionEnabled())[rim removeAnimationForKey:@"LEM.Rainbow.Flow"];
    else if(!old||fabs(old.duration-duration)>.01){
        NSMutableArray *frames=[NSMutableArray new];
        for(NSUInteger i=0;i<=7;i++)[frames addObject:LEMRainbowColors(i)];
        CAKeyframeAnimation *flow=[CAKeyframeAnimation animationWithKeyPath:@"colors"];
        flow.values=frames;flow.duration=duration;flow.repeatCount=HUGE_VALF;flow.calculationMode=kCAAnimationLinear;
        flow.beginTime=[rim convertTime:CACurrentMediaTime()-fmod(CACurrentMediaTime(),duration) fromLayer:nil];
        [rim addAnimation:flow forKey:@"LEM.Rainbow.Flow"];
    }
    [searchDecorated addObject:v];
}
static BOOL safeSearchAncestor(UIView *v){
    for(UIView *p=v;p&&p!=v.window;p=p.superview){
        NSString *n=NSStringFromClass(p.class);
        if([n containsString:@"MSGUniversalUISwiftSearchBar"]||([n hasPrefix:@"MSG"]&&[n rangeOfString:@"search" options:NSCaseInsensitiveSearch].location!=NSNotFound))return YES;
    }
    return NO;
}
static void safeSearchScan(UIView *v,UIWindow *w,NSUInteger depth,NSUInteger *budget,UIView *__strong *field,UIView *__strong *inbox,CGFloat *score){
    if(!v||!*budget||depth>23||v.hidden||v.alpha<.05)return;
    --*budget;
    CGRect r=[v convertRect:v.bounds toView:w];CGFloat ww=w.bounds.size.width;
    if(v!=w&&!CGRectIntersectsRect(r,CGRectMake(0,0,ww,205)))return;
    NSString *name=NSStringFromClass(v.class);
    BOOL exact=[v isKindOfClass:UITextField.class]&&[name containsString:@"SearchBarTextField"];
    if(exact&&safeSearchAncestor(v)&&r.size.width>=ww*.70&&r.size.width<=ww*.96&&r.size.height>=34&&r.size.height<=57&&CGRectGetMinY(r)>=20){
        *field=v;return;
    }
    if([v isKindOfClass:UIScrollView.class]||[v isKindOfClass:UITextField.class])return;
    CGFloat inset=(ww-r.size.width)*.5;
    BOOL home=rainbowSearchOwner.window==w&&!rainbowSearchOwner.hidden;
    CGRect logo=home?[rainbowSearchOwner convertRect:rainbowSearchOwner.bounds toView:w]:CGRectZero;
    CGFloat dy=CGRectGetMinY(r)-CGRectGetMaxY(logo);
    if(home&&dy>=-3&&dy<=65&&inset>=5&&inset<=35&&r.size.width>=ww*.80&&r.size.height>=34&&r.size.height<=52&&fabs(CGRectGetMidX(r)-ww*.5)<8){
        BOOL semantic=safeSearchAncestor(v)||[name rangeOfString:@"search" options:NSCaseInsensitiveSearch].location!=NSNotFound;
        UIColor *bg=v.backgroundColor;
        BOOL fill=bg&&CGColorGetAlpha(bg.CGColor)>.3;
        BOOL rounded=v.layer.cornerRadius>=r.size.height*.25;
        // A real rounded capsule takes priority; the known outer search
        // wrapper is allowed only with a search-related class/ancestor.
        if((semantic&&(fill||rounded||inset<14))||(fill&&rounded&&inset>=16)){
            CGFloat s=(semantic?25:0)+(fill?30:0)+(rounded?20:0)-fabs(inset-21)*2-fabs(r.size.height-44);
            if(s>*score){*score=s;*inbox=v;}
        }
    }
    for(UIView *child in v.subviews)safeSearchScan(child,w,depth+1,budget,field,inbox,score);
}
// B3.5: separate inbox search background discovery. The active UIKit
// search field remains on the unchanged B3.4 path.
static __weak CALayer *inboxSearchFillLayer;
static UIColor *inboxSearchOriginal,*inboxSearchApplied;
static BOOL inboxSearchShape;
static __weak CALayer *inboxImageLayer;
static float inboxImageOriginal,inboxImageApplied;
static void inboxRestoreImage(void){
    CALayer *l=inboxImageLayer;
    if(l&&fabsf(l.opacity-inboxImageApplied)<.001f){[CATransaction begin];[CATransaction setDisableActions:YES];l.opacity=inboxImageOriginal;[CATransaction commit];}
    inboxImageLayer=nil;
}
static void inboxFadeImage(CALayer *l){
    if(l!=inboxImageLayer)inboxRestoreImage();
    if(!l)return;
    if(l!=inboxImageLayer||fabsf(l.opacity-inboxImageApplied)>.001f)inboxImageOriginal=l.opacity;
    inboxImageLayer=l;
    CGFloat clarity=LEMRainbowValue(@"lem.rainbow.transparency");
    inboxImageApplied=inboxImageOriginal*MAX(.12,.44-.32*clarity);
    [CATransaction begin];[CATransaction setDisableActions:YES];l.opacity=inboxImageApplied;[CATransaction commit];
}
static CGColorRef inboxFillColor(CALayer *layer,BOOL shape){
    return shape?((CAShapeLayer *)layer).fillColor:layer.backgroundColor;
}
static void inboxSetFill(CALayer *layer,BOOL shape,UIColor *color){
    if(!layer)return;
    [CATransaction begin];[CATransaction setDisableActions:YES];
    if(shape)((CAShapeLayer *)layer).fillColor=color.CGColor;
    else layer.backgroundColor=color.CGColor;
    [CATransaction commit];
}
static void inboxRestoreFill(void){
    CALayer *layer=inboxSearchFillLayer;
    CGColorRef current=inboxFillColor(layer,inboxSearchShape);
    if(layer&&current&&inboxSearchApplied&&CGColorEqualToColor(current,inboxSearchApplied.CGColor))
        inboxSetFill(layer,inboxSearchShape,inboxSearchOriginal);
    inboxSearchFillLayer=nil;inboxSearchOriginal=nil;inboxSearchApplied=nil;inboxSearchShape=NO;
}
static void inboxFadeFill(CALayer *layer,BOOL shape){
    if(layer!=inboxSearchFillLayer||shape!=inboxSearchShape)inboxRestoreFill();
    if(!layer)return;
    CGColorRef current=inboxFillColor(layer,shape);
    if(!current)return;
    if(!inboxSearchOriginal||!inboxSearchApplied||!CGColorEqualToColor(current,inboxSearchApplied.CGColor)){
        if(CGColorGetAlpha(current)<.15)return;
        inboxSearchOriginal=[UIColor colorWithCGColor:current];
    }
    inboxSearchFillLayer=layer;inboxSearchShape=shape;
    // Preserve some native color at every setting. Never clear the fill or
    // touch the host alpha, text, background images, or private effect views.
    CGFloat clarity=LEMRainbowValue(@"lem.rainbow.transparency");
    CGFloat originalAlpha=CGColorGetAlpha(inboxSearchOriginal.CGColor);
    CGFloat factor=MAX(.12,.44-clarity*.32);
    UIColor *desired=[inboxSearchOriginal colorWithAlphaComponent:originalAlpha*factor];
    if(!CGColorEqualToColor(current,desired.CGColor))inboxSetFill(layer,shape,desired);
    inboxSearchApplied=desired;
}
static BOOL inboxCapsuleRect(CGRect r,CGRect logo,CGFloat ww){
    CGFloat inset=(ww-r.size.width)*.5,dy=CGRectGetMinY(r)-CGRectGetMaxY(logo);
    return inset>=14&&inset<=33&&fabs(CGRectGetMidX(r)-ww*.5)<=7&&
           r.size.height>=35&&r.size.height<=53&&dy>=-12&&dy<=76;
}
static void inboxLayerScan(CALayer *layer,UIView *host,UIWindow *w,CGRect logo,NSUInteger depth,NSUInteger *budget,UIView *__strong *best,CALayer *__strong *fill,BOOL *shape,CGRect *rect,CGFloat *score){
    if(!layer||!*budget||depth>4||layer.hidden||layer.opacity<.05||[layer.name hasPrefix:@"LEM."])return;
    --*budget;
    // A backing layer that belongs to another UIView is inspected by the
    // view traversal instead. No gradient, image, text or effect internals.
    if(layer!=host.layer&&[layer.delegate isKindOfClass:UIView.class])return;
    if([layer isKindOfClass:CATextLayer.class]||[layer isKindOfClass:CAGradientLayer.class])return;
    BOOL isShape=[layer isKindOfClass:CAShapeLayer.class];
    CGRect b=layer.bounds;
    if(isShape&&((CAShapeLayer *)layer).path)b=CGPathGetBoundingBox(((CAShapeLayer *)layer).path);
    CGRect r=[layer convertRect:b toLayer:w.layer];
    CGColorRef color=inboxFillColor(layer,isShape);
    BOOL rounded=layer.cornerRadius>=b.size.height*.27;
    // A shape layer is accepted only if it has a capsule-like path extent
    // and is inside a search-related host; do not change arbitrary shapes.
    BOOL semantic=safeSearchAncestor(host)||[NSStringFromClass(host.class) rangeOfString:@"search" options:NSCaseInsensitiveSearch].location!=NSNotFound;
    if(color&&(CGColorGetAlpha(color)>.20||layer==inboxSearchFillLayer)&&!layer.contents&&(rounded||(isShape&&semantic))&&inboxCapsuleRect(r,logo,w.bounds.size.width)){
        CGFloat value=120+(semantic?15:0)+(rounded?10:0)-fabs((w.bounds.size.width-r.size.width)*.5-21)*2-fabs(r.size.height-44);
        if(value>*score){*best=host;*fill=layer;*shape=isShape;*rect=[layer convertRect:b toLayer:host.layer];*score=value;}
    }
    for(CALayer *sub in layer.sublayers)inboxLayerScan(sub,host,w,logo,depth+1,budget,best,fill,shape,rect,score);
}
static void inboxSearchScan(UIView *v,UIWindow *w,CGRect logo,NSUInteger depth,NSUInteger *budget,UIView *__strong *best,CALayer *__strong *fill,BOOL *shape,CGRect *rect,CGFloat *score){
    if(!v||!*budget||depth>28||v.hidden||v.alpha<.05)return;
    --*budget;
    CGRect r=[v convertRect:v.bounds toView:w];
    CGRect band=CGRectMake(0,CGRectGetMaxY(logo)-12,w.bounds.size.width,135);
    if(v!=w&&!CGRectIntersectsRect(r,band)&&v.clipsToBounds)return;
    if([v isKindOfClass:UITextField.class]||[v isKindOfClass:UIVisualEffectView.class])return;
    if(v!=w&&CGRectIntersectsRect(r,band)){
        NSUInteger layerBudget=35;
        inboxLayerScan(v.layer,v,w,logo,0,&layerBudget,best,fill,shape,rect,score);
        // Last resort: known search wrapper only, inset to the visible
        // capsule as observed in B2.1. Keep its native fill unchanged.
        CGFloat ww=w.bounds.size.width,margin=(ww-r.size.width)*.5,dy=CGRectGetMinY(r)-CGRectGetMaxY(logo);
        NSString *name=NSStringFromClass(v.class);
        if(safeSearchAncestor(v)&&[name rangeOfString:@"search" options:NSCaseInsensitiveSearch].location!=NSNotFound&&
           dy>=-12&&dy<=76&&margin>=4&&margin<=28&&r.size.height>=35&&r.size.height<=53&&fabs(CGRectGetMidX(r)-ww*.5)<7){
            CGFloat value=30-fabs(r.size.height-44)-fabs(margin-21)*.3;
            if(value>*score){*best=v;*fill=nil;*shape=NO;*rect=CGRectInset(v.bounds,MAX(0,21-margin),0);*score=value;}
        }
    }
    // Unlike B3.4, the inbox search can live inside a scroll header.
    for(UIView *child in v.subviews)inboxSearchScan(child,w,logo,depth+1,budget,best,fill,shape,rect,score);
}
// B3.6: only fade a dedicated background image inside the confirmed search capsule.
static void inboxImageScan(CALayer *l,UIView *scope,CGRect rect,NSUInteger depth,NSUInteger *budget,CALayer *__strong *best,CGFloat *score){
    if(!l||!*budget||depth>7||l.hidden||l.opacity<.03||[l.name hasPrefix:@"LEM."])return;
    --*budget;
    id delegate=l.delegate;
    if([l isKindOfClass:CATextLayer.class]||[l isKindOfClass:CAGradientLayer.class])return;
    if([delegate isKindOfClass:UIView.class]){
        UIView *v=delegate;
        if(v!=scope&&([v isKindOfClass:UIControl.class]||[v isKindOfClass:UILabel.class]||[v isKindOfClass:UITextView.class]||[v isKindOfClass:UIVisualEffectView.class]))return;
    }
    CGRect f=[l convertRect:l.bounds toLayer:scope.layer];
    BOOL same=f.size.width>=rect.size.width*.94&&f.size.width<=rect.size.width*1.06&&fabs(f.size.height-rect.size.height)<=4&&fabs(CGRectGetMidX(f)-CGRectGetMidX(rect))<=4&&fabs(CGRectGetMidY(f)-CGRectGetMidY(rect))<=4;
    BOOL imageView=[delegate isKindOfClass:UIImageView.class]&&((UIImageView *)delegate).subviews.count==0&&!((UIImageView *)delegate).userInteractionEnabled;
    BOOL namedBackground=[l.name.lowercaseString containsString:@"background"]||[l.name.lowercaseString containsString:@"fill"];
    BOOL standalone=! [delegate isKindOfClass:UIView.class] && (namedBackground||l.cornerRadius>=l.bounds.size.height*.27);
    if(l!=scope.layer&&same&&l.contents&&l.sublayers.count==0&&(imageView||standalone)){
        CGFloat s=(imageView?20:10)-fabs(f.size.width-rect.size.width)-fabs(f.size.height-rect.size.height);
        if(s>*score){*best=l;*score=s;}
    }
    for(CALayer *sub in l.sublayers)inboxImageScan(sub,scope,rect,depth+1,budget,best,score);
}
static void rainbowSearchRefresh(UIView *owner){
    if(!NSThread.isMainThread||!searchDecorated)return;
    if(owner)rainbowSearchOwner=owner;
    if(!searchEnabled()){
        for(UIView *v in searchDecorated.allObjects)safeSearchRemove(v);
        inboxRestoreFill();inboxRestoreImage();
        rainbowSearchProbe=@"off";nativeSearchProbe=@"off";return;
    }
    NSMutableSet<UIView *> *keep=[NSMutableSet new];BOOL foundInbox=NO;
    for(UIScene *scene in UIApplication.sharedApplication.connectedScenes){
        if(![scene isKindOfClass:UIWindowScene.class]||scene.activationState!=UISceneActivationStateForegroundActive)continue;
        for(UIWindow *w in ((UIWindowScene *)scene).windows){
            if(w.hidden||w.alpha<.05||!w.rootViewController||w.windowLevel!=UIWindowLevelNormal)continue;
            UIView *field=nil,*inbox=nil;CGFloat score=-CGFLOAT_MAX;NSUInteger budget=1200;
            safeSearchScan(w,w,0,&budget,&field,&inbox,&score);
            UIView *target=field;CGRect rect=field.bounds;
            if(!field){
                UIView *wordmark=rainbowSearchOwner;
                if(wordmark.window!=w||wordmark.hidden||wordmark.alpha<.05)continue;
                CGRect logo=[wordmark convertRect:wordmark.bounds toView:w];
                if(CGRectIsEmpty(logo)||CGRectGetMinY(logo)<0||CGRectGetMaxY(logo)>130)continue;
                CALayer *fill=nil;BOOL shape=NO;CGFloat inboxScore=-CGFLOAT_MAX;NSUInteger inboxBudget=1800;
                inboxSearchScan(w,w,logo,0,&inboxBudget,&target,&fill,&shape,&rect,&inboxScore);
                if(!target){rainbowSearchProbe=@"B3.5 no confirmed inbox capsule";continue;}
                if(!foundInbox){
                    CALayer *image=nil;CGFloat imageScore=-CGFLOAT_MAX;NSUInteger imageBudget=100;
                    if(!fill)inboxImageScan(target.layer,target,rect,0,&imageBudget,&image,&imageScore);
                    inboxFadeFill(fill,shape);inboxFadeImage(image);foundInbox=YES;
                    rainbowSearchProbe=[NSString stringWithFormat:@"%@ / %@ %.0fx%.0f | %@",NSStringFromClass(target.class),fill?NSStringFromClass(fill.class):image?NSStringFromClass(image.class):@"wrapper",rect.size.width,rect.size.height,fill?@"B3.6 native fill faded":image?@"B3.6 background image faded":@"rim only"];
                }
            }else{
                nativeSearchProbe=[NSString stringWithFormat:@"%@ %.0fx%.0f | rim only",NSStringFromClass(target.class),rect.size.width,rect.size.height];
            }
            safeSearchDraw(target,rect);[keep addObject:target];
        }
    }
    if(!foundInbox){inboxRestoreFill();inboxRestoreImage();}
    for(UIView *v in searchDecorated.allObjects)if(![keep containsObject:v])safeSearchRemove(v);
}
static void rainbowSearchSchedule(UIView *owner){rainbowSearchOwner=owner;}

void LEMApplyInboxHeaderGlass(UIView *wordmark){
    if(!NSThread.isMainThread || !headerHosts || !usable(wordmark))return;
    rainbowSearchSchedule(wordmark);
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
        fx.frame=frame;LEMRainbowApply(fx,frame.size.height/2);return;
    }
    for(UIView *h in headerHosts.allObjects)removeHeader(h);
}
// Chat-only header pills. The chat controller lifecycle supplies the scope;
// use actual visible geometry, not names, text content, or fixed device pixels.
static NSString *const ChatHeaderKey=@"lem.glass.chatHeader";
static __weak UIViewController *chatHeaderOwner;
static UIVisualEffectView *chatTitleFX,*chatCallsFX;
static NSString *chatHeaderProbe=@"Chưa mở chat";
static NSUInteger chatTitleCount,chatCallsCount;
static NSTimeInterval chatHeaderLast;
static BOOL chatHeaderBusy;
static char kChatGlassStyle;
static __weak UIView *titleAnchorA,*titleAnchorB,*callsAnchorA,*callsAnchorB;
static CGFloat headerAmount(NSString *key){return MAX(0,MIN(1,[MSGPPrefs.shared doubleForKey:key]));}
static __weak UIView *observedComposer;
static __weak UIWindow *observedChatWindow;
static NSString *composerProbe=@"Chưa nhận ô nhập";
static BOOL chatHeaderEnabled(void){return enabled()&&[MSGPPrefs.shared boolForKey:ChatHeaderKey];}
static void chatHeaderRemove(void){
    [chatTitleFX removeFromSuperview];chatTitleFX=nil;
    [chatCallsFX removeFromSuperview];chatCallsFX=nil;
    titleAnchorA=nil;titleAnchorB=nil;callsAnchorA=nil;callsAnchorB=nil;
}
void LEMChatHeaderRestore(UIViewController *vc){
    if(vc!=chatHeaderOwner)return;
    chatHeaderRemove();chatHeaderOwner=nil;
}
static BOOL chatHeaderVisible(UIViewController *vc){
    if(!vc.viewIfLoaded.window||vc.isMovingFromParentViewController||vc.isBeingDismissed)return NO;
    UINavigationController *nav=vc.navigationController;
    if(nav&&nav.topViewController!=vc)return NO;
    if(vc.presentedViewController)return NO;
    return YES;
}
static CGRect hr(UIView *v,UIWindow *w){return [v convertRect:v.bounds toView:w];}
static UIView *chatNamedAncestor(UIView *v,NSString *name){
    for(UIView *p=v;p;p=p.superview){NSString *n=NSStringFromClass(p.class);if([n isEqualToString:name]||[n hasSuffix:[@"." stringByAppendingString:name]])return p;}
    return nil;
}
static void chatHeaderCollect(UIView *v,UIWindow *w,CGRect band,NSMutableArray<UIView *> *buttons,NSMutableArray<UIView *> *titles,NSMutableArray<UIView *> *avatars,NSMutableOrderedSet<NSString *> *probe,NSUInteger depth,NSUInteger *budget){
    if(!v||!*budget||depth>24||v.hidden||v.alpha<.03||[v isKindOfClass:UIVisualEffectView.class])return;
    (*budget)--;
    CGRect f=hr(v,w);CGFloat sw=w.bounds.size.width;
    if(!CGRectIntersectsRect(f,band))return;
    BOOL compact=f.size.width>=16&&f.size.width<=64&&f.size.height>=18&&f.size.height<=64;
    BOOL inBand=CGRectGetMidY(f)>=CGRectGetMinY(band)&&CGRectGetMidY(f)<=CGRectGetMaxY(band);
    NSString *n=NSStringFromClass(v.class),*lower=n.lowercaseString;
    BOOL isCall=[n isEqualToString:@"LSRTCCallButton"]||[n hasSuffix:@".LSRTCCallButton"];
    UIView *callGroup=isCall?chatNamedAncestor(v.superview,@"LSRTCNavigationBarCallButtonsView"):nil;
    UIView *titleGroup=chatNamedAncestor(v,@"MSGNavigationThreadViewTitleView");
    if(inBand&&f.size.height>=14&&f.size.height<=76&&f.size.width>=16&&f.size.width<=sw*.75&&probe.count<32){
        [probe addObject:[NSString stringWithFormat:@"%@ %.0f,%.0f %.0fx%.0f",n,f.origin.x,f.origin.y,f.size.width,f.size.height]];
    }
    // Only verified RTC buttons, not commerce or other right-hand actions.
    if(inBand&&compact&&isCall&&callGroup&&titleGroup&&v.userInteractionEnabled){[buttons addObject:v];return;}
    if(titleGroup&&inBand&&CGRectGetMinX(f)>=sw*.13&&CGRectGetMinX(f)<sw*.49&&CGRectGetMaxX(f)<sw*.77&&f.size.width>=28&&f.size.height>=15&&f.size.height<=55&&([v isKindOfClass:UILabel.class]||[lower hasSuffix:@"label"])){
        [titles addObject:v];return;
    }
    if(titleGroup&&inBand&&CGRectGetMidX(f)>sw*.08&&CGRectGetMidX(f)<sw*.25&&f.size.width>=25&&f.size.width<=55&&f.size.height>=25&&f.size.height<=55&&fabs(f.size.width-f.size.height)<10&&([lower containsString:@"avatar"]||[lower containsString:@"profilepicture"]||[v isKindOfClass:UIImageView.class])){
        [avatars addObject:v];return;
    }
    for(UIView *child in v.subviews)chatHeaderCollect(child,w,band,buttons,titles,avatars,probe,depth+1,budget);
}
static UIView *chatCommon(UIView *a,UIView *b){
    for(UIView *p=a.superview;p;p=p.superview)if(b==p||[b isDescendantOfView:p])return p;
    return nil;
}
static UIView *chatBranch(UIView *v,UIView *host){
    while(v&&v.superview!=host)v=v.superview;
    return v;
}
static BOOL hasOtherGlass(UIView *v,NSUInteger depth){
    if(!v||depth>3)return NO;
    if(v==chatTitleFX||v==chatCallsFX)return NO;
    if([v isKindOfClass:UIVisualEffectView.class])return YES;
    for(UIView *c in v.subviews)if(hasOtherGlass(c,depth+1))return YES;
    return NO;
}
static void styleChatPill(UIVisualEffectView *fx,BOOL title){
    CGFloat clarity=headerAmount(title?@"lem.glass.titleClarity":@"lem.glass.callsClarity");
    if([MSGPPrefs.shared boolForKey:@"lem.glass.pure"] || ([MSGPPrefs.shared boolForKey:@"lem.rainbow.enabled"] && ![MSGPPrefs.shared boolForKey:@"lem.rainbow.full"]))clarity=MAX(clarity,.96);
    NSInteger style=0;
#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 260000
    if(@available(iOS 26.0,*))style=clarity>=.50?UIGlassEffectStyleClear:UIGlassEffectStyleRegular;
#endif
    NSNumber *previous=objc_getAssociatedObject(fx,&kChatGlassStyle);
    if(!previous||previous.integerValue!=style){
        Class c=NSClassFromString(@"UIGlassEffect");SEL sel=NSSelectorFromString(@"effectWithStyle:");
        if([c respondsToSelector:sel]){id e=((id(*)(id,SEL,NSInteger))objc_msgSend)(c,sel,style);if([e isKindOfClass:UIVisualEffect.class]){fx.effect=e;objc_setAssociatedObject(fx,&kChatGlassStyle,@(style),OBJC_ASSOCIATION_RETAIN_NONATOMIC);}}
    }
    // Keep the actual native material at full alpha; adjust only the added tint and rim.
    fx.alpha=1;fx.contentView.backgroundColor=[UIColor.whiteColor colorWithAlphaComponent:(1-clarity)*.22];
    CGFloat edge=headerAmount(@"lem.glass.headerEdge");fx.layer.borderWidth=edge*.85;fx.layer.borderColor=[UIColor.whiteColor colorWithAlphaComponent:edge*.38].CGColor;LEMRainbowApply(fx,fx.layer.cornerRadius);
}
static BOOL placeChatPill(UIView *a,UIView *b,UIWindow *w,BOOL title){
    if(!a||!b)return NO;
    UIView *host=chatCommon(a,b);
    // Use a non-stack ancestor so Messenger's arranged-subview layout never moves the glass.
    UIView *scope=chatNamedAncestor(a,@"MSGNavigationThreadViewTitleView");
    if(!scope||scope!=chatNamedAncestor(b,@"MSGNavigationThreadViewTitleView"))return NO;
    while(host&&[host isKindOfClass:UIStackView.class]&&host!=scope)host=host.superview;
    if(!title){UIView *group=chatNamedAncestor(a.superview,@"LSRTCNavigationBarCallButtonsView");if(group&&group.superview){UIView *p=group.superview;while(p&&[p isKindOfClass:UIStackView.class]&&p!=scope)p=p.superview;if(p&&(p==scope||[p isDescendantOfView:scope]))host=p;}}
    if(!host||host==w||[host isKindOfClass:UIStackView.class]||host.bounds.size.height>150||host.bounds.size.width<45)return NO;
    for(UIView *p=host;p&&p!=w;p=p.superview)if([p isKindOfClass:UIVisualEffectView.class])return NO;
    UIView *branchA=chatBranch(a,host),*branchB=chatBranch(b,host);
    if(!branchA||!branchB||hasOtherGlass(branchA,0)||hasOtherGlass(branchB,0))return NO;
    CGRect content=CGRectUnion([a convertRect:a.bounds toView:host],[b convertRect:b.bounds toView:host]);
    CGFloat h=MIN(44,host.bounds.size.height);
    CGRect wanted=CGRectMake(CGRectGetMinX(content)-(title?7:5),CGRectGetMidY(content)-h*.5,content.size.width+(title?14:10),h);
    CGRect f=CGRectIntersection(wanted,host.bounds);
    if(f.size.height<28||f.size.height>70||f.size.width<55||f.size.width>(title?w.bounds.size.width*.65:150))return NO;
    UIVisualEffectView *fx=title?chatTitleFX:chatCallsFX;
    if(fx&&fx.superview!=host){[fx removeFromSuperview];fx=nil;}
    if(!fx){fx=makeGlass(YES,f.size.height*.5);if(!fx)return NO;if(title)chatTitleFX=fx;else chatCallsFX=fx;}
    NSUInteger ia=[host.subviews indexOfObjectIdenticalTo:branchA],ib=[host.subviews indexOfObjectIdenticalTo:branchB];
    if(ia==NSNotFound||ib==NSNotFound)return NO;
    UIView *front=ia<ib?branchA:branchB;
    NSUInteger index=[host.subviews indexOfObjectIdenticalTo:fx];
    if(fx.superview!=host||index==NSNotFound||index>=MIN(ia,ib))[host insertSubview:fx belowSubview:front];
    [UIView performWithoutAnimation:^{if(!CGRectEqualToRect(fx.frame,f))fx.frame=f;fx.layer.cornerRadius=f.size.height*.5;styleChatPill(fx,title);}];
    if(title){titleAnchorA=a;titleAnchorB=b;}else{callsAnchorA=a;callsAnchorB=b;}
    return YES;
}
static void applyHeaderInWindow(UIWindow *w,NSString *source){
    if(!NSThread.isMainThread||chatHeaderBusy||!w)return;
    if(!chatHeaderEnabled()){chatHeaderRemove();return;}
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;if(now-chatHeaderLast<.32)return;chatHeaderLast=now;chatHeaderBusy=YES;
    @try{
        CGFloat sw=w.bounds.size.width;
        CGRect band=CGRectMake(0,MAX(20,w.safeAreaInsets.top-6),sw,76);
        NSMutableArray *buttons=[NSMutableArray new],*titles=[NSMutableArray new],*avatars=[NSMutableArray new];
        NSMutableOrderedSet *probe=[NSMutableOrderedSet new];NSUInteger budget=3500;
        chatHeaderCollect(w,w,band,buttons,titles,avatars,probe,0,&budget);
        [buttons sortUsingComparator:^NSComparisonResult(UIView *a,UIView *b){CGFloat x=CGRectGetMidX(hr(a,w)),y=CGRectGetMidX(hr(b,w));return x<y?NSOrderedAscending:x>y?NSOrderedDescending:NSOrderedSame;}];
        UIView *leftCall=nil,*rightCall=nil;CGFloat best=-1;
        for(UIView *a in buttons)for(UIView *b in buttons){
            CGRect x=hr(a,w),y=hr(b,w);CGFloat gap=CGRectGetMinX(y)-CGRectGetMaxX(x);
            UIView *group=chatNamedAncestor(a.superview,@"LSRTCNavigationBarCallButtonsView");
            if(a==b||!group||group!=chatNamedAncestor(b.superview,@"LSRTCNavigationBarCallButtonsView")||gap< -3||gap>35||fabs(CGRectGetMidY(x)-CGRectGetMidY(y))>10)continue;
            CGFloat score=100-fabs(gap-8)*.2;
            if(score>best){best=score;leftCall=a;rightCall=b;}
        }
        UIView *title=nil,*avatar=nil;best=-1;
        // Require the title/avatar to share the same row as both right-side controls.
        if(leftCall&&rightCall){
            CGFloat mid=CGRectGetMidY(hr(leftCall,w)),limit=CGRectGetMinX(hr(leftCall,w));
            for(UIView *a in avatars)for(UIView *b in titles){
                CGRect x=hr(a,w),y=hr(b,w);CGFloat gap=CGRectGetMinX(y)-CGRectGetMaxX(x);
                if(chatNamedAncestor(a,@"MSGNavigationThreadViewTitleView")!=chatNamedAncestor(leftCall,@"MSGNavigationThreadViewTitleView")||chatNamedAncestor(b,@"MSGNavigationThreadViewTitleView")!=chatNamedAncestor(leftCall,@"MSGNavigationThreadViewTitleView")||gap< -3||gap>28||CGRectGetMaxX(y)>limit-8||fabs(CGRectGetMidY(x)-mid)>13||fabs(CGRectGetMidY(y)-mid)>19)continue;
                CGFloat score=y.size.width-fabs(CGRectGetMidY(y)-mid)*2;
                if(score>best){best=score;avatar=a;title=b;}
            }
        }
        // Retain exact anchors through brief layout transitions; never reuse detached views.
        if(!avatar||!title){if(titleAnchorA.window==w&&titleAnchorB.window==w&&!titleAnchorA.hidden&&!titleAnchorB.hidden&&chatNamedAncestor(titleAnchorA,@"MSGNavigationThreadViewTitleView")){avatar=titleAnchorA;title=titleAnchorB;}}
        if(!leftCall||!rightCall){if(callsAnchorA.window==w&&callsAnchorB.window==w&&!callsAnchorA.hidden&&!callsAnchorB.hidden&&chatNamedAncestor(callsAnchorA,@"MSGNavigationThreadViewTitleView")){leftCall=callsAnchorA;rightCall=callsAnchorB;}}
        BOOL t=placeChatPill(avatar,title,w,YES),c=placeChatPill(leftCall,rightCall,w,NO);
        if(!t){[chatTitleFX removeFromSuperview];chatTitleFX=nil;titleAnchorA=nil;titleAnchorB=nil;}
        if(!c){[chatCallsFX removeFromSuperview];chatCallsFX=nil;callsAnchorA=nil;callsAnchorB=nil;}
        chatTitleCount=t?1:0;chatCallsCount=c?1:0;
        chatHeaderProbe=[NSString stringWithFormat:@"Title %d | Calls %d | RTC-only candidates title %lu avatar %lu buttons %lu | clarity %.0f/%.0f%% edge %.0f%% | %@ | %@",t,c,(unsigned long)titles.count,(unsigned long)avatars.count,(unsigned long)buttons.count,headerAmount(@"lem.glass.titleClarity")*100,headerAmount(@"lem.glass.callsClarity")*100,headerAmount(@"lem.glass.headerEdge")*100,source,[[probe array] componentsJoinedByString:@" | "]];
    }@finally{chatHeaderBusy=NO;}
}
void LEMChatHeaderApply(UIViewController *vc){
    if(!chatHeaderVisible(vc))return;
    if(chatHeaderOwner!=vc){chatHeaderOwner=vc;chatHeaderLast=0;}
    applyHeaderInWindow(vc.viewIfLoaded.window,NSStringFromClass(vc.class));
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
    fx.frame=v.bounds;fx.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;LEMRainbowApply(fx,fx.layer.cornerRadius);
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

// LEM B3: foreground Messenger notification capsules only. Never modify
// notification payloads, system notifications, text, gestures or timing.
static char kBannerFX,kBannerFill,kBannerTarget;
static NSHashTable<UIView *> *bannerSurfaces;
static NSMutableSet<NSString *> *bannerHooks;
static NSString *bannerProbe=@"waiting for in-app banner";
static BOOL bannerEnabled(void){
    return enabled() && [MSGPPrefs.shared boolForKey:@"lem.rainbow.enabled"] &&
           [MSGPPrefs.shared boolForKey:@"lem.rainbow.banner"];
}
static BOOL bannerClass(NSString *name){
    NSString *n=name.lowercaseString;
    if([n hasPrefix:@"lem"]||[n hasPrefix:@"msgp"]||[n containsString:@"controller"]||
       [n containsString:@"cell"]||[n containsString:@"button"]||[n containsString:@"label"]||
       [n containsString:@"icon"]||[n containsString:@"avatar"]||[n containsString:@"badge"])return NO;
    BOOL meta=[n containsString:@"msg"]||[n containsString:@"messenger"]||
      [n containsString:@"lightspeed"]||[n containsString:@"mds"]||[n containsString:@"hchkit"]||
      [n containsString:@"fb"]||[n containsString:@"inapp"];
    BOOL type=[n containsString:@"banner"]||[n containsString:@"toast"]||[n containsString:@"headsup"];
    BOOL context=[n containsString:@"notification"]||[n containsString:@"inapp"]||
      [n containsString:@"message"]||[n containsString:@"thread"]||[n containsString:@"headsup"];
    return meta&&type&&context;
}
static void bannerClearRim(UIView *v){
    for(CALayer *layer in [v.layer.sublayers copy])if([layer.name isEqualToString:@"LEM.Rainbow.Rim"]){
        [layer removeAllAnimations];[layer removeFromSuperlayer];
    }
}
static void bannerRemove(UIView *v){
    UIView *target=objc_getAssociatedObject(v,&kBannerTarget);
    bannerClearRim(target);
    objc_setAssociatedObject(v,&kBannerTarget,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIVisualEffectView *fx=objc_getAssociatedObject(v,&kBannerFX);
    if(fx){
        [fx removeFromSuperview];
        id old=objc_getAssociatedObject(v,&kBannerFill);
        if([v.backgroundColor isEqual:UIColor.clearColor])v.backgroundColor=old==NSNull.null?nil:old;
        objc_setAssociatedObject(v,&kBannerFX,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(v,&kBannerFill,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    bannerClearRim(v);
    [bannerSurfaces removeObject:v];
}
static BOOL bannerGeometry(UIView *v){
    if(!v.window||v.hidden||v.alpha<.01)return NO;
    CGRect f=[v convertRect:v.bounds toView:v.window];
    CGFloat w=v.window.bounds.size.width,h=v.bounds.size.height;
    if(v.bounds.size.width<w*.68||v.bounds.size.width>w+1||h<44||h>116)return NO;
    if(CGRectGetMinY(f)<-h||CGRectGetMaxY(f)>v.window.safeAreaInsets.top+180)return NO;
    return YES;
}
static UIView *bannerFind(UIView *v,NSUInteger depth,NSUInteger *budget){
    if(!v||!*budget||depth>5||v.hidden||v.alpha<.01)return nil;
    --*budget;
    if(bannerGeometry(v)){
        CGFloat radius=v.layer.cornerRadius;
        UIColor *bg=v.backgroundColor;
        if([v isKindOfClass:UIVisualEffectView.class]||
           objc_getAssociatedObject(v,&kBannerFX)||
           (radius>=10&&bg&&CGColorGetAlpha(bg.CGColor)>.45))return v;
    }
    for(UIView *child in v.subviews){
        UIView *found=bannerFind(child,depth+1,budget);
        if(found)return found;
    }
    return nil;
}
static void bannerStyle(UIView *v){
    if(!NSThread.isMainThread||!bannerSurfaces||!v)return;
    if(!bannerEnabled()||!bannerGeometry(v)){bannerRemove(v);return;}
    // Do not double-decorate a nested banner.
    for(UIView *p=v.superview;p;p=p.superview)if([bannerSurfaces containsObject:p])return;
    for(UIView *other in bannerSurfaces.allObjects)if(other!=v&&[other isDescendantOfView:v])return;
    UIVisualEffectView *fx=objc_getAssociatedObject(v,&kBannerFX);
    BOOL wantGlass=[MSGPPrefs.shared boolForKey:@"lem.rainbow.bannerGlass"];
    if(!wantGlass&&fx){bannerRemove(v);fx=nil;}
    CGFloat radius=v.layer.cornerRadius>5?v.layer.cornerRadius:v.bounds.size.height*.5;
    UIView *target=v;
    if([v isKindOfClass:UIVisualEffectView.class]){
        target=v;
    }else if(wantGlass){
        // Reuse an existing material; otherwise replace only a plain solid fill.
        for(UIView *child in v.subviews){
            if(child!=fx&&[child isKindOfClass:UIVisualEffectView.class]&&
               child.bounds.size.width>=v.bounds.size.width*.9&&child.bounds.size.height>=v.bounds.size.height*.9){
                target=child;break;
            }
        }
        if(target==v){
            BOOL safe=YES;
            for(UIView *p=v.superview;p;p=p.superview)if([p isKindOfClass:UIVisualEffectView.class]){safe=NO;break;}
            UIColor *bg=v.backgroundColor;
            if(!fx&&safe&&bg&&CGColorGetAlpha(bg.CGColor)>.45){
                fx=makeGlass(NO,radius);
                if(fx){
                    Class cls=NSClassFromString(@"UIGlassEffect");SEL sel=NSSelectorFromString(@"effectWithStyle:");
                    if([cls respondsToSelector:sel]){id effect=((id(*)(id,SEL,NSInteger))objc_msgSend)(cls,sel,1);if([effect isKindOfClass:UIVisualEffect.class])fx.effect=effect;}
                    objc_setAssociatedObject(v,&kBannerFX,fx,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    objc_setAssociatedObject(v,&kBannerFill,bg,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    fx.contentView.backgroundColor=[bg colorWithAlphaComponent:.08];
                    fx.frame=v.bounds;fx.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
                    [v insertSubview:fx atIndex:0];
                }
            }
            if(fx){
                if(bg&&CGColorGetAlpha(bg.CGColor)>.45){
                    objc_setAssociatedObject(v,&kBannerFill,bg,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    fx.contentView.backgroundColor=[bg colorWithAlphaComponent:.08];
                }
                v.backgroundColor=UIColor.clearColor;fx.frame=v.bounds;
                fx.layer.cornerRadius=radius;target=fx;
            }
        }
    }
    // Rim only in fallback; never remove the host's native border.
    UIView *previous=objc_getAssociatedObject(v,&kBannerTarget)?:v;
    if(previous!=target)bannerClearRim(previous);
    objc_setAssociatedObject(v,&kBannerTarget,target==v?nil:target,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CGFloat border=target.layer.borderWidth;
    LEMRainbowApply(target,radius);
    if(target!=fx)target.layer.borderWidth=border;
    [bannerSurfaces addObject:v];
    bannerProbe=[NSString stringWithFormat:@"%@ %.0fx%.0f | %@",NSStringFromClass(v.class),v.bounds.size.width,v.bounds.size.height,fx?@"native glass":@"existing surface"];
}
static void bannerApply(UIView *root){
    if(!NSThread.isMainThread||!bannerSurfaces)return;
    if(!root.window||!bannerEnabled()){
        for(UIView *v in bannerSurfaces.allObjects)if(v==root||[v isDescendantOfView:root]||!v.window)bannerRemove(v);
        return;
    }
    NSUInteger budget=100;
    UIView *v=bannerFind(root,0,&budget);
    if(v)bannerStyle(v);
}
static void installBannerHooks(void){
    if(!bannerHooks)bannerHooks=[NSMutableSet new];
    unsigned count=0;Class *classes=objc_copyClassList(&count);
    if(!classes)return;
    for(unsigned i=0;i<count;i++){
        Class cls=classes[i];NSString *name=NSStringFromClass(cls);
        if(!bannerClass(name)||[bannerHooks containsObject:name]||![cls isSubclassOfClass:UIView.class])continue;
        // Hook only the top matching class, avoiding duplicate inherited hooks.
        BOOL nested=NO;
        for(Class p=class_getSuperclass(cls);p&&p!=UIView.class;p=class_getSuperclass(p))
            if(bannerClass(NSStringFromClass(p))){nested=YES;break;}
        if(nested)continue;
        for(NSString *selector in @[@"layoutSubviews",@"didMoveToWindow"]){
            SEL sel=NSSelectorFromString(selector);Method m=class_getInstanceMethod(cls,sel);
            if(!m)continue;
            IMP orig=method_getImplementation(m);
            IMP imp=imp_implementationWithBlock(^(UIView *v){
                ((void(*)(id,SEL))orig)(v,sel);bannerApply(v);
            });
            if(!class_addMethod(cls,sel,imp,method_getTypeEncoding(m)))class_replaceMethod(cls,sel,imp,method_getTypeEncoding(m));
        }
        [bannerHooks addObject:name];
    }
    free(classes);
}


// B3.2 fallback: the transient in-app banner can be a generic Swift/UIView
// with no banner class name. Recognize its compact top overlay geometry and
// avatar + two stacked text surfaces, without reading their contents.
static NSString *bannerFallbackProbe=@"no candidate";
static NSUInteger bannerFallbackHits=0;
static void bannerParts(UIView *root, UIView *v, NSUInteger depth, NSUInteger *budget, BOOL *avatar, NSMutableArray<NSValue *> *rows){
    if(!v||!*budget||depth>5||v.hidden||v.alpha<.05)return;
    --*budget;
    CGRect f=[v convertRect:v.bounds toView:root];
    CGFloat h=root.bounds.size.height;
    NSString *name=NSStringFromClass(v.class).lowercaseString;
    if(v!=root){
        BOOL image=[v isKindOfClass:UIImageView.class]||[name containsString:@"avatar"]||[name containsString:@"profilephoto"]||[name containsString:@"profilepicture"]||v.layer.cornerRadius>=MIN(f.size.width,f.size.height)*.35;
        if(image&&f.size.width>=h*.38&&f.size.width<=h*.9&&fabs(f.size.width-f.size.height)<=8&&CGRectGetMinX(f)>=0&&CGRectGetMaxX(f)<=root.bounds.size.width*.25)*avatar=YES;
        BOOL text=[v isKindOfClass:UILabel.class]||[v isKindOfClass:UITextView.class]||[name containsString:@"text"]||[name containsString:@"label"]||(v.accessibilityTraits&UIAccessibilityTraitStaticText);
        if(text&&CGRectGetMinX(f)>=root.bounds.size.width*.13&&f.size.height>=9&&f.size.height<=32&&f.size.width>=12&&CGRectGetMaxY(f)<=h+2){
            BOOL duplicate=NO;
            for(NSValue *old in rows)if(fabs(CGRectGetMidY(old.CGRectValue)-CGRectGetMidY(f))<5){duplicate=YES;break;}
            if(!duplicate)[rows addObject:[NSValue valueWithCGRect:f]];
        }
    }
    for(UIView *child in v.subviews)bannerParts(root,child,depth+1,budget,avatar,rows);
}
static void bannerOverlayScan(UIView *v, UIWindow *w, NSUInteger depth, NSUInteger *budget, UIView *__strong *best, CGFloat *score){
    if(!v||!*budget||depth>18||v.hidden||v.alpha<.05)return;
    --*budget;
    if([v isKindOfClass:UIScrollView.class]||[v isKindOfClass:UITextField.class]||[v isKindOfClass:UISearchBar.class]||[v isKindOfClass:UIVisualEffectView.class])return;
    CGRect f=[v convertRect:v.bounds toView:w];
    CGFloat ww=w.bounds.size.width,h=f.size.height,inset=(ww-f.size.width)*.5,top=w.safeAreaInsets.top;
    if(v!=w&&!CGRectIntersectsRect(f,CGRectMake(0,MAX(0,top-10),ww,170)))return;
    UIColor *fill=v.backgroundColor;
    BOOL owned=objc_getAssociatedObject(v,&kBannerFX)!=nil;
    if(v!=w&&inset>=10&&inset<=34&&fabs(CGRectGetMidX(f)-ww*.5)<=9&&
       h>=49&&h<=84&&CGRectGetMinY(f)>=MAX(12,top-8)&&CGRectGetMinY(f)<=top+88&&
       v.layer.cornerRadius>=h*.32&&(owned||(fill&&CGColorGetAlpha(fill.CGColor)>.45))){
        BOOL avatar=NO;NSMutableArray<NSValue *> *rows=[NSMutableArray new];NSUInteger partsBudget=100;
        bannerParts(v,v,0,&partsBudget,&avatar,rows);
        bannerFallbackProbe=[NSString stringWithFormat:@"%@ %.0fx%.0f | avatar %d | rows %lu",NSStringFromClass(v.class),f.size.width,h,avatar,(unsigned long)rows.count];
        if(avatar&&rows.count>=2){
            CGFloat value=100-fabs(inset-20)-fabs(h-60)*.5+(owned?10:0);
            if(value>*score){*best=v;*score=value;}
        }
    }
    for(UIView *child in [v.subviews reverseObjectEnumerator])bannerOverlayScan(child,w,depth+1,budget,best,score);
}
static void bannerFallbackTick(void){
    if(!bannerEnabled()||UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;
    for(UIView *v in bannerSurfaces.allObjects)if(!bannerGeometry(v))bannerRemove(v);
    for(UIScene *scene in UIApplication.sharedApplication.connectedScenes){
        if(![scene isKindOfClass:UIWindowScene.class]||scene.activationState!=UISceneActivationStateForegroundActive)continue;
        for(UIWindow *w in ((UIWindowScene *)scene).windows){
            if(w.hidden||w.alpha<.05||!w.rootViewController||w.windowLevel>UIWindowLevelAlert)continue;
            UIView *best=nil;CGFloat score=-CGFLOAT_MAX;NSUInteger budget=650;
            bannerOverlayScan(w,w,0,&budget,&best,&score);
            if(best){BOOL fresh=![bannerSurfaces containsObject:best];bannerStyle(best);if(fresh&&[bannerSurfaces containsObject:best])bannerFallbackHits++;}
        }
    }
}

__attribute__((constructor)) static void start(void){
    dispatch_async(dispatch_get_main_queue(), ^{
        headerHosts=[NSHashTable weakObjectsHashTable];menuHosts=[NSHashTable weakObjectsHashTable];menuCandidates=[NSMutableSet new];menuSeen=[NSMutableSet new];menuProbe=[NSMutableDictionary new];
        bannerSurfaces=[NSHashTable weakObjectsHashTable];installBannerHooks();
        searchDecorated=[NSHashTable weakObjectsHashTable];
        NSTimer *bannerTimer=[NSTimer timerWithTimeInterval:.45 repeats:YES block:^(NSTimer *timer){bannerFallbackTick();if(UIApplication.sharedApplication.applicationState==UIApplicationStateActive)rainbowSearchRefresh(rainbowSearchOwner);}];
        [NSRunLoop.mainRunLoop addTimer:bannerTimer forMode:NSRunLoopCommonModes];
        installMenus();
        for(NSNumber *delay in @[@2,@8,@20,@45])dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay.doubleValue*NSEC_PER_SEC)),dispatch_get_main_queue(),^{installMenus();installBannerHooks();});
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){installMenus();installBannerHooks();}];
        [NSNotificationCenter.defaultCenter addObserverForName:MSGPSettingsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
            rainbowSearchRefresh(rainbowSearchOwner);
            for(UIView *v in bannerSurfaces.allObjects){bannerRemove(v);if(bannerEnabled())bannerStyle(v);}
            for(UIView *v in headerHosts.allObjects)if(!enabled())removeHeader(v);
            for(UIView *v in menuHosts.allObjects)if(!enabled())removeMenu(v);
            if(!chatHeaderEnabled())chatHeaderRemove();else if(chatHeaderOwner){chatHeaderLast=0;LEMChatHeaderApply(chatHeaderOwner);}
        }];
    });
}

NSString *LEMHeaderMenuReport(void){
 NSMutableArray *hits=[NSMutableArray new];
 for(UIView *v in menuHosts.allObjects)if(objc_getAssociatedObject(v,&kMenuFX))[hits addObject:NSStringFromClass(v.class)];
 NSUInteger header=0;for(UIView *v in headerHosts.allObjects)if(objc_getAssociatedObject(v,&kHeaderFX))header++;
 return [NSString stringWithFormat:@"Search rainbow: %@\nNative search: %@\nBanner rainbow: %@ | hooks %lu\nBanner fallback: %@ | hits %lu\nHeader glass: %lu\nChat header: %@\nMenu glass: %@\nMenu seen: %@\nMenu candidates: %@\nMenu probes: %@",rainbowSearchProbe,nativeSearchProbe,bannerProbe,(unsigned long)bannerHooks.count,bannerFallbackProbe,(unsigned long)bannerFallbackHits,(unsigned long)header,chatHeaderProbe,[hits componentsJoinedByString:@", "],[[[menuSeen allObjects] sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@", "],[[[menuCandidates allObjects] sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@", "]?:@"none",[[menuProbe allValues] componentsJoinedByString:@" | "]];
}


// LEM UI inspector: explicitly armed, one tap, structural metadata only.
// No text, accessibility labels, images, account identifiers, or network export.
static NSString *const LEMHideInstantKey=@"lem.instant.hide";
static char kInstantSaved;
static NSHashTable<UIView *> *instantHidden;
static NSMutableOrderedSet<NSString *> *instantSeen;
static NSString *lastUIPick;
static NSMutableArray<NSString *> *pickHistory;
void LEMArmUIPick(void);
static BOOL pickArmed;
static UIView *pickOverlay;
static NSUInteger pickGeneration;
static __weak UIViewController *debugChatOwner;
static NSString *debugWindowProbe=@"Chưa gắn nút";
static UIButton *debugChatButton;
static UIView *pickToolbar,*pickOutline;
static UILabel *pickStatus;
static BOOL pickChatSession,pickToolbarTop;
static NSString *const ChatDebugKey=@"lem.debug.inChat";
NSString *LEMUIPickHistory(void);
static BOOL instantClass(UIView *v){
    NSString *n=NSStringFromClass(v.class);
    return [n isEqualToString:@"MSGQuicksnapCornerPeek.MSGQuicksnapCornerPeekView"]||
           [n isEqualToString:@"MSGQuicksnapCornerPeekView"]||
           [n isEqualToString:@"MSGInstantsPileView"]||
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
    for(UIWindow *w in lemWindows()){
        // Quicksnap is attached directly to LSAppWindow, outside the inbox tree.
        for(UIView *child in w.subviews)if(instantClass(child))instantApply(child);
        NSUInteger budget=3000;instantScan(w,0,&budget);
    }
}
void LEMInstantRefreshFromInbox(UIView *wordmark){
    if(!NSThread.isMainThread||!wordmark.window||![MSGPPrefs.shared boolForKey:LEMHideInstantKey])return;
    static NSTimeInterval last=0;NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    if(now-last<.65)return;last=now;
    for(UIView *child in wordmark.window.subviews)if(instantClass(child))instantApply(child);
    NSUInteger budget=3000;instantScan(wordmark.window,0,&budget);
}
static void pickStop(void){
    pickArmed=NO;pickGeneration++;pickChatSession=NO;
    [pickOverlay removeFromSuperview];pickOverlay=nil;pickToolbar=nil;pickStatus=nil;
    [pickOutline removeFromSuperview];pickOutline=nil;
    debugChatButton.hidden=![MSGPPrefs.shared boolForKey:ChatDebugKey];
}
static void pickPlaceToolbar(void){
    if(!pickOverlay||!pickToolbar)return;
    CGFloat w=MIN(310,pickOverlay.bounds.size.width-16),h=42;
    CGFloat y=pickToolbarTop?MAX(pickOverlay.safeAreaInsets.top+8,36):MAX(100,pickOverlay.bounds.size.height*.56);
    pickToolbar.frame=CGRectMake((pickOverlay.bounds.size.width-w)/2,y,w,h);
}
static void pickStart(UIWindow *w,BOOL chat);
static void collectNearby(UIView *v,UIWindow *w,CGPoint pt,NSUInteger depth,NSUInteger *budget,NSMutableArray<NSDictionary *> *out){
    if(!v||!*budget||depth>32||v.hidden||v.alpha<.01||v==pickOverlay)return;
    (*budget)--;
    CGRect f=[v convertRect:v.bounds toView:w];
    if(!CGRectIsEmpty(f)&&CGRectContainsPoint(CGRectInset(f,-24,-24),pt)&&f.size.width>=6&&f.size.height>=6&&f.size.width<=w.bounds.size.width*.82&&f.size.height<=w.bounds.size.height*.62){
        CGFloat dx=CGRectGetMidX(f)-pt.x,dy=CGRectGetMidY(f)-pt.y;
        CGFloat score=(CGRectContainsPoint(f,pt)?0:1000)+hypot(dx,dy)+sqrt(f.size.width*f.size.height)*.15;
        NSString *n=NSStringFromClass(v.class);
        if(instantClass(v))score-=500;
        [out addObject:@{@"score":@(score),@"rect":[NSValue valueWithCGRect:[v convertRect:v.bounds toView:w]],@"line":[NSString stringWithFormat:@"%@ | %.0f,%.0f %.0fx%.0f | depth %lu | parent %@ | interaction %d",n,f.origin.x,f.origin.y,f.size.width,f.size.height,(unsigned long)depth,NSStringFromClass(v.superview.class),v.userInteractionEnabled]}];
    }
    if(v.clipsToBounds&&!CGRectContainsPoint(CGRectInset(f,-24,-24),pt))return;
    for(UIView *child in v.subviews.reverseObjectEnumerator)collectNearby(child,w,pt,depth+1,budget,out);
}
@interface LEMUIPickTarget : NSObject
- (void)pick:(UITapGestureRecognizer *)g;
- (void)cancel:(id)sender;
- (void)copy:(id)sender;
- (void)move:(id)sender;
- (void)chatStart:(UIButton *)sender;
@end
@implementation LEMUIPickTarget
- (void)cancel:(id)sender{pickStop();}
- (void)copy:(id)sender{
    UIPasteboard.generalPasteboard.string=[NSString stringWithFormat:@"LEM Live Debug 3.2\n%@\n%@",LEMHeaderMenuReport(),LEMUIPickHistory()];
    if(pickStatus)pickStatus.text=@"Đã sao chép";
}
- (void)move:(id)sender{pickToolbarTop=!pickToolbarTop;pickPlaceToolbar();}
- (void)chatStart:(UIButton *)sender{if(sender.window&&sender==debugChatButton)pickStart(sender.window,YES);}
- (void)pick:(UITapGestureRecognizer *)g{
    if(!pickArmed||g.state!=UIGestureRecognizerStateRecognized)return;
    UIWindow *w=g.view.window;if(!w){pickStop();return;}
    CGPoint pt=[g locationInView:w];
    BOOL keep=pickChatSession||[MSGPPrefs.shared boolForKey:@"lem.debug.multiple"];
    // Hide only during synchronous hit-testing, not during the interval between taps.
    // The original app never receives the inspection tap.
    pickOverlay.hidden=YES;
    UIView *hit=[w hitTest:pt withEvent:nil];
    NSMutableArray<NSString *> *lines=[NSMutableArray new];
    [lines addObject:[NSString stringWithFormat:@"Tap %.0f,%.0f | window %@ %.0fx%.0f",pt.x,pt.y,NSStringFromClass(w.class),w.bounds.size.width,w.bounds.size.height]];
    NSUInteger i=0;for(UIView *v=hit;v&&i<12;v=v.superview,i++){
        CGRect f=[v convertRect:v.bounds toView:w];
        [lines addObject:[NSString stringWithFormat:@"%lu %@ | %.0f,%.0f %.0fx%.0f | interaction %d",(unsigned long)i,NSStringFromClass(v.class),f.origin.x,f.origin.y,f.size.width,f.size.height,v.userInteractionEnabled]];
    }
    NSMutableArray<NSDictionary *> *near=[NSMutableArray new];
    for(UIWindow *other in lemWindows()){
        CGPoint local=[other convertPoint:pt fromWindow:w];NSUInteger budget=6000;
        collectNearby(other,other,local,0,&budget,near);
    }
    [near sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [a[@"score"] compare:b[@"score"]];}];
    [lines addObject:@"Nearby views:"];
    NSMutableSet<NSString *> *unique=[NSMutableSet new];
    for(NSDictionary *entry in near){
        NSString *line=entry[@"line"];if([unique containsObject:line])continue;
        [unique addObject:line];[lines addObject:line];if(unique.count>=24)break;
    }
    lastUIPick=[lines componentsJoinedByString:@"\n"];
    if(!pickHistory)pickHistory=[NSMutableArray new];
    [pickHistory addObject:lastUIPick];if(pickHistory.count>8)[pickHistory removeObjectAtIndex:0];
    CGRect rect=hit?[hit convertRect:hit.bounds toView:w]:CGRectZero;
    if(near.count&&rect.size.width>w.bounds.size.width*.82)rect=[near.firstObject[@"rect"] CGRectValue];
    if(keep){
        pickOverlay.hidden=NO;
        [pickOutline removeFromSuperview];
        pickOutline=[[UIView alloc]initWithFrame:rect];pickOutline.layer.borderWidth=2;pickOutline.layer.borderColor=UIColor.systemPinkColor.CGColor;pickOutline.userInteractionEnabled=NO;
        [pickOverlay insertSubview:pickOutline belowSubview:pickToolbar];
        pickStatus.text=[NSString stringWithFormat:@"Mẫu %lu",(unsigned long)pickHistory.count];
        return;
    }
    pickStop();
    UIView *outline=[[UIView alloc]initWithFrame:rect];outline.layer.borderWidth=2;outline.layer.borderColor=UIColor.systemPinkColor.CGColor;outline.userInteractionEnabled=NO;[w addSubview:outline];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.65*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[outline removeFromSuperview];});
    UILabel *hint=[[UILabel alloc]initWithFrame:CGRectMake(16,MAX(w.safeAreaInsets.top+8,36),w.bounds.size.width-32,38)];
    hint.text=@"Đã nhận diện • mở LEM Mod để sao chép";hint.font=[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];hint.textAlignment=NSTextAlignmentCenter;hint.backgroundColor=[UIColor.blackColor colorWithAlphaComponent:.85];hint.textColor=UIColor.whiteColor;hint.layer.cornerRadius=12;hint.clipsToBounds=YES;hint.userInteractionEnabled=NO;[w addSubview:hint];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.3*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[hint removeFromSuperview];});

}
@end
static LEMUIPickTarget *pickTarget(void){static LEMUIPickTarget *target;if(!target)target=[LEMUIPickTarget new];return target;}
static UIButton *pickAction(NSString *title,SEL action){
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];[b setTitle:title forState:UIControlStateNormal];[b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    b.titleLabel.font=[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    [b addTarget:pickTarget() action:action forControlEvents:UIControlEventTouchUpInside];return b;
}
static void pickStart(UIWindow *w,BOOL chat){
    if(!w||!NSThread.isMainThread)return;
    pickStop();NSUInteger generation=pickGeneration;pickChatSession=chat;pickToolbarTop=NO;
    debugChatButton.hidden=YES;
    UIView *overlay=[[UIView alloc]initWithFrame:w.bounds];overlay.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;overlay.backgroundColor=UIColor.clearColor;
    UIView *canvas=[[UIView alloc]initWithFrame:overlay.bounds];canvas.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;canvas.backgroundColor=[UIColor colorWithWhite:0 alpha:.025];[overlay addSubview:canvas];
    UITapGestureRecognizer *g=[[UITapGestureRecognizer alloc]initWithTarget:pickTarget() action:@selector(pick:)];[canvas addGestureRecognizer:g];
    UIStackView *toolbar=[UIStackView new];toolbar.axis=UILayoutConstraintAxisHorizontal;toolbar.alignment=UIStackViewAlignmentFill;toolbar.distribution=UIStackViewDistributionFillEqually;
    toolbar.backgroundColor=[UIColor.blackColor colorWithAlphaComponent:.92];toolbar.layer.cornerRadius=14;toolbar.clipsToBounds=YES;
    UILabel *label=[UILabel new];label.text=@"Chạm UI";label.font=[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];label.textColor=UIColor.whiteColor;label.textAlignment=NSTextAlignmentCenter;
    [toolbar addArrangedSubview:label];[toolbar addArrangedSubview:pickAction(@"Sao chép",@selector(copy:))];[toolbar addArrangedSubview:pickAction(@"Đổi vị trí",@selector(move:))];[toolbar addArrangedSubview:pickAction(@"Xong",@selector(cancel:))];
    [overlay addSubview:toolbar];pickOverlay=overlay;pickToolbar=toolbar;pickStatus=label;pickArmed=YES;[w addSubview:overlay];pickPlaceToolbar();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((chat?120:45)*NSEC_PER_SEC)),dispatch_get_main_queue(),^{if(pickArmed&&generation==pickGeneration)pickStop();});
}
void LEMArmUIPick(void){
    if(!NSThread.isMainThread)return;
    pickStop();NSUInteger generation=pickGeneration;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.8*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        if(generation!=pickGeneration)return;
        UIWindow *w=nil;for(UIWindow *candidate in lemWindows()){if(!w)w=candidate;if(candidate.isKeyWindow){w=candidate;break;}}
        if(w)pickStart(w,NO);
    });
}
void LEMChatDebugRestore(UIViewController *vc){
    if(vc!=debugChatOwner)return;
    debugChatOwner=nil; // Window shortcut is independent of the chat controller.
}
static UIWindow *debugMainWindow(void){
    UIWindow *best=nil;CGFloat area=0;
    for(UIWindow *w in lemWindows()){
        if(!w.rootViewController)continue;
        CGFloat a=w.bounds.size.width*w.bounds.size.height;
        if(a>area||(a==area&&w.isKeyWindow)){best=w;area=a;}
    }
    return best;
}
static BOOL composerVisible(UIView *v){
    UIWindow *w=v.window;if(!w||!w.rootViewController)return NO;
    for(UIView *p=v;p;p=p.superview)if(p.hidden||p.alpha<.03)return NO;
    CGRect f=[v convertRect:v.bounds toView:w];
    return f.size.width>=80&&f.size.height>=18&&CGRectGetMidY(f)>w.bounds.size.height*.45&&CGRectIntersectsRect(f,w.bounds);
}
static void refreshWindowDebug(void){
    UIWindow *w=debugMainWindow();
    if(!w||![MSGPPrefs.shared boolForKey:ChatDebugKey]){
        if(pickChatSession)pickStop();
        [debugChatButton removeFromSuperview];debugChatButton=nil;debugWindowProbe=@"OFF hoặc chưa có cửa sổ";return;
    }
    if(!debugChatButton){
        UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];
        [b setTitle:@"UI" forState:UIControlStateNormal];[b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        b.titleLabel.font=[UIFont systemFontOfSize:13 weight:UIFontWeightBold];
        b.backgroundColor=UIColor.systemPinkColor;b.layer.cornerRadius=19;
        b.accessibilityLabel=@"Nhận diện giao diện LEM";
        [b addTarget:pickTarget() action:@selector(chatStart:) forControlEvents:UIControlEventTouchUpInside];debugChatButton=b;
    }
    if(debugChatButton.superview!=w){[debugChatButton removeFromSuperview];[w addSubview:debugChatButton];}
    debugChatButton.frame=CGRectMake(MAX(0,w.bounds.size.width-46),MAX(w.safeAreaInsets.top+90,w.bounds.size.height*.44),38,38);
    debugChatButton.hidden=pickArmed;
    if(!pickArmed&&w.subviews.lastObject!=debugChatButton)[w bringSubviewToFront:debugChatButton];
    debugWindowProbe=[NSString stringWithFormat:@"%@ %.0fx%.0f | hidden %d",NSStringFromClass(w.class),w.bounds.size.width,w.bounds.size.height,debugChatButton.hidden];
}
void LEMChatDebugApply(UIViewController *vc){debugChatOwner=vc;refreshWindowDebug();}
void LEMObserveChatComposer(UIView *v){
    if(!NSThread.isMainThread||!composerVisible(v))return;
    observedComposer=v;observedChatWindow=v.window;
    composerProbe=[NSString stringWithFormat:@"Composer %@ %.0fx%.0f",NSStringFromClass(v.class),v.bounds.size.width,v.bounds.size.height];
    applyHeaderInWindow(v.window,composerProbe);
}
static void refreshObservedChat(void){
    UIView *v=observedComposer;
    if(v&&composerVisible(v)&&v.window==observedChatWindow){applyHeaderInWindow(v.window,composerProbe);}
    else if(observedChatWindow){chatHeaderRemove();observedComposer=nil;observedChatWindow=nil;chatHeaderLast=0;}
}
void LEMClearUIPick(void){pickStop();lastUIPick=nil;[pickHistory removeAllObjects];}
NSString *LEMUIPickHistory(void){return pickHistory.count? [pickHistory componentsJoinedByString:@"\n\n--- Mẫu tiếp theo ---\n"]: @"Chưa có mẫu chạm";}
NSString *LEMUIPickReport(void){
    return [NSString stringWithFormat:@"Ẩn Ảnh tức thì: %@ | active %lu | classes %@\nChạm UI: %@ | nút nổi %@ | mẫu %lu\nCửa sổ: %@\nComposer: %@\n%@",[MSGPPrefs.shared boolForKey:LEMHideInstantKey]?@"ON":@"OFF",(unsigned long)instantHidden.count,[[instantSeen array] componentsJoinedByString:@", "]?:@"",pickArmed?@"armed":@"idle",[MSGPPrefs.shared boolForKey:ChatDebugKey]?@"ON":@"OFF",(unsigned long)pickHistory.count,debugWindowProbe,composerProbe,lastUIPick?:@"Chưa có mẫu chạm"];
}
__attribute__((constructor)) static void LEMInspectorBoot(void){
    dispatch_async(dispatch_get_main_queue(),^{
        instantHidden=[NSHashTable weakObjectsHashTable];instantSeen=[NSMutableOrderedSet new];
        NSTimer *timer=[NSTimer timerWithTimeInterval:.8 repeats:YES block:^(NSTimer *t){
            refreshWindowDebug();refreshObservedChat();
            if(![MSGPPrefs.shared boolForKey:LEMHideInstantKey])return;
            for(UIWindow *w in lemWindows())for(UIView *child in w.subviews)if(instantClass(child))instantApply(child);
        }];
        [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
        [NSNotificationCenter.defaultCenter addObserverForName:MSGPSettingsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){instantRefresh();refreshWindowDebug();refreshObservedChat();}];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){instantRefresh();refreshWindowDebug();}];
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){pickStop();}];
    });
}
