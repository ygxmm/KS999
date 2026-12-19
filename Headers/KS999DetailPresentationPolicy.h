#pragma once
#include <stdbool.h>

// 观看态两项设置独立；隐藏仅取独占整栏，不满足则保留原生交互。
typedef enum {
    KS999DetailBarNative,
    KS999DetailBarTransparent,
    KS999DetailBarHidden
} KS999DetailBarMode;
static inline KS999DetailBarMode ks999_detailBarMode(bool owned, bool idle,
        bool hidePreference, bool transparentPreference, bool exclusiveBar) {
    if (!owned || !idle) return KS999DetailBarNative;
    if (hidePreference && exclusiveBar) return KS999DetailBarHidden;
    return transparentPreference ? KS999DetailBarTransparent : KS999DetailBarNative;
}

typedef struct {
    bool sameContext, sameComponent, sameParent, compatibleWindow;
    bool pluginValueOwned, sameInputBinding, isOuterBackground;
} KS999DetailBarRestoreFacts;

// 清屏本身不是观看结束：真机只在“进度条拖动”这一临时手势上把底栏与底罩
// 交还观看色。纯清屏、长按倍速、评论/语音、场景失配和任一关态仍按原判断拒绝。
// 两处清屏读取点（底栏空闲判定、底罩退出判定）共用这一条生产谓词。
typedef struct {
    bool transparentPreference;  // 底栏透明开
    bool commentHiddenOff;       // 隐藏评论输入关（隐藏优先，不借道透明）
    bool cleanScreenMode;        // isInZoomInCleanScreenMode 真
    bool dragProgress;           // kmpIsDragPlayProgress（已核 B16@0:8）
    bool speedGetterAvailable;   // kmpIsBeginLongPressSpeed 精确 ABI 可用
    bool longPressSpeed;         // kmpIsBeginLongPressSpeed
    bool updatingContentLayout;
    bool commentZoom;            // isInCommentVideoZoomingMode
    bool videoZoom;              // isVideoZoomingModeUsed
    bool presenting;
    bool showingSlideComment;
    bool commentPanel;
    bool voiceInput;
    bool inputFirstResponder;
    bool sameOwner;              // currentViewController/detailViewController/父VC
    bool sameContext;            // layoutConfig/factoryContext/pageContext
    bool uniqueCurrentCard;      // 当前唯一普通视频卡片
    bool sameModel;              // viewModel/feed 双向相符
    bool sameFeed;               // 组件 currentFeed 相符
    bool sameWindow;
    bool scrolling;              // 表格正在滑动/拖拽/减速/重排
} KS999DetailCleanScreenFacts;

static inline bool ks999_detailDragGesture(KS999DetailCleanScreenFacts f) {
    return f.transparentPreference && f.commentHiddenOff && f.cleanScreenMode &&
        f.dragProgress && f.speedGetterAvailable && !f.longPressSpeed;
}
static inline bool ks999_detailCleanScreenDragAllowed(KS999DetailCleanScreenFacts f) {
    return ks999_detailDragGesture(f) && !f.updatingContentLayout && !f.commentZoom && !f.videoZoom && !f.presenting &&
        !f.showingSlideComment && !f.commentPanel && !f.voiceInput && !f.inputFirstResponder &&
        f.sameOwner && f.sameContext && f.uniqueCurrentCard && f.sameModel && f.sameFeed &&
        f.sameWindow && !f.scrolling;
}
static inline bool ks999_detailCanRestoreBarProperty(KS999DetailBarRestoreFacts f) {
    return f.sameContext && f.sameComponent && f.sameParent && f.compatibleWindow &&
        f.pluginValueOwned && (f.isOuterBackground || f.sameInputBinding);
}
