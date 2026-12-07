#import <UIKit/UIKit.h>
#import <LocalAuthentication/LocalAuthentication.h>
#import <objc/runtime.h>
#import <dispatch/dispatch.h>
@interface NSObject (LEMGlassFactory)
+ (id)effectWithStyle:(NSInteger)style;
@end
static NSString *const G=@"lem.extras.glass", *const B=@"lem.extras.bubble", *const L=@"lem.extras.lockBeta3";
static char kMenu,kGlass,kOriginal,kApplied,kSelected,kShield,kContext;
static NSUserDefaults *D(void){return NSUserDefaults.standardUserDefaults;}
static UIColor *tone(NSInteger n){
 switch(n){case 1:return [UIColor colorWithRed:.12 green:.52 blue:.96 alpha:1];case 2:return [UIColor colorWithRed:.49 green:.27 blue:.80 alpha:1];case 3:return [UIColor colorWithRed:.80 green:.26 blue:.47 alpha:1];case 4:return [UIColor colorWithRed:.06 green:.54 blue:.37 alpha:1];case 5:return [UIColor colorWithRed:.55 green:.39 blue:.17 alpha:1];default:return nil;}
}
static BOOL installIMP(Class c,SEL sel,IMP newIMP,Method m){
 if(!c||!m||!newIMP)return NO;
 if(!class_addMethod(c,sel,newIMP,method_getTypeEncoding(m)))method_setImplementation(m,newIMP);
 return YES;
}
static void refresh(UIView *view){if(!view)return;[view setNeedsLayout];for(UIView *sub in view.subviews)refresh(sub);}
static void applyGlass(UIView *v){
 UIVisualEffectView *fx=objc_getAssociatedObject(v,&kGlass);
 if(![D() boolForKey:G]){if(fx){[fx removeFromSuperview];objc_setAssociatedObject(v,&kGlass,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}return;}
 Class cls=objc_getClass("UIGlassEffect");if(!cls||![(id)cls respondsToSelector:@selector(effectWithStyle:)])return;
 if(!fx){UIVisualEffect *effect=[(id)cls effectWithStyle:0];if(!effect)return;fx=[[UIVisualEffectView alloc]initWithEffect:effect];fx.userInteractionEnabled=NO;fx.accessibilityElementsHidden=YES;fx.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;fx.layer.cornerRadius=v.layer.cornerRadius;fx.clipsToBounds=YES;[v insertSubview:fx atIndex:0];objc_setAssociatedObject(v,&kGlass,fx,OBJC_ASSOCIATION_RETAIN_NONATOMIC);}
 fx.frame=v.bounds;
}
static void applyBubble(UIView *v){
 NSInteger n=[D() integerForKey:B];UIColor *prev=objc_getAssociatedObject(v,&kOriginal),*applied=objc_getAssociatedObject(v,&kApplied),*now=v.backgroundColor;
 if(!n){if(prev&&[now isEqual:applied])v.backgroundColor=prev;objc_setAssociatedObject(v,&kOriginal,nil,1);objc_setAssociatedObject(v,&kApplied,nil,1);return;}
 CGFloat r,g,b,a;if(!now||![now getRed:&r green:&g blue:&b alpha:&a]||a<.9)return;
 if(MAX(MAX(r,g),b)-MIN(MIN(r,g),b)<.25)return;
 if([now isEqual:applied]&&[objc_getAssociatedObject(v,&kSelected) integerValue]==n)return;
 if(![now isEqual:applied])objc_setAssociatedObject(v,&kOriginal,now,1);
 UIColor *c=tone(n);if(c){v.backgroundColor=c;objc_setAssociatedObject(v,&kApplied,c,1);objc_setAssociatedObject(v,&kSelected,@(n),1);}
}
static BOOL viewHook(const char *name,BOOL bubble){
 Class c=objc_getClass(name);if(!c||![c isSubclassOfClass:UIView.class])return NO;SEL s=@selector(layoutSubviews);Method m=class_getInstanceMethod(c,s);if(!m)return NO;IMP old=method_getImplementation(m);
 return installIMP(c,s,imp_implementationWithBlock(^(UIView *v){((void(*)(id,SEL))old)(v,s);if(bubble)applyBubble(v);else applyGlass(v);}),m);
}
static void openMenu(UIViewController *self,SEL s,id sender){
 if(self.presentedViewController)return;
 UIAlertController *a=[UIAlertController alertControllerWithTitle:@"LEM+ • Beta 3" message:@"Kính mở rộng và khóa màn hình chat đang thử nghiệm. Chưa hỗ trợ tự gửi hoặc khóa riêng từng người." preferredStyle:UIAlertControllerStyleAlert];
 BOOL g=[D() boolForKey:G], l=[D() boolForKey:L];
 [a addAction:[UIAlertAction actionWithTitle:g?@"Tắt Liquid Glass mở rộng":@"Bật Liquid Glass mở rộng" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){[D() setBool:!g forKey:G];refresh(self.view.window);}]];
 [a addAction:[UIAlertAction actionWithTitle:l?@"Tắt khóa chat Face ID":@"Bật khóa chat Face ID (thử nghiệm)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){
 if(l){[D() setBool:NO forKey:L];return;}
 LAContext *ctx=[LAContext new];NSError *err=nil;
 if(![ctx canEvaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics error:&err]||ctx.biometryType!=LABiometryTypeFaceID){
 UIAlertController *m=[UIAlertController alertControllerWithTitle:@"Không thể bật Face ID" message:@"Hãy thiết lập Face ID trên iPhone trước." preferredStyle:UIAlertControllerStyleAlert];[m addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];dispatch_async(dispatch_get_main_queue(),^{[self presentViewController:m animated:YES completion:nil];});return;}
 [ctx evaluatePolicy:LAPolicyDeviceOwnerAuthenticationWithBiometrics localizedReason:@"Bật khóa màn hình chat LEM+" reply:^(BOOL ok,NSError *e){if(ok)dispatch_async(dispatch_get_main_queue(),^{[D() setBool:YES forKey:L];});}];
 }]];
 NSArray *names=@[@"Màu chat mặc định",@"Xanh dương",@"Tím",@"Hồng",@"Xanh ngọc",@"Vàng đồng"];
 for(NSInteger i=0;i<6;i++)[a addAction:[UIAlertAction actionWithTitle:names[i] style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){[D() setInteger:i forKey:B];refresh(self.view.window);}]];
 [a addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
 [self presentViewController:a animated:YES completion:nil];
}
static void addMenu(UIViewController *self){
 UINavigationItem *nav=self.navigationItem;if(!nav)return;
 UIBarButtonItem *button=objc_getAssociatedObject(self,&kMenu);
 if(!button){button=[[UIBarButtonItem alloc]initWithTitle:@"LEM+" style:UIBarButtonItemStylePlain target:self action:@selector(lemExtrasOpen:)];objc_setAssociatedObject(self,&kMenu,button,1);}
 NSArray *items=nav.rightBarButtonItems?:@[];
 if(![items containsObject:button])[nav setRightBarButtonItems:[@[button] arrayByAddingObjectsFromArray:items] animated:NO];
}
static void menuHook(void){
 Class c=objc_getClass("MSGPSettingsMenuController");if(!c)return;class_addMethod(c,@selector(lemExtrasOpen:),(IMP)openMenu,"v@:@");
 SEL s=@selector(viewDidAppear:);Method m=class_getInstanceMethod(c,s);if(!m)return;IMP old=method_getImplementation(m);
 installIMP(c,s,imp_implementationWithBlock(^(UIViewController *vc,BOOL animated){((void(*)(id,SEL,BOOL))old)(vc,s,animated);addMenu(vc);}),m);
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
 menuHook();
 BOOL a=viewHook("LSComposerView",NO),b=viewHook("MSGThreadComposerBarPillView",NO),c=viewHook("HCHKitChatScreen.HCHKitChatComposerBackdropView",NO);
 viewHook("UINavigationBar",NO);viewHook("UITabBar",NO);viewHook("MSGMessageBubbleView",YES);
 BOOL locked=chatHook("MSGThreadViewController");
 if(!locked)locked=chatHook("HCHKitChatScreen.HCHKitChatViewController");
 NSLog(@"[LEM Beta3] menu=%@ glass=%d/%d/%d chat=%d",objc_getClass("MSGPSettingsMenuController"),a,b,c,locked);
 });}
