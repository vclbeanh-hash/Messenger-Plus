#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <opus.h>
#import <LocalAuthentication/LocalAuthentication.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <stdint.h>
#import <dispatch/dispatch.h>
@interface NSObject (LEMGlassFactory)
+ (id)effectWithStyle:(NSInteger)style;
- (void)setTintColor:(UIColor *)color;
@end
static NSString *const G=@"lem.extras.glass", *const L=@"lem.extras.lockBeta3";
static char kGlass,kOriginal,kShield,kContext,kInnerOriginal,kLayerOriginal,kLayerApplied,kTint;
static NSString *const BG=@"lem.extras.bubbleGlass";
static NSString *const IN=@"lem.extras.stable.inputTransparency", *const BI=@"lem.extras.stable.bubbleTransparency", *const HP=@"lem.extras.stable.haptic", *const PR=@"lem.extras.stable.privacy";
static CGFloat strength(NSString *key){return MIN(.98,MAX(0,[NSUserDefaults.standardUserDefaults doubleForKey:key]/100.0));}
static NSMapTable<UIWindow *,UIView *> *privacyCovers;
static NSMutableOrderedSet<NSString *> *surfaceLog;
static char kSurfaceAlpha,kClipState;
static NSHashTable<UIView *> *clippedBackgrounds;
static NSHashTable<UIView *> *surfaceViews;
static NSTimeInterval lastScan;
static NSHashTable<CALayer *> *touchedLayers;
static NSHashTable<UIView *> *glassViews;
static NSHashTable<UIView *> *clearedViews;
static NSMutableSet<NSString *> *activeGlass; static NSMutableArray<NSString *> *installedGlass;
static NSUserDefaults *D(void){return NSUserDefaults.standardUserDefaults;}
static BOOL installIMP(Class c,SEL sel,IMP newIMP,Method m){
 if(!c||!m||!newIMP)return NO;
 if(!class_addMethod(c,sel,newIMP,method_getTypeEncoding(m)))method_setImplementation(m,newIMP);
 return YES;
}
static void refresh(UIView *view){if(!view)return;[view setNeedsLayout];for(UIView *sub in view.subviews)refresh(sub);}
static void restoreInner(UIView *v){
 UIColor *old=objc_getAssociatedObject(v,&kInnerOriginal);
 if(old){if([v.backgroundColor isEqual:UIColor.clearColor])v.backgroundColor=old;objc_setAssociatedObject(v,&kInnerOriginal,nil,1);}
}
static void restoreLayer(CALayer *l){
 id old=objc_getAssociatedObject(l,&kLayerOriginal), applied=objc_getAssociatedObject(l,&kLayerApplied);
 if(old&&applied){
 if([l isKindOfClass:CAShapeLayer.class]){CAShapeLayer *sh=(id)l;if(sh.fillColor&&CGColorEqualToColor(sh.fillColor,[applied CGColor]))sh.fillColor=[old CGColor];}
 else if([l isKindOfClass:CAGradientLayer.class]){CAGradientLayer *gr=(id)l;if([gr.colors isEqual:applied])gr.colors=old;}
 else if(l.backgroundColor&&CGColorEqualToColor(l.backgroundColor,[applied CGColor]))l.backgroundColor=[old CGColor];
 }
 objc_setAssociatedObject(l,&kLayerOriginal,nil,1);objc_setAssociatedObject(l,&kLayerApplied,nil,1);
}
static BOOL bubbleName(NSString *n){return [n containsString:@"HCHKitUserBubbleGradientView"]||[n isEqual:@"MSGMessageBubbleView"]||[n hasSuffix:@".HCHKitBubbleView"]||[n isEqual:@"HCHKitBubbleView"]||[n hasSuffix:@"16HCHKitBubbleView"];}
static BOOL enabled(BOOL bubble){return [D() boolForKey:bubble?BG:G];}
static void cleanLayers(UIView *v,BOOL bubble){
 for(CALayer *l in [v.layer.sublayers copy]){
 if([l.delegate isKindOfClass:UIView.class]||l.hidden||l.opacity<.1||l.contents||l.frame.size.width<v.bounds.size.width*.72||l.frame.size.height<v.bounds.size.height*.65||l.frame.size.width>v.bounds.size.width+4||l.frame.size.height>v.bounds.size.height+4)continue;
 if([l isKindOfClass:CAGradientLayer.class]){
 CAGradientLayer *gr=(id)l;NSArray *colors=gr.colors;if(!colors.count||[colors isEqual:objc_getAssociatedObject(l,&kLayerApplied)])continue;
 NSMutableArray *out=[NSMutableArray new];BOOL visible=NO;
 for(id raw in colors){CGColorRef cg=(__bridge CGColorRef)raw;if(CGColorGetAlpha(cg)>.12)visible=YES;UIColor *col=[UIColor colorWithCGColor:cg];[out addObject:(__bridge id)[col colorWithAlphaComponent:CGColorGetAlpha(cg)*(bubble?.70:0)].CGColor];}
 if(!visible)continue;objc_setAssociatedObject(l,&kLayerOriginal,colors,1);objc_setAssociatedObject(l,&kLayerApplied,out,1);gr.colors=out;[touchedLayers addObject:l];[activeGlass addObject:bubble?@"bubble:gradient":@"input:gradient"];continue;
 }
 CGColorRef cg=[l isKindOfClass:CAShapeLayer.class]?((CAShapeLayer *)l).fillColor:l.backgroundColor;
 if(!cg||CGColorGetAlpha(cg)<.12)continue;
 UIColor *col=[UIColor colorWithCGColor:cg];UIColor *last=objc_getAssociatedObject(l,&kLayerApplied);if([last isEqual:col])continue;
 UIColor *newColor=[col colorWithAlphaComponent:CGColorGetAlpha(cg)*(bubble?.70:0)];
 objc_setAssociatedObject(l,&kLayerOriginal,col,1);objc_setAssociatedObject(l,&kLayerApplied,newColor,1);
 if([l isKindOfClass:CAShapeLayer.class])((CAShapeLayer *)l).fillColor=newColor.CGColor;else l.backgroundColor=newColor.CGColor;
 [touchedLayers addObject:l];[activeGlass addObject:bubble?@"bubble:fill":@"input:fill"];
 }
}
static void clearInner(UIView *root,UIView *v,NSUInteger depth){
 if(depth>6||[v isKindOfClass:UIVisualEffectView.class]||[v isKindOfClass:UILabel.class]||[v isKindOfClass:UIImageView.class]||([v isKindOfClass:UIControl.class]&&![v isKindOfClass:UITextField.class]))return;
 NSString *n=NSStringFromClass(v.class);
 BOOL field=[v isKindOfClass:UITextField.class]||[v isKindOfClass:UITextView.class];
 BOOL plain=[v class]==UIView.class||[n containsString:@"Background"]||[n containsString:@"Backdrop"]||[n containsString:@"TextViewStack"]||[n containsString:@"InputView"]||[n containsString:@"Pill"];
 CGFloat w=v.bounds.size.width,h=v.bounds.size.height;UIColor *bg=v.backgroundColor;
 if(v!=root&&(field||plain)&&w>=root.bounds.size.width*.55&&h>=12&&h<=root.bounds.size.height+4){
 if(bg&&CGColorGetAlpha(bg.CGColor)>.1){
 if(!objc_getAssociatedObject(v,&kInnerOriginal))objc_setAssociatedObject(v,&kInnerOriginal,bg,1);
 v.backgroundColor=UIColor.clearColor;[clearedViews addObject:v];[activeGlass addObject:[@"clear:" stringByAppendingString:n]];
 }
 cleanLayers(v,NO);
 }
 for(UIView *sub in [v.subviews copy])clearInner(root,sub,depth+1);
}
static void restoreClip(UIView *v){
 NSArray *state=objc_getAssociatedObject(v,&kClipState);
 if(state){v.layer.cornerRadius=[state[0] doubleValue];v.layer.masksToBounds=[state[1] boolValue];objc_setAssociatedObject(v,&kClipState,nil,1);}
}
static void removeGlass(UIView *v){
 UIVisualEffectView *fx=objc_getAssociatedObject(v,&kGlass);if(fx){[fx removeFromSuperview];objc_setAssociatedObject(v,&kGlass,nil,1);}
 UIColor *old=objc_getAssociatedObject(v,&kOriginal);
 if(old&&[v.backgroundColor isEqual:UIColor.clearColor])v.backgroundColor=old;
 objc_setAssociatedObject(v,&kOriginal,nil,1);objc_setAssociatedObject(v,&kTint,nil,1);
 for(CALayer *l in [v.layer.sublayers copy])restoreLayer(l);
 for(UIView *child in clippedBackgrounds.allObjects)if([child isDescendantOfView:v])restoreClip(child);
 for(UIView *child in surfaceViews.allObjects)if([child isDescendantOfView:v]){NSNumber *a=objc_getAssociatedObject(child,&kSurfaceAlpha);if(a)child.alpha=a.doubleValue;objc_setAssociatedObject(child,&kSurfaceAlpha,nil,1);}
}
static void note(NSString *line){if(surfaceLog.count<90)[surfaceLog addObject:line];}
static UIView *viewIvar(id owner,const char *name){
 Ivar iv=class_getInstanceVariable([owner class],name);if(!iv)return nil;
 const char *type=ivar_getTypeEncoding(iv);if(!type||type[0]!='@')return nil;
 id val=object_getIvar(owner,iv);return [val isKindOfClass:UIView.class]?val:nil;
}
static BOOL backgroundOnly(UIView *v,NSUInteger depth){
 if(depth>4||[v isKindOfClass:UIControl.class]||[v isKindOfClass:UILabel.class]||[v isKindOfClass:UITextView.class]||[v isKindOfClass:UITextField.class])return NO;
 for(UIView *sub in v.subviews)if(!backgroundOnly(sub,depth+1))return NO;return YES;
}
static void inspectInput(UIView *root){
 for(UIView *p=root;p&&p.window&&p!=p.window;p=p.superview){
 if(p.bounds.size.height>180)break;
 UIView *bg=viewIvar(p,"_textFieldBackgroundView");
 if(!bg)continue;
 note([NSString stringWithFormat:@"input ivar: %@ -> %@ %.0fx%.0f",NSStringFromClass(p.class),NSStringFromClass(bg.class),bg.bounds.size.width,bg.bounds.size.height]);
 if(bg==root||[root isDescendantOfView:bg]||!bg.superview||!backgroundOnly(bg,0)||bg.bounds.size.width<root.bounds.size.width*.65||bg.bounds.size.height>root.bounds.size.height+12)continue;
 if(!objc_getAssociatedObject(bg,&kSurfaceAlpha))objc_setAssociatedObject(bg,&kSurfaceAlpha,@(bg.alpha),1);
 if(bg.alpha!=0)bg.alpha=0;
 [surfaceViews addObject:bg];[activeGlass addObject:@"input:exactBackground"];
 }
}
static void describeTree(UIView *v,NSUInteger depth,NSUInteger *budget){
 if(!v||depth>22||!*budget||surfaceLog.count>=90)return;(*budget)--;
 if(v.hidden||v.alpha<.01||[v isKindOfClass:UIVisualEffectView.class])return;
 NSString *n=NSStringFromClass(v.class);
 BOOL interesting=[n containsString:@"Bubble"]||[n containsString:@"Composer"]||[n containsString:@"MessageBackground"]||[n containsString:@"MessageCell"]||[n containsString:@"MessageText"];
 if(interesting){
 UIColor *bg=v.backgroundColor;
 note([NSString stringWithFormat:@"%@ %.0fx%.0f r%.0f a%.2f sub%lu layer:%@",n,v.bounds.size.width,v.bounds.size.height,v.layer.cornerRadius,bg?CGColorGetAlpha(bg.CGColor):0,(unsigned long)v.subviews.count,NSStringFromClass(v.layer.class)]);
 }
 for(UIView *c in v.subviews)describeTree(c,depth+1,budget);
}
static void scanNearComposer(UIView *v){
 NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;if(now-lastScan<1.5)return;lastScan=now;
 NSUInteger budget=2200;describeTree(v.window,0,&budget);
}
// Only inspect the known conversation UI; never read text, images or message data.
static BOOL fitsBackground(UIView *root,UIView *v){
 if(!v||v==root||![v isDescendantOfView:root]||!v.superview||v.hidden)return NO;
 CGRect rect=[v convertRect:v.bounds toView:root];CGFloat w=root.bounds.size.width,h=root.bounds.size.height;
 return w>0&&h>0&&rect.size.width>=w*.72&&rect.size.height>=h*.65&&rect.size.width<=w+8&&rect.size.height<=h+8;
}
static BOOL resizableBackground(UIView *v){
 if(![v isKindOfClass:UIImageView.class])return NO;
 UIImage *im=((UIImageView *)v).image;if(!im)return NO;
 UIEdgeInsets in=im.capInsets;return in.top+in.left+in.bottom+in.right>0;
}
static void childLog(UIView *root,UIView *v,NSUInteger depth){
 if(depth>2)return;
 for(UIView *c in v.subviews){
 if([c isKindOfClass:UIVisualEffectView.class])continue;
 NSString *n=NSStringFromClass(c.class);UIColor *bg=c.backgroundColor;
 note([NSString stringWithFormat:@"%@ child%lu %@ %.0fx%.0f a%.2f stretch%d",NSStringFromClass(root.class),(unsigned long)depth,n,c.bounds.size.width,c.bounds.size.height,bg?CGColorGetAlpha(bg.CGColor):0,resizableBackground(c)]);
 if(depth<2)childLog(root,c,depth+1);
 }
}
static UIView *findSurface(UIView *root,UIView *owner,BOOL bubble,NSUInteger depth){
 if(depth>3)return nil;
 const char *keysBubble[]={"_innerRoundedBubbleImageView","_bubbleImageView","_messageBackgroundView","_backgroundImageView","_bubbleBackgroundView"};
 const char *keysInput[]={"_textFieldBackgroundView","_backgroundView","_backgroundImageView","_pillBackgroundView"};
 const char **keys=bubble?keysBubble:keysInput;NSUInteger count=bubble?5:4;
 for(NSUInteger i=0;i<count;i++){
 UIView *c=viewIvar(owner,keys[i]);
 if(fitsBackground(root,c)&&backgroundOnly(c,0))return c;
 }
 for(UIView *c in owner.subviews){
 if([c isKindOfClass:UIVisualEffectView.class]||[c isKindOfClass:UIControl.class]||[c isKindOfClass:UILabel.class]||[c isKindOfClass:UITextView.class]||[c isKindOfClass:UITextField.class])continue;
 NSString *n=NSStringFromClass(c.class);
 BOOL named=[n containsString:@"Background"]||[n containsString:@"Backdrop"]||[n containsString:@"BubbleImage"];
 // An arbitrary image is not a background: only a stretchable full-size surface qualifies.
 BOOL generated=bubble&&[n isEqual:@"MDSGeneratedImageView"]&&c.superview==root&&c.subviews.count==0;
 if(fitsBackground(root,c)&&backgroundOnly(c,0)&&(generated||resizableBackground(c)||(named&&![c isKindOfClass:UIImageView.class])))return c;
 if(![c isKindOfClass:UIImageView.class]){UIView *hit=findSurface(root,c,bubble,depth+1);if(hit)return hit;}
 }
 return nil;
}
static void fadeSurface(UIView *v,BOOL bubble){
 if(!v)return;
 NSNumber *old=objc_getAssociatedObject(v,&kSurfaceAlpha);
 if(!old){old=@(v.alpha);objc_setAssociatedObject(v,&kSurfaceAlpha,old,1);}
 CGFloat desired=old.doubleValue*(1-strength(bubble?BI:IN));
 if(fabs(v.alpha-desired)>.001)v.alpha=desired;
 [surfaceViews addObject:v];[activeGlass addObject:[(bubble?@"bubble:surface:":@"input:surface:") stringByAppendingString:NSStringFromClass(v.class)]];
}
static void fixBubbleBacking(UIView *root,UIView *surface,CGFloat radius){
 // The observed MSGMessageBubbleView has a generated rounded image and a plain backing sibling.
 // Keep the host image and all foreground content; clip only full-size background-only siblings.
 if(![NSStringFromClass(root.class) isEqual:@"MSGMessageBubbleView"]||![NSStringFromClass(surface.class) isEqual:@"MDSGeneratedImageView"])return;
 for(UIView *child in root.subviews){
 if(child==surface||[child class]!=UIView.class||child.subviews.count!=0||!fitsBackground(root,child)||!backgroundOnly(child,0))continue;
 if(!objc_getAssociatedObject(child,&kClipState))objc_setAssociatedObject(child,&kClipState,@[@(child.layer.cornerRadius),@(child.layer.masksToBounds)],1);
 [CATransaction begin];[CATransaction setDisableActions:YES];
 child.layer.cornerRadius=radius;child.layer.masksToBounds=YES;
 [CATransaction commit];
 [clippedBackgrounds addObject:child];
 fadeSurface(child,YES);
 [activeGlass addObject:@"bubble:roundedBacking"];
 }
}
static void applyGlass(UIView *v){
 NSString *name=NSStringFromClass(v.class);BOOL bubble=bubbleName(name);
 if(!enabled(bubble)){removeGlass(v);return;}
 if(v.window&&bubble)note([NSString stringWithFormat:@"bubble layout %@ %.0fx%.0f",name,v.bounds.size.width,v.bounds.size.height]);
 if(!v.window||v.hidden||v.bounds.size.width<24||v.bounds.size.height<19||v.bounds.size.height>(bubble?180:100))return;
 for(UIView *p=v.superview;p;p=p.superview)if([p isKindOfClass:UIVisualEffectView.class]||objc_getAssociatedObject(p,&kGlass))return;
 UIView *surface=findSurface(v,v,bubble,0);if(!surface)childLog(v,v,0);
 if(bubble){
 // Do not cover media, stickers or transparent containers. Only a genuine filled rounded surface qualifies.
 UIColor *bg=v.backgroundColor;BOOL filled=surface!=nil||(bg&&CGColorGetAlpha(bg.CGColor)>.1);
 for(CALayer *l in v.layer.sublayers)if(![l.delegate isKindOfClass:UIView.class]&&!l.contents&&l.frame.size.width>=v.bounds.size.width*.72&&l.frame.size.height>=v.bounds.size.height*.65&&([l isKindOfClass:CAGradientLayer.class]||([l isKindOfClass:CAShapeLayer.class]&&((CAShapeLayer *)l).fillColor)))filled=YES;
 if(!filled&&!objc_getAssociatedObject(v,&kGlass)){note([NSString stringWithFormat:@"bubble skipped: no direct fill %@",name]);return;}
 }
 Class cls=objc_getClass("UIGlassEffect");if(!cls||![(id)cls respondsToSelector:@selector(effectWithStyle:)])return;
 UIVisualEffectView *fx=objc_getAssociatedObject(v,&kGlass);
 UIColor *bg=v.backgroundColor,*old=objc_getAssociatedObject(v,&kOriginal);
 if(bg&&CGColorGetAlpha(bg.CGColor)>.1){old=bg;objc_setAssociatedObject(v,&kOriginal,bg,1);}
 UIColor *tint=bubble&&old?[old colorWithAlphaComponent:.72]:nil;
 UIColor *lastTint=objc_getAssociatedObject(v,&kTint);
 if(!fx|| (bubble&&tint&&![lastTint isEqual:tint])){
 UIVisualEffect *effect=[(id)cls effectWithStyle:1];if(!effect)return;
 if(tint&&[(id)effect respondsToSelector:@selector(setTintColor:)])[(id)effect setTintColor:tint];
 if(!fx){fx=[[UIVisualEffectView alloc]initWithEffect:effect];fx.userInteractionEnabled=NO;fx.accessibilityElementsHidden=YES;fx.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;objc_setAssociatedObject(v,&kGlass,fx,1);[v insertSubview:fx atIndex:0];[glassViews addObject:v];}
 else fx.effect=effect;
 objc_setAssociatedObject(v,&kTint,tint,1);
 }
 if(bg&&CGColorGetAlpha(bg.CGColor)>.1){
 // Preserve original color as native tint; if unsupported leave the original bubble unchanged.
 if(!bubble||!tint||[(id)fx.effect respondsToSelector:@selector(setTintColor:)])v.backgroundColor=UIColor.clearColor;
 }
 fx.frame=v.bounds;fx.layer.cornerRadius=bubble?(v.layer.cornerRadius>1?v.layer.cornerRadius:MIN(v.bounds.size.height*.5,18)):MIN(v.bounds.size.height*.5,30);
 fx.clipsToBounds=YES;
 if(surface)fadeSurface(surface,bubble);
 if(bubble)fixBubbleBacking(v,surface,fx.layer.cornerRadius);
 if(!bubble||!surface)cleanLayers(v,bubble);if(!bubble){clearInner(v,v,0);inspectInput(v);scanNearComposer(v);}
 if(v.subviews.firstObject!=fx)[v sendSubviewToBack:fx];
 [activeGlass addObject:name];
}
static void attachTemplate(UIView *v);
static BOOL viewHook(const char *name){
 Class c=objc_getClass(name);if(!c||![c isSubclassOfClass:UIView.class])return NO;
 SEL s=@selector(layoutSubviews);Method m=class_getInstanceMethod(c,s);if(!m)return NO;IMP old=method_getImplementation(m);
 BOOL ok=installIMP(c,s,imp_implementationWithBlock(^(UIView *v){((void(*)(id,SEL))old)(v,s);applyGlass(v);}),m);
 SEL move=@selector(didMoveToWindow);Method dm=class_getInstanceMethod(c,move);if(dm){IMP oldMove=method_getImplementation(dm);installIMP(c,move,imp_implementationWithBlock(^(UIView *v){((void(*)(id,SEL))oldMove)(v,move);if(v.window)[v setNeedsLayout];else removeGlass(v);}),dm);}
 return ok;
}
static void clearPrivacyCovers(void){
 for(UIView *v in privacyCovers.objectEnumerator)[v removeFromSuperview];
 [privacyCovers removeAllObjects];
}
static void showPrivacyCover(UIWindow *w){
 if(!w||w.hidden||w.windowLevel!=UIWindowLevelNormal||!w.rootViewController||[privacyCovers objectForKey:w])return;
 UIView *cover=[[UIView alloc]initWithFrame:w.bounds];cover.backgroundColor=UIColor.blackColor;cover.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;cover.accessibilityElementsHidden=YES;cover.userInteractionEnabled=NO;
 UILabel *label=[UILabel new];label.text=@"LEM • Riêng tư";label.textColor=UIColor.whiteColor;label.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];label.translatesAutoresizingMaskIntoConstraints=NO;[cover addSubview:label];
 [NSLayoutConstraint activateConstraints:@[[label.centerXAnchor constraintEqualToAnchor:cover.centerXAnchor],[label.centerYAnchor constraintEqualToAnchor:cover.centerYAnchor]]];
 [w addSubview:cover];[privacyCovers setObject:cover forKey:w];
}
static NSString *const TM=@"lem.extras.templates", *const NT=@"lem.extras.notes", *const SP=@"lem.extras.spring", *const QP=@"lem.extras.quickPrivacy";
static char kQuickGesture,kQuickCover,kQuickOwner;
static NSString *const PY=@"lem.extras.hideSuggestions";
static NSUInteger pymkHooks;
static void installPymk(void){
 const char *classes[]={"MSGPeopleYouMayKnowInboxEligibility","MSGThreadListPeopleYouMayKnow.MSGThreadListPeopleYouMayKnowController","MSGThreadListPeopleYouMayKnowController","MSGPeopleYouMayKnowInboxUnitProvider_MSGInboxUnitViewRenderer","MSGPeopleYouMayKnowUtils"};
 const char *selectors[]={"shouldShowPeopleYouMayKnow","shouldShowThreadlistEndPYMK"};
 NSMutableSet *seen=[NSMutableSet new];
 for(NSUInteger i=0;i<sizeof(classes)/sizeof(classes[0]);i++){
 Class c=objc_getClass(classes[i]);if(!c||[seen containsObject:NSStringFromClass(c)])continue;[seen addObject:NSStringFromClass(c)];
 for(NSUInteger j=0;j<sizeof(selectors)/sizeof(selectors[0]);j++){
 SEL sel=sel_registerName(selectors[j]);Method m=class_getInstanceMethod(c,sel);if(!m||method_getNumberOfArguments(m)!=2)continue;
 char type[8]={0};method_getReturnType(m,type,sizeof(type));if(type[0]!='B'&&type[0]!='c')continue;
 IMP old=method_getImplementation(m);
 if(installIMP(c,sel,imp_implementationWithBlock(^BOOL(id self){if([D() boolForKey:PY])return NO;return ((BOOL(*)(id,SEL))old)(self,sel);}),m)){pymkHooks++;[installedGlass addObject:[NSString stringWithFormat:@"suggestions:%@.%@",NSStringFromClass(c),NSStringFromSelector(sel)]];}
 }}
}
static void diagnoseChat(UIViewController *vc){
 static NSMutableSet *seen; if(!seen)seen=[NSMutableSet new];NSString *name=NSStringFromClass(vc.class);if([seen containsObject:name])return;[seen addObject:name];
 for(Class c=vc.class;c&&c!=UIViewController.class;c=class_getSuperclass(c)){
 unsigned count=0;objc_property_t *props=class_copyPropertyList(c,&count);
 for(unsigned i=0;i<count;i++){NSString *p=@(property_getName(props[i]));if([p.lowercaseString containsString:@"thread"]||[p.lowercaseString containsString:@"account"]||[p.lowercaseString containsString:@"mailbox"])note([NSString stringWithFormat:@"chat property %@.%@",NSStringFromClass(c),p]);}
 free(props);
 }
}
static UIViewController *frontController(UIWindow *w){
 UIViewController *vc=w.rootViewController;
 for(NSUInteger i=0;vc&&i<20;i++){UIViewController *next=vc.presentedViewController;
 if(!next&&[vc isKindOfClass:UINavigationController.class])next=((UINavigationController *)vc).visibleViewController;
 if(!next&&[vc isKindOfClass:UITabBarController.class])next=((UITabBarController *)vc).selectedViewController;
 if(!next||next==vc)break;vc=next;}return vc;
}
static NSArray *templates(void){return [D() arrayForKey:TM]?:@[];}
static void showTemplates(UIViewController *vc,BOOL edit){
 if(!vc||vc.presentedViewController)return;
 UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Tin nhắn mẫu" message:edit?@"Chọn để sao chép hoặc quản lý mẫu.":@"Chọn mẫu để sao chép, rồi dán và gửi khi anh muốn." preferredStyle:UIAlertControllerStyleActionSheet];
 for(NSString *item in templates()){
 if(![item isKindOfClass:NSString.class])continue;
 NSString *title=item.length>70?[[item substringToIndex:70] stringByAppendingString:@"…"]:item;
 [a addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){UIPasteboard.generalPasteboard.string=item;}]];
 }
 if(edit){
 [a addAction:[UIAlertAction actionWithTitle:@"Thêm mẫu" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){
 dispatch_async(dispatch_get_main_queue(),^{UIAlertController *b=[UIAlertController alertControllerWithTitle:@"Thêm tin nhắn mẫu" message:nil preferredStyle:UIAlertControllerStyleAlert];
 [b addTextFieldWithConfigurationHandler:^(UITextField *f){f.placeholder=@"Nội dung mẫu";}];
 [b addAction:[UIAlertAction actionWithTitle:@"Lưu" style:UIAlertActionStyleDefault handler:^(UIAlertAction *y){NSString *value=[b.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];if(!value.length||value.length>500)return;NSMutableArray *items=[templates() mutableCopy];if(items.count<20&&![items containsObject:value]){[items addObject:value];[D() setObject:items forKey:TM];}}]];
 [b addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];[vc presentViewController:b animated:YES completion:nil];});
 }]];
 [a addAction:[UIAlertAction actionWithTitle:@"Xóa tất cả mẫu" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x){dispatch_async(dispatch_get_main_queue(),^{UIAlertController *b=[UIAlertController alertControllerWithTitle:@"Xóa tất cả mẫu?" message:nil preferredStyle:UIAlertControllerStyleAlert];[b addAction:[UIAlertAction actionWithTitle:@"Xóa" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *y){[D() setObject:@[] forKey:TM];}]];[b addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];[vc presentViewController:b animated:YES completion:nil];});}]];
 }
 [a addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
 a.popoverPresentationController.sourceView=vc.view;a.popoverPresentationController.sourceRect=CGRectMake(CGRectGetMidX(vc.view.bounds),CGRectGetMidY(vc.view.bounds),1,1);[vc presentViewController:a animated:YES completion:nil];
}
static void editNote(UIViewController *vc,NSString *name){
 NSDictionary *notes=[D() dictionaryForKey:NT]?:@{};
 UIAlertController *a=[UIAlertController alertControllerWithTitle:name?:@"Ghi chú liên hệ" message:@"Sổ tay cục bộ theo tên do anh đặt, chưa liên kết ID Messenger. Không lưu dữ liệu nhạy cảm." preferredStyle:UIAlertControllerStyleAlert];
 [a addTextFieldWithConfigurationHandler:^(UITextField *f){f.placeholder=@"Tên / biệt danh";f.text=name;f.enabled=name==nil;}];
 [a addTextFieldWithConfigurationHandler:^(UITextField *f){f.placeholder=@"Ghi chú";f.text=name?notes[name]:nil;}];
 [a addAction:[UIAlertAction actionWithTitle:@"Lưu" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){NSString *k=[a.textFields[0].text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet],*v=a.textFields[1].text;if(!k.length||k.length>100||v.length>500)return;NSMutableDictionary *m=[[D() dictionaryForKey:NT] mutableCopy]?:[NSMutableDictionary new];if(m.count>=100&&!m[k])return;m[k]=v?:@"";[D() setObject:m forKey:NT];}]];
 if(name)[a addAction:[UIAlertAction actionWithTitle:@"Xóa ghi chú" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x){NSMutableDictionary *m=[[D() dictionaryForKey:NT] mutableCopy];[m removeObjectForKey:name];[D() setObject:m?:@{} forKey:NT];}]];
 [a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];[vc presentViewController:a animated:YES completion:nil];
}
static void showNotes(UIViewController *vc){
 NSDictionary *notes=[D() dictionaryForKey:NT]?:@{};
 UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Sổ ghi chú liên hệ" message:@"Chọn biệt danh để xem hoặc sửa. Chỉ lưu trên máy, không đồng bộ lên Messenger." preferredStyle:UIAlertControllerStyleActionSheet];
 for(NSString *name in [[notes allKeys] sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)]){[a addAction:[UIAlertAction actionWithTitle:name style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){dispatch_async(dispatch_get_main_queue(),^{editNote(vc,name);});}]];}
 [a addAction:[UIAlertAction actionWithTitle:@"Thêm ghi chú" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){dispatch_async(dispatch_get_main_queue(),^{editNote(vc,nil);});}]];
 [a addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
 a.popoverPresentationController.sourceView=vc.view;a.popoverPresentationController.sourceRect=CGRectMake(CGRectGetMidX(vc.view.bounds),CGRectGetMidY(vc.view.bounds),1,1);[vc presentViewController:a animated:YES completion:nil];
}
static void quickDismiss(id vc,SEL cmd,id sender){
 UIView *cover=objc_getAssociatedObject(vc,&kQuickCover);[cover removeFromSuperview];objc_setAssociatedObject(vc,&kQuickCover,nil,1);
}
static void quickTap(id owner,SEL cmd,UITapGestureRecognizer *g){
 if(g.state!=UIGestureRecognizerStateRecognized||![D() boolForKey:QP])return;
 UIViewController *vc=owner;if(!vc.isViewLoaded||!vc.view.window||vc.presentedViewController||objc_getAssociatedObject(vc,&kShield)||objc_getAssociatedObject(vc,&kQuickCover))return;
 UIView *v=[[UIView alloc]initWithFrame:vc.view.bounds];v.backgroundColor=UIColor.blackColor;v.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;v.accessibilityViewIsModal=YES;
 UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];[b setTitle:@"LEM • Chạm để hiện lại" forState:UIControlStateNormal];[b addTarget:vc action:NSSelectorFromString(@"lemQuickDismiss:") forControlEvents:UIControlEventTouchUpInside];b.translatesAutoresizingMaskIntoConstraints=NO;[v addSubview:b];[NSLayoutConstraint activateConstraints:@[[b.centerXAnchor constraintEqualToAnchor:v.centerXAnchor],[b.centerYAnchor constraintEqualToAnchor:v.centerYAnchor]]];
 [vc.view endEditing:YES];[vc.view addSubview:v];objc_setAssociatedObject(vc,&kQuickCover,v,1);
}
static void templateTap(id owner,SEL cmd,UILongPressGestureRecognizer *g){
 if(g.state!=UIGestureRecognizerStateBegan||!g.view.window)return;
 UIViewController *vc=frontController(g.view.window);showTemplates(vc,NO);
}
static void attachChatTools(UIViewController *vc){
 if(![D() boolForKey:QP]||!vc.isViewLoaded||objc_getAssociatedObject(vc,&kQuickGesture))return;
 UITapGestureRecognizer *g=[[UITapGestureRecognizer alloc]initWithTarget:vc action:NSSelectorFromString(@"lemQuickTap:")];g.numberOfTouchesRequired=3;g.numberOfTapsRequired=2;g.cancelsTouchesInView=NO;[vc.view addGestureRecognizer:g];objc_setAssociatedObject(vc,&kQuickGesture,g,1);
}
static void attachTemplate(UIView *v){
 if(![NSStringFromClass(v.class) isEqual:@"LSComposerTextViewStackView"]||objc_getAssociatedObject(v,&kQuickOwner))return;
 UILongPressGestureRecognizer *g=[[UILongPressGestureRecognizer alloc]initWithTarget:v action:NSSelectorFromString(@"lemTemplateTap:")];g.numberOfTouchesRequired=2;g.minimumPressDuration=.55;g.cancelsTouchesInView=NO;[v addGestureRecognizer:g];objc_setAssociatedObject(v,&kQuickOwner,g,1);
}
static void springComposer(UIView *v){
 if(![D() boolForKey:SP]||UIAccessibilityIsReduceMotionEnabled())return;
 for(UIView *p=v;p;p=p.superview){if(![NSStringFromClass(p.class) isEqual:@"LSComposerTextViewStackView"])continue;
 UIVisualEffectView *fx=objc_getAssociatedObject(p,&kGlass);if(!fx)return;
 [fx.layer removeAnimationForKey:@"lem.spring"];CAKeyframeAnimation *a=[CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];a.values=@[@1,@.975,@1.008,@1];a.keyTimes=@[@0,@.24,@.66,@1];a.duration=.30;[fx.layer addAnimation:a forKey:@"lem.spring"];return;}
}
static void installExtras(void){
 privacyCovers=[NSMapTable weakToStrongObjectsMapTable];
 NSNotificationCenter *nc=NSNotificationCenter.defaultCenter;
 [nc addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
 if(![D() boolForKey:PR])return;
 for(UIScene *scene in UIApplication.sharedApplication.connectedScenes){
 if(![scene isKindOfClass:UIWindowScene.class])continue;
 if(scene.activationState==UISceneActivationStateBackground||scene.activationState==UISceneActivationStateUnattached)continue;
 for(UIWindow *w in ((UIWindowScene *)scene).windows)showPrivacyCover(w);
 }
 }];
 [nc addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){clearPrivacyCovers();}];
 [nc addObserverForName:UITextViewTextDidBeginEditingNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
 if(![n.object isKindOfClass:UITextView.class])return;
 UIView *v=n.object;springComposer(v);if(![D() boolForKey:HP])return;
 for(UIView *p=v;p;p=p.superview){if([NSStringFromClass(p.class) isEqual:@"LSComposerTextViewStackView"]||[NSStringFromClass(p.class) containsString:@"HCHKitComposerTextView"]){
 UIImpactFeedbackGenerator *g=[[UIImpactFeedbackGenerator alloc]initWithStyle:UIImpactFeedbackStyleSoft];[g impactOccurred];break;}}
 }];
}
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

