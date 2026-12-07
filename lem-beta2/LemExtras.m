#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <Speech/Speech.h>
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


static NSString *const LVVoice=@"lem.voice24.voice",*const LVSpeed=@"lem.voice24.speed",*const LVMood=@"lem.voice24.mood";
@interface LEMVoiceStudio : UIViewController <UITextViewDelegate,AVAudioPlayerDelegate,AVAudioRecorderDelegate>
@property(nonatomic,strong) UITextView *entry;
@property(nonatomic,strong) UISegmentedControl *voices,*moods;
@property(nonatomic,strong) UISlider *speed;
@property(nonatomic,strong) UILabel *rateLabel,*status;
@property(nonatomic,strong) UIButton *createButton,*listenButton,*shareButton,*clearButton;
@property(nonatomic,strong) AVSpeechSynthesizer *synth;
@property(nonatomic,strong) AVAudioPlayer *player;
@property(nonatomic,strong) NSURL *audioURL;
@property(nonatomic,assign) BOOL creating;
@property(nonatomic,assign) NSUInteger generation;
@property(nonatomic,strong) UIButton *micButton;
@property(nonatomic,strong) AVAudioRecorder *recorder;
@property(nonatomic,strong) NSURL *recordURL;
@property(nonatomic,strong) SFSpeechRecognizer *recognizer;
@property(nonatomic,strong) SFSpeechRecognitionTask *speechTask;
@property(nonatomic,copy) NSString *priorCategory,*priorMode;
@property(nonatomic,assign) AVAudioSessionCategoryOptions priorOptions;
@property(nonatomic,assign) BOOL sessionChanged, micBusy, transcribing;
@property(nonatomic,assign) NSUInteger micGeneration;
@end
@implementation LEMVoiceStudio
- (UILabel *)caption:(NSString *)t{
 UILabel *v=[UILabel new];v.text=t;v.font=[UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];v.textColor=UIColor.secondaryLabelColor;v.numberOfLines=0;return v;
}
- (UIButton *)action:(NSString *)title icon:(NSString *)icon selector:(SEL)sel prominent:(BOOL)primary{
 UIButtonConfiguration *config=primary?[UIButtonConfiguration filledButtonConfiguration]:[UIButtonConfiguration tintedButtonConfiguration];
 config.title=title;config.image=[UIImage systemImageNamed:icon];config.imagePadding=8;config.cornerStyle=UIButtonConfigurationCornerStyleLarge;
 config.contentInsets=NSDirectionalEdgeInsetsMake(12,12,12,12);
 UIButton *b=[UIButton buttonWithConfiguration:config primaryAction:nil];[b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];return b;
}
- (void)viewDidLoad{
 [super viewDidLoad];self.title=@"LEM Voice Studio";self.view.backgroundColor=UIColor.systemGroupedBackgroundColor;
 [D() registerDefaults:@{LVVoice:@0,LVSpeed:@1.0,LVMood:@1}];
 UIScrollView *sc=[UIScrollView new];sc.translatesAutoresizingMaskIntoConstraints=NO;sc.keyboardDismissMode=UIScrollViewKeyboardDismissModeInteractive;[self.view addSubview:sc];
 UIStackView *stack=[UIStackView new];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=14;stack.translatesAutoresizingMaskIntoConstraints=NO;[sc addSubview:stack];
 [NSLayoutConstraint activateConstraints:@[[sc.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],[sc.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor],[sc.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],[sc.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],[stack.topAnchor constraintEqualToAnchor:sc.contentLayoutGuide.topAnchor constant:20],[stack.bottomAnchor constraintEqualToAnchor:sc.contentLayoutGuide.bottomAnchor constant:-24],[stack.leadingAnchor constraintEqualToAnchor:sc.contentLayoutGuide.leadingAnchor constant:20],[stack.trailingAnchor constraintEqualToAnchor:sc.contentLayoutGuide.trailingAnchor constant:-20],[stack.widthAnchor constraintEqualToAnchor:sc.frameLayoutGuide.widthAnchor constant:-40]]];
 UILabel *head=[UILabel new];head.text=@"Tạo giọng nói";head.font=[UIFont preferredFontForTextStyle:UIFontTextStyleTitle2];head.textColor=UIColor.labelColor;[stack addArrangedSubview:head];
 [stack addArrangedSubview:[self caption:@"Giọng tổng hợp iOS • Tiếng Việt • Không gửi văn bản lên máy chủ. Chất lượng phụ thuộc bộ giọng cài trên máy, chưa phải giọng ChatGPT."]];
 self.micButton=[self action:@"Ghi âm bằng mic (30 giây)" icon:@"mic.fill" selector:@selector(tapMicrophone) prominent:YES];[stack addArrangedSubview:self.micButton];
 [stack addArrangedSubview:[self caption:@"Nói tiếng Việt, dừng ghi âm, kiểm tra chữ nhận diện rồi tạo giọng đã chọn. Chỉ nhận diện trên thiết bị; nếu máy không hỗ trợ thì dùng nhập chữ."]];
 [stack addArrangedSubview:[self caption:@"Nội dung (tối đa 1.000 ký tự)"]];
 self.entry=[UITextView new];self.entry.font=[UIFont preferredFontForTextStyle:UIFontTextStyleBody];self.entry.text=@"Chào anh, hôm nay anh có khỏe không?";self.entry.backgroundColor=UIColor.secondarySystemGroupedBackgroundColor;self.entry.layer.cornerRadius=14;self.entry.textContainerInset=UIEdgeInsetsMake(12,10,12,10);self.entry.delegate=self;
 [stack addArrangedSubview:self.entry];[self.entry.heightAnchor constraintGreaterThanOrEqualToConstant:120].active=YES;
 [stack addArrangedSubview:[self caption:@"Chất giọng"]];
 self.voices=[[UISegmentedControl alloc]initWithItems:@[@"Nữ ngọt",@"Nữ nhẹ",@"Nam ấm",@"Nam trầm"]];
 self.voices.selectedSegmentIndex=MIN(3,MAX(0,[D() integerForKey:LVVoice]));[self.voices addTarget:self action:@selector(settingsChanged) forControlEvents:UIControlEventValueChanged];[stack addArrangedSubview:self.voices];
 [stack addArrangedSubview:[self caption:@"Phong cách (điều chỉnh nhịp và cao độ)"]];
 self.moods=[[UISegmentedControl alloc]initWithItems:@[@"Tự nhiên",@"Dịu dàng",@"Vui vẻ"]];
 self.moods.selectedSegmentIndex=MIN(2,MAX(0,[D() integerForKey:LVMood]));[self.moods addTarget:self action:@selector(settingsChanged) forControlEvents:UIControlEventValueChanged];[stack addArrangedSubview:self.moods];
 self.rateLabel=[self caption:@"Tốc độ: 1.0x"];[stack addArrangedSubview:self.rateLabel];
 self.speed=[UISlider new];self.speed.minimumValue=.7;self.speed.maximumValue=1.3;self.speed.value=MIN(1.3,MAX(.7,[D() doubleForKey:LVSpeed]));[self.speed addTarget:self action:@selector(settingsChanged) forControlEvents:UIControlEventValueChanged];[stack addArrangedSubview:self.speed];
 self.createButton=[self action:@"Tạo âm thanh" icon:@"waveform" selector:@selector(generate) prominent:YES];[stack addArrangedSubview:self.createButton];
 self.listenButton=[self action:@"Nghe thử" icon:@"play.fill" selector:@selector(listen) prominent:NO];[stack addArrangedSubview:self.listenButton];
 self.shareButton=[self action:@"Chia sẻ / lưu file" icon:@"square.and.arrow.up" selector:@selector(shareAudio) prominent:NO];[stack addArrangedSubview:self.shareButton];
 self.clearButton=[self action:@"Xóa bản âm thanh" icon:@"trash" selector:@selector(clearAudio) prominent:NO];[stack addArrangedSubview:self.clearButton];
 self.status=[self caption:@"Chưa tạo âm thanh."];[stack addArrangedSubview:self.status];
 [stack addArrangedSubview:[self caption:@"File có lời báo giọng tổng hợp ở đầu. Chỉ ghi âm khi anh bấm nút mic tại đây. Không tự gửi tin nhắn hoặc đổi giọng cuộc gọi."]];
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(micInterrupted:) name:UIApplicationWillResignActiveNotification object:nil];
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(micInterrupted:) name:AVAudioSessionInterruptionNotification object:nil];
 [self updateControls];
}
- (void)updateControls{
 self.rateLabel.text=[NSString stringWithFormat:@"Tốc độ: %.1fx",self.speed.value];
 BOOL busy=self.creating||self.micBusy||self.transcribing||self.recorder!=nil;
 self.createButton.enabled=!busy;self.listenButton.enabled=!busy&&self.audioURL!=nil;self.shareButton.enabled=!busy&&self.audioURL!=nil;self.clearButton.enabled=busy||self.audioURL!=nil;
 self.voices.enabled=!busy;self.moods.enabled=!busy;self.speed.enabled=!busy;self.entry.editable=!busy;
 self.micButton.enabled=!self.creating&&!self.micBusy&&!self.transcribing;
 UIButtonConfiguration *c=[self.micButton.configuration copy];c.title=self.recorder?@"Dừng ghi âm và nhận diện":@"Ghi âm bằng mic (30 giây)";c.image=[UIImage systemImageNamed:self.recorder?@"stop.circle.fill":@"mic.fill"];self.micButton.configuration=c;
}
- (void)invalidateAudio{
 self.generation++;[self.synth stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];self.synth=nil;
 [self.player stop];self.player=nil;self.creating=NO;
 if(self.audioURL){[NSFileManager.defaultManager removeItemAtURL:self.audioURL error:nil];self.audioURL=nil;}
 [self updateControls];
}

