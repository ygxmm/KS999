#import "KS999CommercialPromotion.h"
#import "KS999Config.h"
#import "KS999HotEntry.h"
#import <substrate.h>

// 快手 14.11.20 / 10129。仅注册列出的展示接口，不改通用 Provider、订单或播放状态。
// KSTunaPLCWeakStyle5View 的图标、分类、分隔线、标题对应 PLC 弱样式；强卡有独立提供者。
#define KS999_PROMOTION_MODELS(X) \
    X(KSFeaturedPLCProvider) \
    X(KSFeaturedPLCCardProvider) \
    X(KSNovelDramaGuideBottomProvider) \
    X(KSNovelDramaGuideV2Provider) \
    X(KSSlideNovelVideoActionBarProvider) \
    X(KSLongToShortUnlockExternalProvider) \
    X(KSLongToShortGuideV2Provider) \
    X(KSNovelDramaUnlockTruckProvider) \
    X(KSNovelDramaAdPaymentProvider) \
    X(KSMerchantCardProvider) \
    X(KSMerchantDynamikProvider) \
    X(KSSlideAdFansTopActionBarProvider) \
    X(KSSlideAdTKBarProvider) \
    X(KSSlideAdTopActionbarProvider) \
    X(KSSlideAdTkCommonActionBarProvider) \
    X(KSSlideInstreamAdBottomBarProvider) \
    X(KSSlideAdSerialMetaBottomProvider) \
    X(KSSlideMidRollAdV2ActionBarProvider)

// 详情广告底栏不走信息组。只否决其自身的显示许可，不碰播放器锚点和通用渲染能力。
#define KS999_PROMOTION_GATES(X) \
    X(KSThanosFeedAdBottomProvider, shouldShowView) \
    X(KSAdTKBottomActionBarComponent, enableShowTK)

static NSHashTable *ks999_promotionProviders;
static BOOL ks999_promotionRefreshing, ks999_promotionRefreshPending;

// 只在主线程跟踪实际产出过模型的对象。即使关闭时也登记，以便开启后能刷新当前分组。
static id ks999_promotionModel(id provider, Class target, id model) {
    if (!model || !target || object_getClass(provider) != target || !NSThread.isMainThread) return model;
    [ks999_promotionProviders addObject:provider];
    return ks999_isCommercialPromotionHiddenEnabled() ? nil : model;
}

