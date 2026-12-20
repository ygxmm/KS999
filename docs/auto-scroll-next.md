# 自动滑动（自动切换下一条）

## 使用与范围

- 独立开关默认关闭。开启后，KS999 自己的 `auto_scroll_next` 开关还会让每次被调用的 normal-screen 自动播放 permission gate 对普通视频页 `KSTabBarNewSlideFeedViewController`、广告视频页 `KSAdTabBarFeedViewController` 与广告预测 actor `KSAdPredictToNextActor` 返回 `YES`。关态逐次 `%orig`，保留快手原 gate 结果。这只授予 permission，不会自行启动播放或翻页。
- 此独立开关仅保存 KS999 自己的 `com.ygxmm.ks999.auto_scroll_next`；不写快手 `KSSlideFeedBrowsingConfig`/全局偏好，也不改系统音量。
- 视频页原生模块实例仍按原路径同步两个切换标志：装配 `loadComponents:` 之后，以及 `updateWithFeed:`、`enableSwitchNextWithFeed:`、`videoPlayingStatusChanged:feed:`、`ksgr_itemDidChange:`、`observeStatusEvents` 五个原生入口。不是只对精选页生效。
- 三类 gate 的类、`enableAutoPlayNextInNormalScreen` 实例 selector 与 `B16@0:8` ABI 均须通过同一安装预检；缺少任何一个必要类/签名时整个 `KS999AutoScrollNextEntry` 安全不安装。
- 一次标志授权失败（例如模块 manager 尚未接线完成时 setter 抛异常）会保留该标志为未完成状态，下一次原生回调继续重试；已经成功写入（Applied）的标志在原生取消后不会被抢回。
- native `p_tryAutoPlayNext:`、其余原生 should/feed eligibility、播放完成、降级/disabled、后台/面板/取消等判定及实际 next/slide 逻辑继续生效。没有改这些下游 selector，没有定时模拟滑动、逐帧滚动 Hook 或强制每条播放改写。

## 单一装配与状态归属

`KSGRComponentManager -loadComponents:` 是装配增强的唯一入口。目标缺失时仅追加 `KSGrootComponentItem` 描述项，实际创建、原生接线、`modInit`、持有与退出由 Groot 负责；删除了对旧 `KSGRKwaiModuleInitializer` 的失效接线及手动构造/假回滚路径。

构造前按实际组件、同上下文服务和共享 pending 预约排重，保留其它 Item 的身份与顺序。`%orig` 一次且原生异常不吞；只有增强准备失败时原样透传。关态从未接管时不检查原生集合、不创建描述项。

两个标志共用一条状态写入/恢复路径，按真实 TipsManager 的弱身份分别记录每轮基线及不确定写入。部分 setter 失败仍可在关闭时归还；稳定开启不重写原生取消。同一 manager 仅在 `ksgr_itemDidChange:` 的原生 `%orig` 完成后，且模块 `currentFeed` 与 manager `feed` 两个 getter 均通过 `@16@0:8` ABI、各自 Feed 的 `feedIdString` 均为非空 NSString 且逻辑 ID 相等，并不同于绑定记忆的 `feedID` 时，才开启新的 feed 授权周期；新周期读取当前原生 flags 建基线，不恢复旧 feed 快照。无效、缺失、不一致或未能证明 ID 变化时不重绑；关态仍按原基线 compare-before-restore。

## 证据与未验项

本轮所依目标声明来自快手 14.11.20 / build10129 classdump，三类均声明实例 `-enableAutoPlayNextInNormalScreen`；普通页的运行时 selector/ABI 及 gate 开启时真实原生 `p_tryAutoPlayNext:` 返回 true 已在 PID62567 的临时、未写 flags 探针中观察。探针两次令 gate 假值变真，两次对应原生 `p_tryAutoPlayNext:` 返回假变真；38 秒观察内未见真实 `slideToNextItem`，因此不声称自然翻页通过。探针 unload/detach/shutdown 均成功；该临时运行证据不是本次源码候选的部署证据。

当前源码专项测试执行生产 C 策略 29 用例（17 flags/feed、12 装配），其中新增覆盖同 feed 原生取消、有效 feed ID 改变后的新基线、无效/不一致身份拒绝重绑及 manager/OFF 恢复隔离；并以实际三个 Hook 方法体降阶成 C 跑 12 项开关/原生返回真值组合。其它检查是源码合同。此类测试不执行 Logos 派发/Objective-C 运行时，三类设备端广告路径、原生后续 eligibility 与自然换页仍待目标包验收。CI 原生构建、正式安装与实际自动翻页分别待核；未安装新包前不能称源码修复已真机通过。
