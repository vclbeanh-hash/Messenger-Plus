#import <UIKit/UIKit.h>
#import <LocalAuthentication/LocalAuthentication.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <dispatch/dispatch.h>
@interface NSObject (LEMGlassFactory)
+ (id)effectWithStyle:(NSInteger)style;
- (void)setTintColor:(UIColor *)color;
@end
static NSString *const G=@"lem.extras.glass", *const L=@"lem.extras.lockBeta3";
static char kGlass,kOriginal,kShield,kContext,kInnerOriginal,kLayerOriginal,kLayerApplied,kTint;
static NSString *const BG=@"lem.extras.bubbleGlass";
static NSString *const SG=@"lem.extras.searchGlass";
static NSString *const BI=@"lem.extras.bubbleTransparency", *const IN=@"lem.extras.inputTransparency", *const SI=@"lem.extras.searchTransparency";
static CGFloat strength(NSString *key){return MIN(.98,MAX(.0,[NSUserDefaults.standardUserDefaults doubleForKey:key]/100.0));}
static BOOL searchName(NSString *n){return [n containsString:@"SearchBar"]||[n containsString:@"SearchField"]||[n containsString:@"SearchContainerView"];}
static NSMutableOrderedSet<NSString *> *surfaceLog;
static char kSurfaceAlpha,kClipState,kSearchOriginal,kSearchApplied;
static NSHashTable<UITextField *> *searchFields;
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
static void restoreSearchField(UITextField *f){
 NSArray *old=objc_getAssociatedObject(f,&kSearchOriginal),*applied=objc_getAssociatedObject(f,&kSearchApplied);
 if(!old||!applied)return;
 id nilValue=NSNull.null;
 if((f.backgroundColor?:nilValue)==applied[0]||[f.backgroundColor isEqual:applied[0]])f.backgroundColor=old[0]==nilValue?nil:old[0];
 if((f.background?:nilValue)==applied[1])f.background=old[1]==nilValue?nil:old[1];
 objc_setAssociatedObject(f,&kSearchOriginal,nil,1);objc_setAssociatedObject(f,&kSearchApplied,nil,1);
}
static void removeGlass(UIView *v){
 if(objc_getAssociatedObject(v,&kGlass))for(UITextField *f in searchFields.allObjects)if(f==v||[f isDescendantOfView:v])restoreSearchField(f);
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
static UITextField *findSearchField(UIView *v,NSUInteger depth){
 if(depth>7||v.hidden||[v isKindOfClass:UIVisualEffectView.class])return nil;
 if([v isKindOfClass:UITextField.class]&&v.bounds.size.width>=110&&v.bounds.size.height>=24&&v.bounds.size.height<=75)return (UITextField *)v;
 for(UIView *c in v.subviews){UITextField *f=findSearchField(c,depth+1);if(f)return f;}return nil;
}
static UIView *findSearchSurface(UIView *root,UIView *p,NSUInteger depth){
 if(depth>5)return nil;
 for(UIView *c in p.subviews){
 if(c.hidden||[c isKindOfClass:UIVisualEffectView.class]||[c isKindOfClass:UILabel.class]||[c isKindOfClass:UITextField.class])continue;
 NSString *n=NSStringFromClass(c.class);CGFloat w=c.bounds.size.width,h=c.bounds.size.height;
 BOOL named=[n containsString:@"Background"]||[n containsString:@"Backdrop"];
 BOOL shape=c.layer.cornerRadius>=h*.28&&h>=26&&h<=68;
 if(w>=root.bounds.size.width*.65&&h>=26&&h<=68&&backgroundOnly(c,0)&&(named||shape||resizableBackground(c)))return c;
 if(![c isKindOfClass:UIImageView.class]){UIView *hit=findSearchSurface(root,c,depth+1);if(hit)return hit;}
 }return nil;
}
static void fadeSearchSurface(UIView *surface,CGFloat factor){
 if(!surface)return;
 NSNumber *old=objc_getAssociatedObject(surface,&kSurfaceAlpha);if(!old){old=@(surface.alpha);objc_setAssociatedObject(surface,&kSurfaceAlpha,old,1);}
 CGFloat target=old.doubleValue*factor;if(fabs(surface.alpha-target)>.001)surface.alpha=target;
 [surfaceViews addObject:surface];[activeGlass addObject:[@"search:surface:" stringByAppendingString:NSStringFromClass(surface.class)]];
}
static void fadeFieldBackings(UITextField *field,UIView *v,NSUInteger depth){
 if(depth>4)return;
 for(UIView *c in v.subviews){
 if([c isKindOfClass:UIVisualEffectView.class]||[c isKindOfClass:UIControl.class]||[c isKindOfClass:UILabel.class])continue;
 NSString *n=NSStringFromClass(c.class);
 BOOL named=[n containsString:@"Background"]||[n containsString:@"Backdrop"];
 if(named&&c.bounds.size.width>=field.bounds.size.width*.75&&c.bounds.size.height>=field.bounds.size.height*.70&&backgroundOnly(c,0)){
 fadeSearchSurface(c,1-strength(SI));continue;
 }
 if(![c isKindOfClass:UIImageView.class])fadeFieldBackings(field,c,depth+1);
 }
}
static void fadeSearchField(UITextField *f){
 id nilValue=NSNull.null;
 NSArray *old=objc_getAssociatedObject(f,&kSearchOriginal),*last=objc_getAssociatedObject(f,&kSearchApplied);
 id currentColor=f.backgroundColor?:nilValue,currentImage=f.background?:nilValue;
 if(!old)old=@[currentColor,currentImage];
 else if(last){old=@[([currentColor isEqual:last[0]]?old[0]:currentColor),(currentImage==last[1]?old[1]:currentImage)];}
 UIColor *base=old[0]==nilValue?nil:old[0];
 UIColor *newColor=base?[base colorWithAlphaComponent:CGColorGetAlpha(base.CGColor)*(1-strength(SI))]:UIColor.clearColor;
 UIImage *newImage=nil;
 if(old[1]!=nilValue){
 // Replace only the field background image, never the text or search icon.
 UIImage *source=old[1];
 if(source.size.width>0&&source.size.height>0&&source.size.width<2048&&source.size.height<2048){
 UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc]initWithSize:source.size];
 NSNumber *level=@([D() doubleForKey:SI]);static char kSearchImageLevel;
 if(last&&[objc_getAssociatedObject(f,&kSearchImageLevel) isEqual:level]&&currentImage==last[1]&&last[1]!=nilValue)newImage=last[1];
 else{newImage=[renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx){[source drawInRect:(CGRect){CGPointZero,source.size} blendMode:kCGBlendModeNormal alpha:1-strength(SI)];}];newImage=[newImage resizableImageWithCapInsets:source.capInsets resizingMode:source.resizingMode];objc_setAssociatedObject(f,&kSearchImageLevel,level,1);}
 }else newImage=source;
 }
 }
 if(![f.backgroundColor isEqual:newColor])f.backgroundColor=newColor;
 if(f.background!=newImage)f.background=newImage;
 objc_setAssociatedObject(f,&kSearchOriginal,old,1);objc_setAssociatedObject(f,&kSearchApplied,@[newColor,newImage?:nilValue],1);[searchFields addObject:f];
 fadeFieldBackings(f,f,0);[activeGlass addObject:@"search:actualTextField"];
}
static void applySearch(UIView *v){
 if(![D() boolForKey:SG]){removeGlass(v);return;}
 if(!v.window||v.hidden||v.bounds.size.width<130||v.bounds.size.height<27||v.bounds.size.height>100)return;
 for(UIView *p=v.superview;p;p=p.superview)if(objc_getAssociatedObject(p,&kGlass)||[p isKindOfClass:UIVisualEffectView.class]){removeGlass(v);return;}
 UITextField *field=findSearchField(v,0);UIView *surface=findSearchSurface(v,v,0);
 if(!field&&[surface isKindOfClass:UIView.class]&&[NSStringFromClass(surface.class) isEqual:@"UISearchBarBackground"]){childLog(v,v,0);return;}
 UIColor *bg=v.backgroundColor;CGFloat h=v.bounds.size.height;
 BOOL rootShape=h<=65&&v.layer.cornerRadius>=h*.28&&bg&&CGColorGetAlpha(bg.CGColor)>.1;
 UIVisualEffectView *fx=objc_getAssociatedObject(v,&kGlass);
 if(!field&&!surface&&!rootShape&&!fx){childLog(v,v,0);return;}
 Class cls=objc_getClass("UIGlassEffect");if(!cls||![(id)cls respondsToSelector:@selector(effectWithStyle:)])return;
 if(!fx){UIVisualEffect *effect=[(id)cls effectWithStyle:1];if(!effect)return;
 fx=[[UIVisualEffectView alloc]initWithEffect:effect];fx.userInteractionEnabled=NO;fx.accessibilityElementsHidden=YES;[v insertSubview:fx atIndex:0];objc_setAssociatedObject(v,&kGlass,fx,1);[glassViews addObject:v];}
 if(field){fx.frame=[field convertRect:field.bounds toView:v];fadeSearchField(field);
 if(surface&&![field isDescendantOfView:surface]&&![surface isDescendantOfView:field])fadeSearchSurface(surface,0);
 }else if(surface){fx.frame=[surface convertRect:surface.bounds toView:v];fadeSearchSurface(surface,1-strength(SI));}
 else{fx.frame=v.bounds;if(rootShape){objc_setAssociatedObject(v,&kOriginal,bg,1);v.backgroundColor=UIColor.clearColor;}}
 fx.layer.cornerRadius=MIN(fx.bounds.size.height*.5,30);fx.clipsToBounds=YES;if(v.subviews.firstObject!=fx)[v sendSubviewToBack:fx];[activeGlass addObject:NSStringFromClass(v.class)];
}
static void applyGlass(UIView *v){
 NSString *name=NSStringFromClass(v.class);if(searchName(name)){applySearch(v);return;}BOOL bubble=bubbleName(name);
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
 UIColor *tint=bubble&&old?[old colorWithAlphaComponent:MAX(.25,1-strength(BI))]:nil;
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
static BOOL viewHook(const char *name){
 Class c=objc_getClass(name);if(!c||![c isSubclassOfClass:UIView.class])return NO;
 SEL s=@selector(layoutSubviews);Method m=class_getInstanceMethod(c,s);if(!m)return NO;IMP old=method_getImplementation(m);
 BOOL ok=installIMP(c,s,imp_implementationWithBlock(^(UIView *v){((void(*)(id,SEL))old)(v,s);applyGlass(v);}),m);
 SEL move=@selector(didMoveToWindow);Method dm=class_getInstanceMethod(c,move);if(dm){IMP oldMove=method_getImplementation(dm);installIMP(c,move,imp_implementationWithBlock(^(UIView *v){((void(*)(id,SEL))oldMove)(v,move);if(v.window)[v setNeedsLayout];else removeGlass(v);}),dm);}
 return ok;
}
@interface LEMModController : UITableViewController
@end
@implementation LEMModController
- (void)viewDidLoad{[super viewDidLoad];self.title=@"LEM Mod";self.tableView.allowsSelection=YES;self.tableView.backgroundColor=UIColor.systemGroupedBackgroundColor;}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView{return 3;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{return s==0?7:1;}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{return s==0?@"GIAO DIỆN":s==1?@"BẢO MẬT":@"CHẨN ĐOÁN";}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s{return s==0?@"Độ trong suốt là mức giảm nền gốc (không phải độ trong tuyệt đối). Mở lại chat hoặc tìm kiếm để áp dụng. Header và tab giữ nguyên.":s==1?@"Khóa màn hình chat thử nghiệm; không khóa riêng từng người, không thay thế bảo mật của Messenger.":@"Chỉ ghi tên lớp giao diện, không ghi nội dung tin nhắn.";}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
 if(p.section==2){c.textLabel.text=@"Sao chép chẩn đoán kính";c.detailTextLabel.text=[NSString stringWithFormat:@"%lu lớp đã hiển thị",(unsigned long)activeGlass.count];c.imageView.image=[UIImage systemImageNamed:@"doc.on.doc"];c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;}
 if(p.section==0&&p.row==6){c.textLabel.text=@"Mức kính có sẵn";c.detailTextLabel.text=@"Khôi phục Beta 10 hoặc mặc định mới";c.imageView.image=[UIImage systemImageNamed:@"arrow.counterclockwise"];c.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return c;}
 c.selectionStyle=UITableViewCellSelectionStyleNone;
 if(p.section==0&&(p.row%2==1)){
 NSString *key=p.row==1?IN:p.row==3?BI:SI;
 c.textLabel.text=[NSString stringWithFormat:@"Độ trong suốt: %.0f%%",[D() doubleForKey:key]];
 c.detailTextLabel.text=@"Kéo để chỉnh · giữ nguyên chữ";
 UISlider *slider=[[UISlider alloc]initWithFrame:CGRectMake(0,0,130,36)];slider.minimumValue=0;slider.maximumValue=98;slider.value=[D() doubleForKey:key];slider.tag=p.row;slider.continuous=YES;[slider addTarget:self action:@selector(slide:) forControlEvents:UIControlEventValueChanged];c.accessoryView=slider;return c;
 }
 c.textLabel.text=p.section==0?(p.row==0?@"Liquid Glass ô nhập":p.row==2?@"Liquid Glass bong bóng":@"Liquid Glass tìm kiếm"):@"Khóa chat Face ID";
 c.detailTextLabel.text=p.section==0?(p.row==0?@"Kính native trong suốt":p.row==2?@"Giữ màu Messenger":@"Thử nghiệm · chỉ nền tìm kiếm"):@"Giữ nguyên cơ chế Beta 3";
 c.imageView.image=[UIImage systemImageNamed:p.section==0?@"sparkles":@"faceid"];
 UISwitch *sw=[UISwitch new];sw.on=[D() boolForKey:p.section==0?(p.row==0?G:p.row==2?BG:SG):L];sw.tag=p.section==0?(p.row==0?0:p.row==2?2:4):1;[sw addTarget:self action:@selector(change:) forControlEvents:UIControlEventValueChanged];c.accessoryView=sw;return c;
}
- (void)slide:(UISlider *)slider{
 NSString *key=slider.tag==1?IN:slider.tag==3?BI:SI;
 NSInteger value=(NSInteger)roundf(slider.value);[D() setInteger:value forKey:key];
 UITableViewCell *cell=[self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:slider.tag inSection:0]];
 cell.textLabel.text=[NSString stringWithFormat:@"Độ trong suốt: %ld%%",(long)value];
 for(UIView *v in glassViews.allObjects)[v setNeedsLayout];
}
- (void)applyPreset:(BOOL)classic{
 [D() setInteger:classic?88:95 forKey:IN];[D() setInteger:classic?44:65 forKey:BI];[D() setInteger:85 forKey:SI];
 [D() setBool:!classic forKey:SG];[self.tableView reloadData];for(UIView *v in glassViews.allObjects)[v setNeedsLayout];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];
 if(p.section==0&&p.row==6){UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Mức kính" message:@"Giữ nguyên Face ID và công tắc ô nhập / bong bóng." preferredStyle:UIAlertControllerStyleAlert];
 [a addAction:[UIAlertAction actionWithTitle:@"Mặc định mới" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){[self applyPreset:NO];}]];
 [a addAction:[UIAlertAction actionWithTitle:@"Mức Beta 10" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){[self applyPreset:YES];}]];
 [a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];[self presentViewController:a animated:YES completion:nil];return;}if(p.section!=2)return;
 NSString *report=[NSString stringWithFormat:@"LEM Beta 12\\nHook: %@\\nDisplayed: %@\\nSurfaces:\\n%@",[installedGlass componentsJoinedByString:@", "],[[activeGlass allObjects] componentsJoinedByString:@", "],[[surfaceLog array] componentsJoinedByString:@"\\n"]];
 UIPasteboard.generalPasteboard.string=report;
 UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Đã sao chép" message:@"Gửi nội dung chẩn đoán cho em sau khi mở màn hình chat." preferredStyle:UIAlertControllerStyleAlert];[a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];[self presentViewController:a animated:YES completion:nil];
}
- (void)change:(UISwitch *)sw{
 if(sw.tag==0||sw.tag==2||sw.tag==4){
 [D() setBool:sw.on forKey:sw.tag==0?G:sw.tag==2?BG:SG];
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
 if(![D() boolForKey:L]||!vc.isViewLoaded)return;
 UIView *v=vc.view;UIView *shield=objc_getAssociatedObject(vc,&kShield);
 if(!shield){
 shield=[[UIView alloc]initWithFrame:v.bounds];shield.backgroundColor=UIColor.blackColor;shield.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;shield.accessibilityViewIsModal=YES;
 UIButton *button=[UIButton buttonWithType:UIButtonTypeSystem];[button setTitle:@"Mở khóa bằng Face ID" forState:UIControlStateNormal];button.titleLabel.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];[button addTarget:vc action:@selector(lemRetryFaceID:) forControlEvents:UIControlEventTouchUpInside];button.translatesAutoresizingMaskIntoConstraints=NO;[shield addSubview:button];[NSLayoutConstraint activateConstraints:@[[button.centerXAnchor constraintEqualToAnchor:shield.centerXAnchor],[button.centerYAnchor constraintEqualToAnchor:shield.centerYAnchor]]];
 objc_setAssociatedObject(vc,&kShield,shield,1);
 }
 if(shield.superview!=v)[v addSubview:shield];else [v bringSubviewToFront:shield];
}
static void auth(UIViewController *vc){
 if(![D() boolForKey:L])return;if(!objc_getAssociatedObject(vc,&kShield)||objc_getAssociatedObject(vc,&kContext))return;
 LAContext *ctx=[LAContext new];NSError *err=nil;if(![ctx canEvaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics error:&err]||ctx.biometryType!=LABiometryTypeFaceID)return;
 objc_setAssociatedObject(vc,&kContext,ctx,1);__weak UIViewController *w=vc;
 [ctx evaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics localizedReason:@"Mở màn hình trò chuyện" reply:^(BOOL ok,NSError *error){dispatch_async(dispatch_get_main_queue(),^{UIViewController *strong=w;if(!strong)return; if(objc_getAssociatedObject(strong,&kContext)!=ctx)return;objc_setAssociatedObject(strong,&kContext,nil,1);if(ok){UIView *v=objc_getAssociatedObject(strong,&kShield);[v removeFromSuperview];objc_setAssociatedObject(strong,&kShield,nil,1);}});}];
}
static BOOL chatHook(const char *name){
 Class c=objc_getClass(name);if(!c||![c isSubclassOfClass:UIViewController.class])return NO;
 class_addMethod(c,@selector(lemRetryFaceID:),(IMP)retry,"v@:@");
 SEL before=@selector(viewWillAppear:),after=@selector(viewDidAppear:);
 Method m=class_getInstanceMethod(c,before),n=class_getInstanceMethod(c,after);if(!m||!n)return NO;
 IMP prev=method_getImplementation(m),next=method_getImplementation(n);
 installIMP(c,before,imp_implementationWithBlock(^(UIViewController *vc,BOOL animated){((void(*)(id,SEL,BOOL))prev)(vc,before,animated);cover(vc);}),m);
 return installIMP(c,after,imp_implementationWithBlock(^(UIViewController *vc,BOOL animated){((void(*)(id,SEL,BOOL))next)(vc,after,animated);cover(vc);auth(vc);}),n);
}
__attribute__((constructor)) static void install(void){dispatch_async(dispatch_get_main_queue(), ^{
 [D() removeObjectForKey:@"lem.extras.bubble"];
 menuHook();
 [D() registerDefaults:@{BG:@YES,SG:@YES,IN:@95,BI:@65,SI:@85}];activeGlass=[NSMutableSet new];installedGlass=[NSMutableArray new];clearedViews=[NSHashTable weakObjectsHashTable];touchedLayers=[NSHashTable weakObjectsHashTable];glassViews=[NSHashTable weakObjectsHashTable];surfaceViews=[NSHashTable weakObjectsHashTable];searchFields=[NSHashTable weakObjectsHashTable];clippedBackgrounds=[NSHashTable weakObjectsHashTable];surfaceLog=[NSMutableOrderedSet new];
 const char *targets[]={"LSComposerTextViewStackView","MSGThreadComposerBarPillView","HCHKitMessagesViews.HCHKitComposerTextView","_TtC19HCHKitMessagesViews22HCHKitComposerTextView","MSGMessageBubbleView","HCHKitUIFoundation.HCHKitUserBubbleGradientView","_TtC18HCHKitUIFoundation28HCHKitUserBubbleGradientView","HCHKitUIFoundation.HCHKitBubbleView","_TtC18HCHKitUIFoundation16HCHKitBubbleView","MDSSearchBar","MSGUniversalUISearchBar","MSGUniversalUISwiftSearchBar","_TtC28MSGUniversalUISwiftSearchBar28MSGUniversalUISwiftSearchBar","MSGInboxUnitPositionSearchBar","LSSearchContainerView","HCHKitConnectorsViews.HCHKitConnectorSearchFieldView","MSGAskMetaAISearchBarButton.MSGAskMetaAISearchBarButton"};
 NSMutableSet *seen=[NSMutableSet new];NSUInteger hits=0;for(NSUInteger i=0;i<sizeof(targets)/sizeof(targets[0]);i++){Class c=objc_getClass(targets[i]);if(!c)continue;NSString *name=NSStringFromClass(c);if([seen containsObject:name])continue;[seen addObject:name];if(viewHook(targets[i])){hits++;[installedGlass addObject:name];}}
 BOOL locked=chatHook("MSGThreadViewController");if(!locked)locked=chatHook("HCHKitChatScreen.HCHKitChatViewController");
 NSLog(@"[LEM Mod Beta12] glass=%lu chat=%d",(unsigned long)hits,locked);
 });}