static BOOL exactMethod(Method m,unsigned argc,char ret,const char *args){
 if(!m||method_getNumberOfArguments(m)!=argc+2)return NO;
 char type[32]={0};method_getReturnType(m,type,sizeof(type));if(type[0]!=ret)return NO;
 for(unsigned i=0;i<argc;i++){method_getArgumentType(m,i+2,type,sizeof(type));if(type[0]!=args[i])return NO;}
 return YES;
}
static NSString *const GH=@"lem.extras.ghost.read",*const PL=@"lem.extras.perChatLocks";
static BOOL ghostReady;
static char kIndividualGesture,kIndividualIdentity;
static void installGhost(void){
 Class c=objc_getClass("MSGMessageListViewController");SEL sel=NSSelectorFromString(@"_sendReadReceiptIfNeeded");Method m=c?class_getInstanceMethod(c,sel):NULL;
 if(!m||method_getNumberOfArguments(m)!=2)return;char ret[8]={0};method_getReturnType(m,ret,sizeof(ret));if(ret[0]!='v')return;
 IMP old=method_getImplementation(m);
 ghostReady=installIMP(c,sel,imp_implementationWithBlock(^(id obj){if(![D() boolForKey:GH])((void(*)(id,SEL))old)(obj,sel);}),m);
 if(ghostReady)[installedGlass addObject:@"ghost:MSGMessageListViewController._sendReadReceiptIfNeeded"];
}
// Only accept an exact, numeric account and thread identity. Never fall back to display name.
static NSString *numericGetter(id o,NSString *key){
 NSString *value=LEMID(LEMGet(o,key));if(value)return value;
 SEL sel=NSSelectorFromString(key);if(LEMSignature(o,sel,0,'q',"")){int64_t v=LEMInt64(o,key,0);if(v>0)return [NSString stringWithFormat:@"%lld",(long long)v];}
 if(LEMSignature(o,sel,0,'Q',"")){uint64_t v=((uint64_t(*)(id,SEL))objc_msgSend)(o,sel);if(v>0)return [NSString stringWithFormat:@"%llu",(unsigned long long)v];}return nil;
}
static NSString *uniqueNumeric(id o,NSArray<NSString *> *keys){
 NSString *found=nil;
 for(NSString *key in keys){NSString *v=numericGetter(o,key);if(v&&found&&![found isEqual:v])return nil;if(v)found=v;}return found;
}
static NSInteger lockMailboxType(id o){
 SEL sel=NSSelectorFromString(@"mailboxType");return LEMSignature(o,sel,0,'i',"")?((int(*)(id,SEL))objc_msgSend)(o,sel):-1;
}
// Only the persisted threads-table key is the identity used in the saved lock list.
// The other query keys can describe an optimistic or cutover thread.
static NSString *individualIdentity(UIViewController *vc){
 @try{
 if(!vc)return nil;
 id query=LEMGet(vc,@"threadQueryKey");
 if(![query isKindOfClass:NSClassFromString(@"LSThreadQueryKey")])return nil;
 NSString *account=numericGetter(vc,@"longPressManagerViewerId");
 NSString *key=numericGetter(query,@"threadKeyOfThreadsTable");
 NSInteger box=lockMailboxType(query);
 if(!account||box<0)return nil;
 if(!key){
 // A persisted model is an alternative only when it agrees with the controller.
 id model=LEMGet(vc,@"threadModel");
 NSString *modelKey=[model isKindOfClass:NSClassFromString(@"MBQThreadModelModel")]?numericGetter(model,@"threadKey"):nil;
 NSString *controller=numericGetter(vc,@"longPressManagerThreadKey");
 if(!LEMBool(vc,@"isOptimisticThread",YES)&&modelKey&&[modelKey isEqual:controller]&&lockMailboxType(model)==box)key=modelKey;
 }
 if(!key&&!LEMBool(vc,@"isOptimisticThread",YES)){
 // Require two independent persisted signals; do not use a client PK or a display name.
 NSString *controller=numericGetter(vc,@"longPressManagerThreadKey");
 NSString *queryKey=numericGetter(query,@"threadKey");
 NSString *client=numericGetter(query,@"clientThreadPK");
 if(controller&&[controller isEqual:queryKey]&&(!client||![client isEqual:controller])){
 id model=LEMGet(vc,@"threadModel");
 if([model isKindOfClass:NSClassFromString(@"MBQThreadModelModel")]&&[numericGetter(model,@"threadKey") isEqual:controller]&&lockMailboxType(model)==box)key=controller;
 }
 }
 if(!key)return nil;
 [activeGlass addObject:@"lock:verifiedThreadKey"];
 return [NSString stringWithFormat:@"%@:%ld:%@",account,(long)box,key];
 }@catch(NSException *e){return nil;}
}
static NSArray *individualLocks(void){return [D() arrayForKey:PL]?:@[];}
static BOOL lockCandidateMatches(NSArray *locks,NSString *account,NSInteger box,id query,UIViewController *vc){
 NSMutableArray *keys=[NSMutableArray new];
 for(NSString *selector in @[@"threadKeyOfThreadsTable",@"threadKey",@"threadKeyOrClientThreadPK",@"clientThreadPK"]){
 NSString *k=numericGetter(query,selector);if(k)[keys addObject:k];
 }
 NSString *controller=numericGetter(vc,@"longPressManagerThreadKey");if(controller)[keys addObject:controller];
 for(NSString *k in keys)if([locks containsObject:[NSString stringWithFormat:@"%@:%ld:%@",account,(long)box,k]])return YES;
 return NO;
}
static NSString *lastLockDecision=@"Chưa mở chat";
static NSInteger lockDecision(NSInteger state,NSString *why){lastLockDecision=why;return state;}
static NSInteger chatLockState(UIViewController *vc){
 if([D() boolForKey:L])return lockDecision(2,@"Khóa toàn bộ đang bật");
 NSArray *locks=individualLocks();if(!locks.count)return lockDecision(0,@"Danh sách khóa trống");
 NSString *key=individualIdentity(vc);
 if(key)return [locks containsObject:key]?lockDecision(2,@"ID có trong danh sách khóa"):lockDecision(0,@"ID không nằm trong danh sách khóa");
 @try{
 NSString *account=numericGetter(vc,@"longPressManagerViewerId");
 id q=LEMGet(vc,@"threadQueryKey");
 if(account){
 NSString *prefix=[account stringByAppendingString:@":"];BOOL scoped=NO;
 for(id value in locks){if([value isKindOfClass:NSString.class]&&[value hasPrefix:prefix]){scoped=YES;break;}}
 if(!scoped)return lockDecision(0,@"Tài khoản không có khóa riêng");
 }
 if(account&&[q isKindOfClass:NSClassFromString(@"LSThreadQueryKey")]){
 NSInteger box=lockMailboxType(q);
 if(box>=0){
 NSString *scope=[NSString stringWithFormat:@"%@:%ld:",account,(long)box];BOOL mailboxHasLock=NO;
 for(id value in locks)if([value isKindOfClass:NSString.class]&&[value hasPrefix:scope]){mailboxHasLock=YES;break;}
 if(!mailboxHasLock)return lockDecision(0,@"Hộp thư không có khóa riêng");
 }
 int64_t persisted=LEMInt64(q,@"threadKeyOfThreadsTable",INT64_MIN);
 int64_t client=LEMInt64(q,@"clientThreadPK",INT64_MIN);
 id model=LEMGet(vc,@"threadModel");
 BOOL modelKnown=LEMSignature(vc,NSSelectorFromString(@"threadModel"),0,'@',"");
 if(box>=0&&persisted==0&&modelKnown&&!model&&
 (LEMBool(vc,@"isOptimisticThread",NO)||client>0)&&!lockCandidateMatches(locks,account,box,q,vc)){
 return lockDecision(0,@"Chat mới chưa có khóa bảng dữ liệu");
 }
 }
 }@catch(NSException *e){}
 return lockDecision(1,@"ID chưa rõ • chỉ mở bằng xác thực thủ công");
}
static BOOL requiresChatLock(UIViewController *vc){return chatLockState(vc)!=0;}
static char kLockPending,kLockVisit,kLockAuthed,kLockFallbackQuery;
static void changeIndividual(id owner,SEL cmd,UILongPressGestureRecognizer *g){
 if(g.state!=UIGestureRecognizerStateBegan)return;
 UIViewController *vc=owner;if(!vc.view.window||vc.presentedViewController||objc_getAssociatedObject(vc,&kShield))return;
 NSString *key=individualIdentity(vc);
 if(!key){UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Chưa xác minh được chat" message:@"Không khóa theo tên để tránh nhầm người. Gửi nhật ký tương thích trong LEM Mod." preferredStyle:UIAlertControllerStyleAlert];[a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];[vc presentViewController:a animated:YES completion:nil];return;}
 BOOL locked=[individualLocks() containsObject:key];
 UIAlertController *a=[UIAlertController alertControllerWithTitle:locked?@"Bỏ khóa cuộc chat này?":@"Khóa cuộc chat này?" message:@"Face ID cục bộ thử nghiệm, chỉ áp dụng màn hình chat. Không che thông báo hoặc thiết bị khác." preferredStyle:UIAlertControllerStyleAlert];
 __weak UIViewController *w=vc;
 [a addAction:[UIAlertAction actionWithTitle:@"Xác nhận Face ID" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){
 LAContext *ctx=[LAContext new];if(![ctx canEvaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics error:nil]||ctx.biometryType!=LABiometryTypeFaceID)return;
 [ctx evaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics localizedReason:@"Thay đổi khóa riêng cuộc trò chuyện" reply:^(BOOL ok,NSError *error){dispatch_async(dispatch_get_main_queue(),^{UIViewController *v=w;if(!ok||!v.view.window||![[individualIdentity(v) copy] isEqual:key])return;
 NSMutableArray *m=[individualLocks() mutableCopy];if(locked)[m removeObject:key];else if(![m containsObject:key])[m addObject:key];[D() setObject:m forKey:PL];[D() setBool:NO forKey:L];UIAlertController *done=[UIAlertController alertControllerWithTitle:locked?@"Đã bỏ khóa":@"Đã bật khóa chat" message:locked?@"Đã xóa khóa của chat này và tắt chế độ khóa toàn bộ.":@"Chỉ chat này được thêm vào danh sách khóa. Chế độ khóa toàn bộ đã tắt." preferredStyle:UIAlertControllerStyleAlert];[done addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];if(!v.presentedViewController)[v presentViewController:done animated:YES completion:nil];});}];
 }]];
 [a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];[vc presentViewController:a animated:YES completion:nil];
}
static void attachIndividual(UIViewController *vc){
 if(!vc.isViewLoaded||objc_getAssociatedObject(vc,&kIndividualGesture))return;
 UILongPressGestureRecognizer *g=[[UILongPressGestureRecognizer alloc]initWithTarget:vc action:NSSelectorFromString(@"lemIndividualLock:")];g.numberOfTouchesRequired=2;g.minimumPressDuration=.85;g.cancelsTouchesInView=NO;[vc.view addGestureRecognizer:g];objc_setAssociatedObject(vc,&kIndividualGesture,g,1);
}
static void resetIndividual(UIViewController *vc){
 UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Xóa các khóa riêng?" message:@"Cần xác thực Face ID. Không thay đổi khóa toàn bộ chat." preferredStyle:UIAlertControllerStyleAlert];
 [a addAction:[UIAlertAction actionWithTitle:@"Xác thực và xóa" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x){LAContext *ctx=[LAContext new];if(![ctx canEvaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics error:nil]||ctx.biometryType!=LABiometryTypeFaceID)return;[ctx evaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics localizedReason:@"Xóa các khóa chat riêng" reply:^(BOOL ok,NSError *e){if(ok)dispatch_async(dispatch_get_main_queue(),^{[D() setObject:@[] forKey:PL];});}];}]];
 [a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];[vc presentViewController:a animated:YES completion:nil];
}



