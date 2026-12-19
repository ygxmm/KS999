# 进度条拖动时的底部黑底：只清视频页假评论输入背板

## 现象与证据

在 `14.11.20 / build10129`、KS999 5.2.0-52（arm64e UUID `a5b95bf3…`）实采首页推荐流：

- 视频页为 `KSGRTabBarBrowseViewController`（index 3），表格/宿主/媒体/播放器均为 `393×852`；拖动进度条时几何不变，排除“视口缩回 769”。
- 判定不再限定 `KSGRTabBarBrowseViewController` / `KSGRTabBarFeaturedBrowseViewController` 两个类：只要假评论输入容器被隐藏、其父视图是不透明黑、外层容器里有一个几何贴合底部进度条的 `KSGRMPlayProgressView`（多进度条时只认几何贴合的那个，多个同时贴合仍放弃），且该页面由任意可见视图控制器承载，就清该背板。首页、精选、关注、同城、详情、广告详情等全部视频页共用同一判定。
- 底部 83pt 的黑来自页面叠加层：`KSUnhittableView` 的子视图 `UIView`（`0,769,393,83`）。静止时它的背景是透明灰（`UIExtendedGrayColorSpace 0 0`），拖动时命中链显示它变成不透明黑（`UIExtendedSRGBColorSpace 0 0 0 1`）。
- 黑出现的同时，原生把假评论输入容器 `KSCommentFakeInputViewContainer` `setHidden:YES`；两者叠在同一条底部区域。松手后容器恢复显示、背板回到透明。

## 修复

- 只 Hook 私有类 `KSCommentFakeInputViewContainer` 的 `setHidden:`（真实 ABI `v20@0:8B16`，可选安装门）。
- 隐藏前仅当同时满足下列事实才把自己的 `backgroundColor` 换成 `clear`：
  - 现有“视频全屏+底栏透明”开关开启；
  - 容器精确类匹配、背板为不透明近黑、叠加层为 `KSUnhittableView` 且含可见的 `KSGRMPlayProgressView`；
  - 页面控制器是当前可见的 `KSGRTabBarBrowseViewController` / `KSGRTabBarFeaturedBrowseViewController`。
- 记录背板最新原生颜色；容器恢复显示、关闭开关、页面离开或窗口失效时归还。外来写入或背板迁移则让权，不追写。
- 不写 hidden/alpha/frame/bounds，不全局 Hook `UIView`，不开定时器或异步补写；文字、播放与手势保持原生。

## 真机临时预览

在同上进程上用临时脚本模拟正式行为（只写该背板背景），用户拖动进度条 2 次后目视确认“不黑了”；脚本带自动还原与卸载，未改设置、未重启、未安装。

该预览只证明首页推荐流同一作品场景；精选页、其它机型/版本、横屏与广告卡仍待正式包装机验收。

## 边界

- 源码合同 + C 规则 + 双架构语法通过，不代表真机最终包验收。
- 背板写入为背景色单点写；底板颜色由原生在隐藏前设置，清空只覆盖该次显示窗口。