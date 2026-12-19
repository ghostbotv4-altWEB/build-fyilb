#import "overlay.h"
#import <QuartzCore/QuartzCore.h>

#include <vector>
#include <string>
#include <mutex>

struct ZLine { CGFloat x1, y1, x2, y2; };
struct ZRect { CGFloat x, y, w, h; };
struct ZText { std::string s; CGFloat x, y; };

static std::mutex        g_mtx;
static std::vector<ZLine> g_lines;
static std::vector<ZRect> g_rects;
static std::vector<ZText> g_texts;

// Прозрачный корень: тачи проходят насквозь, кроме кнопки меню.
@interface ZTapView : UIView
@end

@implementation ZTapView
- (UIView*)hitTest:(CGPoint)p withEvent:(UIEvent*)e {
    UIView* v = [super hitTest:p withEvent:e];
    return (v == self) ? nil : v;
}
@end

@interface ZKOverlay () {
    UIWindow*       _win;
    UIWindowScene*  _scene;
    ZTapView*       _root;
    CAShapeLayer*   _shape;
    UIView*         _menu;
    NSMutableArray<UILabel*>* _pool;
}
@end

@implementation ZKOverlay

+ (instancetype)shared {
    static ZKOverlay* s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [ZKOverlay new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _enabled = YES;
        _pool = [NSMutableArray array];
        [self setup];
    }
    return self;
}

- (void)setup {
    if (![NSThread isMainThread]) {
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf setup]; });
        return;
    }
    if (_win) return;

    for (UIScene* s in UIApplication.sharedApplication.connectedScenes) {
        if ([s isKindOfClass:[UIWindowScene class]]) { _scene = (UIWindowScene*)s; break; }
    }

    if (_scene) _win = [[UIWindow alloc] initWithWindowScene:_scene];
    else        _win = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];

    _win.frame = UIScreen.mainScreen.bounds;
    _win.windowLevel = UIWindowLevelAlert + 1;
    _win.backgroundColor = [UIColor clearColor];

    _root = [[ZTapView alloc] initWithFrame:_win.bounds];
    _root.backgroundColor = [UIColor clearColor];
    _root.userInteractionEnabled = YES;

    UIViewController* vc = [UIViewController new];
    vc.view = _root;
    _win.rootViewController = vc;

    _shape = [CAShapeLayer layer];
    _shape.strokeColor = [UIColor colorWithRed:0.2 green:1.0 blue:0.35 alpha:0.9].CGColor;
    _shape.fillColor   = [UIColor clearColor].CGColor;
    _shape.lineWidth   = 1.2;
    _shape.lineJoin    = kCALineJoinRound;
    [_root.layer addSublayer:_shape];

    _menu = [[UIView alloc] initWithFrame:CGRectMake(24, 92, 78, 32)];
    _menu.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.45];
    _menu.layer.cornerRadius = 8;
    _menu.layer.borderWidth = 1;
    _menu.layer.borderColor = [UIColor colorWithRed:0.2 green:1.0 blue:0.35 alpha:0.7].CGColor;

    UIButton* btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.frame = _menu.bounds;
    [btn setTitle:@"ESP" forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor colorWithRed:0.2 green:1.0 blue:0.35 alpha:1.0] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [btn addTarget:self action:@selector(onToggle) forControlEvents:UIControlEventTouchUpInside];
    [_menu addSubview:btn];

    UIPanGestureRecognizer* pan =
        [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onDrag:)];
    [_menu addGestureRecognizer:pan];
    [_root addSubview:_menu];

    _win.hidden = NO;
}

- (void)onToggle {
    self.enabled = !self.enabled;
    if (!self.enabled) {
        [self frameBegin];
        [self frameEnd];
    }
}

- (void)onDrag:(UIPanGestureRecognizer*)g {
    CGPoint d = [g translationInView:_root];
    _menu.center = CGPointMake(_menu.center.x + d.x, _menu.center.y + d.y);
    [g setTranslation:CGPointZero inView:_root];
}

- (void)frameBegin {
    std::lock_guard<std::mutex> lk(g_mtx);
    g_lines.clear();
    g_rects.clear();
    g_texts.clear();
}

- (void)lineX1:(CGFloat)x1 y1:(CGFloat)y1 x2:(CGFloat)x2 y2:(CGFloat)y2 {
    std::lock_guard<std::mutex> lk(g_mtx);
    g_lines.push_back({x1, y1, x2, y2});
}

- (void)rectX:(CGFloat)x y:(CGFloat)y w:(CGFloat)w h:(CGFloat)h {
    std::lock_guard<std::mutex> lk(g_mtx);
    g_rects.push_back({x, y, w, h});
}

- (void)text:(NSString*)s x:(CGFloat)x y:(CGFloat)y {
    if (!s) return;
    std::lock_guard<std::mutex> lk(g_mtx);
    g_texts.push_back({std::string(s.UTF8String ? s.UTF8String : ""), x, y});
}

- (void)frameEnd {
    std::vector<ZLine> lines;
    std::vector<ZRect> rects;
    std::vector<ZText> texts;
    {
        std::lock_guard<std::mutex> lk(g_mtx);
        lines.swap(g_lines);
        rects.swap(g_rects);
        texts.swap(g_texts);
    }

    __weak typeof(self) weakSelf = self;
    void (^work)(void) = ^{
        __strong typeof(weakSelf) self = weakSelf;
        if (!self || !self->_shape) return;

        UIBezierPath* path = [UIBezierPath bezierPath];
        for (const auto& l : lines) {
            [path moveToPoint:CGPointMake(l.x1, l.y1)];
            [path addLineToPoint:CGPointMake(l.x2, l.y2)];
        }
        for (const auto& r : rects) {
            [path appendPath:[UIBezierPath bezierPathWithRect:CGRectMake(r.x, r.y, r.w, r.h)]];
        }
        self->_shape.path = path.CGPath;

        NSUInteger used = 0;
        for (const auto& t : texts) {
            UILabel* lb = nil;
            if (used < self->_pool.count) {
                lb = self->_pool[used];
            } else {
                lb = [UILabel new];
                lb.font = [UIFont boldSystemFontOfSize:11];
                lb.textColor = [UIColor colorWithRed:0.2 green:1.0 blue:0.35 alpha:1.0];
                lb.backgroundColor = [UIColor clearColor];
                [self->_root addSubview:lb];
                [self->_pool addObject:lb];
            }
            lb.text = [NSString stringWithUTF8String:t.s.c_str()];
            [lb sizeToFit];
            lb.frame = CGRectMake(t.x, t.y, lb.frame.size.width, lb.frame.size.height);
            lb.hidden = NO;
            used++;
        }
        for (NSUInteger i = used; i < self->_pool.count; i++) {
            self->_pool[i].hidden = YES;
        }
    };

    if ([NSThread isMainThread]) work();
    else dispatch_async(dispatch_get_main_queue(), work);
}

@end
