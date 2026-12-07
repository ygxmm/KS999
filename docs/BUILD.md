# 构建 KS999

## 环境

需要 Theos、iOS SDK、Clang、ldid 与 dpkg。主工程收集 `Hooks/*.xm` 和 `Sources/*.m`；编译包版本通过 `KS999_PACKAGE_VERSION=$(THEOS_PACKAGE_BASE_VERSION)` 内嵌到关于页，不读取快手 App 的版本冒充插件版本。

日常保留本地编译方式。正式三环境双架构构建使用本仓库 `Build KS999` 工作流：macOS／Xcode 16.4、固定提交的 RootHide Theos、`iPhoneOS16.5.sdk`。此 SDK 目录的上游元数据实际可能为 16.4，不能把目录名当成链接版本的证明。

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