static NSString *const NV=@"lem.voice34.worldVoice";
static BOOL nvReady;
static NSMutableArray<NSString *> *nvInstalled;
static NSMutableDictionary<NSString *,NSNumber *> *nvCounts;
static NSString *nvAssetState=@"Chưa có asset";


static char nvEngineKey;
static NSString *const NVStyle=@"lem.voice34.style";
extern int lem_world_voice(const float *,float *,int,int,double,double);
static NSArray<NSString *> *nvStyleNames(void){return @[@"Cao độ gốc Beta 33",@"Nữ nhẹ nhàng • DSP",@"Nữ ngọt ngào • DSP",@"Nữ trưởng thành • DSP"];}
static NSInteger nvStyle(void){NSInteger n=[D() integerForKey:NVStyle];return n>=0&&n<4?n:0;}
static NSString *nvEffectState=@"Chưa thử";
static NSString *nvRenderState=@"Chưa xuất",*nvSendState=@"Chưa gửi";
static NSString *nvContainerState=@"Chưa nhận dạng";
static NSUInteger nvRenderAttempts,nvRenderErrors;
static BOOL nvPlayReady,nvSendReady;
static NSUInteger nvRendered,nvListened,nvHandedOff,nvBlocked;
static void nvAlert(UIViewController *vc,NSString *title,NSString *msg){
 if(!vc.viewIfLoaded.window||vc.presentedViewController)return;
 UIAlertController *a=[UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
 [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
 [vc presentViewController:a animated:YES completion:nil];
}
@interface LEMVoice29State : NSObject <AVAudioPlayerDelegate>
@property(nonatomic,strong) NSURL *source,*output;
@property(nonatomic,strong) NSDictionary *fingerprint;
@property(nonatomic,strong) AVAudioPlayer *player;
@property(nonatomic,assign) BOOL rendering,heard,submitted,cancelled;
@property(nonatomic,weak) UIAlertController *progress;
@property(nonatomic,assign) NSInteger style;
@end
@implementation LEMVoice29State
- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)p successfully:(BOOL)ok{
 if(p!=self.player||self.cancelled||self.submitted)return;
 self.heard=ok;
 if(ok){nvListened++;nvEffectState=@"Đã nghe hết file giọng đã chỉnh";}
 else nvEffectState=@"Nghe thử bị gián đoạn";
}
- (void)dealloc{
 [self.player stop];
 if(self.output&&!self.submitted)[NSFileManager.defaultManager removeItemAtURL:self.output error:nil];
}
@end
static Ivar nvURLIvar(id obj){
 Class c=NSClassFromString(@"MSGVoiceClipRecordingControlsViewController");
 if(!c||![obj isKindOfClass:c])return NULL;
 Ivar iv=class_getInstanceVariable(c,"_recordingUrl");
 return iv&&strcmp(ivar_getTypeEncoding(iv),"@\"NSURL\"")==0?iv:NULL;
}
static NSURL *nvOwnRecordingURL(id obj){
 Ivar iv=nvURLIvar(obj);if(!iv)return nil;
 NSURL *url=object_getIvar(obj,iv);
 if(![url isKindOfClass:NSURL.class]||!url.isFileURL)return nil;
 NSURL *resolved=url.URLByResolvingSymlinksInPath.URLByStandardizingPath;
 NSString *home=[[NSURL fileURLWithPath:NSHomeDirectory()] URLByResolvingSymlinksInPath].path;
 if(![resolved.path hasPrefix:[home stringByAppendingString:@"/"]])return nil;
 NSNumber *regular=nil,*size=nil;
 if(![resolved getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nil]||!regular.boolValue)return nil;
 if(![resolved getResourceValue:&size forKey:NSURLFileSizeKey error:nil]||size.unsignedLongLongValue==0||size.unsignedLongLongValue>25*1024*1024)return nil;
 return resolved;
}
static NSDictionary *nvFingerprint(NSURL *url){
 if(!url)return nil;
 NSDictionary *a=[NSFileManager.defaultManager attributesOfItemAtPath:url.path error:nil];
 if(!a[NSFileSize]||!a[NSFileModificationDate])return nil;
 return @{@"size":a[NSFileSize],@"modified":a[NSFileModificationDate]};
}
static BOOL nvStopped(id obj){
 Class c=NSClassFromString(@"MSGVoiceClipRecordingControlsViewController");
 Ivar iv=c?class_getInstanceVariable(c,"_recorderController"):NULL;
 if(!iv||strcmp(ivar_getTypeEncoding(iv),"@\"MSGVoiceClipRecorderController\"")!=0)return NO;
 id recorder=object_getIvar(obj,iv);
 SEL sel=NSSelectorFromString(@"isRecording");
 return recorder&&LEMSignature(recorder,sel,0,'B',"")&&!((BOOL(*)(id,SEL))objc_msgSend)(recorder,sel);
}
static BOOL nvSame(id vc,LEMVoice29State *st){
 return st&&!st.cancelled&&nvStopped(vc)&&[nvOwnRecordingURL(vc) isEqual:st.source]&&[nvFingerprint(st.source) isEqual:st.fingerprint];
}
static void nvStop(id vc){
 LEMVoice29State *p=objc_getAssociatedObject(vc,&nvEngineKey);
 [p.player stop];p.player=nil;p.cancelled=YES;
 objc_setAssociatedObject(vc,&nvEngineKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
// Render an independent same-codec copy. Preserve source duration/sample rate/channels, leave the original intact.
static NSString *nvError(NSString *stage,NSError *err){
 return err?[NSString stringWithFormat:@"%@ (%@ %ld)",stage,err.domain,(long)err.code]:stage;
}
// Inspect only the container signature, never log a file path or any recording content.
static NSString *nvContainer(NSURL *url){
 if(!url.isFileURL)return @"unknown";
 @try{
 NSFileHandle *h=[NSFileHandle fileHandleForReadingFromURL:url error:nil];
 if(!h)return @"unknown";
 NSData *data=[h readDataOfLength:12];[h closeFile];
 if(data.length<12)return @"unknown";
 const unsigned char *p=data.bytes;
 if(!memcmp(p,"caff",4))return @"caf";
 if(!memcmp(p+4,"ftyp",4))return @"mp4";
 if(!memcmp(p,"OggS",4))return @"ogg";
 return @"unknown";
 }@catch(NSException *e){return @"unknown";}
}
// Ogg framing, RFC 3533/7845. Each packet is contained in a single page.
static void nvLE(unsigned char *p,uint64_t n,unsigned count){for(unsigned i=0;i<count;i++)p[i]=(unsigned char)(n>>(8*i));}
static BOOL nvOggPage(NSMutableData *out,const unsigned char *packet,NSUInteger length,uint32_t serial,uint32_t seq,uint64_t granule,unsigned flags){
 NSUInteger segments=length/255+1;
 if(segments>255)return NO;
 NSMutableData *page=[NSMutableData dataWithLength:27+segments+length];
 unsigned char *p=page.mutableBytes;
 memcpy(p,"OggS",4);p[5]=flags;nvLE(p+6,granule,8);nvLE(p+14,serial,4);nvLE(p+18,seq,4);p[26]=(unsigned char)segments;
 for(NSUInteger j=0;j<segments;j++)p[27+j]=(unsigned char)(j+1<segments?255:length%255);
 memcpy(p+27+segments,packet,length);
 uint32_t crc=0;
 for(NSUInteger j=0;j<page.length;j++){crc^=(uint32_t)p[j]<<24;for(int k=0;k<8;k++)crc=(crc<<1)^((crc&0x80000000u)?0x04c11db7u:0);}
 nvLE(p+22,crc,4);[out appendData:page];return YES;
}
static BOOL nvWriteOgg(AVAudioPCMBuffer *pcm,NSURL *dest,NSString *__strong *failure){
 int rate=(int)llround(pcm.format.sampleRate),channels=(int)pcm.format.channelCount;
 if((rate!=8000&&rate!=12000&&rate!=16000&&rate!=24000&&rate!=48000)||channels<1||channels>2||!pcm.floatChannelData||pcm.frameLength==0){*failure=@"PCM không phù hợp encoder Opus";return NO;}
 int rc=0;OpusEncoder *enc=opus_encoder_create(rate,channels,OPUS_APPLICATION_AUDIO,&rc);
 if(!enc||rc!=OPUS_OK){if(enc)opus_encoder_destroy(enc);*failure=@"Không mở được libopus";return NO;}
 @try{
 int lookahead=0;
 if(opus_encoder_ctl(enc,OPUS_GET_LOOKAHEAD(&lookahead))!=OPUS_OK||lookahead<0||lookahead*(48000/rate)>65535||opus_encoder_ctl(enc,OPUS_SET_BITRATE(channels==1?32000:64000))!=OPUS_OK){*failure=@"Không thiết lập được Opus";return NO;}
 uint32_t serial=arc4random(),seq=0;uint64_t scale=48000/rate;
 unsigned char head[19]={0};memcpy(head,"OpusHead",8);head[8]=1;head[9]=(unsigned char)channels;nvLE(head+10,lookahead*scale,2);nvLE(head+12,rate,4);
 unsigned char tags[24]={0};memcpy(tags,"OpusTags",8);nvLE(tags+8,8,4);memcpy(tags+12,"LEMVoice",8);
 NSMutableData *out=[NSMutableData data];
 if(!nvOggPage(out,head,sizeof(head),serial,seq++,0,2)||!nvOggPage(out,tags,sizeof(tags),serial,seq++,0,0)){*failure=@"Không tạo được header Ogg";return NO;}
 int frame=rate/50;float samples[1920];unsigned char packet[4000];
 uint64_t total=(uint64_t)pcm.frameLength+lookahead;
 NSTimeInterval deadline=NSProcessInfo.processInfo.systemUptime+10;
 for(uint64_t pos=0;pos<total;pos+=frame){
 if(NSProcessInfo.processInfo.systemUptime>deadline){*failure=@"Mã hóa Opus quá thời gian";return NO;}
 for(int i=0;i<frame;i++)for(int c=0;c<channels;c++){uint64_t at=pos+i;float v=at<pcm.frameLength?pcm.floatChannelData[c][at]:0;samples[i*channels+c]=isfinite(v)?fmaxf(-1,fminf(1,v)):0;}
 int n=opus_encode_float(enc,samples,frame,packet,sizeof(packet));
 BOOL last=pos+frame>=total;uint64_t granule=(last?total:pos+frame)*scale;
 if(n<=0||!nvOggPage(out,packet,n,serial,seq++,granule,last?4:0)){*failure=@"Mã hóa hoặc đóng gói Ogg thất bại";return NO;}
 }
 NSError *err=nil;if(![out writeToURL:dest options:NSDataWritingAtomic error:&err]){*failure=nvError(@"Ghi Ogg thất bại",err);return NO;}
 return YES;
 }@finally{opus_encoder_destroy(enc);}
}

static BOOL nvRender(NSURL *source,NSURL *dest,NSInteger style,NSString *__strong *failure,void(^stage)(NSString *)){
 @autoreleasepool{
 @try{
 stage(@"Đọc bản ghi");
 NSError *err=nil;
 AVAudioFile *file=[[AVAudioFile alloc]initForReading:source commonFormat:AVAudioPCMFormatFloat32 interleaved:NO error:&err];
 if(!file){*failure=nvError(@"Không mở được file nguồn",err);return NO;}
 AVAudioFormat *fmt=file.processingFormat;
 const AudioStreamBasicDescription *asbd=file.fileFormat.streamDescription;
 if(!asbd||!fmt||fmt.sampleRate<8000||fmt.sampleRate>48000||fmt.channelCount<1||fmt.channelCount>2||file.length<=0||file.length/fmt.sampleRate>60){
 *failure=@"Nguồn không hợp lệ hoặc quá 60 giây";return NO;}
 AudioFormatID codec=asbd->mFormatID;
 if(codec!=kAudioFormatOpus&&codec!=kAudioFormatMPEG4AAC){*failure=[NSString stringWithFormat:@"Codec nguồn chưa hỗ trợ (%08x)",(unsigned)codec];return NO;}
 NSString *container=nvContainer(source);
 if(![container isEqual:@"caf"]&&![container isEqual:@"mp4"]&&![container isEqual:@"ogg"]){*failure=[@"Chưa hỗ trợ vỏ file " stringByAppendingString:container];return NO;}
 BOOL ogg=[container isEqual:@"ogg"];
 if(ogg&&codec!=kAudioFormatOpus){*failure=@"Ogg không chứa Opus";return NO;}
 stage([NSString stringWithFormat:@"Nguồn %@ / %@",codec==kAudioFormatOpus?@"Opus":@"AAC",container]);
 AVAudioFramePosition target=file.length;
 if(target>UINT32_MAX){*failure=@"Bản ghi quá dài";return NO;}
 AVAudioPCMBuffer *input=[[AVAudioPCMBuffer alloc]initWithPCMFormat:fmt frameCapacity:(AVAudioFrameCount)target];
 err=nil;
 if(!input||![file readIntoBuffer:input error:&err]||input.frameLength==0){*failure=nvError(@"Giải mã PCM thất bại",err);return NO;}
 target=input.frameLength;file=nil;
 stage(@"Đã giải mã PCM");
 if(style>0){
 if(!ogg||fmt.channelCount!=1||fmt.sampleRate<16000||target>15*fmt.sampleRate||!input.floatChannelData){*failure=@"Preset WORLD chỉ hỗ trợ Ogg Opus mono từ 0,25 đến 15 giây; dùng preset Beta 33 cho bản dài";return NO;}
 stage(@"WORLD: phân tích cao độ và âm sắc");
 const double pitchFactors[]={1.0,1.32,1.49,1.20},formantFactors[]={1.0,1.12,1.18,1.08};
 AVAudioPCMBuffer *converted=[[AVAudioPCMBuffer alloc]initWithPCMFormat:fmt frameCapacity:(AVAudioFrameCount)target];
 if(!converted||!converted.floatChannelData||!lem_world_voice(input.floatChannelData[0],converted.floatChannelData[0],(int)target,(int)llround(fmt.sampleRate),pitchFactors[style],formantFactors[style])){*failure=@"WORLD chưa xử lý được bản này; thử preset Beta 33";return NO;}
 converted.frameLength=(AVAudioFrameCount)target;
 stage(@"Mã hóa Ogg Opus");
 if(!nvWriteOgg(converted,dest,failure))return NO;
 stage(@"Xác minh file WORLD");
 err=nil;AVAudioFile *verify=[[AVAudioFile alloc]initForReading:dest error:&err];
 const AudioStreamBasicDescription *outFmt=verify.fileFormat.streamDescription;
 if(!verify||err||!outFmt||outFmt->mFormatID!=kAudioFormatOpus||![nvContainer(dest) isEqual:@"ogg"]||verify.processingFormat.channelCount!=fmt.channelCount||fabs(verify.processingFormat.sampleRate-fmt.sampleRate)>1||fabs(verify.length/verify.processingFormat.sampleRate-target/fmt.sampleRate)>.12){*failure=nvError(@"File WORLD không đạt kiểm tra định dạng",err);return NO;}
 return YES;
 }
 AVAudioEngine *engine=[AVAudioEngine new];AVAudioPlayerNode *node=[AVAudioPlayerNode new];AVAudioUnitTimePitch *pitch=[AVAudioUnitTimePitch new];pitch.pitch=400;pitch.rate=1;
 [engine attachNode:node];[engine attachNode:pitch];
 [engine connect:node to:pitch format:fmt];[engine connect:pitch to:engine.mainMixerNode format:fmt];
 err=nil;
 if(![engine enableManualRenderingMode:AVAudioEngineManualRenderingModeOffline format:fmt maximumFrameCount:4096 error:&err]){
 *failure=nvError(@"Không mở được chế độ offline",err);return NO;}
 stage(@"Khởi động render");
 err=nil;
 if(![engine startAndReturnError:&err]){*failure=nvError(@"Không khởi động được engine",err);return NO;}
 // Use a decoded buffer, not an asynchronous compressed-file schedule.
 [node scheduleBuffer:input completionHandler:nil];[node play];
 // Ask the system encoder to preserve codec, sample rate and channel count.
 NSDictionary *settings=@{AVFormatIDKey:@(codec),AVSampleRateKey:@(fmt.sampleRate),AVNumberOfChannelsKey:@(fmt.channelCount)};
 stage([NSString stringWithFormat:@"Mở encoder %@ / %@",codec==kAudioFormatOpus?@"Opus":@"AAC",container]);err=nil;
 AVAudioFile *writer=ogg?nil:[[AVAudioFile alloc]initForWriting:dest settings:settings commonFormat:AVAudioPCMFormatFloat32 interleaved:NO error:&err];
 AVAudioPCMBuffer *rendered=ogg?[[AVAudioPCMBuffer alloc]initWithPCMFormat:fmt frameCapacity:(AVAudioFrameCount)target]:nil;
 if((ogg&&!rendered)||(!ogg&&!writer)){[node stop];[engine stop];*failure=nvError(@"Không mở được encoder cùng định dạng nguồn",err);return NO;}
 AVAudioPCMBuffer *buf=[[AVAudioPCMBuffer alloc]initWithPCMFormat:engine.manualRenderingFormat frameCapacity:engine.manualRenderingMaximumFrameCount];
 AVAudioFramePosition written=0;NSUInteger stalled=0;BOOL ok=buf!=nil;
 NSTimeInterval deadline=NSProcessInfo.processInfo.systemUptime+12;
 stage(@"Render cao độ");
 while(ok&&written<target){
 if(NSProcessInfo.processInfo.systemUptime>deadline){*failure=@"Render quá thời gian";ok=NO;break;}
 AVAudioFrameCount count=(AVAudioFrameCount)MIN((AVAudioFramePosition)buf.frameCapacity,target-written);
 err=nil;AVAudioEngineManualRenderingStatus status=[engine renderOffline:count toBuffer:buf error:&err];
 if(status==AVAudioEngineManualRenderingStatusSuccess&&buf.frameLength>0){
 if(buf.frameLength>target-written){*failure=@"Render vượt số mẫu";ok=NO;break;}
 if(ogg){if(!buf.floatChannelData||!rendered.floatChannelData){*failure=@"PCM không tương thích";ok=NO;break;}for(unsigned c=0;c<fmt.channelCount;c++)memcpy(rendered.floatChannelData[c]+written,buf.floatChannelData[c],buf.frameLength*sizeof(float));}
 else if(![writer writeFromBuffer:buf error:&err]){*failure=nvError(@"Ghi audio thất bại",err);ok=NO;break;}written+=buf.frameLength;stalled=0;
 }else if(status==AVAudioEngineManualRenderingStatusCannotDoInCurrentContext||status==AVAudioEngineManualRenderingStatusInsufficientDataFromInputNode){if(++stalled>80){*failure=[NSString stringWithFormat:@"Render không có mẫu (%ld)",(long)status];ok=NO;}}
 else {*failure=nvError([NSString stringWithFormat:@"Render lỗi (%ld)",(long)status],err);ok=NO;}
 }
 [node stop];[engine stop];writer=nil;
 if(!ok||written!=target){if(!*failure)*failure=@"Render không hoàn thành";return NO;}
 if(ogg){rendered.frameLength=(AVAudioFrameCount)written;stage(@"Mã hóa Opus và đóng gói Ogg");if(!nvWriteOgg(rendered,dest,failure))return NO;}
 stage(@"Xác minh codec, vỏ file và thời lượng");err=nil;
 AVAudioFile *verify=[[AVAudioFile alloc]initForReading:dest error:&err];
 double seconds=verify&&verify.processingFormat.sampleRate>0?verify.length/verify.processingFormat.sampleRate:0;
 const AudioStreamBasicDescription *outFmt=verify.fileFormat.streamDescription;
 if(!verify||err||!outFmt||fabs(seconds-target/fmt.sampleRate)>.12||outFmt->mFormatID!=codec||![nvContainer(dest) isEqual:container]||verify.processingFormat.channelCount!=fmt.channelCount||fabs(verify.processingFormat.sampleRate-fmt.sampleRate)>1){
 *failure=nvError(@"Không xác minh được định dạng hoặc thời lượng đầu ra",err);return NO;}
 return YES;
 }@catch(NSException *e){*failure=[NSString stringWithFormat:@"Ngoại lệ bộ xử lý (%@)",e.name];return NO;}
 }
}
static void nvPlayRendered(UIViewController *vc,LEMVoice29State *st){
 if(!nvSame(vc,st)||!st.output||st.submitted)return;
 [st.player stop];st.heard=NO;
 NSError *err=nil;st.player=[[AVAudioPlayer alloc]initWithContentsOfURL:st.output error:&err];st.player.delegate=st;
 if(err||![st.player play]){nvEffectState=@"Không phát được file đã xuất";nvAlert(vc,@"Chưa nghe được",nvEffectState);return;}
 nvEffectState=@"Đang nghe chính file sẽ thử gửi";
 __weak LEMVoice29State *w=st;
 UIAlertController *a=[UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"Nghe bản đã chỉnh • %@",nvStyleNames()[st.style]] message:@"Đây là file đã xử lý, không phải hiệu ứng phát tạm. Hãy nghe hết, sau đó bấm gửi. Khi thử, báo người nhận đây là giọng đã chỉnh." preferredStyle:UIAlertControllerStyleAlert];
 [a addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
 [a addAction:[UIAlertAction actionWithTitle:@"Dừng nghe" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){[w.player stop];w.heard=NO;}]];
 [vc presentViewController:a animated:YES completion:nil];
}
static void nvFinishRender(UIViewController *vc,LEMVoice29State *st,BOOL ok,NSString *failure){
 if(!vc||objc_getAssociatedObject(vc,&nvEngineKey)!=st||!st.rendering)return;
 st.rendering=NO;
 if(!ok||!nvSame(vc,st)||![D() boolForKey:NV]){
 nvRenderErrors++;nvRenderState=failure?:@"Bản ghi thay đổi hoặc đã hủy";nvEffectState=nvRenderState;
 UIAlertController *progress=st.progress;
 void (^report)(void)=^{nvStop(vc);nvAlert(vc,@"Không xử lý được",nvRenderState);};
 if(progress&&vc.presentedViewController==progress)[progress dismissViewControllerAnimated:YES completion:report];else report();
 return;
 }
 nvRendered++;nvRenderState=@"Đã xuất và kiểm tra audio cùng codec/vỏ file";nvEffectState=nvRenderState;
 UIAlertController *progress=st.progress;
 void (^play)(void)=^{if(objc_getAssociatedObject(vc,&nvEngineKey)==st&&nvSame(vc,st)&&!vc.presentedViewController)nvPlayRendered(vc,st);};
 if(progress&&vc.presentedViewController==progress)[progress dismissViewControllerAnimated:YES completion:play];else play();
}
static void nvPreview(id obj){
 if(!NSThread.isMainThread)return;
 UIViewController *vc=obj;if(!vc.viewIfLoaded.window||vc.presentedViewController)return;
 LEMVoice29State *st=objc_getAssociatedObject(vc,&nvEngineKey);
 if(st.submitted)return;
 if(st.rendering){nvAlert(vc,@"Đang xử lý",nvRenderState);return;}
 if(nvSame(vc,st)&&st.output&&st.style==nvStyle()){nvPlayRendered(vc,st);return;}
 nvStop(vc);
 NSURL *source=nvOwnRecordingURL(vc);NSDictionary *fp=nvFingerprint(source);
 if(!source||!fp||!nvStopped(vc)){nvRenderState=@"Bản ghi chưa dừng hoặc không xác minh được file";nvEffectState=nvRenderState;nvAlert(vc,@"Chưa thể xử lý",nvRenderState);return;}
 NSString *container=nvContainer(source);
 nvContainerState=container;
 NSString *ext=[container isEqual:@"ogg"]?@"ogg":([container isEqual:@"caf"]?@"caf":([container isEqual:@"mp4"]?@"mp4":nil));
 if(!ext){nvRenderErrors++;nvRenderState=[@"Chưa hỗ trợ vỏ file " stringByAppendingString:container];nvEffectState=nvRenderState;nvAlert(vc,@"Chưa xử lý được",nvRenderState);return;}
 st=[LEMVoice29State new];st.source=source;st.fingerprint=fp;st.rendering=YES;st.style=nvStyle();
 st.output=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"LEM-Voice33-%@.%@",NSUUID.UUID.UUIDString,ext]]];
 objc_setAssociatedObject(vc,&nvEngineKey,st,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
 nvRenderAttempts++;nvRenderState=@"Bắt đầu";nvEffectState=@"Đang xuất file";
 __weak UIViewController *w=vc;
 UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Đang đổi giọng" message:@"Bắt đầu xử lý trên máy. Sẽ tự phát khi hoàn thành." preferredStyle:UIAlertControllerStyleAlert];
 st.progress=a;
 [a addAction:[UIAlertAction actionWithTitle:@"Hủy xử lý" style:UIAlertActionStyleCancel handler:^(UIAlertAction *x){UIViewController *v=w;if(v&&objc_getAssociatedObject(v,&nvEngineKey)==st){nvRenderState=@"Người dùng hủy";nvStop(v);}}]];
 [vc presentViewController:a animated:YES completion:nil];
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
 __strong NSString *failure=nil;
 BOOL ok=nvRender(st.source,st.output,st.style,&failure,^(NSString *stage){
 dispatch_async(dispatch_get_main_queue(),^{UIViewController *v=w;if(v&&objc_getAssociatedObject(v,&nvEngineKey)==st&&st.rendering){nvRenderState=stage;st.progress.message=stage;}});
 });
 dispatch_async(dispatch_get_main_queue(),^{
 UIViewController *v=w;
 if(!v||objc_getAssociatedObject(v,&nvEngineKey)!=st||!st.rendering){[NSFileManager.defaultManager removeItemAtURL:st.output error:nil];return;}
 nvFinishRender(v,st,ok,failure);
 });
 });
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,18*NSEC_PER_SEC),dispatch_get_main_queue(),^{
 UIViewController *v=w;if(v&&objc_getAssociatedObject(v,&nvEngineKey)==st&&st.rendering)nvFinishRender(v,st,NO,[@"Quá thời gian tại: " stringByAppendingString:nvRenderState]);
 });
}
static void nvConfirmSend(id obj,SEL sel,IMP prior){
 UIViewController *vc=obj;if(!NSThread.isMainThread||!vc.viewIfLoaded.window||vc.presentedViewController)return;
 LEMVoice29State *st=objc_getAssociatedObject(vc,&nvEngineKey);
 if(st.submitted)return;
 if(!nvSame(vc,st)||st.rendering||!st.output||!st.heard||st.style!=nvStyle()||!nvURLIvar(vc)){
 nvBlocked++;nvSendState=@"Chặn gửi: chưa có file đã nghe hoặc bản ghi thay đổi";
 nvAlert(vc,@"Chưa gửi",@"Bấm Play để xuất file, nghe hết bản đã chỉnh rồi gửi lại. Không tự gửi giọng thật.");return;
 }
 UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Thử gửi voice đã chỉnh?" message:@"Sẽ đưa đúng file cùng định dạng đã nghe vào đường gửi Messenger gốc. Đây là bản thử nghiệm; chưa xác nhận người nhận nghe đúng. Chỉ thử trong chat của mình hoặc người biết đây là giọng đã chỉnh. Sóng âm giữ từ bản gốc." preferredStyle:UIAlertControllerStyleAlert];
 __weak UIViewController *w=vc;
 [a addAction:[UIAlertAction actionWithTitle:@"Gửi thử • đã báo người nhận" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){
 UIViewController *v=w;Ivar iv=nvURLIvar(v);
 if(!v.viewIfLoaded.window||![D() boolForKey:NV]||objc_getAssociatedObject(v,&nvEngineKey)!=st||!nvSame(v,st)||!st.heard||st.style!=nvStyle()||st.submitted||!iv||!nvFingerprint(st.output)){nvBlocked++;nvEffectState=@"Chặn gửi: điều kiện thay đổi";return;}
 // Binary confirmed the native send completion reads _recordingUrl, _recordingDuration and _waveformAmplitudes.
 // Leave the replacement URL in the controller for the asynchronous native send; never overwrite original bytes.
 @try{
 object_setIvar(v,iv,st.output);
 if(![object_getIvar(v,iv) isEqual:st.output]){object_setIvar(v,iv,st.source);nvBlocked++;nvEffectState=@"Không gán được URL";return;}
 st.submitted=YES;[st.player stop];nvHandedOff++;
 nvSendState=@"Đã chuyển URL audio đã chỉnh vào đường gửi • chưa xác minh đầu nhận";
 ((void(*)(id,SEL))prior)(v,sel);
 }@catch(NSException *e){nvEffectState=@"Luồng gửi gặp lỗi • không tự thử lại";if(!st.submitted)object_setIvar(v,iv,st.source);}
 }]];
 [a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];[vc presentViewController:a animated:YES completion:nil];
}
static NSString *const LEM35RecordMode=@"lem.voice35.recordMode";
static void lem35RecordingPreview(UIViewController *vc);
static void nvInstallPreview(void){
 Class c=NSClassFromString(@"MSGVoiceClipRecordingControlsViewController");
 SEL play=NSSelectorFromString(@"_HandlePlay"),send=NSSelectorFromString(@"_HandleSend");
 Method pm=c?class_getInstanceMethod(c,play):NULL,sm=c?class_getInstanceMethod(c,send):NULL;
 if(!exactMethod(pm,0,'v',"")||!exactMethod(sm,0,'v',""))return;
 IMP originalSend=method_getImplementation(sm),originalPlay=method_getImplementation(pm);
 nvSendReady=installIMP(c,send,imp_implementationWithBlock(^(id obj){if([D() boolForKey:LEM35RecordMode]){nvAlert(obj,@"Voice AI",@"Bấm Play để tạo và chia sẻ audio AI. Tắt chế độ AI để gửi voice gốc.");return;}if([D() boolForKey:NV]){nvConfirmSend(obj,send,originalSend);return;}((void(*)(id,SEL))originalSend)(obj,send);}),sm);
 if(!nvSendReady)return;
 nvPlayReady=installIMP(c,play,imp_implementationWithBlock(^(id obj){if([D() boolForKey:LEM35RecordMode]){lem35RecordingPreview(obj);return;}if([D() boolForKey:NV]){nvPreview(obj);return;}((void(*)(id,SEL))originalPlay)(obj,play);}),pm);
 SEL leave=@selector(viewWillDisappear:);Method lm=class_getInstanceMethod(c,leave);
 if(exactMethod(lm,1,'v',"B")){IMP old=method_getImplementation(lm);installIMP(c,leave,imp_implementationWithBlock(^(id obj,BOOL anim){if([obj isMovingFromParentViewController]||[obj isBeingDismissed]||[[obj navigationController] isBeingDismissed])nvStop(obj);((void(*)(id,SEL,BOOL))old)(obj,leave,anim);}),lm);}
 for(NSString *name in @[@"_HandleCancel",@"_HandleReset",@"_HandleAddRecording"]){
 SEL sel=NSSelectorFromString(name);Method m=class_getInstanceMethod(c,sel);if(!exactMethod(m,0,'v',""))continue;
 IMP old=method_getImplementation(m);installIMP(c,sel,imp_implementationWithBlock(^(id obj){nvStop(obj);((void(*)(id,SEL))old)(obj,sel);}),m);
 }
 // Delete only our stale temporary copies, not any Messenger recording.
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
 NSURL *dir=[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES];
 for(NSURL *u in [NSFileManager.defaultManager contentsOfDirectoryAtURL:dir includingPropertiesForKeys:@[NSURLContentModificationDateKey] options:0 error:nil]){
 if(!([u.lastPathComponent hasPrefix:@"LEM-Voice29-"]&&[u.pathExtension isEqual:@"m4a"])&&!([u.lastPathComponent hasPrefix:@"LEM-Voice33-"]&&[@[@"caf",@"mp4",@"ogg"] containsObject:u.pathExtension]))continue;
 NSDate *date=nil;[u getResourceValue:&date forKey:NSURLContentModificationDateKey error:nil];
 if(date&&[date timeIntervalSinceNow]<-172800)[NSFileManager.defaultManager removeItemAtURL:u error:nil];
 }
 });
}

