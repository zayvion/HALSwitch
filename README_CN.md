<p align="center"><img src="App/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" width="88" alt=""></p>
<h1 align="center">HALSwitch</h1>
<p align="center"><strong>收起暂时不用的虚拟声卡，需要时再打开。</strong></p>
<p align="center">
  <a href="README.md">English</a> · <b>简体中文</b>
  <br>
  macOS 13+ · SwiftUI · Core Audio · <a href="LICENSE">MIT</a>
</p>

<p align="center">
  <strong><a href="https://github.com/zayvion/HALSwitch/releases">前往 GitHub Releases 下载 DMG</a></strong>
  <br>
  <sub>适用于 Apple 芯片和 Intel 芯片的 Mac · 无需安装 Xcode</sub>
</p>

在最新版本的 **Assets** 下点击 <code>HALSwitch-版本号-universal.dmg</code> 即可下载。打开 DMG，将 **HALSwitch** 拖入“应用程序”，再从“应用程序”中启动。若发布页为空，说明安装包尚未发布，可按下方说明从源码构建。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/zh-dark.png">
    <img src="docs/images/zh-light.png" width="610" alt="虚拟声卡列表中，Studio Loop 已启用，Remote Audio 已停用，Screen Capture 因正在使用而受限">
  </picture>
  <br>
  <sub>原生界面预览，设备为示例数据 · <a href="docs/images/zh-light.png">浅色</a> / <a href="docs/images/zh-dark.png">深色</a></sub>
</p>

录屏、投屏或远程桌面软件可能会在 Mac 的声音列表里留下虚拟输入或输出。HALSwitch 让你按插件停用这些设备，保留原文件和恢复记录，之后可以在同一窗口重新启用。

> [!IMPORTANT]
> 当前为开发版。已在一台 Mac 上核对空闲插件移出、放回后的文件完整性。重启后的状态和恢复传声仍待验证。建议先在测试机上试用。

## 从源码构建（可选）

准备一台运行 macOS 13 或更高版本的 Mac，安装完整版 Xcode。项目不依赖第三方 Swift 包。

```sh
git clone https://github.com/zayvion/HALSwitch.git
cd HALSwitch
open HALSwitch.xcodeproj
```

1. 在 Xcode 顶部选择 **HALSwitch → My Mac**，按 **⌘R** 构建并运行。
2. 打开主窗口即可查看设备。按 **⌘R** 可在 HALSwitch 中重新检测，查看列表无需管理员授权。
3. 如需单独运行，在 Xcode 的 **Products** 中找到 `HALSwitch.app`，右键选择 **Show in Finder**，将整个应用复制到“应用程序”。请保留包内的辅助程序。

## 停用和恢复

> [!WARNING]
> **切换会影响这台 Mac 的所有账户。** 请先保存工作，结束播放、录音和投屏。如果目标设备是默认输入或输出，请先在“系统设置 → 声音”中切到其他设备。

1. **确认影响范围。** 点击 ⓘ 查看插件文件名、版本和设备方向。展开“受影响设备”可查看完整列表。上图的 Studio Loop 关联两个设备，关闭一次会同时停用两者。
2. **停用插件。** 关闭右侧开关，核对确认窗口列出的设备，点击“停用虚拟声卡”，按 macOS 提示授权。辅助程序仅在执行变更时运行。
3. **核对结果。** 在“系统设置 → 声音”中检查相关输入和输出是否消失。HALSwitch 会保留已停用的条目。
4. **恢复使用。** 重新打开开关并确认“恢复虚拟声卡”。也可以选择“撤销上次变更”，或点击“恢复全部”并核对将跳过的受限项。恢复后，请在原软件中实际测试录音、播放或投屏。

**未启动所属软件时**，已安装的插件也可以停用。系统没有活动设备时无法完全判断是否关联外接硬件。请核对插件名称和来源，确认它只提供虚拟声卡后再勾选确认项。开关表示插件是否安装在加载目录，实际传声请在所属软件中验证。

**需要修复 Info.plist 权限时**，请单独确认授权。HALSwitch 会保留原文件，将内容相同、权限为 `root:wheel 0644` 的副本放进插件，并重新核对签名和摘要。恢复插件后默认保留安全权限。如果恢复后原软件仍不能正常使用，退出相关软件，点 ⓘ → **恢复停用前的权限…**，确认后放回原文件。此操作也会恢复原来的写入权限。若厂商已替换插件或内容校验失败，程序会拒绝覆盖。

## 常见问题

| 遇到的情况 | 处理方法 |
| --- | --- |
| 找不到设备 | 打开所属软件后按 **⌘R**。仅支持能独立恢复的第三方 HAL 虚拟音频插件。实体声卡、系统组件和系统扩展不在管理范围内。 |
| 显示“受限” | 按行内提示处理。若设备属于聚集设备或多输出设备，请先在“音频 MIDI 设置”中解除引用。签名或权限异常时请联系厂商，勿放宽权限。 |
| 显示“待生效” | 打开所属软件后重新检测。若系统列表仍未更新，保存工作并重启 Mac，再检查声音设置。 |
| 原位置已有文件 | 厂商更新可能重新安装了插件。请保留两份文件，核对版本并联系厂商，切勿覆盖。 |

## 卸载与恢复记录

**删除应用前请先执行“恢复全部”**，确认没有跳过或待生效的设备，并在原软件中逐项验证。删除应用本身不会恢复驱动。

停用时，HALSwitch 将完整的 `.driver` 从 `/Library/Audio/Plug-Ins/HAL/` 移入下方目录的 `Disabled/` 子目录。若已误删应用，请重新构建并运行 HALSwitch，或在 Finder 中按 **⇧⌘G** 前往此目录，查看 `Recovery.txt`。恢复完成前请保留整个目录。

```text
/Library/Application Support/HALSwitch/
```

## 更新与测试

设备列表留在本机。默认每天向 [GitHub Releases](https://github.com/zayvion/HALSwitch/releases) 检查更新，不会自动下载安装。可在“关于 HALSwitch”中关闭自动检查或手动检查。

在仓库根目录运行 `swift test` 测试共享逻辑，或在 macOS 14 及以上版本的 Xcode 中按 **⌘U**。文件操作测试使用临时目录中的样本。

[反馈问题](https://github.com/zayvion/HALSwitch/issues) · [联系作者](mailto:me@lzllzl.cn) · [MIT 许可证](LICENSE) · © 2026 Zayvion
