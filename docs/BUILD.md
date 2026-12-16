# 构建 KS999

## 环境

需要 Theos、iOS SDK、Clang、ldid 与 Debian 包校验工具。主工程收集 `Hooks/*.xm` 和 `Sources/*.m`；插件在 Xcode 主机上编译成 arm64 与 arm64e。包随后交给 Ubuntu job 用 `dpkg-deb` 检查相同 SHA-256 的原生构建产物，不在 macOS runner 上排 Homebrew 的 Intel 工具源码构建队列。

推送 main 时，工作流默认使用公开仓库免费的 `macos-15-intel`（Xcode 16.4）构建，再由 `ubuntu-24.04` 验包；手动运行可选 `macos-15` Apple Silicon。Intel 主机只安装有固定 SHA-256 和 Mach-O 架构门禁的 ldid，Theos 使用固定提交内的 `dm.pl` 并将 DEB 压缩设为 gzip，Ubuntu 对 DEB 执行实际元数据与 arm64/arm64e payload 校验。两种主机的 iPhoneOS16.5 SDK 都使用相同的摘要固定缓存。插件版本会内嵌到关于页；不读取快手 App 的版本冒充插件版本。

日常保留本地编译方式。正式三环境构建仍使用同一固定 RootHide Theos 和 Xcode 16.4；构建本身不会发布 Release。

本地命令：

```sh
export THEOS=/path/to/compatible/theos
sh build.sh rootless
sh build.sh rootful rootless roothide
```

每种环境必须真实分别编译，不得把 Rootless 包改名为 RootHide 包，或把 arm64 切片头改成 arm64e。某些 Linux 链接器接受 arm64e 目标却生成 arm64 头，须检查实际 Mach-O 切片。

## 回归

```sh
for test in Tests/check-*.py; do python3 "$test" -q || exit; done
for source in Tests/*-policy.c; do
  output=$(mktemp)
  cc -I Headers "$source" -lm -o "$output" && "$output" || exit
  rm "$output"
done
python3 .github/scripts/test_collect_release.py -q
```

这些分别验证源码接线、生产 C 策略及打包校验器；不是 UIKit 真机视觉测试。直播交接、浅深色、商品卡动态变化、开关恢复仍需安装后验证。

## 发布

推送 main 或手动执行工作流会生成三种环境的制品，**不会自动创建 Release**。CI 版本按 `5.2.0-${github.run_number}` 生成，不使用历史本地测试后缀。

下载同一提交的三个制品 ZIP，核对 GitHub artifact digest 后运行：

```sh
python3 .github/scripts/collect-release.py verify-all \
  --artifacts ./downloaded --version 5.2.0-N --source-sha 完整提交SHA
```

只有三环境均成功且校验通过，才发布三个 DEB、Rootful 原样提取的 `KS999.dylib`、`SHA256SUMS` 五个附件。检查所有切片签名及实际下载摘要；不要用旧包补新提交的缺失产物。构建脚本不安装插件、不改用户设置或重启设备。
