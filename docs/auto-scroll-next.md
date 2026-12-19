# 自动滑动（自动切换下一条）

## 使用与范围

- 独立开关默认关闭，设置只保存 KS999 自己的 `com.ygxmm.ks999.auto_scroll_next`。
- 开启代表对当前原生模块实例的两个切换标志授权；不改快手全局自动播放设置或系统音量。
- 全部视频页（首页 Tab、发现、精选、关注、同城、详情、广告详情）各自的原生模块实例都会同步：装配 `loadComponents:` 之后，以及 `updateWithFeed:`、`enableSwitchNextWithFeed:`、`videoPlayingStatusChanged:feed:`、`ksgr_itemDidChange:`、`observeStatusEvents` 五个原生入口。不是只对精选页生效。
- 一次授权失败（例如模块 manager 尚未接线完成时 setter 抛异常）会保留该标志为未完成状态，下一次原生回调继续重试；已经成功写入（Applied）的标志在原生取消后不会被抢回。
- 原生 Feed 资格、播放完成、降级/disabled、后台/面板/取消等判定继续生效。没有定时模拟滑动、逐帧滚动 Hook 或强制每条播放改写。

## 单一装配与状态归属

`KSGRComponentManager -loadComponents:` 是装配增强的唯一入口。目标缺失时仅追加 `KSGrootComponentItem` 描述项，实际创建、原生接线、`modInit`、持有与退出由 Groot 负责；删除了对旧 `KSGRKwaiModuleInitializer` 的失效接线及手动构造/假回滚路径。

构造前按实际组件、同上下文服务和共享 pending 预约排重，保留其它 Item 的身份与顺序。`%orig` 一次且原生异常不吞；只有增强准备失败时原样透传。关态从未接管时不检查原生集合、不创建描述项。

两个标志共用一条状态写入/恢复路径，按真实 TipsManager 的弱身份分别记录每轮基线及不确定写入。部分 setter 失败仍可在关闭时归还；稳定开启不重写原生取消。关闭只归还本增强仍拥有的字段，不用旧 manager 快照覆盖新对象。

## 证据与未验项

本轮只读证据对应快手 14.11.20 / build10129，PID8629：当前精选页旧 initializer=nil、旧 modules=[]，Groot 持有174个组件。已核原生装配/初始化桥/退出链；切页事件窗口未触发重新装配，不作为新功能运行通过证据。

主机测试执行实际生产 C 策略24用例（12状态、12装配），其它合同/解析器测试是源码检查或独立模型。CI 原生构建、正式安装和实际自动翻页需分别核验；未安装新包前不能称真机功能已通过。
