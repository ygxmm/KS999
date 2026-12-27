#import <UIKit/UIKit.h>
#import <mach-o/dyld.h>
#import <objc/runtime.h>
#import "KS999Config.h"
#import "KS999BottomBar.h"
#import "KS999BarContrast.h"
#import "KS999Private.h"
#import "KS999SettingsEntry.h"
#import "KS999SettingsController.h"
#import "KS999SidebarEntry.h"
#import "KS999Viewports.h"
#import "KS999FeaturedAdNative.h"
#import "KS999LivePreview.h"
#import "KS999FollowDetail.h"
#import "KS999Quicksilver.h"
#import "KS999HotEntry.h"
#import "KS999PublishTime.h"
#import "KS999Caption.h"
#import "KS999AdFloat.h"
#import "KS999CommercialPromotion.h"
#import "KS999ShareSave.h"
#import "KS999HomeChannelRuntime.h"
#import "KS999HomeChannelSort.h"
#import "KS999StartupMute.h"

BOOL ks999_installAutoScrollNextHooks(void);
BOOL ks999_autoScrollNextLiveHooksReady(void);

static dispatch_source_t ks999_imageLoads;

%group KS999SettingsEntry
%hook KS999KwaiSettingsHome

- (void)viewDidLoad {
    %orig;
    ks999_updateSettingsEntry(self);
}

- (void)viewDidLayoutSubviews {
    %orig;
    ks999_updateSettingsEntry(self);
}

- (void)refreshImage {
    %orig;
    ks999_updateSettingsEntry(self);
}

%end
%end

static id ks999_emptyCommercialSplashTask(void) {
    if (!ks999_isSplashAdRemovalEnabled()) return nil;
    Class taskClass = objc_lookUpClass("BFTask");
    if (!taskClass || !class_getClassMethod(taskClass, @selector(taskWithResult:))) return nil;
    // 保留原生任务完成链，nil 是已完成任务的结果。
    return [taskClass taskWithResult:nil];
}

%group KS999SplashAdEntry
%hook KS999KwaiSplashAdService

+ (BOOL)splashEnableWithLaunchType:(unsigned long long)launchType {
    if (ks999_isSplashAdRemovalEnabled()) return NO;
    return %orig(launchType);
}

+ (id)hotLaunchTask {
    id task = ks999_emptyCommercialSplashTask();
    if (task) return task;
    return %orig;
}

- (id)getSplashInfoTaskWithType:(unsigned long long)launchType {
    id task = ks999_emptyCommercialSplashTask();
    if (task) return task;
    return %orig(launchType);
}

%end
%end

static BOOL ks999_installSplashHooks(void) {
    static BOOL installed;
    if (installed) return YES;
    Class splash = objc_lookUpClass("KSSplashAdService");
    if (!splash || !class_getClassMethod(splash, @selector(splashEnableWithLaunchType:)) ||
        !class_getClassMethod(splash, @selector(hotLaunchTask)) ||
        !class_getInstanceMethod(splash, @selector(getSplashInfoTaskWithType:))) return NO;
    %init(KS999SplashAdEntry, KS999KwaiSplashAdService = splash);
    installed = YES;
    return YES;
}

%group KS999CubeBottomBarEntry
%hook KS999KwaiCubeBottomBar

- (void)didMoveToWindow {
    ks999_updateCubeBottomBar(self, ^{ %orig; });
}

- (void)layoutSubviews {
    ks999_updateCubeBottomBar(self, ^{ %orig; });
}

- (void)updateBarColorWithPageProgress:(id)progress pageConfig:(id)config isChildConfig:(BOOL)isChild {
    ks999_prepareBottomBarContrast(self);
    ks999_updateCubeBottomBar(self, ^{ %orig; });
}

- (void)updateBarAppearanceWithPageProgress:(id)progress pageConfig:(id)config changeToDark:(BOOL)dark {
    ks999_prepareBottomBarContrast(self);
    ks999_updateCubeBottomBar(self, ^{ %orig; });
}

%end
%end

static BOOL ks999_installBottomBarHooks(void) {
    static BOOL installed;
    if (installed) return YES;
    Class cubeBar = objc_lookUpClass("KSCubeRFBottomBarView");
    Class cubeRoot = objc_lookUpClass("KSCubeRootViewController");
    SEL selectors[] = {@selector(didMoveToWindow), @selector(layoutSubviews),
        @selector(updateBarColorWithPageProgress:pageConfig:isChildConfig:),
        @selector(updateBarAppearanceWithPageProgress:pageConfig:changeToDark:),
        @selector(rootVC), @selector(backgroundView), @selector(bgImageContentView),
        @selector(blurMaskView), @selector(shadowView)};
    if (!cubeBar || !cubeRoot || !class_getInstanceMethod(cubeRoot, @selector(boxBarView))) return NO;
    for (NSUInteger index = 0; index < sizeof(selectors) / sizeof(SEL); index++) {
        if (!class_getInstanceMethod(cubeBar, selectors[index])) return NO;
    }
    %init(KS999CubeBottomBarEntry, KS999KwaiCubeBottomBar = cubeBar);
    installed = YES;
    return YES;
}

%group KS999SidebarEntry
%hook KSProfileSideBarContentView

- (void)setData:(id)data {
    %orig(ks999_sidebarData(data));
}

%end
%hook KSProfileSideBarViewController

- (void)didClickItem:(id)item {
    ks999_captureSidebarNavigation(self, item);
    %orig;
}

- (void)didSelectActionWithItem:(id)item nativeParams:(id)nativeParams {
    if (ks999_isSidebarItem(item)) {
        ks999_openSidebarSettings(item);
        return;
    }
    %orig(item, nativeParams);
}