- (void)restoreMicSession{
 if(!self.sessionChanged)return;
 AVAudioSession *session=AVAudioSession.sharedInstance;
 [session setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
 if(self.priorCategory.length&&self.priorMode.length)[session setCategory:self.priorCategory mode:self.priorMode options:self.priorOptions error:nil];
 self.sessionChanged=NO;self.priorCategory=nil;self.priorMode=nil;
}
- (void)cancelMic{
 self.micGeneration++;self.micBusy=NO;self.transcribing=NO;
 AVAudioRecorder *rec=self.recorder;self.recorder=nil;rec.delegate=nil;[rec stop];
 [self.speechTask cancel];self.speechTask=nil;self.recognizer=nil;
 [self restoreMicSession];
 if(self.recordURL){[NSFileManager.defaultManager removeItemAtURL:self.recordURL error:nil];self.recordURL=nil;}
 [self updateControls];
}
- (void)micInterrupted:(NSNotification *)n{
 if([n.name isEqual:AVAudioSessionInterruptionNotification]&&[n.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue]!=AVAudioSessionInterruptionTypeBegan)return;
 if(self.recorder||self.transcribing){[self cancelMic];self.status.text=@"Đã dừng vì ứng dụng rời màn hình hoặc âm thanh bị gián đoạn.";}
}
- (void)micFailure:(NSString *)msg{
 [self cancelMic];self.status.text=msg;
}
- (void)tapMicrophone{
 if(self.recorder){[self.recorder stop];return;}
 if(self.creating||self.micBusy||self.transcribing)return;
 [self.view endEditing:YES];[self invalidateAudio];
 self.recognizer=[[SFSpeechRecognizer alloc]initWithLocale:[NSLocale localeWithLocaleIdentifier:@"vi-VN"]];
 if(!self.recognizer||!self.recognizer.supportsOnDeviceRecognition){
 [self micFailure:@"Máy chưa hỗ trợ nhận diện tiếng Việt trên thiết bị. Dùng nhập chữ hoặc bàn phím đọc chính tả. Không gửi bản ghi lên máy chủ."];return;}
 NSUInteger gen=++self.micGeneration;self.micBusy=YES;self.status.text=@"Đang kiểm tra quyền micro và nhận diện tiếng nói…";[self updateControls];
 __weak typeof(self) w=self;
 [SFSpeechRecognizer requestAuthorization:^(SFSpeechRecognizerAuthorizationStatus status){
 dispatch_async(dispatch_get_main_queue(),^{
 LEMVoiceStudio *v=w;if(!v||v.micGeneration!=gen)return;
 if(status!=SFSpeechRecognizerAuthorizationStatusAuthorized){[v micFailure:@"Chưa có quyền nhận diện tiếng nói. Kiểm tra Cài đặt iOS > Quyền riêng tư."];return;}
 [AVAudioSession.sharedInstance requestRecordPermission:^(BOOL granted){
 dispatch_async(dispatch_get_main_queue(),^{
 LEMVoiceStudio *studio=w;if(!studio||studio.micGeneration!=gen)return;
 if(!granted){[studio micFailure:@"Chưa cấp quyền micro."];return;}
 if(!studio.viewIfLoaded.window||UIApplication.sharedApplication.applicationState!=UIApplicationStateActive){[studio micFailure:@"Mở lại Voice Studio rồi bấm micro."];return;}
 [studio beginMicRecording];
 });
 }];
 });
 }];
}
- (void)beginMicRecording{
 AVAudioSession *session=AVAudioSession.sharedInstance;
 if(!self.recognizer.isAvailable){[self micFailure:@"Bộ nhận diện tiếng Việt hiện chưa sẵn sàng."];return;}
 self.priorCategory=session.category;self.priorMode=session.mode;self.priorOptions=session.categoryOptions;
 NSError *err=nil;
 if(![session setCategory:AVAudioSessionCategoryRecord mode:AVAudioSessionModeMeasurement options:0 error:&err]){
 [self micFailure:@"Không thể mở phiên âm thanh."];return;}
 self.sessionChanged=YES;
 if(![session setActive:YES error:&err]){[self micFailure:@"Không thể kích hoạt micro."];return;}
 self.recordURL=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"LEM-Mic-%@.m4a",NSUUID.UUID.UUIDString]]];
 NSDictionary *settings=@{AVFormatIDKey:@(kAudioFormatMPEG4AAC),AVSampleRateKey:@16000,AVNumberOfChannelsKey:@1,AVEncoderAudioQualityKey:@(AVAudioQualityHigh)};
 self.recorder=[[AVAudioRecorder alloc]initWithURL:self.recordURL settings:settings error:&err];self.recorder.delegate=self;
 if(!self.recorder||err||![self.recorder prepareToRecord]||![self.recorder recordForDuration:30]){[self micFailure:@"Không ghi âm được. Kiểm tra micro và cuộc gọi đang chạy."];return;}
 self.micBusy=NO;self.status.text=@"Đang ghi âm… Bấm dừng khi nói xong (tối đa 30 giây).";[self updateControls];
}
- (void)audioRecorderDidFinishRecording:(AVAudioRecorder *)recorder successfully:(BOOL)flag{
 if(recorder!=self.recorder)return;
 self.recorder=nil;[self restoreMicSession];
 if(!flag||!self.recordURL){[self micFailure:@"Bản ghi không thành công."];return;}
 if(!self.recognizer||!self.recognizer.supportsOnDeviceRecognition||!self.recognizer.isAvailable){[self micFailure:@"Nhận diện trên máy chưa sẵn sàng."];return;}
 SFSpeechURLRecognitionRequest *req=[[SFSpeechURLRecognitionRequest alloc]initWithURL:self.recordURL];
 req.requiresOnDeviceRecognition=YES;req.shouldReportPartialResults=NO;req.taskHint=SFSpeechRecognitionTaskHintDictation;
 self.transcribing=YES;self.status.text=@"Đang nhận diện tiếng Việt trên thiết bị…";[self updateControls];
 NSUInteger gen=self.micGeneration;__weak typeof(self) w=self;
 self.speechTask=[self.recognizer recognitionTaskWithRequest:req resultHandler:^(SFSpeechRecognitionResult *result,NSError *error){
 dispatch_async(dispatch_get_main_queue(),^{
 LEMVoiceStudio *v=w;if(!v||v.micGeneration!=gen||!v.transcribing)return;
 if(result.isFinal){
 NSString *text=[result.bestTranscription.formattedString stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
 if(!text.length||text.length>1000){[v micFailure:@"Không nhận diện được nội dung hợp lệ. Thử nói ngắn và rõ hơn."];return;}
 [v cancelMic];v.entry.text=text;v.status.text=@"Đã nhận diện. Kiểm tra chữ rồi bấm Tạo âm thanh để chuyển giọng.";
 }else if(error){[v micFailure:@"Nhận diện trên máy thất bại. Không chuyển sang dịch vụ mạng."];}
 });
 }];
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,45*NSEC_PER_SEC),dispatch_get_main_queue(),^{LEMVoiceStudio *v=w;if(v&&v.micGeneration==gen&&v.transcribing)[v micFailure:@"Nhận diện quá thời gian. Hãy thử đoạn ngắn hơn."];});
}
- (void)audioRecorderEncodeErrorDidOccur:(AVAudioRecorder *)recorder error:(NSError *)error{if(recorder==self.recorder)[self micFailure:@"Lỗi mã hóa bản ghi."];}