static void nvEvent(NSString *name){
 if(![D() boolForKey:NV])return;
 void (^work)(void)=^{nvCounts[name]=@([nvCounts[name] unsignedIntegerValue]+1);};
 if(NSThread.isMainThread)work();else dispatch_async(dispatch_get_main_queue(),work);
}
static void nvObserveAsset(id info){
 if(![D() boolForKey:NV])return;
 @try{
 BOOL expected=[info isKindOfClass:NSClassFromString(@"MSGVoiceClipAssetInfo")];
 if(!expected){dispatch_async(dispatch_get_main_queue(),^{nvAssetState=@"Asset không đúng lớp dự kiến";});return;}
 id url=LEMGet(info,@"assetURL");
 BOOL local=[url isKindOfClass:NSURL.class]&&[(NSURL *)url isFileURL];
 BOOL hasWave=LEMGet(info,@"waveformData")!=nil;
 SEL d=NSSelectorFromString(@"durationSeconds");
 BOOL hasDuration=LEMSignature(info,d,0,'d',"");
 double duration=hasDuration?((double(*)(id,SEL))objc_msgSend)(info,d):0;
 // Do not read audio or log any path, identifier or message content.
 NSString *state=[NSString stringWithFormat:@"Lớp đúng: Có • File cục bộ: %@ • Sóng âm: %@ • Thời lượng hợp lệ: %@",local?@"Có":@"Không",hasWave?@"Có":@"Không",(hasDuration&&duration>0&&duration<86400)?@"Có":@"Không"];
 dispatch_async(dispatch_get_main_queue(),^{nvAssetState=state;});
 }@catch(NSException *e){dispatch_async(dispatch_get_main_queue(),^{nvAssetState=@"Getter không tương thích";});}
}
static void nvHook(NSString *className,NSString *methodName,NSString *label,BOOL takesObject,BOOL asset){
 Class c=NSClassFromString(className);SEL sel=NSSelectorFromString(methodName);
 Method m=c?class_getInstanceMethod(c,sel):NULL;
 if(!exactMethod(m,takesObject?1:0,'v',takesObject?"@":""))return;
 IMP prior=method_getImplementation(m);IMP replacement;
 if(takesObject)replacement=imp_implementationWithBlock(^(id obj,id arg){nvEvent(label);if(asset)nvObserveAsset(arg);((void(*)(id,SEL,id))prior)(obj,sel,arg);});
 else replacement=imp_implementationWithBlock(^(id obj){nvEvent(label);((void(*)(id,SEL))prior)(obj,sel);});
 if(installIMP(c,sel,replacement,m)&&method_getImplementation(class_getInstanceMethod(c,sel))==replacement){[nvInstalled addObject:label];nvCounts[label]=@0;nvReady=YES;}
}
static NSString *nativeVoiceReport(void){
 NSMutableArray *lines=[NSMutableArray arrayWithArray:@[@"LEM Beta 34 • WORLD Voice", [NSString stringWithFormat:@"Chẩn đoán: %@",[D() boolForKey:NV]?@"Bật":@"Tắt"],[NSString stringWithFormat:@"Hook cài: %lu",(unsigned long)nvInstalled.count]]];
 for(NSString *name in nvInstalled)[lines addObject:[NSString stringWithFormat:@"%@: %@",name,nvCounts[name]?:@0]];
 [lines addObject:[@"Asset: " stringByAppendingString:nvAssetState]];
 [lines addObject:[@"Kiểu giọng: " stringByAppendingString:nvStyleNames()[nvStyle()]]];
 [lines addObject:[@"Hiệu ứng: " stringByAppendingString:nvEffectState]];
 [lines addObject:[@"Xuất âm thanh: " stringByAppendingString:nvRenderState]];
 [lines addObject:[@"Vỏ file nguồn: " stringByAppendingString:nvContainerState]];
 [lines addObject:[@"Gửi: " stringByAppendingString:nvSendState]];
 [lines addObject:[NSString stringWithFormat:@"Lần xử lý: %lu • Lỗi: %lu",(unsigned long)nvRenderAttempts,(unsigned long)nvRenderErrors]];
 [lines addObject:[NSString stringWithFormat:@"Xuất audio: %lu • Nghe hết: %lu • Chuyển đường gửi: %lu • Chặn: %lu",(unsigned long)nvRendered,(unsigned long)nvListened,(unsigned long)nvHandedOff,(unsigned long)nvBlocked]];
 [lines addObject:@"Không ghi âm vào log. Chuyển đường gửi không chứng minh bên nhận đã nhận đúng."];
 return [lines componentsJoinedByString:@"\n"];
}
static void nativeVoiceInfo(UIViewController *vc){
 UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Kiểm tra luồng voice gốc" message:[nativeVoiceReport() stringByAppendingString:@"\n\nBật gửi thử voice đã chỉnh, ghi âm, dừng, bấm Play để xuất audio cùng định dạng. Nghe hết rồi gửi thử trong chat của mình hoặc người đã biết giọng được chỉnh. Kiểm tra bản đã nhận."] preferredStyle:UIAlertControllerStyleAlert];
 [a addAction:[UIAlertAction actionWithTitle:@"Sao chép chẩn đoán" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){UIPasteboard.generalPasteboard.string=nativeVoiceReport();}]];
 [a addAction:[UIAlertAction actionWithTitle:@"Đặt lại chỉ số" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x){for(NSString *k in nvInstalled)nvCounts[k]=@0;nvAssetState=@"Chưa có asset";}]];
 [a addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];[vc presentViewController:a animated:YES completion:nil];
}
static void installNativeVoice(void){
 nvInstalled=[NSMutableArray new];nvCounts=[NSMutableDictionary new];
 NSString *creation=@"MSGVoiceClipCreationViewController",*controls=@"MSGVoiceClipRecordingControlsViewController";
 nvHook(creation,@"presentRecordingControlsWithAssetInfo:",@"A • Nhận asset",YES,YES);
 nvHook(creation,@"voiceClipCreationViewDidTapPause:",@"A • Dừng",YES,NO);
 nvHook(creation,@"voiceClipCreationViewDidTapInlinePreviewPlay:",@"A • Nghe thử",YES,NO);
 nvHook(creation,@"voiceClipCreationViewDidTapSend:",@"A • Gửi",YES,NO);
 nvHook(controls,@"viewDidLoad",@"B • Mở điều khiển",NO,NO);
 nvHook(controls,@"_HandleStopRecording",@"B • Dừng",NO,NO);
 nvHook(controls,@"_HandlePlay",@"B • Nghe thử",NO,NO);
 nvHook(controls,@"_HandleSend",@"B • Gửi",NO,NO);
 nvHook(controls,@"_HandleCancel",@"B • Hủy",NO,NO);
 nvInstallPreview();
}


