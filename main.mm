// main.mm — точка входа dylib. Никакого джейлбрейка: грузимся в процесс игры,
// ждём UnityFramework, дальше рисуем свой оверлей и (по желанию) дергаем il2cpp.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

#include <pthread.h>
#include <unistd.h>
#include <string.h>
#include <math.h>

#include "il2cpp_api.h"
#include "overlay.h"

// ============================================================================
//  1. ИМЕНА ИЗ dump.cs — заполняется под конкретную версию игры.
//     Пока пусто — работает только проверочный слой (крестик + статус).
// ============================================================================
static const char* kNsGame        = "";   // namespace класса игрока
static const char* kClsPlayer     = "";   // TODO: "Player"
static const char* kFldIsLocal    = "";   // TODO: bool IsLocal / IsLocalPlayer
static const char* kFldIsDead     = "";   // TODO: bool IsDead / IsDie
static const char* kFldTeam       = "";   // TODO: int TeamId
static const char* kClsPlayerList = "";   // TODO: "PlayerManager" / "GameFacade"
static const char* kFldPlayerList = "";   // TODO: static List<Player>

// ============================================================================
//  2. Служебное
// ============================================================================
static CADisplayLink* g_link   = nullptr;
static double         g_lastTs = 0.0;
static double         g_fps    = 0.0;

static void DrawGameESP(void);

// --- world -> screen (Unity отдаёт пиксели, UIKit — поинты) -------------------
static bool worldToScreen(void* camObj, float wx, float wy, float wz, CGPoint* out) {
    static void* kCam = nullptr;
    static void* mW2S = nullptr;
    if (!kCam) kCam = il2::klass("UnityEngine", "Camera");
    if (!kCam) return false;
    if (!mW2S) mW2S = il2::method(kCam, "WorldToScreenPoint", 1);
    if (!mW2S || !camObj || !out) return false;

    float v[3] = { wx, wy, wz };
    void* params[1] = { v };
    void* res = il2::invoke(mW2S, camObj, params);
    if (!res) return false;
    float* r = (float*)il2::unbox(res);
    if (!r) return false;
    if (r[2] <= 0.0f) return false;            // за камерой

    CGFloat scale = UIScreen.mainScreen.scale;
    if (scale <= 0) scale = 1.0;
    CGRect b = UIScreen.mainScreen.bounds;
    out->x = r[0] / scale;
    out->y = b.size.height - (r[1] / scale);
    return true;
}

static void* cameraMain(void) {
    static void* kCam = nullptr;
    static void* mGet = nullptr;
    if (!kCam) kCam = il2::klass("UnityEngine", "Camera");
    if (!kCam) return nullptr;
    if (!mGet) mGet = il2::method(kCam, "get_main", 0);
    if (!mGet) return nullptr;
    return il2::invoke(mGet, nullptr, nullptr);
}

// ============================================================================
//  3. Игровой ESP — включится, когда заполнишь имена выше
// ============================================================================
static void DrawGameESP(void) {
    if (!kClsPlayer[0] || !kClsPlayerList[0]) return;

    void* cam = cameraMain();
    if (!cam) return;

    void* kList = il2::klass(kNsGame, kClsPlayerList);
    if (!kList) return;
    void* fList = il2::field(kList, kFldPlayerList);
    if (!fList) return;

    void* listObj = nullptr;
    if (!il2::fieldGet(nullptr, fList, &listObj) || !listObj) return;
    if (il2::arrayLen(listObj) <= 0) return;

    void* kPlayer = il2::klass(kNsGame, kClsPlayer);
    if (!kPlayer) return;

    void* fIsLocal = kFldIsLocal[0] ? il2::field(kPlayer, kFldIsLocal) : nullptr;
    void* fIsDead  = kFldIsDead[0]  ? il2::field(kPlayer, kFldIsDead)  : nullptr;

    static void* mGetTransform = nullptr;
    static void* mGetPosition  = nullptr;
    if (!mGetTransform) mGetTransform = il2::method(kPlayer, "get_transform", 0);
    if (!mGetPosition)  mGetPosition  = il2::method(il2::klass("UnityEngine", "Transform"),
                                                    "get_position", 0);
    if (!mGetTransform || !mGetPosition) return;

    ZKOverlay* ov = [ZKOverlay shared];
    int len = il2::arrayLen(listObj);

    for (int i = 0; i < len; i++) {
        void* p = il2::arrayAt(listObj, i);
        if (!p) continue;

        bool isLocal = false;
        if (fIsLocal) il2::fieldGet(p, fIsLocal, &isLocal);
        if (isLocal) continue;

        if (fIsDead) {
            bool dead = false;
            il2::fieldGet(p, fIsDead, &dead);
            if (dead) continue;
        }

        void* tr = il2::invoke(mGetTransform, p, nullptr);
        if (!tr) continue;
        void* posObj = il2::invoke(mGetPosition, tr, nullptr);
        if (!posObj) continue;
        float* pos = (float*)il2::unbox(posObj);
        if (!pos) continue;

        CGPoint sp;
        if (!worldToScreen(cam, pos[0], pos[1], pos[2], &sp)) continue;

        [ov rectX:sp.x - 18 y:sp.y - 34 w:36 h:72];
    }
}

// ============================================================================
//  4. Кадр + старт
// ============================================================================
@interface ZTicker : NSObject
- (void)tick:(CADisplayLink*)link;
@end

@implementation ZTicker
- (void)tick:(CADisplayLink*)link {
    @autoreleasepool {
        double now = link.timestamp;
        if (g_lastTs > 0.0) {
            double d = now - g_lastTs;
            if (d > 0.0) {
                double inst = 1.0 / d;
                g_fps = (g_fps > 0.0) ? (g_fps * 0.9 + inst * 0.1) : inst;
            }
        }
        g_lastTs = now;

        ZKOverlay* ov = [ZKOverlay shared];
        CGRect b  = UIScreen.mainScreen.bounds;
        CGFloat cx = b.size.width * 0.5;
        CGFloat cy = b.size.height * 0.5;

        [ov frameBegin];

        if (ov.enabled) {
            // крестик — индикатор, что dylib реально живёт в процессе
            [ov lineX1:cx - 14 y1:cy      x2:cx - 5  y2:cy];
            [ov lineX1:cx + 5  y1:cy      x2:cx + 14 y2:cy];
            [ov lineX1:cx      y1:cy - 14 x2:cx      y2:cy - 5];
            [ov lineX1:cx      y1:cy + 5  x2:cx      y2:cy + 14];

            NSString* st = [NSString stringWithFormat:@"built ok | il2cpp:%@ | %.0f fps",
                            (il2::bind() ? @"ok" : @"wait"), g_fps];
            [ov text:st x:16 y:b.size.height - 46];
            [ov text:@"tap ESP to toggle" x:16 y:b.size.height - 28];

            DrawGameESP();
        }

        [ov frameEnd];
    }
}
@end

static void StartFrameLoop(void) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ StartFrameLoop(); });
        return;
    }
    if (g_link) return;

    static ZTicker* ticker = nil;
    if (!ticker) ticker = [ZTicker new];

    g_link = [CADisplayLink displayLinkWithTarget:ticker selector:@selector(tick:)];
    [g_link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

__attribute__((constructor))
static void zaka_entry(void) {
    NSLog(@"[zaka] dylib loaded");
    StartFrameLoop();
}