- (void)settingsChanged{
 [D() setInteger:self.voices.selectedSegmentIndex forKey:LVVoice];[D() setInteger:self.moods.selectedSegmentIndex forKey:LVMood];[D() setDouble:self.speed.value forKey:LVSpeed];
 [self invalidateAudio];self.status.text=@"Đã đổi cài đặt. Tạo âm thanh mới.";
}
- (void)textViewDidChange:(UITextView *)textView{[self invalidateAudio];self.status.text=@"Đã đổi nội dung. Tạo âm thanh mới.";}
- (AVSpeechSynthesisVoice *)bestVoice:(BOOL)female{
 AVSpeechSynthesisVoice *best=nil;
 AVSpeechSynthesisVoiceGender target=female?AVSpeechSynthesisVoiceGenderFemale:AVSpeechSynthesisVoiceGenderMale;
 for(AVSpeechSynthesisVoice *v in [AVSpeechSynthesisVoice speechVoices]){
 if(![v.language.lowercaseString hasPrefix:@"vi"]||v.gender!=target)continue;
 if(!best||v.quality>best.quality)best=v;
 }
 return best?:[AVSpeechSynthesisVoice voiceWithLanguage:@"vi-VN"];
}
- (void)generate{
 [self.view endEditing:YES];if(self.creating)return;
 NSString *txt=[self.entry.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
 if(!txt.length||txt.length>1000){self.status.text=@"Nhập từ 1 đến 1.000 ký tự.";return;}
 [self invalidateAudio];NSUInteger gen=++self.generation;
 NSInteger profile=self.voices.selectedSegmentIndex;NSInteger mood=self.moods.selectedSegmentIndex;
 BOOL female=profile<2;AVSpeechSynthesisVoice *voice=[self bestVoice:female];
 if(!voice){self.status.text=@"Chưa có giọng tiếng Việt. Hãy tải giọng nói trong Cài đặt iOS > Trợ năng > Nội dung được đọc.";return;}
 AVSpeechUtterance *u=[AVSpeechUtterance speechUtteranceWithString:[@"Đây là giọng nói tổng hợp. " stringByAppendingString:txt]];
 u.voice=voice;u.pitchMultiplier=profile==0?1.09:profile==1?1.02:profile==2?.98:.86;
 if(mood==1)u.pitchMultiplier*=.98;else if(mood==2)u.pitchMultiplier*=1.05;
 float rate=AVSpeechUtteranceDefaultSpeechRate*self.speed.value*(mood==1?.94:mood==2?1.04:1);
 u.rate=MIN(AVSpeechUtteranceMaximumSpeechRate,MAX(AVSpeechUtteranceMinimumSpeechRate,rate));u.volume=1;
 NSURL *url=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"LEM-Giong-tong-hop-%@.caf",NSUUID.UUID.UUIDString]]];
 self.creating=YES;self.status.text=[NSString stringWithFormat:@"Đang tạo bằng %@ (%@)…",voice.name,voice.language];[self updateControls];
 self.synth=[AVSpeechSynthesizer new];self.synth.usesApplicationAudioSession=NO;
 __block AVAudioFile *file=nil;__block BOOL errorOccurred=NO;__block BOOL finished=NO;__block AVAudioFramePosition frames=0;
 __weak typeof(self) weakSelf=self;
 NSString *voiceName=voice.name;BOOL fallback=(voice.gender!=(female?AVSpeechSynthesisVoiceGenderFemale:AVSpeechSynthesisVoiceGenderMale));
 @try{
 [self.synth writeUtterance:u toBufferCallback:^(AVAudioBuffer *buffer){
 @synchronized(url){
 if(finished)return;
 if(![buffer isKindOfClass:AVAudioPCMBuffer.class]){errorOccurred=YES;return;}
 AVAudioPCMBuffer *pcm=(AVAudioPCMBuffer *)buffer;
 if(pcm.frameLength==0){
 finished=YES;file=nil;BOOL success=!errorOccurred&&frames>0;
 dispatch_async(dispatch_get_main_queue(),^{
 LEMVoiceStudio *v=weakSelf;
 if(!v||gen!=v.generation){[NSFileManager.defaultManager removeItemAtURL:url error:nil];return;}
 v.creating=NO;v.synth=nil;
 if(success){v.audioURL=url;v.status.text=[NSString stringWithFormat:@"Đã tạo • %@%@. Nghe thử hoặc chia sẻ file CAF.",voiceName,fallback?@" (giọng có sẵn thay thế)":@""];}
 else {[NSFileManager.defaultManager removeItemAtURL:url error:nil];v.status.text=@"Không tạo được âm thanh. Thử tải giọng tiếng Việt trong Cài đặt.";}
 [v updateControls];
 });return;
 }
 if(errorOccurred)return;
 NSError *err=nil;
 if(!file)file=[[AVAudioFile alloc]initForWriting:url settings:pcm.format.settings commonFormat:pcm.format.commonFormat interleaved:pcm.format.interleaved error:&err];
 if(!file||err||![file writeFromBuffer:pcm error:&err])errorOccurred=YES;else frames+=pcm.frameLength;
 }
 }];
 }@catch(NSException *e){self.creating=NO;self.synth=nil;self.status.text=@"Không thể tạo giọng trên phiên bản iOS này.";[self updateControls];}
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,90*NSEC_PER_SEC),dispatch_get_main_queue(),^{
 LEMVoiceStudio *v=weakSelf;if(v&&v.generation==gen&&v.creating){[v invalidateAudio];v.status.text=@"Quá thời gian tạo. Thử lại với đoạn ngắn hơn.";}
 if(!v||v.generation!=gen){@synchronized(url){finished=YES;file=nil;}[NSFileManager.defaultManager removeItemAtURL:url error:nil];}
 });
}
- (void)listen{
 if(!self.audioURL)return;
 if(self.player.isPlaying){[self.player stop];self.listenButton.configuration=[self.listenButton.configuration copy];self.status.text=@"Đã dừng nghe.";return;}
 NSError *err=nil;self.player=[[AVAudioPlayer alloc]initWithContentsOfURL:self.audioURL error:&err];self.player.delegate=self;
 if(err||![self.player play]){self.status.text=@"Không phát được file âm thanh.";return;}
 self.status.text=@"Đang phát • giọng tổng hợp.";
}
- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)flag{if(player==self.player)self.status.text=flag?@"Đã nghe xong.":@"Phát âm thanh bị gián đoạn.";}
- (void)shareAudio{
 if(!self.audioURL)return;[self.player stop];
 UIActivityViewController *a=[[UIActivityViewController alloc]initWithActivityItems:@[self.audioURL,@"Âm thanh giọng nói tổng hợp (không phải giọng người thật)."] applicationActivities:nil];
 a.popoverPresentationController.sourceView=self.shareButton;a.popoverPresentationController.sourceRect=self.shareButton.bounds;[self presentViewController:a animated:YES completion:nil];
}
- (void)clearAudio{[self cancelMic];[self invalidateAudio];self.status.text=@"Đã xóa bản âm thanh.";}
- (void)viewDidDisappear:(BOOL)animated{[super viewDidDisappear:animated];if(self.isMovingFromParentViewController||self.navigationController.isBeingDismissed){[self cancelMic];[self invalidateAudio];}}
- (void)dealloc{[NSNotificationCenter.defaultCenter removeObserver:self];self.recorder.delegate=nil;[self.recorder stop];[self.speechTask cancel];if(self.recordURL)[NSFileManager.defaultManager removeItemAtURL:self.recordURL error:nil];[self restoreMicSession];}
@end

