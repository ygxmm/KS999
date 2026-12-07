#pragma once
#import <UIKit/UIKit.h>

// Runtime names are resolved, never linked as private app class symbols.
@interface KS999KwaiSettingsHome : UIViewController
- (void)refreshImage;
@end

// 快手 10112 的商业开屏服务与原生已完成任务。
@interface KSSplashAdService : NSObject
+ (BOOL)splashEnableWithLaunchType:(unsigned long long)launchType;
+ (id)hotLaunchTask;
- (id)getSplashInfoTaskWithType:(unsigned long long)launchType;
@end

@interface KS999KwaiSplashTask : NSObject
+ (instancetype)taskWithResult:(id)result;
@end

@interface KS999KwaiCubeRoot : UIViewController
@property (nonatomic, readonly) UIView *boxBarView;
@end

@interface KS999KwaiCubeBottomBar : UIView
@property (nonatomic, readonly) KS999KwaiCubeRoot *rootVC;
@property (nonatomic, readonly) UIView *backgroundView;
@property (nonatomic, readonly) UIView *bgImageContentView;
@property (nonatomic, readonly) UIView *blurMaskView;
@property (nonatomic, readonly) UIView *shadowView;
- (void)updateBarColorWithPageProgress:(id)progress pageConfig:(id)config isChildConfig:(BOOL)isChild;
- (void)updateBarAppearanceWithPageProgress:(id)progress pageConfig:(id)config changeToDark:(BOOL)dark;
@end

@interface KSSettingItem : NSObject
@property (nonatomic) long long settingItemType;
@property (nonatomic, copy) NSString *settingKey;
@property (nonatomic, strong) id currentValue;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, strong) UIImage *image;
@property (nonatomic, strong) UIImage *indicatorImage;
@property (nonatomic) BOOL usesCardStyle;
@property (nonatomic) BOOL firstInCard;
@property (nonatomic) BOOL lastInCard;
@property (nonatomic) BOOL cardShowsSeparator;
@property (nonatomic) double height;
@end

@interface KSSettingItemCell : UITableViewCell
@property (nonatomic, weak) id delegate;
@property (nonatomic, readonly) KSSettingItem *baseSettingItem;
@property (nonatomic, readonly) UISwitch *rightSwitch;
- (void)updateUIWithItem:(KSSettingItem *)item;
+ (double)cellHeightWithItem:(KSSettingItem *)item;
@end

@interface KSEntranceItem : NSObject
@property (nonatomic, copy) NSString *entranceType;
@property (nonatomic, copy) NSString *entranceName;
@property (nonatomic, copy) NSString *entranceIcon;
@property (nonatomic, copy) NSString *entranceDarkIcon;
@property (nonatomic) long long actionType;
@end

@interface KSUserEntrance : NSObject
@property (nonatomic) long long entranceGroup;
@property (nonatomic, copy) NSArray *entrances;
@property (nonatomic) long long style;
@property (nonatomic, copy) NSString *groupTitle;
@property (nonatomic, copy) NSString *groupType;
@end

@interface KSUserProfileEntranceSidebar : NSObject
@property (nonatomic, copy) NSArray *topEntrances;
@property (nonatomic, copy) NSArray *commonEntrances;
@property (nonatomic, copy) NSArray *bottomEntrances;
@property (nonatomic, strong) KSEntranceItem *moreEntrance;
@property (nonatomic, copy) NSString *bundleID;
@property (nonatomic, copy) NSString *viewID;
@property (nonatomic) long long miniVersion;
@property (nonatomic) double containerWidth;
@end

@interface KSProfileSideBarContentView : UIView
@property (nonatomic, readonly) UIStackView *stackView;
@property (nonatomic, readonly) KSUserProfileEntranceSidebar *data;
- (void)setData:(KSUserProfileEntranceSidebar *)data;
- (void)didClickItem:(KSEntranceItem *)item;
@end

@interface KSProfileSideBarViewController : UIViewController
- (void)didClickItem:(KSEntranceItem *)item;
- (void)didSelectActionWithItem:(KSEntranceItem *)item;
- (void)dismissControllerAnimated:(BOOL)animated completion:(void (^)(void))completion;
@end
