#import <UIKit/UIKit.h>
#import "MSGPPrefs.h"
@interface LEMGlassControls : UIViewController
@end
@implementation LEMGlassControls
- (void)viewDidLoad{
    [super viewDidLoad];self.title=@"Liquid Glass 2.0";self.view.backgroundColor=UIColor.systemBackgroundColor;
    UIStackView *stack=[UIStackView new];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=16;stack.translatesAutoresizingMaskIntoConstraints=NO;
    [self.view addSubview:stack];
    UILayoutGuide *safe=self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:safe.topAnchor constant:20],[stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],[stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20]]];
    NSArray *names=@[@"Màu nền còn lại của bong bóng",@"Màu nền còn lại của ô nhập",@"Độ sáng viền kính"];
    NSArray *keys=@[@"lem.glass.bubbleFill",@"lem.glass.inputFill",@"lem.glass.edge"];
    for(NSUInteger i=0;i<keys.count;i++){
        UILabel *label=[UILabel new];label.text=names[i];label.numberOfLines=0;[stack addArrangedSubview:label];
        UISlider *slider=[UISlider new];slider.minimumValue=0;slider.maximumValue=1;slider.value=[MSGPPrefs.shared doubleForKey:keys[i]];slider.tag=(NSInteger)i;
        [slider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel];[stack addArrangedSubview:slider];
    }
    UILabel *hint=[UILabel new];hint.text=@"Kéo về trái để giảm lớp màu, giữ hiệu ứng kính gốc Apple. Pure Glass giảm thêm lớp màu. Thay đổi được lưu khi thả thanh trượt.";hint.numberOfLines=0;hint.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];hint.textColor=UIColor.secondaryLabelColor;[stack addArrangedSubview:hint];
    UIButton *reset=[UIButton buttonWithType:UIButtonTypeSystem];[reset setTitle:@"Khôi phục mức Beta 7" forState:UIControlStateNormal];[reset addTarget:self action:@selector(reset:) forControlEvents:UIControlEventTouchUpInside];[stack addArrangedSubview:reset];
}
- (void)sliderChanged:(UISlider *)sender{
    NSArray *keys=@[@"lem.glass.bubbleFill",@"lem.glass.inputFill",@"lem.glass.edge"];
    if(sender.tag<0||sender.tag>2)return;[MSGPPrefs.shared setDouble:sender.value forKey:keys[(NSUInteger)sender.tag]];[MSGPPrefs.shared commit];
}
- (void)reset:(UIButton *)sender{
    [MSGPPrefs.shared setDouble:.56 forKey:@"lem.glass.bubbleFill"];[MSGPPrefs.shared setDouble:.12 forKey:@"lem.glass.inputFill"];[MSGPPrefs.shared setDouble:0 forKey:@"lem.glass.edge"];[MSGPPrefs.shared setBool:NO forKey:@"lem.glass.pure"];[MSGPPrefs.shared commit];[self.navigationController popViewControllerAnimated:YES];
}
@end
UIViewController *LEMGlassSettings(void){return [LEMGlassControls new];}