// 每个声明类独占原 IMP；子类向父类派发时不得从动态类反查原实现，否则会递归。
#define KS999_MODEL_HOOK(T) \
    static Class ks999_target_##T; \
    static id (*ks999_orig_##T)(id, SEL); \
    static id ks999_hook_##T(id provider, SEL cmd) { \
        id model = ks999_orig_##T(provider, cmd); \
        return ks999_promotionModel(provider, ks999_target_##T, model); \
    }
#define KS999_GATE_HOOK(T, S) \
    static Class ks999_target_##T; \
    static BOOL (*ks999_orig_##T)(id, SEL); \
    static BOOL ks999_hook_##T(id owner, SEL cmd) { \
        BOOL allowed = ks999_orig_##T(owner, cmd); \
        return allowed && !(object_getClass(owner) == ks999_target_##T && \
                            ks999_isCommercialPromotionHiddenEnabled()); \
    }
KS999_PROMOTION_MODELS(KS999_MODEL_HOOK)
KS999_PROMOTION_GATES(KS999_GATE_HOOK)

// 单列之外，首页卡和横向详情由独立控制器展示。同一类也能服务其他页面，
// 只认已声明的视频宿主，分组内的 PLC 仍只由 getModel 处理。
@protocol KS999PromotionPLC <NSObject>
- (id)delegate;
@end
static Class ks999_plcBase;
static BOOL (*ks999_nativePLCBanned)(id, SEL);
static BOOL ks999_videoPLCBanned(id controller, SEL cmd) {
    BOOL banned = ks999_nativePLCBanned(controller, cmd);
    if (banned || !ks999_isCommercialPromotionHiddenEnabled() || !NSThread.isMainThread) return banned;
    Class cls = object_getClass(controller);
    BOOL single = cls == objc_lookUpClass("KSTunaPLCSingleController");
    if (!single && cls != objc_lookUpClass("KSTunaPLCController")) return banned;
    if (!ks999_hotEntryMethodMatches(class_getInstanceMethod(cls, @selector(delegate)), @encode(id)))
        return banned;
    @try {
        id host = [(id<KS999PromotionPLC>)controller delegate];
        BOOL inVideo = single ? ([host isKindOfClass:objc_lookUpClass("KSHomeFeedCell")] ||
                                 [host isKindOfClass:objc_lookUpClass("KSCoronaDetailContentPLC")])
                              : [host isKindOfClass:objc_lookUpClass("KSFeedVideoWidgetComponent")];
        return inVideo && ks999_isCommercialPromotionHiddenEnabled();
    } @catch (__unused NSException *exception) {
        return banned;
    }
}

static BOOL ks999_isPromotionProvider(id provider) {
    Class cls = object_getClass(provider);
    if (!cls) return NO;
#define KS999_MATCH(T) if (cls == ks999_target_##T) return YES;
    KS999_PROMOTION_MODELS(KS999_MATCH)
#undef KS999_MATCH
    return NO;
}

void ks999_refreshCommercialPromotions(void) {
    if (!NSThread.isMainThread) return;
    ks999_promotionRefreshPending = YES;
    if (ks999_promotionRefreshing) return;
    ks999_promotionRefreshing = YES;
    @try {
        for (unsigned pass = 0; pass < 2 && ks999_promotionRefreshPending; ++pass) {
            ks999_promotionRefreshPending = NO;
            ks999_reloadSlideProviderGroups(ks999_promotionProviders, ks999_isPromotionProvider);
        }
    } @finally {
        ks999_promotionRefreshing = NO;
    }
}

// 缺类、签名漂移、退化成父类公共实现时仅跳过本项。主线程重试不重复安装。
static void ks999_installPromotionSlot(const char *name, const char *selector, const char *type,
                                        Class *target, IMP hook, IMP *original) {
    if (*target) return;
    Class cls = objc_lookUpClass(name);
    if (!cls) return;
    SEL cmd = sel_registerName(selector);
    Method method = class_getInstanceMethod(cls, cmd);
    if (!ks999_hotEntryMethodMatches(method, type) ||
        method == class_getInstanceMethod(class_getSuperclass(cls), cmd)) return;
    *target = cls;
    MSHookMessageEx(cls, cmd, hook, original);
}

BOOL ks999_installCommercialPromotionHooks(void) {
    if (!NSThread.isMainThread) return NO;
    if (!ks999_promotionProviders)
        ks999_promotionProviders = [NSHashTable hashTableWithOptions:
            NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality];
#define KS999_REGISTER(T, S, R) \
    ks999_installPromotionSlot(#T, #S, @encode(R), &ks999_target_##T, \
                               (IMP)ks999_hook_##T, (IMP *)&ks999_orig_##T);
#define KS999_REGISTER_MODEL(T) KS999_REGISTER(T, getModel, id)
#define KS999_REGISTER_GATE(T, S) KS999_REGISTER(T, S, BOOL)
    KS999_PROMOTION_MODELS(KS999_REGISTER_MODEL)
    KS999_PROMOTION_GATES(KS999_REGISTER_GATE)
#undef KS999_REGISTER_GATE
#undef KS999_REGISTER_MODEL
#undef KS999_REGISTER
    ks999_installPromotionSlot("KSTunaPLCBaseController", "isBannedPLCView", @encode(BOOL),
                               &ks999_plcBase, (IMP)ks999_videoPLCBanned, (IMP *)&ks999_nativePLCBanned);
    return ks999_target_KSFeaturedPLCProvider || ks999_target_KSNovelDramaGuideV2Provider ||
           ks999_target_KSNovelDramaGuideBottomProvider;
}