@interface LEMModController : UITableViewController
@end
@implementation LEMModController
- (void)viewDidLoad{[super viewDidLoad];self.title=@"LEM Mod";self.tableView.allowsSelection=YES;self.tableView.backgroundColor=UIColor.systemGroupedBackgroundColor;}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView{return 4;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{return s==0?6:s==1?5:s==2?3:2;}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{return s==0?@"GIAO DIỆN":s==1?@"BẢO MẬT":s==2?@"CÔNG CỤ CHAT":@"CHẨN ĐOÁN";}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s{return s==0?@"Nền Beta 10. Chỉ áp kính trong cuộc chat, không chỉnh tìm kiếm. Mức trong suốt giảm nền gốc, không đổi màu chủ đề.":s==1?@"Giữ hai ngón trên màn hình chat để bật/tắt khóa riêng khi xác minh được ID. Ghost chỉ hạn chế một đường gửi trạng thái đã đọc.":s==2?@"Giọng tổng hợp, ghi chú cục bộ và ẩn gợi ý kết bạn.":@"Chỉ ghi tên lớp giao diện, không ghi nội dung tin nhắn.";}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
 if(p.section==3&&p.row==1){c.textLabel.text=@"Sao chép chẩn đoán kính";c.detailTextLabel.text=[NSString stringWithFormat:@"%lu lớp đã hiển thị",(unsigned long)activeGlass.count];c.imageView.image=[UIImage systemImageNamed:@"doc.on.doc"];c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;}
 if(p.section==0&&p.row==4){c.textLabel.text=@"Khôi phục mức Beta 10";c.imageView.image=[UIImage systemImageNamed:@"arrow.counterclockwise"];c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;}
 if(p.section==1&&p.row==3){c.textLabel.text=@"Ghost • hạn chế đã xem";c.detailTextLabel.text=ghostReady?@"Thử nghiệm · không bảo đảm ẩn mọi trạng thái":@"Chưa tương thích";c.imageView.image=[UIImage systemImageNamed:@"eye.slash"];UISwitch *sw=[UISwitch new];sw.on=[D() boolForKey:GH];sw.enabled=ghostReady;sw.tag=8;[sw addTarget:self action:@selector(change:) forControlEvents:UIControlEventValueChanged];c.accessoryView=sw;c.selectionStyle=UITableViewCellSelectionStyleNone;return c;}
 if(p.section==1&&p.row==4){c.textLabel.text=@"Face ID từng chat";c.detailTextLabel.text=[NSString stringWithFormat:@"%lu khóa · giữ 2 ngón trong chat",(unsigned long)individualLocks().count];c.imageView.image=[UIImage systemImageNamed:@"faceid"];c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;}
 if(p.section==2&&p.row==2){c.textLabel.text=@"Voice Studio";c.detailTextLabel.text=@"Ghi âm mic · tạo giọng · nghe thử";c.imageView.image=[UIImage systemImageNamed:@"waveform"];c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;}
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
 if(p.section==2){if(p.row==0)showNotes(self);else if(p.row==2)[self.navigationController pushViewController:[LEMVoiceStudio new] animated:YES];return;}
 if(p.section!=3||p.row!=1)return;
 NSString *report=[NSString stringWithFormat:@"LEM Beta 25 Mic Studio\\nKhóa toàn bộ: %@\\nSố chat khóa: %lu\\nQuyết định cuối: %@\\nHook: %@\\nDisplayed: %@\\nSurfaces:\\n%@",[D() boolForKey:L]?@"Bật":@"Tắt",(unsigned long)individualLocks().count,lastLockDecision,[installedGlass componentsJoinedByString:@", "],[[activeGlass allObjects] componentsJoinedByString:@", "],[[surfaceLog array] componentsJoinedByString:@"\\n"]];
 UIPasteboard.generalPasteboard.string=report;
 UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Đã sao chép" message:@"Gửi nội dung chẩn đoán cho em sau khi mở màn hình chat." preferredStyle:UIAlertControllerStyleAlert];[a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];[self presentViewController:a animated:YES completion:nil];
}
- (void)change:(UISwitch *)sw{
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
 SEL disappear=@selector(viewWillDisappear:);Method dm=class_getInstanceMethod(c,disappear);if(dm){IMP old=method_getImplementation(dm);installIMP(c,disappear,imp_implementationWithBlock(^(UIViewController *vc,BOOL animated){lockResetVisit(vc);((void(*)(id,SEL,BOOL))old)(vc,disappear,animated);}),dm);}
 SEL setThread=NSSelectorFromString(@"_setThreadWithQueryKey:dataSource:");Method qm=class_getInstanceMethod(c,setThread);
 if(exactMethod(qm,2,'v',"@@")){
 IMP old=method_getImplementation(qm);
 installIMP(c,setThread,imp_implementationWithBlock(^(UIViewController *vc,id key,id source){
 lockResetVisit(vc);((void(*)(id,SEL,id,id))old)(vc,setThread,key,source);
 if(vc.viewIfLoaded.window){cover(vc);auth(vc);lockRefreshPending(vc,objc_getAssociatedObject(vc,&kLockVisit),32);}
 }),qm);
 }
 SEL before=@selector(viewWillAppear:),after=@selector(viewDidAppear:);
 Method m=class_getInstanceMethod(c,before),n=class_getInstanceMethod(c,after);if(!m||!n)return NO;
 IMP prev=method_getImplementation(m),next=method_getImplementation(n);
 installIMP(c,before,imp_implementationWithBlock(^(UIViewController *vc,BOOL animated){lockResetVisit(vc);((void(*)(id,SEL,BOOL))prev)(vc,before,animated);cover(vc);}),m);
 return installIMP(c,after,imp_implementationWithBlock(^(UIViewController *vc,BOOL animated){((void(*)(id,SEL,BOOL))next)(vc,after,animated);diagnoseChat(vc);attachChatTools(vc);attachIndividual(vc);cover(vc);auth(vc);lockRefreshPending(vc,objc_getAssociatedObject(vc,&kLockVisit),32);}),n);
}
__attribute__((constructor)) static void install(void){dispatch_async(dispatch_get_main_queue(), ^{
 [D() removeObjectForKey:@"lem.extras.bubble"];
 if(![D() boolForKey:@"lem.lock23.modeMigrated"]){[D() setBool:NO forKey:L];[D() setBool:YES forKey:@"lem.lock23.modeMigrated"];}
 menuHook();
 [D() registerDefaults:@{BG:@YES,IN:@88,BI:@44,HP:@NO,PR:@NO,SP:@NO,QP:@NO,PY:@NO,GH:@NO,PL:@[],TM:@[@"Anh đang bận, lát anh trả lời nhé.",@"Cảm ơn em nhé."]}];installExtras();activeGlass=[NSMutableSet new];installedGlass=[NSMutableArray new];clearedViews=[NSHashTable weakObjectsHashTable];touchedLayers=[NSHashTable weakObjectsHashTable];glassViews=[NSHashTable weakObjectsHashTable];surfaceViews=[NSHashTable weakObjectsHashTable];clippedBackgrounds=[NSHashTable weakObjectsHashTable];surfaceLog=[NSMutableOrderedSet new];
 const char *targets[]={"LSComposerTextViewStackView","MSGThreadComposerBarPillView","HCHKitMessagesViews.HCHKitComposerTextView","_TtC19HCHKitMessagesViews22HCHKitComposerTextView","MSGMessageBubbleView","HCHKitUIFoundation.HCHKitUserBubbleGradientView","_TtC18HCHKitUIFoundation28HCHKitUserBubbleGradientView","HCHKitUIFoundation.HCHKitBubbleView","_TtC18HCHKitUIFoundation16HCHKitBubbleView"};
 NSMutableSet *seen=[NSMutableSet new];NSUInteger hits=0;for(NSUInteger i=0;i<sizeof(targets)/sizeof(targets[0]);i++){Class c=objc_getClass(targets[i]);if(!c)continue;NSString *name=NSStringFromClass(c);if([seen containsObject:name])continue;[seen addObject:name];if(viewHook(targets[i])){hits++;[installedGlass addObject:name];}}
 installPymk();installGhost();[D() setBool:NO forKey:@"lem.extras.reply18.enabled"];[D() setBool:NO forKey:@"lem.extras.reply16.enabled"];
 BOOL locked=chatHook("MSGThreadViewController");if(!locked)locked=chatHook("HCHKitChatScreen.HCHKitChatViewController");
 NSLog(@"[LEM Mod Beta25MicStudio] glass=%lu chat=%d",(unsigned long)hits,locked);
 });}
