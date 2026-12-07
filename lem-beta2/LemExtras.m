#import <UIKit/UIKit.h>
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
// Session-only, opt-in one-recipient auto reply experiment.
static void (*LEMOriginalSend)(id, SEL, id, id);
static id (*LEMOriginalRows)(id, SEL);
static __weak id LEMInboxSource;
static __weak id LEMConfirmedSource;
static id LEMRequired;
static NSString *LEMTarget, *LEMSender;
static NSString *const Enabled=@"lem.extras.reply16.enabled",*const Message=@"lem.extras.reply16.message";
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
    LEMGeneration++; LEMRequired=nil; LEMTarget=nil; LEMSender=nil;LEMConfirmedSource=nil;
    LEMStatus=status;[D() setBool:NO forKey:Enabled];
}
static id LEMFindRow(void) {
    id source=LEMInboxSource;
    if (!source || !LEMTarget || !LEMOriginalRows || (LEMActive&&source!=LEMConfirmedSource)) return nil;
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
    if([D() boolForKey:@"lem.extras.ghost.read"]){LEMStop(@"Ghost đang bật; đã dừng Auto Reply");return;}
    if (CACurrentMediaTime()>=LEMEnabledUntil) { LEMStop(@"Hết thời hạn thử nghiệm"); return; }
    if (![D() boolForKey:Enabled] || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
    @try {
        id row=LEMFindRow();
        if (!row || ![LEMID(LEMGet(LEMRequired,@"senderId")) isEqualToString:LEMSender] || !LEMBool(row,@"isUnreadValid",NO) || !LEMBool(row,@"isUnread",NO)) return;
        if (LEMInt64(row,@"lastActivityTimestampMs",0)<=LEMAfterMs) return;
        NSString *peer=LEMID(LEMGet(row,@"contactIdInt64"));
        if (!peer || ![LEMID(LEMGet(row,@"snippetSenderContactId")) isEqualToString:peer]) return;
        if ([LEMGet(row,@"draftMessage") length] || [LEMGet(row,@"currentComposerUserInput") length]) return;
        NSString *message=[[D() stringForKey:Message] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!message.length || message.length>1000 || !LEMRequired || !LEMOriginalSend) return;
        Class factory=NSClassFromString(@"MSGSendMessageTextOptionalInputBuilder");
        id b=LEMGet(factory,@"sendMessageTextOptionalInput");
        b=LEMWithObject(b,@"withText:",message);
        b=LEMWithObject(b,@"withThreadFbid:",LEMGet(row,@"consistentThreadFbid"));
        int64_t caps=LEMInt64(row,@"threadCapabilities",INT64_MIN);
        int64_t caps2=LEMInt64(row,@"threadCapabilities2",INT64_MIN);
        if (caps==INT64_MIN || caps2==INT64_MIN || ![LEMID(LEMGet(row,@"consistentThreadFbid")) isEqualToString:LEMTarget]) { LEMStop(@"Không xác minh được tham số chat"); return; }
        b=LEMWithInt64(b,@"withThreadCapabilities:",caps);
        b=LEMWithInt64(b,@"withThreadCapabilities2:",caps2);
        id optional=LEMGet(b,@"build");
        if (![optional isKindOfClass:NSClassFromString(@"MSGSendMessageTextOptionalInput")] || ![LEMID(LEMGet(optional,@"threadFbid")) isEqualToString:LEMTarget]) {
            LEMStop(@"Không tạo được nội dung gửi"); return;
        }
        id required=LEMRequired;
        // Disarm BEFORE invoking the send method: never retry or send twice.
        LEMStop(@"Đã gọi hàm gửi một lần; kiểm tra chat để xác nhận");
        [D() setBool:NO forKey:Enabled];
        
        LEMOriginalSend(NSClassFromString(@"MSGThreadMessageSendTextHelper"),
                        NSSelectorFromString(@"sendMessageWithText:optionalInput:"),required,optional);
    } @catch (__unused NSException *exception) { LEMStop(@"API không tương thích; đã dừng"); }
}
static id LEMRowsHook(id self, SEL cmd) {
    id rows=LEMOriginalRows(self,cmd);
    if (NSThread.isMainThread){if(LEMActive&&self!=LEMConfirmedSource)LEMStop(@"Nguồn inbox thay đổi; đã dừng");LEMInboxSource=self;}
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
                id key=LEMGet(required,@"threadQueryKey");NSString *keyID=LEMID(LEMGet(key,@"threadFbid"))?:LEMID(LEMGet(key,@"consistentThreadFbid"));
                if (sender && target && [keyID isEqualToString:target] && LEMGet(required,@"mailbox")) {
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
    LEMOriginalRows=(id(*)(id,SEL))method_getImplementation(m);
    Method sm=class_getClassMethod(send,sendSel);if(!sm)return NO;LEMOriginalSend=(void(*)(id,SEL,id,id))method_getImplementation(sm);
    if(!installIMP(ds,rowsSel,(IMP)LEMRowsHook,m)||!installIMP(object_getClass(send),sendSel,(IMP)LEMSendHook,sm)){LEMOriginalSend=NULL;return NO;}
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
static void LEMAutoReplyTest(UIViewController *controller) {
    if (LEMActive && CACurrentMediaTime()>=LEMEnabledUntil) LEMStop(@"Hết thời hạn thử nghiệm");
    id row=nil;
    @try { row=LEMFindRow(); } @catch (__unused NSException *e) {}
    NSString *name=LEMGet(row,@"threadName");
    if (![name isKindOfClass:NSString.class]) name=nil;
    NSString *details=[NSString stringWithFormat:@"%@\n\nThử nghiệm một chat riêng, một lần gửi, trong 10 phút. Chỉ phản hồi tin mới khi mở lại Messenger; không lưu đối tượng gửi qua lần tắt hẳn app. Tắt Ghost trước khi bật.",LEMStatus];
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Auto Reply • thử nghiệm Beta 17" message:details preferredStyle:UIAlertControllerStyleAlert];
    if (!LEMActive && name.length && LEMRequired && ![D() boolForKey:@"lem.extras.ghost.read"]) {
        NSString *title=[NSString stringWithFormat:@"Bật cho %@",name];
        [a addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            @try {
                id current=LEMFindRow();
                if (!current || ![LEMGet(current,@"threadName") isEqualToString:name]) { LEMStop(@"Chat đã thay đổi; cần cấu hình lại"); return; }
                LEMAfterMs=(int64_t)(NSDate.date.timeIntervalSince1970*1000);
                LEMEnabledUntil=CACurrentMediaTime()+600; LEMGeneration++; LEMConfirmedSource=LEMInboxSource;LEMActive=YES;
                LEMStatus=@"Đang bật cho một chat đã xác nhận";
                [D() setBool:YES forKey:Enabled]; 
            } @catch (__unused NSException *e) { LEMStop(@"Không xác minh được chat"); }
        }]];
    }
    if (!LEMActive) {
        __weak UIViewController *weak=controller;
        [a addAction:[UIAlertAction actionWithTitle:@"Chọn chat thử (gửi mẫu một lần)" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            LEMStop(@"Chưa cấu hình");
            [D() setBool:NO forKey:Enabled]; 
            if (!LEMInstallSessionHooks()) { LEMStatus=@"Không tương thích API gửi"; return; }
            LEMCaptureUntil=CACurrentMediaTime()+90;
            LEMStatus=@"Mở chat riêng, gửi một tin bình thường, rồi quay lại menu để xác nhận.";
            if(weak.navigationController.presentingViewController)[weak.navigationController dismissViewControllerAnimated:YES completion:nil];else [weak.navigationController popToRootViewControllerAnimated:YES];
        }]];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"Tắt / xóa chat thử" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        LEMStop(@"Đã tắt"); [D() setBool:NO forKey:Enabled]; 
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    [controller presentViewController:a animated:YES completion:nil];
}


static NSString *const GH=@"lem.extras.ghost.read",*const PL=@"lem.extras.perChatLocks";
static BOOL ghostReady;
static char kIndividualGesture,kIndividualIdentity;
static void editReply(UIViewController *vc){
 UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Nội dung tự trả lời" message:@"Dùng cho phiên thử nghiệm một người đã xác nhận." preferredStyle:UIAlertControllerStyleAlert];
 [a addTextFieldWithConfigurationHandler:^(UITextField *f){f.text=[D() stringForKey:Message];f.placeholder=@"Nội dung trả lời";}];
 __weak UIAlertController *w=a;
 [a addAction:[UIAlertAction actionWithTitle:@"Lưu" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){NSString *v=[w.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];if(v.length&&v.length<=1000)[D() setObject:v forKey:Message];}]];
 [a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];[vc presentViewController:a animated:YES completion:nil];
}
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
static NSString *individualIdentity(UIViewController *vc){
 @try{
 if(!vc)return nil;
 id query=LEMGet(vc,@"threadQueryKey");
 if(![query isKindOfClass:NSClassFromString(@"LSThreadQueryKey")]){note(@"lock identity: query unavailable");return nil;}
 NSString *key=numericGetter(query,@"threadKeyOfThreadsTable");
 NSString *key2=numericGetter(query,@"threadKey");
 NSString *account=numericGetter(vc,@"longPressManagerViewerId");
 NSString *controllerKey=numericGetter(vc,@"longPressManagerThreadKey");
 if(!key||!account||!key2||![key isEqual:key2]||(controllerKey&&![controllerKey isEqual:key])){note([NSString stringWithFormat:@"lock identity: account=%d key=%d keyMatch=%d controllerMatch=%d",account!=nil,key!=nil,[key isEqual:key2],!controllerKey||[controllerKey isEqual:key]]);return nil;}
 SEL mailboxSel=NSSelectorFromString(@"mailboxType");
 if(!LEMSignature(query,mailboxSel,0,'i',"")){note(@"lock identity: mailbox type unavailable");return nil;}
 int mailboxType=((int(*)(id,SEL))objc_msgSend)(query,mailboxSel);
 if(mailboxType<0){note(@"lock identity: mailbox type invalid");return nil;}
 [activeGlass addObject:@"lock:verifiedThreadKey"];note(@"lock identity: verified account + mailbox type + threadKey");
 return [NSString stringWithFormat:@"%@:%d:%@",account,mailboxType,key];
 }@catch(NSException *e){note(@"lock identity: incompatible getter");return nil;}
}
static NSArray *individualLocks(void){return [D() arrayForKey:PL]?:@[];}
static BOOL requiresChatLock(UIViewController *vc){
 if([D() boolForKey:L])return YES;
 NSArray *locks=individualLocks();if(!locks.count)return NO;
 NSString *key=individualIdentity(vc);
 return !key||[locks containsObject:key];
}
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
 NSMutableArray *m=[individualLocks() mutableCopy];if(locked)[m removeObject:key];else if(![m containsObject:key])[m addObject:key];[D() setObject:m forKey:PL];UIAlertController *done=[UIAlertController alertControllerWithTitle:locked?@"Đã bỏ khóa":@"Đã bật khóa chat" message:locked?@"Cuộc chat này sẽ không yêu cầu Face ID riêng nữa.":@"Thoát chat và mở lại để kiểm tra Face ID. Khóa chỉ áp dụng màn hình chat trên máy này." preferredStyle:UIAlertControllerStyleAlert];[done addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];if(!v.presentedViewController)[v presentViewController:done animated:YES completion:nil];});}];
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