%end
%end

static BOOL ks999_installHooks(void) {
    static BOOL installedSidebar;
    static BOOL installedSettings;
    BOOL installedSplash = ks999_installSplashHooks();
    BOOL installedCubeBottomBar = ks999_installBottomBarHooks();
    BOOL installedViewports = ks999_installViewportHooks();
    BOOL installedFeaturedAds = ks999_installFeaturedAdHooks();
    BOOL installedLivePreview = ks999_installLivePreviewHooks();
    BOOL installedFollowDetail = ks999_installFollowDetailHooks();
    BOOL installedQuicksilver = ks999_installQuicksilverHooks();
    BOOL installedHotEntry = ks999_installHotEntryHooks();
    // Optional capability: its ABI gate must never disable the existing settings
    // or other feature installers on unsupported application versions.
    ks999_installPublishTimeHooks();
    ks999_installCaptionHooks(); // 只在作品文案子类处理显示副本。
    ks999_installAdFloatHooks(); // Optional pendant capability, independent of existing modules.
    ks999_installShareSaveHooks(); // 分享按钮长按；独立于列表准入和自动播放。
    ks999_installCommercialPromotionHooks(); // 独立可选，某个推广类缺失不阻塞别的功能。
    ks999_installHomeChannelHooks(); // Optional list projection; never gates legacy modules.
    ks999_installHomeChannelSortHooks(); // Independent edit-button preference.
    ks999_installStartupMuteHooks(); // Optional startup-only capability.
    if (!ks999_nativeSettingsAvailable()) return NO;
    if (!installedSidebar) {
        Class content = objc_lookUpClass("KSProfileSideBarContentView");
        Class controller = objc_lookUpClass("KSProfileSideBarViewController");
        if (content && controller && class_getInstanceMethod(content, @selector(setData:)) &&
            class_getInstanceMethod(controller, @selector(didClickItem:)) &&
            class_getInstanceMethod(controller, @selector(didSelectActionWithItem:nativeParams:))) {
            %init(KS999SidebarEntry, KSProfileSideBarContentView = content,
                                      KSProfileSideBarViewController = controller);
            installedSidebar = YES;
        }
    }
    if (!installedSettings) {
        Class settings = NSClassFromString(@"gifSettingModule.KSSettingHomeViewController");
        SEL selectors[] = {@selector(viewDidLoad), @selector(viewDidLayoutSubviews),
            @selector(refreshImage)};
        BOOL available = settings != Nil;
        for (NSUInteger index = 0; index < sizeof(selectors) / sizeof(SEL); index++) {
            if (!class_getInstanceMethod(settings, selectors[index])) available = NO;
        }
        if (available) {
            %init(KS999SettingsEntry, KS999KwaiSettingsHome = settings);
            installedSettings = YES;
        }
    }
    return installedHotEntry && installedSidebar && installedSettings && installedSplash && installedCubeBottomBar && installedViewports && installedFeaturedAds && installedLivePreview && installedFollowDetail && installedQuicksilver;
}

// The eager ctor probe and image-driven retries share success. The native
// installer still owns its own installed gate around %init.
static BOOL ks999_installAutoScrollNextIfNeeded(void) {
    static BOOL installed;
    if (!installed) installed = ks999_installAutoScrollNextHooks();
    else (void)ks999_installAutoScrollNextHooks();
    return installed && ks999_autoScrollNextLiveHooksReady();
}

// One retry owner, with independent completion: auto-next must not gate legacy
// installation, nor rerun the completed legacy family while its classes lag.
static BOOL ks999_installPendingHooks(void) {
    static BOOL installedLegacy;
    if (!installedLegacy) installedLegacy = ks999_installHooks();
    BOOL installedAutoScrollNext = ks999_installAutoScrollNextIfNeeded();
    return installedLegacy && installedAutoScrollNext;
}

static void ks999_imageAdded(const struct mach_header *header, intptr_t slide) {
    // dyld can notify off-main, including after cancellation. All source reads,
    // merges and retirement stay serialized on main; never merge a stale source.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (ks999_imageLoads) dispatch_source_merge_data(ks999_imageLoads, 1);
    });
}

%ctor {
    @autoreleasepool {
        NSBundle *bundle = NSBundle.mainBundle;
        if (![bundle.bundleIdentifier isEqualToString:@"com.jiangjia.gif"]) return;
        ks999_prepareStartupMute();
        ks999_installStartupMuteHooks();
        ks999_installSplashHooks();
        ks999_installBottomBarHooks();
        ks999_installViewportHooks();
        ks999_installFeaturedAdHooks();
        ks999_installLivePreviewHooks();
        ks999_installFollowDetailHooks();
        ks999_installQuicksilverHooks();
        ks999_installHotEntryHooks();
        ks999_installAutoScrollNextIfNeeded();
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (ks999_installPendingHooks()) return;
        ks999_imageLoads = dispatch_source_create(DISPATCH_SOURCE_TYPE_DATA_OR, 0, 0,
                                                   dispatch_get_main_queue());
        if (!ks999_imageLoads) return;
        dispatch_source_set_event_handler(ks999_imageLoads, ^{
            if (ks999_installPendingHooks()) {
                dispatch_source_t source = ks999_imageLoads;
                ks999_imageLoads = nil;
                if (source) dispatch_source_cancel(source);
            }
        });
        dispatch_resume(ks999_imageLoads);
        // Registration replays loaded images as well as future additions, so
        // images arriving between the first attempt and registration are covered.
        _dyld_register_func_for_add_image(ks999_imageAdded);
    });
}
