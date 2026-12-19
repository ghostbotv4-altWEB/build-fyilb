// overlay.h — свой прозрачный UIWindow поверх игры. Ни ImGui, ни Metal не нужны.
#pragma once
#import <UIKit/UIKit.h>

@interface ZKOverlay : NSObject

@property (atomic) BOOL enabled;

+ (instancetype)shared;

- (void)frameBegin;
- (void)lineX1:(CGFloat)x1 y1:(CGFloat)y1 x2:(CGFloat)x2 y2:(CGFloat)y2;
- (void)rectX:(CGFloat)x y:(CGFloat)y w:(CGFloat)w h:(CGFloat)h;
- (void)text:(NSString*)s x:(CGFloat)x y:(CGFloat)y;
- (void)frameEnd;

@end
