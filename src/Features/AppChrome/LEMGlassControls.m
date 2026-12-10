#import <UIKit/UIKit.h>
#import "MSGPPrefs.h"
static NSArray<NSString *> *glassKeys(void){
    return @[@"lem.glass.bubbleFill",@"lem.glass.inputFill",@"lem.glass.edge",@"lem.glass.titleClarity",@"lem.glass.callsClarity",@"lem.glass.headerEdge",@"lem.rainbow.speed",@"lem.rainbow.intensity",@"lem.rainbow.transparency"];
}
@interface LEMGlassControls : UIViewController
@property(nonatomic,strong) NSMutableArray<UILabel *> *values;
@property(nonatomic,strong) NSMutableArray<UISlider *> *sliders;
@end
@implementation LEMGlassControls
- (void)viewDidLoad{
    [super viewDidLoad];self.title=@"Rainbow Glass 1.0";self.view.backgroundColor=UIColor.systemBackgroundColor;
    self.values=[NSMutableArray new];self.sliders=[NSMutableArray new];
    UIScrollView *scroll=[UIScrollView new];scroll.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:scroll];
    UIStackView *stack=[UIStackView new];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=12;stack.translatesAutoresizingMaskIntoConstraints=NO;[scroll addSubview:stack];
    UILayoutGuide *safe=self.view.safeAreaLayoutGuide,*content=scroll.contentLayoutGuide,*frame=scroll.frameLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[[scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],[scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],[scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],[scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],[stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:20],[stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-24],[stack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:20],[stack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-20],[stack.widthAnchor constraintEqualToAnchor:frame.widthAnchor constant:-40]]];
    NSArray *names=@[@"Màu nền còn lại của bong bóng",@"Màu nền còn lại của ô nhập",@"Độ sáng viền kính",@"Độ trong kính avatar + tên",@"Độ trong kính gọi thoại + video",@"Độ sáng viền header",@"Tốc độ chuyển màu",@"Cường độ cầu vồng",@"Độ trong màu nền cầu vồng"];
    NSArray *keys=glassKeys();
    for(NSUInteger i=0;i<keys.count;i++){
        if(i==0||i==3||i==6){
            UILabel *heading=[UILabel new];heading.text=i==0?@"KÍNH TIN NHẮN":(i==3?@"KÍNH HEADER CỐ ĐỊNH":@"RAINBOW GLASS");heading.font=[UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];heading.textColor=UIColor.secondaryLabelColor;[stack addArrangedSubview:heading];
        }
        UILabel *label=[UILabel new];label.text=names[i];label.numberOfLines=0;
        UILabel *value=[UILabel new];value.font=[UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightMedium];value.textColor=UIColor.secondaryLabelColor;
        [value setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        UIStackView *row=[[UIStackView alloc]initWithArrangedSubviews:@[label,value]];row.alignment=UIStackViewAlignmentCenter;row.spacing=8;[stack addArrangedSubview:row];
        UISlider *slider=[UISlider new];slider.minimumValue=0;slider.maximumValue=1;slider.value=[MSGPPrefs.shared doubleForKey:keys[i]];slider.tag=(NSInteger)i;
        slider.accessibilityLabel=names[i];value.text=[NSString stringWithFormat:@"%.0f%%",slider.value*100];
        [self.values addObject:value];[self.sliders addObject:slider];
        [slider addTarget:self action:@selector(sliderPreview:) forControlEvents:UIControlEventValueChanged];
        [slider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventTouchUpInside|UIControlEventTouchUpOutside|UIControlEventTouchCancel];[stack addArrangedSubview:slider];
    }
    UILabel *hint=[UILabel new];hint.text=@"Với bong bóng và ô nhập: kéo trái để bớt màu nền. Với header: kéo phải để tăng độ trong; mức 50% trở lên dùng native Clear Glass khi được hỗ trợ. Pure Glass có thể nâng độ trong header lên tối thiểu 92%. Mức 100% vẫn giữ hiệu ứng khúc xạ và viền native. Lưu khi thả thanh trượt.";hint.numberOfLines=0;hint.font=[UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];hint.textColor=UIColor.secondaryLabelColor;[stack addArrangedSubview:hint];
    UIButton *reset=[UIButton buttonWithType:UIButtonTypeSystem];[reset setTitle:@"Khôi phục mặc định kính header" forState:UIControlStateNormal];[reset addTarget:self action:@selector(resetHeader:) forControlEvents:UIControlEventTouchUpInside];[stack addArrangedSubview:reset];
    UIButton *all=[UIButton buttonWithType:UIButtonTypeSystem];[all setTitle:@"Khôi phục kính tin nhắn Beta 7" forState:UIControlStateNormal];[all addTarget:self action:@selector(reset:) forControlEvents:UIControlEventTouchUpInside];[stack addArrangedSubview:all];
}
- (void)sliderPreview:(UISlider *)sender{
    if(sender.tag<0||sender.tag>=(NSInteger)self.values.count)return;
    self.values[(NSUInteger)sender.tag].text=[NSString stringWithFormat:@"%.0f%%",sender.value*100];
}
- (void)sliderChanged:(UISlider *)sender{
    NSArray *keys=glassKeys();if(sender.tag<0||sender.tag>=(NSInteger)keys.count)return;
    [self sliderPreview:sender];[MSGPPrefs.shared setDouble:sender.value forKey:keys[(NSUInteger)sender.tag]];[MSGPPrefs.shared commit];
}
- (void)resetHeader:(UIButton *)sender{
    NSArray *keys=glassKeys();NSArray *defaults=@[@.88,@.88,@.18];
    for(NSUInteger i=3;i<6;i++){double v=[defaults[i-3] doubleValue];[MSGPPrefs.shared setDouble:v forKey:keys[i]];self.sliders[i].value=v;[self sliderPreview:self.sliders[i]];}
    [MSGPPrefs.shared commit];
}
- (void)reset:(UIButton *)sender{
    NSArray *keys=glassKeys();NSArray *defaults=@[@.56,@.12,@0];
    for(NSUInteger i=0;i<3;i++){double v=[defaults[i] doubleValue];[MSGPPrefs.shared setDouble:v forKey:keys[i]];self.sliders[i].value=v;[self sliderPreview:self.sliders[i]];}
    [MSGPPrefs.shared setBool:NO forKey:@"lem.glass.pure"];[MSGPPrefs.shared commit];
}
@end
UIViewController *LEMGlassSettings(void){return [LEMGlassControls new];}
