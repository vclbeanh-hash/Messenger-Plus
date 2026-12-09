#import <UIKit/UIKit.h>
#import <PhotosUI/PhotosUI.h>
#import <CommonCrypto/CommonDigest.h>
#import <objc/runtime.h>
#import "MSGPPrefs.h"
extern NSString *LEMVerifiedChatIdentity(UIViewController *vc);
static char kState,kGesture,kPicker;
static NSString *const ChatOn=@"lem.wallpaper.chat";
static NSString *status=@"Chưa mở chat";
@interface LEMChatWallpaperState : NSObject
@property(nonatomic,copy) NSString *identity;
@property(nonatomic,strong) UIImageView *image;
@property(nonatomic,strong) NSMapTable<UIView *,id> *fills;
@property(nonatomic,weak) UIScrollView *list;
@property(nonatomic) NSTimeInterval lastCheck;
@end
@implementation LEMChatWallpaperState
@end
static NSURL *chatImageURL(NSString *identity){
    NSData *bytes=[identity dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];CC_SHA256(bytes.bytes,(CC_LONG)bytes.length,digest);
    NSMutableString *name=[NSMutableString new];for(NSUInteger i=0;i<sizeof(digest);i++)[name appendFormat:@"%02x",digest[i]];
    NSURL *base=[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *dir=[base URLByAppendingPathComponent:@"LEMMod/chat-wallpapers" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];
    [dir setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
    return [dir URLByAppendingPathComponent:[name stringByAppendingString:@".jpg"]];
}
static BOOL chatMarker(UIView *v,NSUInteger depth,NSUInteger *budget){
    if(!v||!*budget||depth>12)return NO;(*budget)--;
    NSString *n=NSStringFromClass(v.class);
    if([n isEqualToString:@"MSGMessageBubbleView"]||[n hasSuffix:@".HCHKitBubbleView"]||[n containsString:@"HCHKitUserBubbleGradientView"])return YES;
    for(UIView *c in v.subviews)if(chatMarker(c,depth+1,budget))return YES;
    return NO;
}
static UIScrollView *chatList(UIView *v,UIView *root,NSUInteger depth,NSUInteger *budget){
    if(!v||!*budget||depth>20||v.hidden||v.alpha<.01||[v isKindOfClass:UIVisualEffectView.class])return nil;(*budget)--;
    if([v isKindOfClass:UIScrollView.class]&&v.bounds.size.width>=root.bounds.size.width*.85&&v.bounds.size.height>=root.bounds.size.height*.45){
        NSUInteger b=1800;if(chatMarker(v,0,&b))return (UIScrollView *)v;
    }
    for(UIView *c in v.subviews){UIScrollView *found=chatList(c,root,depth+1,budget);if(found)return found;}
    return nil;
}
static void clearFill(UIView *v,LEMChatWallpaperState *state){
    if(!v)return;
    UIColor *color=v.backgroundColor;
    if(color&&CGColorGetAlpha(color.CGColor)>.01){
        if(![state.fills objectForKey:v])[state.fills setObject:color forKey:v];
        v.backgroundColor=UIColor.clearColor;
    }
}
void LEMChatWallpaperRestore(UIViewController *vc){
    LEMChatWallpaperState *s=objc_getAssociatedObject(vc,&kState);if(!s)return;
    [s.image removeFromSuperview];
    for(UIView *v in s.fills.keyEnumerator){UIColor *old=[s.fills objectForKey:v];if([v.backgroundColor isEqual:UIColor.clearColor])v.backgroundColor=old;}
    objc_setAssociatedObject(vc,&kState,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
void LEMChatWallpaperApply(UIViewController *vc){
    if(!NSThread.isMainThread||!vc.viewIfLoaded.window)return;
    BOOL enabled=[MSGPPrefs.shared boolForKey:ChatOn];
    UIGestureRecognizer *g=objc_getAssociatedObject(vc,&kGesture);g.enabled=enabled;
    LEMChatWallpaperState *s=objc_getAssociatedObject(vc,&kState);
    if(!enabled){if(s)LEMChatWallpaperRestore(vc);status=@"OFF";return;}
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    if(s&&now-s.lastCheck<.4)return;
    NSString *identity=LEMVerifiedChatIdentity(vc);
    if(!identity){LEMChatWallpaperRestore(vc);status=@"Chưa xác minh chat";return;}
    if(s&&![s.identity isEqual:identity]){LEMChatWallpaperRestore(vc);s=nil;}
    if(!s){
        s=[LEMChatWallpaperState new];s.identity=identity;s.fills=[NSMapTable weakToStrongObjectsMapTable];
        objc_setAssociatedObject(vc,&kState,s,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIImage *img=[UIImage imageWithContentsOfFile:chatImageURL(identity).path];
        if(img){
            s.image=[[UIImageView alloc]initWithImage:img];s.image.contentMode=UIViewContentModeScaleAspectFill;s.image.clipsToBounds=YES;s.image.userInteractionEnabled=NO;s.image.accessibilityElementsHidden=YES;
        }
    }
    s.lastCheck=now;if(!s.image){status=@"Chat chưa chọn ảnh";return;}
    UIView *root=vc.view;UIScrollView *list=s.list;
    if(!list||![list isDescendantOfView:root]){NSUInteger budget=3500;list=chatList(root,root,0,&budget);s.list=list;}
    if(!list){status=@"Chưa nhận diện được danh sách tin nhắn";return;}
    s.image.frame=root.bounds;s.image.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    if(s.image.superview!=root)[root insertSubview:s.image atIndex:0];
    else if(root.subviews.firstObject!=s.image)[root sendSubviewToBack:s.image];
    for(UIView *v=list;v&&v!=root;v=v.superview)clearFill(v,s);
    if([list isKindOfClass:UITableView.class])clearFill(((UITableView *)list).backgroundView,s);
    else if([list isKindOfClass:UICollectionView.class])clearFill(((UICollectionView *)list).backgroundView,s);
    status=[NSString stringWithFormat:@"Đã đặt ảnh | %@",NSStringFromClass(list.class)];
}
@interface LEMChatWallpaperPicker : NSObject <PHPickerViewControllerDelegate>
@property(nonatomic,weak) UIViewController *owner;
@property(nonatomic,copy) NSString *identity;
@end
@implementation LEMChatWallpaperPicker
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results{
    [picker dismissViewControllerAnimated:YES completion:nil];
    NSItemProvider *provider=results.firstObject.itemProvider;
    if(![provider canLoadObjectOfClass:UIImage.class])return;
    [provider loadObjectOfClass:UIImage.class completionHandler:^(id<NSItemProviderReading> object,NSError *error){
        if(![object isKindOfClass:UIImage.class])return;
        UIImage *img=(UIImage *)object;CGFloat longest=MAX(img.size.width,img.size.height);if(longest<=0)return;
        CGFloat ratio=MIN(1,1440.0/longest);CGSize size=CGSizeMake(MAX(1,img.size.width*ratio),MAX(1,img.size.height*ratio));
        UIGraphicsImageRendererFormat *fmt=[UIGraphicsImageRendererFormat defaultFormat];fmt.scale=1;fmt.opaque=YES;
        UIImage *normalized=[[[UIGraphicsImageRenderer alloc]initWithSize:size format:fmt] imageWithActions:^(UIGraphicsImageRendererContext *ctx){[img drawInRect:(CGRect){CGPointZero,size}];}];
        NSData *data=UIImageJPEGRepresentation(normalized,.88);
        if(!data||![data writeToURL:chatImageURL(self.identity) atomically:YES])return;
        dispatch_async(dispatch_get_main_queue(),^{
            UIViewController *vc=self.owner;if(vc&&[LEMVerifiedChatIdentity(vc) isEqual:self.identity]){LEMChatWallpaperRestore(vc);LEMChatWallpaperApply(vc);}
        });
    }];
}
@end
@interface LEMChatWallpaperGestureTarget : NSObject
- (void)choose:(UILongPressGestureRecognizer *)g;
@end
@implementation LEMChatWallpaperGestureTarget
- (void)choose:(UILongPressGestureRecognizer *)g{
    if(g.state!=UIGestureRecognizerStateBegan||![MSGPPrefs.shared boolForKey:ChatOn])return;
    UIResponder *responder=g.view;
    while(responder&&![responder isKindOfClass:UIViewController.class])responder=responder.nextResponder;
    UIViewController *vc=(UIViewController *)responder;if(!vc||vc.presentedViewController)return;
    NSString *identity=LEMVerifiedChatIdentity(vc);
    if(!identity){
        UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"Wallpaper Pro" message:@"Chưa xác minh được cuộc trò chuyện." preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];[vc presentViewController:alert animated:YES completion:nil];return;
    }
    UIAlertController *menu=[UIAlertController alertControllerWithTitle:@"Ảnh nền chat này" message:@"Lưu riêng trên máy, không gửi tới người trò chuyện." preferredStyle:UIAlertControllerStyleAlert];
    __weak UIViewController *weakVC=vc;
    [menu addAction:[UIAlertAction actionWithTitle:@"Chọn ảnh" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
        UIViewController *owner=weakVC;if(!owner)return;
        LEMChatWallpaperPicker *delegate=[LEMChatWallpaperPicker new];delegate.owner=owner;delegate.identity=identity;
        objc_setAssociatedObject(owner,&kPicker,delegate,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        PHPickerConfiguration *cfg=[[PHPickerConfiguration alloc]init];cfg.filter=PHPickerFilter.imagesFilter;cfg.selectionLimit=1;
        PHPickerViewController *picker=[[PHPickerViewController alloc]initWithConfiguration:cfg];picker.delegate=delegate;
        dispatch_async(dispatch_get_main_queue(),^{[owner presentViewController:picker animated:YES completion:nil];});
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:@"Xóa ảnh riêng" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a){
        [NSFileManager.defaultManager removeItemAtURL:chatImageURL(identity) error:nil];LEMChatWallpaperRestore(weakVC);LEMChatWallpaperApply(weakVC);
    }]];
    [menu addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];[vc presentViewController:menu animated:YES completion:nil];
}
@end
void LEMChatWallpaperAttach(UIViewController *vc){
    if(!vc.isViewLoaded)return;
    UILongPressGestureRecognizer *g=objc_getAssociatedObject(vc,&kGesture);
    if(!g){static LEMChatWallpaperGestureTarget *target; if(!target)target=[LEMChatWallpaperGestureTarget new];
        g=[[UILongPressGestureRecognizer alloc]initWithTarget:target action:@selector(choose:)];g.numberOfTouchesRequired=3;g.minimumPressDuration=.7;g.cancelsTouchesInView=NO;
        [vc.view addGestureRecognizer:g];objc_setAssociatedObject(vc,&kGesture,g,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    g.enabled=[MSGPPrefs.shared boolForKey:ChatOn];
}
NSString *LEMChatWallpaperReport(void){return [NSString stringWithFormat:@"Wallpaper chat: %@ | %@",[MSGPPrefs.shared boolForKey:ChatOn]?@"ON":@"OFF",status];}
