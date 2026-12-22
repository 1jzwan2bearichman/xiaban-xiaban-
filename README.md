# 下班倒计时

Mac 桌面常驻的下班倒计时，做成动态岛一样的黑色胶囊：中间是距离下班的倒计时，右侧「今日已赚」按月薪实时跳动，文案会定时转场滑出。默认上班 09:30、下班 18:30，可在设置里改。

A Mac desktop countdown to the end of the workday, as a Dynamic Island–style black capsule showing time left and money earned today.

## 功能

- **倒计时 + 今日已赚**：同一套逻辑同步开始和结束，金额精确到分实时跳动，下班即停
- **文案转场**：阶段变化、整点时滑出一句文案，平时每 5 分钟轮播，设置里可关
- **整胶囊拖动**：拖到任意位置，重启保留
- **没有打卡**：只按上下班时间走，胶囊单击不做事、拖动移位
- **今天休息**：休息日一键切换
- **菜单栏显示**：距离下班 / 已上班 / 今日已赚可选
- **可设置**：上下班时间、月薪、币种、开机启动

不联网，不申请辅助功能、屏幕录制等隐私权限，数据只存本机。

## 下载安装

到 [Releases](https://github.com/1jzwan2bearichman/xiaban-xiaban-/releases) 下载压缩包，解压后把 `Xiaban.app` 拖进「应用程序」。第一次打开如提示无法验证开发者：右键 `Xiaban.app` →「打开」→ 再点「打开」（个人开发未做 Apple 公证，之后正常双击即可，不需要关闭 Gatekeeper）。

系统要求：macOS 13 或更新，Apple 芯片和 Intel 均可。

## 从源码构建

需要 macOS 13+ 和 Xcode 命令行工具（`xcode-select --install`），仓库根目录执行：

```bash
bash macos/scripts/build-app.sh
```

脚本先跑工时规则测试，再生成 `dist/Xiaban.app` 并临时签名，不会自动安装或启动。

## 规则测试

```bash
python3 -m unittest discover -s macos/Tests -v
```

## 目录

- `macos/`：应用源码与构建脚本
- `copy/`：各阶段文案
- `design/`：早期设计稿
