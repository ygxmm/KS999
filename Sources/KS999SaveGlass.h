#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, KS999GlassResult) {
    KS999GlassSuccess,
    KS999GlassFailure,
    KS999GlassCancelled
};

/// 主线程使用。仅呈现与命中，不安装手势；不会拦截原按钮的触摸。
@interface KS999GlassMenu : UIView
+ (nullable instancetype)showAtButton:(UIView *)button
                              titles:(NSArray<NSString *> *)titles
                             symbols:(NSArray<NSString *> *)symbols
                             details:(NSArray<NSString *> *)details;
/// point 为 button.window 坐标；滑出、关闭或离窗时返回 NSNotFound。
- (NSInteger)trackPoint:(CGPoint)point;
- (void)dismissAnimated:(BOOL)animated;
@end

/// 主线程使用。只在有效的取消圆键内拦截触摸，取消回调最多执行一次。
@interface KS999GlassHUD : UIView
+ (nullable instancetype)showAtButton:(UIView *)button
                              cancel:(void (^ _Nullable)(void))cancel;
/// total <= 1 为单视频不定环；total > 1 显示按件数推进的圆环与 done/total。
- (void)updateDone:(NSUInteger)done total:(NSUInteger)total;
/// 第一个结束结果生效，后续进度/结束调用忽略；结果气泡会自行消失。
- (void)finishText:(NSString *)text state:(KS999GlassResult)state;
- (void)dismissAnimated:(BOOL)animated;
@end

NS_ASSUME_NONNULL_END
