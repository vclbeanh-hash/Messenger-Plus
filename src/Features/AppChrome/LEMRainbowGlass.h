// LEM Rainbow Glass B2: recolour existing glass only; no new material views.
#pragma once
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <math.h>
#import "MSGPPrefs.h"

static inline CGFloat LEMRainbowValue(NSString *key) {
    return MAX(0.0,MIN(1.0,[MSGPPrefs.shared doubleForKey:key]));
}
static inline NSArray *LEMRainbowColors(NSUInteger phase) {
    NSArray<UIColor *> *palette=@[
        [UIColor colorWithRed:1 green:.22 blue:.36 alpha:1],
        [UIColor colorWithRed:1 green:.58 blue:.20 alpha:1],
        [UIColor colorWithRed:1 green:.86 blue:.32 alpha:1],
        [UIColor colorWithRed:.26 green:.95 blue:.53 alpha:1],
        [UIColor colorWithRed:.25 green:.78 blue:1 alpha:1],
        [UIColor colorWithRed:.37 green:.40 blue:1 alpha:1],
        [UIColor colorWithRed:.85 green:.35 blue:1 alpha:1]];
    NSMutableArray *result=[NSMutableArray arrayWithCapacity:7];
    for(NSUInteger i=0;i<7;i++){
        UIColor *color=palette[(i+phase)%7];
        if(i==(7-phase%7)%7){
            CGFloat r=0,g=0,b=0,alpha=0;
            if([color getRed:&r green:&g blue:&b alpha:&alpha])
                color=[UIColor colorWithRed:r+(1-r)*.38 green:g+(1-g)*.38 blue:b+(1-b)*.38 alpha:1];
        }
        [result addObject:(__bridge id)color.CGColor];
    }
    return result;
}
static inline void LEMRainbowApply(UIView *glass, CGFloat radius) {
    if(!glass || !NSThread.isMainThread)return;
    static char key;
    CAGradientLayer *rim=objc_getAssociatedObject(glass,&key);
    CGFloat strength=LEMRainbowValue(@"lem.rainbow.intensity");
    if(![MSGPPrefs.shared boolForKey:@"lem.rainbow.enabled"] || strength<=.001 || CGRectIsEmpty(glass.bounds)){
        [rim removeAllAnimations];[rim removeFromSuperlayer];
        objc_setAssociatedObject(glass,&key,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);return;
    }
    CGFloat speed=LEMRainbowValue(@"lem.rainbow.speed");
    BOOL full=[MSGPPrefs.shared boolForKey:@"lem.rainbow.full"];
    CGFloat transparency=LEMRainbowValue(@"lem.rainbow.transparency");
    if(!rim){
        rim=[CAGradientLayer layer];rim.name=@"LEM.Rainbow.Rim";
        rim.startPoint=CGPointMake(0,.15);rim.endPoint=CGPointMake(1,.85);
        rim.mask=[CAShapeLayer layer];
        objc_setAssociatedObject(glass,&key,rim,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction begin];[CATransaction setDisableActions:YES];
    if(rim.superlayer!=glass.layer)[glass.layer addSublayer:rim];
    rim.frame=glass.bounds;rim.opacity=(float)strength;
    BOOL neon=[MSGPPrefs.shared boolForKey:@"lem.rainbow.neon"];
    CGFloat width=neon?1.0+strength*1.15:.55+strength*.65;
    rim.opacity=(float)(neon?MIN(1,strength*1.45):strength);
    CGRect b=CGRectInset(rim.bounds,width*.5,width*.5);
    CAShapeLayer *mask=(CAShapeLayer *)rim.mask;mask.frame=rim.bounds;
    CGFloat r=MAX(0,MIN(radius-width*.5,MIN(b.size.width,b.size.height)*.5));
    mask.path=[UIBezierPath bezierPathWithRoundedRect:b cornerRadius:r].CGPath;
    mask.lineWidth=width;mask.strokeColor=UIColor.whiteColor.CGColor;
    mask.fillColor=[UIColor.whiteColor colorWithAlphaComponent:full?(1-transparency)*.38:0].CGColor;
    glass.layer.borderWidth=0;
    if(!rim.colors.count)rim.colors=LEMRainbowColors(0);
    [CATransaction commit];
    if(speed<=.001 || UIAccessibilityIsReduceMotionEnabled()){
        [rim removeAnimationForKey:@"LEM.Rainbow.Flow"];return;
    }
    CFTimeInterval duration=18.0-14.0*speed;
    CAAnimation *existing=[rim animationForKey:@"LEM.Rainbow.Flow"];
    if(existing && fabs(existing.duration-duration)<.01)return;
    NSMutableArray *frames=[NSMutableArray array];
    for(NSUInteger i=0;i<=7;i++)[frames addObject:LEMRainbowColors(i)];
    CAKeyframeAnimation *flow=[CAKeyframeAnimation animationWithKeyPath:@"colors"];
    flow.values=frames;flow.duration=duration;flow.repeatCount=HUGE_VALF;
    flow.calculationMode=kCAAnimationLinear;
    flow.beginTime=[rim convertTime:CACurrentMediaTime()-fmod(CACurrentMediaTime(),duration) fromLayer:nil];
    [rim addAnimation:flow forKey:@"LEM.Rainbow.Flow"];
}
