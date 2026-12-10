# 下班倒计时

Mac 桌面常驻的下班倒计时。黑色团子陪你等下班，背景是透明的。上班时间、下班时间和每天的工作时长可以自己设，默认上班 09:30、下班 18:30、8 小时。

A Mac desktop countdown to the end of the workday. A black blob keeps you company on a transparent background. Start, clock-out, and daily hours are editable; the defaults are 09:30, 18:30, and 8 hours.

## 现在有什么

- `design/`：定稿设计 v2.3（补卡流程），以及 v2.2 的状态总览和惊讶动效。
- `copy/`：各阶段的趣味文案。同一阶段里的句子随机出现。
- `macos/`：菜单栏应用。构建后得到 `dist/Xiaban.app`，不会装进「应用程序」。

## 在 Mac 上构建

需要 macOS 13 或更新，并装有 Xcode 命令行工具（`xcode-select --install`）。在仓库根目录执行：

```bash
bash macos/scripts/build-app.sh
```

脚本会先跑工时规则测试，再在 `dist/Xiaban.app` 里生成应用，并做临时签名。它不会把应用拷进「应用程序」，也不会启动它。构建完成后，在 Finder 里打开 `dist/Xiaban.app`。

在本机刚构建出来的应用可以直接打开，不需要关闭 Gatekeeper，也不要执行 `sudo spctl --master-disable`。应用不联网，不申请辅助功能、屏幕录制或其他隐私权限。开机启动是设置里的可选项，默认关闭。

这不是经过 Apple 公证的安装包。换一台 Mac 使用时，请在那台 Mac 上重新构建，而不是关掉 Gatekeeper。

没有 Xcode 图形界面也可以，脚本用的是 `swiftc` 和 `codesign`。

## 图标

软件图标是方案 A 的暖米白底，在 `macos/Resources/AppIcon.icns`。Finder 里，以及把应用固定在程序坞时，用的是这张图。应用运行时留在菜单栏，不占程序坞图标，也不抢当前窗口的焦点，这样开机启动不会把登录界面顶住。菜单栏只显示数字：距离下班、已上班，或今日已赚，在设置里选。时间含秒，金额是两位小数。

最低系统是 macOS 13。工程按 macOS 13 的 AppKit 编写（构建目标 `apple-macosx13.0`）。

## 规则测试

工时、阶段和总览图里的示例数字有一份对照实现，在这台没有 Mac SDK 的环境里也能跑：

```bash
python3 -m unittest discover -s macos/Tests -v
```

Mac 上的构建脚本会另外编译并运行 `macos/Tests/RunCases.swift`，用同一组数字检查 Swift 实现。

## 协作方式

主分支只放定稿。每次改动在单独的分支上提交，再开合并请求，审查通过后再合进主分支。