#import <dlfcn.h>
#include <whisper.h>
static AVAudioPlayer *lem35Player;
static BOOL lem35Busy;
static void lem35Notice(UIViewController *vc, NSString *msg){
 UIAlertController *a=[UIAlertController alertControllerWithTitle:@"ElevenLabs AI • Beta 35" message:msg preferredStyle:UIAlertControllerStyleAlert];
 [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
 [vc presentViewController:a animated:YES completion:nil];
}
@interface LEM35PreviewDelegate : NSObject <AVAudioPlayerDelegate>
@property(nonatomic,weak) UIViewController *owner;
@property(nonatomic,strong) NSURL *url;
@end
@implementation LEM35PreviewDelegate
- (void)dealloc{if(self.url)[NSFileManager.defaultManager removeItemAtURL:self.url error:nil];}
- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)p successfully:(BOOL)ok{
 UIViewController *vc=self.owner;
 if(!ok||!vc.viewIfLoaded.window||vc.presentedViewController)return;
 NSURL *url=self.url;
 UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Đã nghe hết audio AI" message:@"Chia sẻ file tổng hợp đã nghe. Chọn người nhận trong giao diện iOS." preferredStyle:UIAlertControllerStyleAlert];
 [a addAction:[UIAlertAction actionWithTitle:@"Chia sẻ audio AI" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){
 UIActivityViewController *sheet=[[UIActivityViewController alloc] initWithActivityItems:@[url,@"Đây là giọng nói tổng hợp AI."] applicationActivities:nil];
 sheet.popoverPresentationController.sourceView=vc.view;
 sheet.popoverPresentationController.sourceRect=CGRectMake(CGRectGetMidX(vc.view.bounds),CGRectGetMidY(vc.view.bounds),1,1);
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,450*NSEC_PER_MSEC),dispatch_get_main_queue(),^{if(vc.viewIfLoaded.window&&!vc.presentedViewController)[vc presentViewController:sheet animated:YES completion:nil];});
 }]];
 [a addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
 [vc presentViewController:a animated:YES completion:nil];
}
@end
static LEM35PreviewDelegate *lem35Delegate;
// Only stock female voices supplied by ElevenLabs; no voice cloning.
static NSString *lem35ElevenKey;
static NSString *lem35VoiceID;
static NSString *lem35VoiceName;
static NSURLSession *lem35Session(void){
 NSURLSessionConfiguration *c=[NSURLSessionConfiguration ephemeralSessionConfiguration];
 c.timeoutIntervalForRequest=45;c.timeoutIntervalForResource=90;c.URLCache=nil;c.HTTPCookieStorage=nil;
 return [NSURLSession sessionWithConfiguration:c];
}
static void lem35Render(UIViewController *vc, NSInteger region, NSString *text){
 if(lem35Busy)return;
 if(!text.length||[text lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>1200){lem35Notice(vc,@"Nhập nội dung từ 1 đến 1200 byte.");return;}
 if(!lem35ElevenKey.length||!lem35VoiceID.length){lem35Notice(vc,@"Vào menu ElevenLabs để nhập API Key và chọn giọng nữ trước.");return;}
 NSString *voice=[lem35VoiceID copy];NSString *key=[lem35ElevenKey copy];
 if([voice rangeOfCharacterFromSet:NSCharacterSet.alphanumericCharacterSet.invertedSet].location!=NSNotFound){lem35Notice(vc,@"Voice ID không hợp lệ.");return;}
 UIAlertController *confirm=[UIAlertController alertControllerWithTitle:@"Tạo audio AI online?" message:@"Văn bản đã duyệt sẽ được gửi tới ElevenLabs qua Internet và có thể trừ credits. Bản ghi âm gốc không được tải lên." preferredStyle:UIAlertControllerStyleAlert];
 [confirm addAction:[UIAlertAction actionWithTitle:@"Đồng ý tạo giọng AI" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){
 if(lem35Busy)return;lem35Busy=YES;
 NSString *endpoint=[NSString stringWithFormat:@"https://api.elevenlabs.io/v1/text-to-speech/%@?output_format=mp3_44100_128",voice];
 NSMutableURLRequest *req=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:endpoint]];
 req.HTTPMethod=@"POST";[req setValue:key forHTTPHeaderField:@"xi-api-key"];[req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];[req setValue:@"audio/mpeg" forHTTPHeaderField:@"Accept"];
 req.HTTPBody=[NSJSONSerialization dataWithJSONObject:@{@"text":[@"Giọng AI. " stringByAppendingString:text],@"model_id":@"eleven_flash_v2_5",@"language_code":@"vi"} options:0 error:nil];
 NSURLSession *session=lem35Session();
 [[session dataTaskWithRequest:req completionHandler:^(NSData *audio,NSURLResponse *response,NSError *error){
 NSInteger status=[(NSHTTPURLResponse *)response statusCode];[session finishTasksAndInvalidate];
 dispatch_async(dispatch_get_main_queue(),^{
 lem35Busy=NO;if(!vc.viewIfLoaded.window||vc.presentedViewController)return;
 if(error||status!=200||!audio.length||audio.length>16000000){lem35Notice(vc,[NSString stringWithFormat:@"ElevenLabs lỗi HTTP %ld. Kiểm tra mạng, API Key và credits.",(long)status]);return;}
 NSError *err=nil;lem35Player=[[AVAudioPlayer alloc] initWithData:audio error:&err];
 if(!lem35Player||lem35Player.duration>120){lem35Notice(vc,@"Audio trả về không hợp lệ.");return;}
 NSURL *url=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"LEM-AI-%@.mp3",NSUUID.UUID.UUIDString]]];
 if(![audio writeToURL:url atomically:YES]){lem35Notice(vc,@"Không lưu được audio AI.");return;}
 LEM35PreviewDelegate *d=[LEM35PreviewDelegate new];d.owner=vc;d.url=url;lem35Delegate=d;lem35Player.delegate=d;
 if(![lem35Player play])lem35Notice(vc,@"Không phát được bản nghe thử.");
 });
 }] resume];
 }]];
 [confirm addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,450*NSEC_PER_MSEC),dispatch_get_main_queue(),^{if(vc.viewIfLoaded.window&&!vc.presentedViewController)[vc presentViewController:confirm animated:YES completion:nil];});
}
static BOOL lem35ASRBusy;
static BOOL lem35Current(UIViewController *vc,NSURL *source,NSDictionary *fp){
 return vc.viewIfLoaded.window&&nvStopped(vc)&&[nvOwnRecordingURL(vc) isEqual:source]&&[nvFingerprint(source) isEqual:fp];
}
static void lem35Review(UIViewController *vc,NSURL *source,NSDictionary *fp,NSString *transcript,NSString *note){
 if(!lem35Current(vc,source,fp)||vc.presentedViewController)return;
 UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Duyệt lời ghi âm • ElevenLabs" message:note preferredStyle:UIAlertControllerStyleAlert];
 [a addTextFieldWithConfigurationHandler:^(UITextField *f){f.text=transcript?:@"";f.placeholder=@"Kiểm tra hoặc nhập lời tiếng Việt";}];
 [a addAction:[UIAlertAction actionWithTitle:lem35VoiceName?[NSString stringWithFormat:@"Tạo giọng %@",lem35VoiceName]:@"Tạo giọng AI" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){if(lem35Current(vc,source,fp))lem35Render(vc,0,[a.textFields.firstObject.text copy]);}]];
 [a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
 [vc presentViewController:a animated:YES completion:nil];
}
// Decode the user's own stopped recording locally, then transcribe with a multilingual model.
static NSString *lem35Whisper(NSURL *source,NSString *__strong *failure){
 NSString *model=[NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"Frameworks/LEMWhisper/ggml-base-q5_1.bin"];
 if(![NSFileManager.defaultManager isReadableFileAtPath:model])model=[NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"Frameworks/LEMNeural35/ggml-base-q5_1.bin"];
 if(![NSFileManager.defaultManager isReadableFileAtPath:model]){*failure=@"Thiếu model ggml-base-q5_1.bin trong Frameworks/LEMWhisper.";return nil;}
 NSError *err=nil;
 AVAudioFile *file=[[AVAudioFile alloc] initForReading:source commonFormat:AVAudioPCMFormatFloat32 interleaved:NO error:&err];
 AVAudioFormat *fmt=file.processingFormat;
 if(!file||!fmt||fmt.sampleRate<8000||fmt.sampleRate>96000||fmt.channelCount<1||fmt.channelCount>2||file.length<=0||file.length/fmt.sampleRate>60){*failure=@"Không đọc được bản ghi hoặc dài quá 60 giây.";return nil;}
 AVAudioPCMBuffer *pcm=[[AVAudioPCMBuffer alloc] initWithPCMFormat:fmt frameCapacity:(AVAudioFrameCount)file.length];
 if(!pcm||![file readIntoBuffer:pcm error:&err]||!pcm.floatChannelData||!pcm.frameLength){*failure=@"Giải mã âm thanh thất bại.";return nil;}
 // Mix channels and resample to 16 kHz mono using AVAudioConverter (anti-aliasing).
 AVAudioFormat *monoFmt=[[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatFloat32 sampleRate:fmt.sampleRate channels:1 interleaved:NO];
 AVAudioPCMBuffer *mono=[[AVAudioPCMBuffer alloc] initWithPCMFormat:monoFmt frameCapacity:pcm.frameLength];
 if(!mono||!mono.floatChannelData){*failure=@"Thiếu bộ nhớ PCM.";return nil;}
 mono.frameLength=pcm.frameLength;
 for(AVAudioFrameCount i=0;i<pcm.frameLength;i++){float x=0;for(AVAudioChannelCount c=0;c<fmt.channelCount;c++)x+=pcm.floatChannelData[c][i];mono.floatChannelData[0][i]=isfinite(x)?fmaxf(-1,fminf(1,x/fmt.channelCount)):0;}
 AVAudioFormat *outFmt=[[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatFloat32 sampleRate:16000 channels:1 interleaved:NO];
 AVAudioPCMBuffer *out=[[AVAudioPCMBuffer alloc] initWithPCMFormat:outFmt frameCapacity:(AVAudioFrameCount)ceil(mono.frameLength*16000.0/fmt.sampleRate)+1024];
 AVAudioConverter *conv=[[AVAudioConverter alloc] initFromFormat:monoFmt toFormat:outFmt];
 if(!conv||!out){*failure=@"Không tạo được bộ chuyển mẫu.";return nil;}
 __block BOOL fed=NO;
 AVAudioConverterOutputStatus status=[conv convertToBuffer:out error:&err withInputFromBlock:^AVAudioBuffer *(AVAudioPacketCount n,AVAudioConverterInputStatus *st){if(fed){*st=AVAudioConverterInputStatus_EndOfStream;return nil;}fed=YES;*st=AVAudioConverterInputStatus_HaveData;return mono;}];
 if(status==AVAudioConverterOutputStatus_Error||!out.floatChannelData||out.frameLength<3200){*failure=@"Không chuyển được âm thanh 16 kHz hoặc bản ghi quá ngắn.";return nil;}
 struct whisper_context_params cp=whisper_context_default_params();cp.use_gpu=false;
 struct whisper_context *ctx=whisper_init_from_file_with_params(model.fileSystemRepresentation,cp);
 if(!ctx){*failure=@"Không nạp được model Whisper.";return nil;}
 NSMutableString *result=[NSMutableString string];
 struct whisper_full_params p=whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
 p.language="vi";p.translate=false;p.n_threads=4;p.no_context=true;p.print_progress=false;p.print_realtime=false;p.print_timestamps=false;p.print_special=false;
 int rc=whisper_full(ctx,p,out.floatChannelData[0],(int)out.frameLength);
 if(rc==0){for(int i=0;i<whisper_full_n_segments(ctx);i++){const char *t=whisper_full_get_segment_text(ctx,i);if(t){NSString *v=[NSString stringWithUTF8String:t];if(v)[result appendString:v];}}}
 whisper_free(ctx);
 if(rc){*failure=[NSString stringWithFormat:@"Whisper lỗi %d.",rc];return nil;}
 NSString *trim=[result stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
 if(!trim.length)*failure=@"Whisper không tìm thấy lời nói.";
 return trim.length?trim:nil;
}
static void lem35RecordingPreview(UIViewController *vc){
 if(!NSThread.isMainThread||!vc.viewIfLoaded.window||vc.presentedViewController||lem35Busy||lem35ASRBusy)return;
 NSURL *source=nvOwnRecordingURL(vc);NSDictionary *fp=nvFingerprint(source);
 if(!source||!fp||!nvStopped(vc)){nvAlert(vc,@"Voice AI",@"Dừng ghi âm trước khi chọn giọng.");return;}
 lem35ASRBusy=YES;
 UIAlertController *progress=[UIAlertController alertControllerWithTitle:@"Whisper Offline" message:@"Đang nhận dạng tiếng Việt trên iPhone…" preferredStyle:UIAlertControllerStyleAlert];
 __block BOOL cancelled=NO;
 [progress addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a){cancelled=YES;}]];
 [vc presentViewController:progress animated:YES completion:^{
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
 NSString *failure=nil;NSString *t=nil;
 @autoreleasepool{@try{t=lem35Whisper(source,&failure);}@catch(NSException *ex){failure=@"Không xử lý được bản ghi.";}}
 dispatch_async(dispatch_get_main_queue(),^{
 lem35ASRBusy=NO;
 if(cancelled||![D() boolForKey:LEM35RecordMode]||!lem35Current(vc,source,fp)){if(vc.presentedViewController==progress)[progress dismissViewControllerAnimated:YES completion:nil];return;}
 void (^show)(void)=^{lem35Review(vc,source,fp,t,t.length?@"Whisper offline đã nhận dạng. Kiểm tra nội dung rồi chọn giọng.":failure?:@"Không nhận dạng được.");};
 if(vc.presentedViewController==progress)[progress dismissViewControllerAnimated:YES completion:show];else if(!vc.presentedViewController)show();
 });
 });
 }];
}
@interface LEMVoiceStudio : UITableViewController <UITextFieldDelegate>
@property(nonatomic,strong) UITextField *keyField;
@property(nonatomic,strong) UITextField *previewField;
@property(nonatomic,strong) NSArray<NSDictionary *> *voices;
@property(nonatomic,copy) NSString *statusText;
@property(nonatomic,assign) BOOL loading;
@property(nonatomic,assign) NSUInteger requestVersion;
@end
@implementation LEMVoiceStudio
- (void)viewDidLoad{
 [super viewDidLoad];self.title=@"LEM Voice Studio";self.tableView.backgroundColor=UIColor.systemGroupedBackgroundColor;
 self.voices=@[];self.statusText=lem35ElevenKey.length?@"Đã có khóa trong phiên • tải danh sách giọng":@"Nhập API Key để kết nối";
 self.keyField=[[UITextField alloc]init];self.keyField.placeholder=@"API Key ElevenLabs";self.keyField.secureTextEntry=YES;self.keyField.text=lem35ElevenKey;self.keyField.autocorrectionType=UITextAutocorrectionTypeNo;self.keyField.autocapitalizationType=UITextAutocapitalizationTypeNone;self.keyField.clearButtonMode=UITextFieldViewModeWhileEditing;self.keyField.delegate=self;
 self.previewField=[[UITextField alloc]init];self.previewField.placeholder=@"Nhập câu tiếng Việt nghe thử";self.previewField.text=@"Chào bạn, hôm nay bạn thế nào?";self.previewField.delegate=self;
}
- (BOOL)textFieldShouldReturn:(UITextField *)field{[field resignFirstResponder];return YES;}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{return 4;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{return s==0?1:s==1?3:s==2?MAX((NSUInteger)1,self.voices.count):2;}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{return @[@"WHISPER × ELEVENLABS",@"KẾT NỐI API",@"CHỌN GIỌNG NỮ",@"NGHE THỬ"][s];}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s{return s==0?@"Nhận dạng offline. Chỉ văn bản đã duyệt được gửi đến ElevenLabs.":s==1?self.statusText:s==2?@"Giọng mặc định của ElevenLabs. Chạm một giọng để chọn.":@"Tạo audio tổng hợp có thông báo AI. Có thể sử dụng credits.";}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];c.textLabel.numberOfLines=0;c.detailTextLabel.numberOfLines=0;c.tintColor=UIColor.systemBlueColor;
 if(p.section==0){c.textLabel.text=@"Kích hoạt AI trong ghi âm";c.detailTextLabel.text=@"Whisper offline • ElevenLabs online";c.imageView.image=[UIImage systemImageNamed:@"waveform"];UISwitch *sw=[UISwitch new];sw.on=[D() boolForKey:LEM35RecordMode];[sw addTarget:self action:@selector(toggleAI:) forControlEvents:UIControlEventValueChanged];c.accessoryView=sw;c.selectionStyle=UITableViewCellSelectionStyleNone;}
 else if((p.section==1&&p.row==0)||(p.section==3&&p.row==0)){UITextField *f=p.section==1?self.keyField:self.previewField;[f removeFromSuperview];f.translatesAutoresizingMaskIntoConstraints=NO;[c.contentView addSubview:f];[NSLayoutConstraint activateConstraints:@[[f.leadingAnchor constraintEqualToAnchor:c.contentView.leadingAnchor constant:16],[f.trailingAnchor constraintEqualToAnchor:c.contentView.trailingAnchor constant:-16],[f.topAnchor constraintEqualToAnchor:c.contentView.topAnchor constant:12],[f.bottomAnchor constraintEqualToAnchor:c.contentView.bottomAnchor constant:-12]]];c.selectionStyle=UITableViewCellSelectionStyleNone;}
 else if(p.section==1){c.textLabel.text=p.row==1?(self.loading?@"Đang kết nối…":@"Lưu khóa & tải giọng nữ"):@"Xóa API Key";c.textLabel.textColor=p.row==1?UIColor.systemBlueColor:UIColor.systemRedColor;c.imageView.image=[UIImage systemImageNamed:p.row==1?@"arrow.clockwise":@"trash"];}
 else if(p.section==2){if(!self.voices.count){c.textLabel.text=self.loading?@"Đang tải danh sách…":(lem35VoiceName?:@"Chưa có danh sách giọng");c.detailTextLabel.text=@"Dùng nút kết nối phía trên";c.selectionStyle=UITableViewCellSelectionStyleNone;}else{NSDictionary *v=self.voices[p.row];c.textLabel.text=v[@"name"];NSDictionary *labels=[v[@"labels"] isKindOfClass:NSDictionary.class]?v[@"labels"]:@{};c.detailTextLabel.text=[labels[@"accent"] isKindOfClass:NSString.class]?labels[@"accent"]:@"Giọng nữ mặc định";c.imageView.image=[UIImage systemImageNamed:@"person.wave.2"];c.accessoryType=[lem35VoiceID isEqual:v[@"voice_id"]]?UITableViewCellAccessoryCheckmark:UITableViewCellAccessoryNone;}}
 else {c.textLabel.text=@"Nghe thử giọng AI";c.detailTextLabel.text=lem35VoiceName?:@"Chưa chọn giọng";c.textLabel.textColor=UIColor.systemBlueColor;c.imageView.image=[UIImage systemImageNamed:@"play.circle"];}
 return c;
}
- (void)toggleAI:(UISwitch *)sw{[D() setBool:sw.on forKey:LEM35RecordMode];}
- (void)loadVoices{
 if(self.loading)return;[self.view endEditing:YES];NSString *key=[self.keyField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
 if(!key.length){self.statusText=@"Chưa nhập API Key.";[self.tableView reloadData];return;}
 if(![key isEqual:lem35ElevenKey]){lem35VoiceID=nil;lem35VoiceName=nil;self.voices=@[];}
 lem35ElevenKey=[key copy];self.loading=YES;self.statusText=@"Đang kiểm tra kết nối ElevenLabs…";NSUInteger version=++self.requestVersion;[self.tableView reloadData];
 NSMutableURLRequest *r=[NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://api.elevenlabs.io/v2/voices?page_size=100&voice_type=default&gender=female"]];
 [r setValue:key forHTTPHeaderField:@"xi-api-key"];NSURLSession *session=lem35Session();
 [[session dataTaskWithRequest:r completionHandler:^(NSData *data,NSURLResponse *response,NSError *error){
 NSInteger status=[(NSHTTPURLResponse *)response statusCode];id json=data?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
 NSArray *voices=[json isKindOfClass:NSDictionary.class]&&[json[@"voices"] isKindOfClass:NSArray.class]?json[@"voices"]:@[];
 NSMutableArray *allowed=[NSMutableArray array];
 for(id v in voices){if(![v isKindOfClass:NSDictionary.class])continue;NSDictionary *labels=[v[@"labels"] isKindOfClass:NSDictionary.class]?v[@"labels"]:@{};NSString *gender=[labels[@"gender"] isKindOfClass:NSString.class]?[labels[@"gender"] lowercaseString]:nil;
 if([v[@"category"] isEqual:@"premade"]&&[gender isEqual:@"female"]&&[v[@"name"] isKindOfClass:NSString.class]&&[v[@"voice_id"] isKindOfClass:NSString.class])[allowed addObject:v];}
 [session finishTasksAndInvalidate];
 dispatch_async(dispatch_get_main_queue(),^{if(self.requestVersion!=version)return;self.loading=NO;self.voices=allowed;
 if(error)self.statusText=[NSString stringWithFormat:@"Lỗi kết nối (%ld). Kiểm tra Internet.",(long)error.code];
 else if(status==401||status==403)self.statusText=[NSString stringWithFormat:@"HTTP %ld • kiểm tra API Key và quyền Voices Read.",(long)status];
 else if(status!=200)self.statusText=[NSString stringWithFormat:@"ElevenLabs HTTP %ld.",(long)status];
 else self.statusText=allowed.count?[NSString stringWithFormat:@"Kết nối thành công • %lu giọng nữ. Khóa giữ trong RAM.",(unsigned long)allowed.count]:@"Kết nối thành công nhưng chưa có giọng nữ mặc định phù hợp.";
 [self.tableView reloadData];});
 }] resume];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];[self.view endEditing:YES];
 if(p.section==1&&p.row==1){[self loadVoices];return;}
 if(p.section==1&&p.row==2){self.requestVersion++;self.loading=NO;lem35ElevenKey=nil;lem35VoiceID=nil;lem35VoiceName=nil;self.keyField.text=@"";self.voices=@[];self.statusText=@"Đã xóa khóa.";[t reloadData];return;}
 if(p.section==2&&p.row<self.voices.count){NSDictionary *v=self.voices[p.row];lem35VoiceID=[v[@"voice_id"] copy];lem35VoiceName=[v[@"name"] copy];[t reloadData];return;}
 if(p.section==3&&p.row==1){lem35Render(self,0,[self.previewField.text copy]);return;}
}
@end
static void lem35Menu(UIViewController *vc){
 LEMVoiceStudio *studio=[[LEMVoiceStudio alloc]initWithStyle:UITableViewStyleInsetGrouped];
 if(vc.navigationController)[vc.navigationController pushViewController:studio animated:YES];
 else [vc presentViewController:[[UINavigationController alloc]initWithRootViewController:studio] animated:YES completion:nil];
}

// Hide only the Instant photo tab, never the general camera or media composer.
static NSString *const LEMHideInstant=@"lem.extras.hideInstant";
static char kInstantHidden;
static BOOL lemInstantTab(UIView *v){
 NSString *identifier=v.accessibilityIdentifier.lowercaseString;
 NSString *label=[v.accessibilityLabel stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
 return [@[@"tabbar-instant",@"tabbar-instants",@"tabbar-instant-camera",@"tabbar-instant-photo",@"tabbar-instant-photos"] containsObject:identifier?:@""]||
 ([identifier hasPrefix:@"tabbar-"]&&[@[@"tức thì",@"ảnh tức thì",@"instant",@"instants",@"instant photos"] containsObject:label?:@""]);
}
static void lemHideInstantLayout(UIView *bar){
 NSMutableArray<UIView *> *visible=[NSMutableArray new];UIView *selected=nil,*pill=nil;NSUInteger hidden=0;
 for(UIView *sub in bar.subviews){
 NSString *identifier=sub.accessibilityIdentifier;
 if(![identifier hasPrefix:@"tabbar-"]){if(sub.bounds.size.width>0&&sub.bounds.size.width<bar.bounds.size.width*.6&&!CGSizeEqualToSize(sub.bounds.size,bar.bounds.size))pill=sub;continue;}
 if(identifier.length<96&&surfaceLog.count<100)[surfaceLog addObject:[@"tab: " stringByAppendingString:identifier]];
 if(lemInstantTab(sub)){
 if([D() boolForKey:LEMHideInstant]){sub.hidden=YES;sub.userInteractionEnabled=NO;objc_setAssociatedObject(sub,&kInstantHidden,@YES,1);hidden++;if(surfaceLog.count<100)[surfaceLog addObject:@"Instant: hidden"];continue;}
 if(objc_getAssociatedObject(sub,&kInstantHidden)){sub.hidden=NO;sub.userInteractionEnabled=YES;objc_setAssociatedObject(sub,&kInstantHidden,nil,1);}
 }
 if(!sub.hidden){[visible addObject:sub];if([sub isKindOfClass:UIControl.class]&&((UIControl *)sub).selected)selected=sub;}
 }
 if(!hidden||!visible.count)return;
 [visible sortUsingComparator:^NSComparisonResult(UIView *a,UIView *b){return a.frame.origin.x<b.frame.origin.x?NSOrderedAscending:(a.frame.origin.x>b.frame.origin.x?NSOrderedDescending:NSOrderedSame);}];
 CGFloat width=bar.bounds.size.width;
 for(NSUInteger i=0;i<visible.count;i++){UIView *button=visible[i];CGRect f=button.frame;f.origin.x=width*(i+.5)/visible.count-f.size.width/2;button.frame=f;}
 if(pill&&selected){CGPoint center=pill.center;center.x=selected.center.x;pill.center=center;}
}
static void installInstantTab(void){
 Class c=objc_getClass("_TtC15MDSModernTabBar15MDSModernTabBar");SEL sel=@selector(layoutSubviews);Method m=c?class_getInstanceMethod(c,sel):NULL;
 if(!exactMethod(m,0,'v',""))return;
 IMP old=method_getImplementation(m);
 if(installIMP(c,sel,imp_implementationWithBlock(^(UIView *bar){((void(*)(id,SEL))old)(bar,sel);lemHideInstantLayout(bar);}),m))[installedGlass addObject:@"instant:tabbar"];
}

@interface LEMModController : UITableViewController
@end
@implementation LEMModController
- (void)viewDidLoad{[super viewDidLoad];self.title=@"LEM Mod";self.tableView.allowsSelection=YES;self.tableView.backgroundColor=UIColor.systemGroupedBackgroundColor;}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView{return 4;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{return s==0?6:s==1?5:s==2?7:2;}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{return s==0?@"GIAO DIỆN":s==1?@"BẢO MẬT":s==2?@"CÔNG CỤ CHAT":@"CHẨN ĐOÁN";}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s{return s==0?@"Nền Beta 10. Chỉ áp kính trong cuộc chat, không chỉnh tìm kiếm. Mức trong suốt giảm nền gốc, không đổi màu chủ đề.":s==1?@"Giữ hai ngón trên màn hình chat để bật/tắt khóa riêng khi xác minh được ID. Ghost chỉ hạn chế một đường gửi trạng thái đã đọc.":s==2?@"Thử xuất và gửi Opus qua đường voice gốc. Chưa xác minh đầu nhận.":@"Chỉ ghi tên lớp giao diện, không ghi nội dung tin nhắn.";}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
 if(p.section==3&&p.row==1){c.textLabel.text=@"Sao chép chẩn đoán kính";c.detailTextLabel.text=[NSString stringWithFormat:@"%lu lớp đã hiển thị",(unsigned long)activeGlass.count];c.imageView.image=[UIImage systemImageNamed:@"doc.on.doc"];c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;}
 if(p.section==0&&p.row==4){c.textLabel.text=@"Khôi phục mức Beta 10";c.imageView.image=[UIImage systemImageNamed:@"arrow.counterclockwise"];c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;}
 if(p.section==1&&p.row==3){c.textLabel.text=@"Ghost • hạn chế đã xem";c.detailTextLabel.text=ghostReady?@"Thử nghiệm · không bảo đảm ẩn mọi trạng thái":@"Chưa tương thích";c.imageView.image=[UIImage systemImageNamed:@"eye.slash"];UISwitch *sw=[UISwitch new];sw.on=[D() boolForKey:GH];sw.enabled=ghostReady;sw.tag=8;[sw addTarget:self action:@selector(change:) forControlEvents:UIControlEventValueChanged];c.accessoryView=sw;c.selectionStyle=UITableViewCellSelectionStyleNone;return c;}
 if(p.section==1&&p.row==4){c.textLabel.text=@"Face ID từng chat";c.detailTextLabel.text=[NSString stringWithFormat:@"%lu khóa · giữ 2 ngón trong chat",(unsigned long)individualLocks().count];c.imageView.image=[UIImage systemImageNamed:@"faceid"];c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;}
 if(p.section==2&&p.row==6){c.textLabel.text=@"Ẩn ảnh tức thì";c.detailTextLabel.text=@"Chỉ tab Instant · mở lại Messenger";UISwitch *sw=[UISwitch new];sw.on=[D() boolForKey:LEMHideInstant];sw.tag=35;[sw addTarget:self action:@selector(change:) forControlEvents:UIControlEventValueChanged];c.accessoryView=sw;c.selectionStyle=UITableViewCellSelectionStyleNone;return c;}
 if(p.section==2&&p.row==5){c.textLabel.text=@"LEM Voice Studio";c.detailTextLabel.text=@"Whisper offline · ElevenLabs online";c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;}
 if(p.section==2&&p.row==2){c.textLabel.text=@"Gửi thử voice đã chỉnh";c.detailTextLabel.text=nvStyleNames()[nvStyle()];c.imageView.image=[UIImage systemImageNamed:@"waveform"];UISwitch *sw=[UISwitch new];sw.on=[D() boolForKey:NV];sw.enabled=nvPlayReady&&nvSendReady;sw.tag=26;[sw addTarget:self action:@selector(change:) forControlEvents:UIControlEventValueChanged];c.accessoryView=sw;c.selectionStyle=UITableViewCellSelectionStyleNone;return c;}
 if(p.section==2&&p.row==4){c.textLabel.text=@"Kiểu giọng";c.detailTextLabel.text=nvStyleNames()[nvStyle()];c.imageView.image=[UIImage systemImageNamed:@"slider.horizontal.3"];c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;}
 if(p.section==2&&p.row==3){c.textLabel.text=@"Sao chép log voice";c.detailTextLabel.text=nvAssetState;c.imageView.image=[UIImage systemImageNamed:@"info.circle"];c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;}
 if(p.section==2&&p.row==1){c.textLabel.text=@"Ẩn gợi ý kết bạn";c.detailTextLabel.text=pymkHooks?@"Thử nghiệm · mở lại Messenger":@"Chưa nhận diện được hàm hỗ trợ";c.imageView.image=[UIImage systemImageNamed:@"person.crop.circle.badge.minus"];UISwitch *sw=[UISwitch new];sw.on=[D() boolForKey:PY];sw.enabled=pymkHooks>0;sw.tag=7;[sw addTarget:self action:@selector(change:) forControlEvents:UIControlEventValueChanged];c.accessoryView=sw;c.selectionStyle=UITableViewCellSelectionStyleNone;return c;}
 if(p.section==2){c.textLabel.text=@"Ghi chú liên hệ";c.detailTextLabel.text=@"Sổ tay cục bộ theo biệt danh";c.imageView.image=[UIImage systemImageNamed:@"note.text"];c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;}
 c.selectionStyle=UITableViewCellSelectionStyleNone;
 if(p.section==0&&(p.row==1||p.row==3)){
 NSString *key=p.row==1?IN:BI;c.textLabel.text=[NSString stringWithFormat:@"Trong suốt: %.0f%%",[D() doubleForKey:key]];
 UISlider *sl=[[UISlider alloc]initWithFrame:CGRectMake(0,0,128,36)];sl.minimumValue=0;sl.maximumValue=98;sl.value=[D() doubleForKey:key];sl.tag=p.row;sl.continuous=YES;
 [sl addTarget:self action:@selector(slide:) forControlEvents:UIControlEventValueChanged];c.accessoryView=sl;return c;
 }
 NSString *key=nil;NSInteger tag=0;NSString *icon=nil;
 if(p.section==0&&p.row==5){key=SP;tag=5;icon=@"sparkles";c.textLabel.text=@"Đàn hồi ô nhập";}
 else if(p.section==0){BOOL input=p.row==0;key=input?G:BG;tag=input?0:2;icon=@"sparkles";c.textLabel.text=input?@"Liquid Glass ô nhập":@"Liquid Glass bong bóng";}
 else if(p.section==1&&p.row==0){key=L;tag=1;icon=@"faceid";c.textLabel.text=@"Khóa TẤT CẢ cuộc chat";c.detailTextLabel.text=@"Tắt nếu chỉ khóa từng người";}
 else if(p.section==1&&p.row==2){key=QP;tag=6;icon=@"hand.tap";c.textLabel.text=@"Che nhanh cuộc chat";c.detailTextLabel.text=@"Chạm 2 lần bằng 3 ngón";}
 else if(p.section==1){key=PR;tag=3;icon=@"eye.slash";c.textLabel.text=@"Che nội dung đa nhiệm";c.detailTextLabel.text=@"Thử nghiệm · khi rời ứng dụng";}
 else {key=HP;tag=4;icon=@"waveform";c.textLabel.text=@"Rung nhẹ khi nhập chat";}
 c.imageView.image=[UIImage systemImageNamed:icon];UISwitch *sw=[UISwitch new];sw.on=[D() boolForKey:key];sw.tag=tag;[sw addTarget:self action:@selector(change:) forControlEvents:UIControlEventValueChanged];c.accessoryView=sw;return c;
}
- (void)slide:(UISlider *)sl{
 NSInteger n=(NSInteger)roundf(sl.value);[D() setInteger:n forKey:sl.tag==1?IN:BI];
 UITableViewCell *c=[self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:sl.tag inSection:0]];
 c.textLabel.text=[NSString stringWithFormat:@"Trong suốt: %ld%%",(long)n];
 for(UIView *v in glassViews.allObjects)[v setNeedsLayout];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];
 if(p.section==0&&p.row==4){[D() setInteger:88 forKey:IN];[D() setInteger:44 forKey:BI];[t reloadData];for(UIView *v in glassViews.allObjects)[v setNeedsLayout];return;}
 if(p.section==1&&p.row==4){resetIndividual(self);return;}
 if(p.section==2){if(p.row==5){lem35Menu(self);return;}if(p.row==0)showNotes(self);else if(p.row==3)nativeVoiceInfo(self);else if(p.row==4){UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Kiểu giọng tổng hợp" message:@"WORLD chỉnh cao độ và âm sắc offline, không phải AI nhân bản giọng. Giới hạn 15 giây cho preset WORLD." preferredStyle:UIAlertControllerStyleAlert];for(NSInteger i=0;i<4;i++){[a addAction:[UIAlertAction actionWithTitle:nvStyleNames()[i] style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){[D() setInteger:i forKey:NVStyle];[t reloadData];}]];}[a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];[self presentViewController:a animated:YES completion:nil];}return;}
 if(p.section!=3||p.row!=1)return;
 NSString *report=[NSString stringWithFormat:@"LEM Beta 34 WORLD Voice\\nKhóa toàn bộ: %@\\nSố chat khóa: %lu\\nQuyết định cuối: %@\\nHook: %@\\nDisplayed: %@\\nSurfaces:\\n%@",[D() boolForKey:L]?@"Bật":@"Tắt",(unsigned long)individualLocks().count,lastLockDecision,[installedGlass componentsJoinedByString:@", "],[[activeGlass allObjects] componentsJoinedByString:@", "],[[surfaceLog array] componentsJoinedByString:@"\\n"]];
 UIPasteboard.generalPasteboard.string=report;
 UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Đã sao chép" message:@"Gửi nội dung chẩn đoán cho em sau khi mở màn hình chat." preferredStyle:UIAlertControllerStyleAlert];[a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];[self presentViewController:a animated:YES completion:nil];
}
- (void)change:(UISwitch *)sw{
 if(sw.tag==35){[D() setBool:sw.on forKey:LEMHideInstant];return;}
 if(sw.tag==26){[D() setBool:sw.on forKey:NV];return;}
 if(sw.tag==8){[D() setBool:sw.on forKey:GH];return;}
 if(sw.tag==7){[D() setBool:sw.on forKey:PY];return;}
 if(sw.tag==5||sw.tag==6){[D() setBool:sw.on forKey:sw.tag==5?SP:QP];return;}
 if(sw.tag==3||sw.tag==4){[D() setBool:sw.on forKey:sw.tag==3?PR:HP];if(sw.tag==3&&!sw.on)clearPrivacyCovers();return;}
 if(sw.tag==0||sw.tag==2){
 [D() setBool:sw.on forKey:sw.tag==0?G:BG];
 if(!sw.on){for(UIView *v in clippedBackgrounds.allObjects)restoreClip(v);for(UIView *v in glassViews.allObjects)removeGlass(v);for(CALayer *l in touchedLayers.allObjects)restoreLayer(l);for(UIView *v in clearedViews.allObjects)restoreInner(v);for(UIView *v in surfaceViews.allObjects){NSNumber *old=objc_getAssociatedObject(v,&kSurfaceAlpha);if(old)v.alpha=old.doubleValue;objc_setAssociatedObject(v,&kSurfaceAlpha,nil,1);}}
 refresh(self.view.window);return;
 }
 if(!sw.on){[D() setBool:NO forKey:L];return;}
 LAContext *ctx=[LAContext new];NSError *err=nil;
 if(![ctx canEvaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics error:&err]||ctx.biometryType!=LABiometryTypeFaceID){[sw setOn:NO animated:YES];return;}
 sw.enabled=NO;[ctx evaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics localizedReason:@"Bật khóa màn hình chat LEM Mod" reply:^(BOOL ok,NSError *e){dispatch_async(dispatch_get_main_queue(),^{[D() setBool:ok forKey:L];[sw setOn:ok animated:YES];sw.enabled=YES;});}];
}
@end
static void addMenuRow(id vc){
 Ivar iv=class_getInstanceVariable([vc class],"_sections");if(!iv)return;
 NSArray *sections=object_getIvar(vc,iv);
 if(![sections isKindOfClass:NSArray.class]||!sections.count||![sections[0] isKindOfClass:NSArray.class])return;
 NSMutableArray *rows=[sections[0] mutableCopy];NSUInteger index=rows.count;
 for(NSUInteger i=0;i<rows.count;i++){NSDictionary *r=rows[i];if(![r isKindOfClass:NSDictionary.class])continue;if([r[@"key"] isEqual:@"lem.mod"])return;if([r[@"icon"] isEqual:@"magic"]||[r[@"title"] isEqual:@"Giao diện"]||[r[@"title"] isEqual:@"Appearance"])index=i+1;}
 [rows insertObject:@{@"type":@"catnav",@"key":@"lem.mod",@"title":@"LEM Mod",@"desc":@"Liquid Glass và khóa chat Face ID",@"icon":@"sparkles",@"category":@[]} atIndex:MIN(index,rows.count)];
 NSMutableArray *all=[sections mutableCopy];all[0]=rows;
 @try{[vc setValue:all forKey:@"sections"];}@catch(NSException *e){NSLog(@"[LEM Mod] menu insertion unavailable");}
}
static void menuHook(void){
 Class c=objc_getClass("MSGPSettingsMenuController");if(!c)return;
 SEL rebuild=NSSelectorFromString(@"rebuild");Method m=class_getInstanceMethod(c,rebuild);
 SEL select=@selector(tableView:didSelectRowAtIndexPath:);Method n=class_getInstanceMethod(c,select);
 if(!m||!n)return;IMP prev=method_getImplementation(m),next=method_getImplementation(n);
 installIMP(c,rebuild,imp_implementationWithBlock(^(id vc){((void(*)(id,SEL))prev)(vc,rebuild);addMenuRow(vc);}),m);
 installIMP(c,select,imp_implementationWithBlock(^(UIViewController *vc,UITableView *t,NSIndexPath *p){
 Ivar iv=class_getInstanceVariable([vc class],"_sections");NSArray *sections=iv?object_getIvar(vc,iv):nil;
 if(p.section<sections.count&&p.row<[sections[p.section] count]&&[sections[p.section][p.row][@"key"] isEqual:@"lem.mod"]){[t deselectRowAtIndexPath:p animated:YES];[vc.navigationController pushViewController:[[LEMModController alloc]initWithStyle:UITableViewStyleInsetGrouped] animated:YES];return;}
 ((void(*)(id,SEL,id,id))next)(vc,select,t,p);
 }),n);
}
static void auth(UIViewController *vc);
static void cover(UIViewController *vc);
static void authenticate(UIViewController *vc,BOOL manual);
static void retry(id vc,SEL s,id sender){cover(vc);authenticate(vc,YES);}
static NSString *lockSessionKey(UIViewController *vc){
 return individualIdentity(vc);
}
static void cover(UIViewController *vc){
 if(!vc.isViewLoaded)return;
 NSInteger state=chatLockState(vc);
 NSString *sessionKey=lockSessionKey(vc);
 NSString *passed=objc_getAssociatedObject(vc,&kLockAuthed);
 id q=LEMGet(vc,@"threadQueryKey");
 id fallbackQuery=objc_getAssociatedObject(vc,&kLockFallbackQuery);
 BOOL fallbackOK=state!=0&&!sessionKey&&fallbackQuery&&q==fallbackQuery&&[passed isEqual:@"unresolved-visit"];
 if(state==0||(state==2&&sessionKey&&[sessionKey isEqual:passed])||fallbackOK){
 [objc_getAssociatedObject(vc,&kShield) removeFromSuperview];objc_setAssociatedObject(vc,&kShield,nil,1);objc_setAssociatedObject(vc,&kLockPending,nil,1);return;
 }
 UIView *v=vc.view;UIView *shield=objc_getAssociatedObject(vc,&kShield);
 if(!shield){
 shield=[[UIView alloc]initWithFrame:v.bounds];shield.backgroundColor=UIColor.systemBackgroundColor;shield.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;shield.accessibilityViewIsModal=YES;
 UIButton *button=[UIButton buttonWithType:UIButtonTypeSystem];button.tag=94221;button.titleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];button.titleLabel.numberOfLines=0;button.titleLabel.textAlignment=NSTextAlignmentCenter;[button addTarget:vc action:@selector(lemRetryFaceID:) forControlEvents:UIControlEventTouchUpInside];button.translatesAutoresizingMaskIntoConstraints=NO;[shield addSubview:button];[NSLayoutConstraint activateConstraints:@[[button.centerXAnchor constraintEqualToAnchor:shield.centerXAnchor],[button.centerYAnchor constraintEqualToAnchor:shield.centerYAnchor],[button.leadingAnchor constraintGreaterThanOrEqualToAnchor:shield.leadingAnchor constant:20],[button.trailingAnchor constraintLessThanOrEqualToAnchor:shield.trailingAnchor constant:-20]]];
 objc_setAssociatedObject(vc,&kShield,shield,1);
 }
 UIButton *button=(UIButton *)[shield viewWithTag:94221];
 [button setTitle:state==1?@"Xác minh Face ID để mở chat":@"Mở khóa bằng Face ID" forState:UIControlStateNormal];
 objc_setAssociatedObject(vc,&kLockPending,state==1?@YES:nil,1);
 if(shield.superview!=v)[v addSubview:shield];else [v bringSubviewToFront:shield];
}
static void authenticate(UIViewController *vc,BOOL manual){
 NSInteger state=chatLockState(vc);
 if(state==0||(!manual&&state==1)||!objc_getAssociatedObject(vc,&kShield)||objc_getAssociatedObject(vc,&kContext))return;
 NSString *identity=[lockSessionKey(vc) copy];id query=LEMGet(vc,@"threadQueryKey");
 if(!identity&&!query){
 // No stable query at all: no biometric grant can safely be tied to this chat.
 UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Chat chưa tải xong" message:@"Quay lại danh sách chat rồi mở lại. Chưa có khóa dữ liệu để xác minh." preferredStyle:UIAlertControllerStyleAlert];[a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];if(manual&&!vc.presentedViewController)[vc presentViewController:a animated:YES completion:nil];return;
 }
 LAContext *ctx=[LAContext new];NSError *err=nil;
 if(![ctx canEvaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics error:&err]||ctx.biometryType!=LABiometryTypeFaceID)return;
 NSNumber *visit=objc_getAssociatedObject(vc,&kLockVisit);if(!visit)return;
 objc_setAssociatedObject(vc,&kContext,ctx,1);__weak UIViewController *w=vc;
 [ctx evaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics localizedReason:@"Mở màn hình trò chuyện" reply:^(BOOL ok,NSError *error){dispatch_async(dispatch_get_main_queue(),^{UIViewController *strong=w;if(!strong)return;
 if(objc_getAssociatedObject(strong,&kContext)!=ctx)return;objc_setAssociatedObject(strong,&kContext,nil,1);
 if(!ok||!strong.viewIfLoaded.window||![visit isEqual:objc_getAssociatedObject(strong,&kLockVisit)])return;
 NSString *current=lockSessionKey(strong);
 if(identity&&[identity isEqual:current])objc_setAssociatedObject(strong,&kLockAuthed,identity,1);
 else if(!identity&&query&&LEMGet(strong,@"threadQueryKey")==query){
 if(current)objc_setAssociatedObject(strong,&kLockAuthed,current,1);
 else {objc_setAssociatedObject(strong,&kLockFallbackQuery,query,1);objc_setAssociatedObject(strong,&kLockAuthed,@"unresolved-visit",1);}
 }
 cover(strong);
 });}];
}
static void auth(UIViewController *vc){authenticate(vc,NO);}
static void lockRefreshPending(UIViewController *vc,NSNumber *visit,NSUInteger left){
 if(!left||!vc.viewIfLoaded.window||![visit isEqual:objc_getAssociatedObject(vc,&kLockVisit)]||!objc_getAssociatedObject(vc,&kLockPending))return;
 cover(vc);if(!objc_getAssociatedObject(vc,&kLockPending)){auth(vc);return;}
 __weak UIViewController *w=vc;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC),dispatch_get_main_queue(),^{lockRefreshPending(w,visit,left-1);});
}
static void lockResetVisit(UIViewController *vc){
 LAContext *ctx=objc_getAssociatedObject(vc,&kContext);objc_setAssociatedObject(vc,&kContext,nil,1);[ctx invalidate];
 NSUInteger n=[objc_getAssociatedObject(vc,&kLockVisit) unsignedIntegerValue]+1;
 objc_setAssociatedObject(vc,&kLockVisit,@(n),1);objc_setAssociatedObject(vc,&kLockAuthed,nil,1);objc_setAssociatedObject(vc,&kLockFallbackQuery,nil,1);
}
static BOOL chatHook(const char *name){
 Class c=objc_getClass(name);if(!c||![c isSubclassOfClass:UIViewController.class])return NO;
 class_addMethod(c,@selector(lemRetryFaceID:),(IMP)retry,"v@:@");class_addMethod(c,NSSelectorFromString(@"lemIndividualLock:"),(IMP)changeIndividual,"v@:@");
 class_addMethod(c,NSSelectorFromString(@"lemQuickTap:"),(IMP)quickTap,"v@:@");class_addMethod(c,NSSelectorFromString(@"lemQuickDismiss:"),(IMP)quickDismiss,"v@:@");
 SEL disappear=@selector(viewWillDisappear:);Method dm=class_getInstanceMethod(c,disappear);if(dm){IMP old=method_getImplementation(dm);installIMP(c,disappear,imp_implementationWithBlock(^(UIViewController *vc,BOOL animated){
 BOOL leaving=vc.isMovingFromParentViewController||vc.isBeingDismissed||vc.navigationController.isBeingDismissed||(vc.navigationController&&vc.navigationController.topViewController!=vc);
 if(leaving)lockResetVisit(vc);
 ((void(*)(id,SEL,BOOL))old)(vc,disappear,animated);
 }),dm);}
 SEL setThread=NSSelectorFromString(@"_setThreadWithQueryKey:dataSource:");Method qm=class_getInstanceMethod(c,setThread);
 if(exactMethod(qm,2,'v',"@@")){
 IMP old=method_getImplementation(qm);
 installIMP(c,setThread,imp_implementationWithBlock(^(UIViewController *vc,id key,id source){
 NSString *before=[individualIdentity(vc) copy];id prior=LEMGet(vc,@"threadQueryKey");
 ((void(*)(id,SEL,id,id))old)(vc,setThread,key,source);
 NSString *after=individualIdentity(vc);id current=LEMGet(vc,@"threadQueryKey");
 BOOL same=before&&after&&[before isEqual:after];
 if(!same&&(before||after||prior!=current))lockResetVisit(vc);
 if(!objc_getAssociatedObject(vc,&kLockVisit))lockResetVisit(vc);
 if(vc.viewIfLoaded.window){cover(vc);auth(vc);lockRefreshPending(vc,objc_getAssociatedObject(vc,&kLockVisit),32);}
 }),qm);
 }
 SEL before=@selector(viewWillAppear:),after=@selector(viewDidAppear:);
 Method m=class_getInstanceMethod(c,before),n=class_getInstanceMethod(c,after);if(!m||!n)return NO;
 IMP prev=method_getImplementation(m),next=method_getImplementation(n);
 installIMP(c,before,imp_implementationWithBlock(^(UIViewController *vc,BOOL animated){
 if(!objc_getAssociatedObject(vc,&kLockVisit)||vc.isMovingToParentViewController)lockResetVisit(vc);
 ((void(*)(id,SEL,BOOL))prev)(vc,before,animated);cover(vc);}),m);
 return installIMP(c,after,imp_implementationWithBlock(^(UIViewController *vc,BOOL animated){((void(*)(id,SEL,BOOL))next)(vc,after,animated);diagnoseChat(vc);attachChatTools(vc);attachIndividual(vc);cover(vc);auth(vc);lockRefreshPending(vc,objc_getAssociatedObject(vc,&kLockVisit),32);}),n);
}
__attribute__((constructor)) static void install(void){dispatch_async(dispatch_get_main_queue(), ^{
 [D() removeObjectForKey:@"lem.extras.bubble"];
 if(![D() boolForKey:@"lem.lock23.modeMigrated"]){[D() setBool:NO forKey:L];[D() setBool:YES forKey:@"lem.lock23.modeMigrated"];}
 menuHook();
 [D() registerDefaults:@{BG:@YES,IN:@88,BI:@44,HP:@NO,PR:@NO,SP:@NO,QP:@NO,PY:@NO,GH:@NO,PL:@[],LEMHideInstant:@YES,TM:@[@"Anh đang bận, lát anh trả lời nhé.",@"Cảm ơn em nhé."]}];installExtras();activeGlass=[NSMutableSet new];installedGlass=[NSMutableArray new];clearedViews=[NSHashTable weakObjectsHashTable];touchedLayers=[NSHashTable weakObjectsHashTable];glassViews=[NSHashTable weakObjectsHashTable];surfaceViews=[NSHashTable weakObjectsHashTable];clippedBackgrounds=[NSHashTable weakObjectsHashTable];surfaceLog=[NSMutableOrderedSet new];
 const char *targets[]={"LSComposerTextViewStackView","MSGThreadComposerBarPillView","HCHKitMessagesViews.HCHKitComposerTextView","_TtC19HCHKitMessagesViews22HCHKitComposerTextView","MSGMessageBubbleView","HCHKitUIFoundation.HCHKitUserBubbleGradientView","_TtC18HCHKitUIFoundation28HCHKitUserBubbleGradientView","HCHKitUIFoundation.HCHKitBubbleView","_TtC18HCHKitUIFoundation16HCHKitBubbleView"};
 NSMutableSet *seen=[NSMutableSet new];NSUInteger hits=0;for(NSUInteger i=0;i<sizeof(targets)/sizeof(targets[0]);i++){Class c=objc_getClass(targets[i]);if(!c)continue;NSString *name=NSStringFromClass(c);if([seen containsObject:name])continue;[seen addObject:name];if(viewHook(targets[i])){hits++;[installedGlass addObject:name];}}
 installInstantTab();installPymk();installGhost();installNativeVoice();[D() setBool:NO forKey:@"lem.extras.reply18.enabled"];[D() setBool:NO forKey:@"lem.extras.reply16.enabled"];
 if(![D() boolForKey:@"lem.lock35.individualOnlyMigration"]){[D() setBool:NO forKey:L];[D() setBool:YES forKey:@"lem.lock35.individualOnlyMigration"];}
 BOOL locked=chatHook("MSGThreadViewController");if(!locked)locked=chatHook("HCHKitChatScreen.HCHKitChatViewController");
 NSLog(@"[LEM Mod Beta34WORLDVoice] glass=%lu chat=%d",(unsigned long)hits,locked);
 });}
