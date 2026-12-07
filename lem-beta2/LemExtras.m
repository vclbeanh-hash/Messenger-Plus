#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <dispatch/dispatch.h>
@interface NSObject (LEMGlassFactory)
+ (id)effectWithStyle:(NSInteger)style;
@end
static NSString *const G=@"lem.extras.glass", *const B=@"lem.extras.bubble";
static char kMenu,kGlass,kOriginal,kApplied,kSelected;
static IMP oldSettings,oldBubble,oldComposer;
static NSUserDefaults *D(void){return NSUserDefaults.standardUserDefaults;}
static UIColor *color(NSInteger c){
 switch(c){case 1:return [UIColor colorWithRed:.12 green:.52 blue:.96 alpha:1];case 2:return [UIColor colorWithRed:.49 green:.27 blue:.80 alpha:1];case 3:return [UIColor colorWithRed:.80 green:.26 blue:.47 alpha:1];case 4:return [UIColor colorWithRed:.06 green:.54 blue:.37 alpha:1];case 5:return [UIColor colorWithRed:.55 green:.39 blue:.17 alpha:1];default:return nil;}
}
static void bubble(UIView *self,SEL s){
 ((void(*)(id,SEL))oldBubble)(self,s);
 NSInteger v=[D() integerForKey:B]; UIColor *prev=objc_getAssociatedObject(self,&kOriginal), *applied=objc_getAssociatedObject(self,&kApplied), *current=self.backgroundColor;
 if(!v){if(prev && current==applied)self.backgroundColor=prev;objc_setAssociatedObject(self,&kOriginal,nil,1);objc_setAssociatedObject(self,&kApplied,nil,1);return;}
 CGFloat r,g,b,a;if(!current || ![current getRed:&r green:&g blue:&b alpha:&a] || a<.9)return;
 if(MAX(MAX(r,g),b)-MIN(MIN(r,g),b)<.25)return;
 if(current==applied && [objc_getAssociatedObject(self,&kSelected) integerValue]==v)return;
 if(current!=applied)objc_setAssociatedObject(self,&kOriginal,current,1);
 UIColor *chosen=color(v);if(chosen){self.backgroundColor=chosen;objc_setAssociatedObject(self,&kApplied,chosen,1);objc_setAssociatedObject(self,&kSelected,@(v),1);}
}
static void composer(UIView *self,SEL s){
 ((void(*)(id,SEL))oldComposer)(self,s);
 UIVisualEffectView *effectView=objc_getAssociatedObject(self,&kGlass);
 if(![D() integerForKey:G]){if(effectView){[effectView removeFromSuperview];objc_setAssociatedObject(self,&kGlass,nil,1);}return;}
 Class glass=objc_getClass("UIGlassEffect");if(!glass || ![(id)glass respondsToSelector:@selector(effectWithStyle:)])return;
 if(!effectView){UIVisualEffect *effect=[(id)glass effectWithStyle:0];if(!effect)return;effectView=[[UIVisualEffectView alloc] initWithEffect:effect];effectView.userInteractionEnabled=NO;effectView.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;[self insertSubview:effectView atIndex:0];objc_setAssociatedObject(self,&kGlass,effectView,1);}
 effectView.frame=self.bounds;
}
static void menu(UIViewController *self,SEL s,id sender){
 if(self.presentedViewController)return;
 UIAlertController *a=[UIAlertController alertControllerWithTitle:@"LEM Plus • Beta 2" message:@"Mở lại cuộc chat để áp dụng. Chỉ đổi bong bóng màu đơn; kính có thể bị nền Messenger che." preferredStyle:UIAlertControllerStyleAlert];
 NSInteger g=[D() integerForKey:G];
 [a addAction:[UIAlertAction actionWithTitle:g?@"Tắt kính thanh soạn tin":@"Bật kính thanh soạn tin" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){[D() setInteger:!g forKey:G];}]];
 NSArray *names=@[@"Màu mặc định",@"Xanh dương",@"Tím",@"Hồng",@"Xanh ngọc",@"Vàng đồng"];
 for(NSInteger i=0;i<6;i++) [a addAction:[UIAlertAction actionWithTitle:names[i] style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){[D() setInteger:i forKey:B];}]];
 [a addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
 [self presentViewController:a animated:YES completion:nil];
}
static void settings(UIViewController *self,SEL s,BOOL animated){
 ((void(*)(id,SEL,BOOL))oldSettings)(self,s,animated);
 if(objc_getAssociatedObject(self,&kMenu)||!self.navigationController)return;
 UINavigationItem *nav=self.navigationItem;
 UIBarButtonItem *button=[[UIBarButtonItem alloc] initWithTitle:@"LEM+" style:UIBarButtonItemStylePlain target:self action:@selector(lemExtrasOpen:)];
 NSArray *items=nav.rightBarButtonItems;
 [nav setRightBarButtonItems:items?[@[button] arrayByAddingObjectsFromArray:items]:@[button] animated:NO];objc_setAssociatedObject(self,&kMenu,button,1);
}
static BOOL hook(Class cls,SEL sel,IMP replacement,IMP *original){
 if(!cls)return NO;Method m=class_getInstanceMethod(cls,sel);if(!m)return NO;*original=method_getImplementation(m);if(!*original)return NO;
 if(!class_addMethod(cls,sel,replacement,method_getTypeEncoding(m)))method_setImplementation(m,replacement);return YES;
}
__attribute__((constructor)) static void install(void){dispatch_async(dispatch_get_main_queue(), ^{
 Class c=objc_getClass("MSGPSettingsController");if(!c)c=objc_getClass("MSGPSettingsMenuController");
 if(c){class_addMethod(c,@selector(lemExtrasOpen:),(IMP)menu,"v@:@");hook(c,@selector(viewDidAppear:),(IMP)settings,&oldSettings);}
 hook(objc_getClass("MSGMessageBubbleView"),@selector(layoutSubviews),(IMP)bubble,&oldBubble);
 hook(objc_getClass("LSComposerComponentStackView"),@selector(layoutSubviews),(IMP)composer,&oldComposer);
 NSLog(@"[LEM Extras] settings=%d bubble=%d composer=%d",oldSettings!=0,oldBubble!=0,oldComposer!=0);
 });}