@interface LEMModController : UITableViewController
@end
@implementation LEMModController
- (void)viewDidLoad{[super viewDidLoad];self.title=@"LEM Mod";self.tableView.allowsSelection=YES;self.tableView.backgroundColor=UIColor.systemGroupedBackgroundColor;}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView{return 4;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{return s==0?6:s==1?5:s==2?4:2;}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{return s==0?@"GIAO DIỆN":s==1?@"BẢO MẬT":s==2?@"CÔNG CỤ CHAT":@"CHẨN ĐOÁN";}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s{return s==0?@"Nền Beta 10. Chỉ áp kính trong cuộc chat, không chỉnh tìm kiếm. Mức trong suốt giảm nền gốc, không đổi màu chủ đề.":s==1?@"Giữ hai ngón trên màn hình chat để bật/tắt khóa riêng khi xác minh được ID. Ghost chỉ hạn chế một đường gửi trạng thái đã đọc.":s==2?@"Auto Reply thử nghiệm một chat riêng, trong phiên đang mở. Không gửi khi iOS đình chỉ app.":@"Chỉ ghi tên lớp giao diện, không ghi nội dung tin nhắn.";}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
 if(p.section==3&&p.row==1){c.textLabel.text=@"Sao chép chẩn đoán kính";c.detailTextLabel.text=[NSString stringWithFormat:@"%lu lớp đã hiển thị",(unsigned long)activeGlass.count];c.imageView.image=[UIImage systemImageNamed:@"doc.on.doc"];c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;}
 if(p.section==0&&p.row==4){c.textLabel.text=@"Khôi phục mức Beta 10";c.imageView.image=[UIImage systemImageNamed:@"arrow.counterclockwise"];c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;}
 if(p.section==1&&p.row==3){c.textLabel.text=@"Ghost • hạn chế đã xem";c.detailTextLabel.text=ghostReady?@"Thử nghiệm · không bảo đảm ẩn mọi trạng thái":@"Chưa tương thích";c.imageView.image=[UIImage systemImageNamed:@"eye.slash"];UISwitch *sw=[UISwitch new];sw.on=[D() boolForKey:GH];sw.enabled=ghostReady;sw.tag=8;[sw addTarget:self action:@selector(change:) forControlEvents:UIControlEventValueChanged];c.accessoryView=sw;c.selectionStyle=UITableViewCellSelectionStyleNone;return c;}
 if(p.section==1&&p.row==4){c.textLabel.text=@"Face ID từng chat";c.detailTextLabel.text=[NSString stringWithFormat:@"%lu khóa · giữ 2 ngón trong chat",(unsigned long)individualLocks().count];c.imageView.image=[UIImage systemImageNamed:@"faceid"];c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;}
 if(p.section==2&&p.row==3){c.textLabel.text=@"Auto Reply • thử nghiệm";c.detailTextLabel.text=LEMStatus;c.imageView.image=[UIImage systemImageNamed:@"paperplane"];c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;}
 if(p.section==2&&p.row==2){c.textLabel.text=@"Ẩn gợi ý kết bạn";c.detailTextLabel.text=pymkHooks?@"Thử nghiệm · mở lại Messenger":@"Chưa nhận diện được hàm hỗ trợ";c.imageView.image=[UIImage systemImageNamed:@"person.crop.circle.badge.minus"];UISwitch *sw=[UISwitch new];sw.on=[D() boolForKey:PY];sw.enabled=pymkHooks>0;sw.tag=7;[sw addTarget:self action:@selector(change:) forControlEvents:UIControlEventValueChanged];c.accessoryView=sw;c.selectionStyle=UITableViewCellSelectionStyleNone;return c;}
 if(p.section==2){c.textLabel.text=p.row==0?@"Nội dung Auto Reply":@"Ghi chú liên hệ";c.detailTextLabel.text=p.row==0?@"Câu trả lời tự động":@"Sổ tay cục bộ theo biệt danh";c.imageView.image=[UIImage systemImageNamed:p.row==0?@"text.bubble":@"note.text"];c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;}
 c.selectionStyle=UITableViewCellSelectionStyleNone;
 if(p.section==0&&(p.row==1||p.row==3)){
 NSString *key=p.row==1?IN:BI;c.textLabel.text=[NSString stringWithFormat:@"Trong suốt: %.0f%%",[D() doubleForKey:key]];
 UISlider *sl=[[UISlider alloc]initWithFrame:CGRectMake(0,0,128,36)];sl.minimumValue=0;sl.maximumValue=98;sl.value=[D() doubleForKey:key];sl.tag=p.row;sl.continuous=YES;
 [sl addTarget:self action:@selector(slide:) forControlEvents:UIControlEventValueChanged];c.accessoryView=sl;return c;
 }
 NSString *key=nil;NSInteger tag=0;NSString *icon=nil;
 if(p.section==0&&p.row==5){key=SP;tag=5;icon=@"sparkles";c.textLabel.text=@"Đàn hồi ô nhập";}
 else if(p.section==0){BOOL input=p.row==0;key=input?G:BG;tag=input?0:2;icon=@"sparkles";c.textLabel.text=input?@"Liquid Glass ô nhập":@"Liquid Glass bong bóng";}
 else if(p.section==1&&p.row==0){key=L;tag=1;icon=@"faceid";c.textLabel.text=@"Khóa chat Face ID";}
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
 if(p.section==2){if(p.row==0)editReply(self);else if(p.row==1)showNotes(self);else if(p.row==3)LEMAutoReplyTest(self);return;}
 if(p.section!=3||p.row!=1)return;
 NSString *report=[NSString stringWithFormat:@"LEM Beta 17 Face ID\\nHook: %@\\nDisplayed: %@\\nSurfaces:\\n%@",[installedGlass componentsJoinedByString:@", "],[[activeGlass allObjects] componentsJoinedByString:@", "],[[surfaceLog array] componentsJoinedByString:@"\\n"]];
 UIPasteboard.generalPasteboard.string=report;
 UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Đã sao chép" message:@"Gửi nội dung chẩn đoán cho em sau khi mở màn hình chat." preferredStyle:UIAlertControllerStyleAlert];[a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];[self presentViewController:a animated:YES completion:nil];
}
- (void)change:(UISwitch *)sw{
 if(sw.tag==8){[D() setBool:sw.on forKey:GH];if(sw.on)LEMStop(@"Đã tắt Auto Reply khi bật Ghost");return;}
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
static void retry(id vc,SEL s,id sender){auth(vc);}
static void cover(UIViewController *vc){
 if(!vc.isViewLoaded)return;
 if(!requiresChatLock(vc)){[objc_getAssociatedObject(vc,&kShield) removeFromSuperview];objc_setAssociatedObject(vc,&kShield,nil,1);return;}
 UIView *v=vc.view;UIView *shield=objc_getAssociatedObject(vc,&kShield);
 if(!shield){
 shield=[[UIView alloc]initWithFrame:v.bounds];shield.backgroundColor=UIColor.blackColor;shield.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;shield.accessibilityViewIsModal=YES;
 UIButton *button=[UIButton buttonWithType:UIButtonTypeSystem];[button setTitle:@"Mở khóa bằng Face ID" forState:UIControlStateNormal];button.titleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];[button addTarget:vc action:@selector(lemRetryFaceID:) forControlEvents:UIControlEventTouchUpInside];button.translatesAutoresizingMaskIntoConstraints=NO;[shield addSubview:button];[NSLayoutConstraint activateConstraints:@[[button.centerXAnchor constraintEqualToAnchor:shield.centerXAnchor],[button.centerYAnchor constraintEqualToAnchor:shield.centerYAnchor]]];
 objc_setAssociatedObject(vc,&kShield,shield,1);
 }
 if(shield.superview!=v)[v addSubview:shield];else [v bringSubviewToFront:shield];
}
static void auth(UIViewController *vc){
 if(!requiresChatLock(vc))return;if(!objc_getAssociatedObject(vc,&kShield)||objc_getAssociatedObject(vc,&kContext))return;
 LAContext *ctx=[LAContext new];NSError *err=nil;if(![ctx canEvaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics error:&err]||ctx.biometryType!=LABiometryTypeFaceID)return;
 NSString *identity=[individualIdentity(vc) copy];objc_setAssociatedObject(vc,&kContext,ctx,1);__weak UIViewController *w=vc;
 [ctx evaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics localizedReason:@"Mở màn hình trò chuyện" reply:^(BOOL ok,NSError *error){dispatch_async(dispatch_get_main_queue(),^{UIViewController *strong=w;if(!strong)return; if(objc_getAssociatedObject(strong,&kContext)!=ctx)return;objc_setAssociatedObject(strong,&kContext,nil,1);if(ok&&strong.viewIfLoaded.window&&((!identity&&!individualIdentity(strong))||[identity isEqualToString:individualIdentity(strong)])){UIView *v=objc_getAssociatedObject(strong,&kShield);[v removeFromSuperview];objc_setAssociatedObject(strong,&kShield,nil,1);}});}];
}
static BOOL chatHook(const char *name){
 Class c=objc_getClass(name);if(!c||![c isSubclassOfClass:UIViewController.class])return NO;
 class_addMethod(c,@selector(lemRetryFaceID:),(IMP)retry,"v@:@");class_addMethod(c,NSSelectorFromString(@"lemIndividualLock:"),(IMP)changeIndividual,"v@:@");
 class_addMethod(c,NSSelectorFromString(@"lemQuickTap:"),(IMP)quickTap,"v@:@");class_addMethod(c,NSSelectorFromString(@"lemQuickDismiss:"),(IMP)quickDismiss,"v@:@");
 SEL disappear=@selector(viewWillDisappear:);Method dm=class_getInstanceMethod(c,disappear);if(dm){IMP old=method_getImplementation(dm);installIMP(c,disappear,imp_implementationWithBlock(^(UIViewController *vc,BOOL animated){LAContext *ctx=objc_getAssociatedObject(vc,&kContext);objc_setAssociatedObject(vc,&kContext,nil,1);[ctx invalidate];((void(*)(id,SEL,BOOL))old)(vc,disappear,animated);}),dm);}
 SEL before=@selector(viewWillAppear:),after=@selector(viewDidAppear:);
 Method m=class_getInstanceMethod(c,before),n=class_getInstanceMethod(c,after);if(!m||!n)return NO;
 IMP prev=method_getImplementation(m),next=method_getImplementation(n);
 installIMP(c,before,imp_implementationWithBlock(^(UIViewController *vc,BOOL animated){((void(*)(id,SEL,BOOL))prev)(vc,before,animated);cover(vc);}),m);
 return installIMP(c,after,imp_implementationWithBlock(^(UIViewController *vc,BOOL animated){((void(*)(id,SEL,BOOL))next)(vc,after,animated);diagnoseChat(vc);attachChatTools(vc);attachIndividual(vc);cover(vc);auth(vc);}),n);
}
__attribute__((constructor)) static void install(void){dispatch_async(dispatch_get_main_queue(), ^{
 [D() removeObjectForKey:@"lem.extras.bubble"];
 menuHook();
 [D() registerDefaults:@{BG:@YES,IN:@88,BI:@44,HP:@NO,PR:@NO,SP:@NO,QP:@NO,PY:@NO,GH:@NO,PL:@[],Message:@"Anh đang bận, lát anh trả lời nhé.",Enabled:@NO,TM:@[@"Anh đang bận, lát anh trả lời nhé.",@"Cảm ơn em nhé."]}];installExtras();activeGlass=[NSMutableSet new];installedGlass=[NSMutableArray new];clearedViews=[NSHashTable weakObjectsHashTable];touchedLayers=[NSHashTable weakObjectsHashTable];glassViews=[NSHashTable weakObjectsHashTable];surfaceViews=[NSHashTable weakObjectsHashTable];clippedBackgrounds=[NSHashTable weakObjectsHashTable];surfaceLog=[NSMutableOrderedSet new];
 const char *targets[]={"LSComposerTextViewStackView","MSGThreadComposerBarPillView","HCHKitMessagesViews.HCHKitComposerTextView","_TtC19HCHKitMessagesViews22HCHKitComposerTextView","MSGMessageBubbleView","HCHKitUIFoundation.HCHKitUserBubbleGradientView","_TtC18HCHKitUIFoundation28HCHKitUserBubbleGradientView","HCHKitUIFoundation.HCHKitBubbleView","_TtC18HCHKitUIFoundation16HCHKitBubbleView"};
 NSMutableSet *seen=[NSMutableSet new];NSUInteger hits=0;for(NSUInteger i=0;i<sizeof(targets)/sizeof(targets[0]);i++){Class c=objc_getClass(targets[i]);if(!c)continue;NSString *name=NSStringFromClass(c);if([seen containsObject:name])continue;[seen addObject:name];if(viewHook(targets[i])){hits++;[installedGlass addObject:name];}}
 [D() setBool:NO forKey:Enabled];installPymk();installGhost();
 BOOL locked=chatHook("MSGThreadViewController");if(!locked)locked=chatHook("HCHKitChatScreen.HCHKitChatViewController");
 NSLog(@"[LEM Mod Beta17FaceID] glass=%lu chat=%d",(unsigned long)hits,locked);
 });}
