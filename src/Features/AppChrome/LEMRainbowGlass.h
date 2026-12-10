// LEM Rainbow Glass B1: recolour existing glass only; no new material views.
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
    for(NSUInteger i=0;i<7;i++) [result addObject:(__bridge id)palette[(i+phase)%7].CGColor];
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
    CGFloat width=.8+strength*1.0;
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
    flow.calculationMode=kCAAnimationLinear;[rim addAnimation:flow forKey:@"LEM.Rainbow.Flow"];
}
