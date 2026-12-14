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

**首次打开提示“Apple 无法验证 HALSwitch”？** 请先点“完成”，再前往 **系统设置 → 隐私与安全性 → 安全性**，找到 HALSwitch 旁的 **仍要打开**。仅在确认安装包来源可信且未经篡改后继续。

<details>
<summary>查看提示截图和完整操作步骤</summary>

<img src="docs/images/macos-verification-zh.png" width="282" alt="未打开 HALSwitch，提示 Apple 无法验证，左下角为完成按钮">

1. 从“应用程序”打开 HALSwitch。看到上图时，点击左下角的“完成”，保留应用。
2. 打开苹果菜单 → **系统设置 → 隐私与安全性**，向下滚动至“安全性”。如果没有看到 HALSwitch 的提示，请重新尝试打开应用，再返回此处。
3. 确认是本项目发布的可信安装包后，点击 HALSwitch 旁的**仍要打开**，按系统提示验证身份，再点“打开”确认。以后可直接从“应用程序”启动。

此说明仅适用于上图的验证提示。如果系统报告检测到恶意软件或应用已损坏，请停止安装。无需更改全局安全设置。参阅 [Apple 官方说明](https://support.apple.com/zh-cn/102445)。

</details>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/zh-dark.png">
    <img src="docs/images/zh-light.png" width="650" alt="虚拟声卡主窗口，展示已启用、已停用、已启用（隐藏）和受限四种状态，以及重启音频服务入口">
  </picture>
  <br>
  <sub>原生界面预览，设备为示例数据 · <a href="docs/images/zh-light.png">浅色</a> / <a href="docs/images/zh-dark.png">深色</a></sub>
</p>

## 什么是虚拟声卡？

在主窗口点击标题旁的 **什么是虚拟声卡？**，即可查看常见用途和停用后的影响。

没插新耳机，“系统设置 → 声音”里却多了一个设备？它可能是软件创建的**虚拟声卡**。它像一根看不见的音频线，让一个软件播放的声音直接传给另一个软件。

- **录屏**时，录屏软件可以通过这根“线”直接录下视频的声音，无需用麦克风对着扬声器录，也不会通过这条线路录进房间里的说话声。
- **投屏**时，投屏软件可以通过它把声音送到电视。停用后，电视上可能有画面却没声音。

HALSwitch 可以暂时停用这类设备，并保留原文件供你恢复。**不确定哪个软件在用时，先保持原状。** 如果停用后录屏或投屏没声音，重新打开对应开关，再到原软件里测试。

> [!IMPORTANT]
> 当前为开发版。已在一台 Mac 上核对空闲插件移出、放回后的文件完整性。重启后的状态和恢复传声仍待验证。建议先在测试机上试用。

## 从源码构建（可选）

准备一台运行 macOS 13 或更高版本的 Mac，安装完整版 Xcode。首次构建时，Xcode 会通过 Swift Package Manager 获取 [Sparkle](https://sparkle-project.org/) 2.10.1。只有独立更新器链接该框架。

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

HALSwitch 可识别 ToDesk 和贝锐向日葵的部分驱动。匹配到已安装的应用后，列表显示应用图标和本机名称，下方保留声卡名称。无法确认所属应用时，保留原来的声波图标和声卡名称。

1. **确认影响范围。** 点击 ⓘ 查看插件文件名、版本和设备方向。展开“受影响设备”可查看完整列表。上图的 Studio Loop 关联两个设备，关闭一次会同时停用两者。
2. **停用插件。** 关闭右侧开关，核对确认窗口列出的设备，点击“停用虚拟声卡”，按 macOS 提示授权。辅助程序仅在执行变更时运行。
3. **重启音频服务并核对结果。** 停用成功后，点击“重启音频服务”并授权。所有用户的音频会短暂中断。选择“稍后”可在主窗口手动重启音频服务。重启后，在“系统设置 → 声音”中检查相关输入和输出是否消失。HALSwitch 会保留已停用的条目。
4. **恢复使用。** 重新打开开关并确认“恢复虚拟声卡”。也可以选择“撤销上次变更”，或点击“恢复全部”并核对将跳过的受限项。恢复后，请在原软件中实际测试录音、播放或投屏。

**未启动所属软件时**，已安装的插件也可以停用。系统没有活动设备时无法完全判断是否关联外接硬件。请核对插件名称和来源，确认它只提供虚拟声卡后再勾选确认项。开关表示插件是否安装在加载目录，实际传声请在所属软件中验证。

**需要修复 Info.plist 权限时**，请单独确认授权。HALSwitch 会保留原文件，将内容相同、权限为 `root:wheel 0644` 的副本放进插件，并重新核对签名和摘要。恢复插件后默认保留安全权限。如果恢复后原软件仍不能正常使用，退出相关软件，点 ⓘ → **恢复停用前的权限…**，确认后放回原文件。此操作也会恢复原来的写入权限。若厂商已替换插件或内容校验失败，程序会拒绝覆盖。

## 常见问题

| 遇到的情况 | 处理方法 |
| --- | --- |
| 找不到设备 | 打开所属软件后按 **⌘R**。仅支持能独立恢复的第三方 HAL 虚拟音频插件。实体声卡、系统组件和系统扩展不在管理范围内。 |
| 已启用（隐藏） | 如上图的 Meeting Bridge，驱动已加载，但所有设备都隐藏在系统声音列表之外。点 ⓘ 可查看各设备的隐藏标记。 |
| 已安装 | 插件已安装，当前没有活动设备。请先确认它只提供虚拟声卡，再决定是否停用。 |
| 显示“受限” | 按行内提示处理。若设备属于聚集设备或多输出设备，请先在“音频 MIDI 设置”中解除引用。签名或权限异常时请联系厂商，勿放宽权限。 |
| 关闭后显示“待生效” | 请先保存录音、结束通话，再点击“重启音频服务…”。确认并授权后，所有用户的音频会短暂中断，随后自动复查。若仍显示，请保存工作并重启 Mac。 |
| 恢复后显示“待生效” | 打开所属软件后重新检测。若设备仍未出现，保存工作并重启 Mac，再检查声音设置。 |
| 原位置已有文件 | 厂商更新可能重新安装了插件。请保留两份文件，核对版本并联系厂商，切勿覆盖。 |

## 卸载与恢复记录

**删除应用前请先执行“恢复全部”**，确认没有跳过或待生效的设备，并在原软件中逐项验证。删除应用本身不会恢复驱动。

停用时，HALSwitch 将完整的 `.driver` 从 `/Library/Audio/Plug-Ins/HAL/` 移入下方目录的 `Disabled/` 子目录。若已误删应用，请重新构建并运行 HALSwitch，或在 Finder 中按 **⇧⌘G** 前往此目录，查看 `Recovery.txt`。恢复完成前请保留整个目录。

```text
/Library/Application Support/HALSwitch/
```

## 更新与测试

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/zh-about-dark.png">
    <img src="docs/images/zh-about-light.png" width="47%" alt="关于 HALSwitch，版本号旁可打开更新日志，下方可检查更新">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/zh-notes-dark.png">
    <img src="docs/images/zh-notes-light.png" width="47%" alt="0.1.3 更新日志，展示应用识别和停用后的重启提示">
  </picture>
</p>

首次安装或升级到带有内置更新日志的新版本时，启动后会自动显示一次本版变化。点击“知道了”关闭，之后可从 **关于 HALSwitch → 更新日志** 再次查看。日志支持离线阅读，“查看所有版本”会打开 GitHub Releases。

默认每次启动都检查正式版。持续运行时，每 24 小时再检查一次。应用先读取 GitHub Pages 的版本信息，读取失败时通过 [GitHub Releases](https://github.com/zayvion/HALSwitch/releases/latest) 确认最新标签。设备清单和声卡操作记录留在本机。可在 **关于 HALSwitch** 中关闭自动检查或手动检查。

- 发现新版本时，点击 **下载并安装**。更新器会核对所选版本，验证发布清单和 DMG 的 Ed25519 签名，安装后重新打开 HALSwitch。若校验失败，请保留现有版本。
- 点击 **稍后**，本次运行期间不会再提醒同一版本。需要时仍可从窗口底部或“关于”中安装。
- 从 0.1.1 或更早版本升级时，需先手动安装一次带更新器的版本。请从“应用程序”中启动。更新签名与 Apple Developer ID 签名、公证相互独立。

### 发布可自动安装的版本

维护者应同时递增应用版本号和构建号，在保存 HALSwitch 签名密钥的 Mac 上运行 `Scripts/Package.sh --sign-update`。将 `dist/v<版本号>/` 中的原始 DMG、`.sha256` 和 `appcast.xml` 一起上传到对应的 `v<版本号>` 正式 Release，然后标记为 Latest。签名后不要修改清单或重新打包。普通本地构建运行 `Scripts/Package.sh`，无需访问维护者密钥。

私钥保存在登录钥匙串的 `cn.lzllzl.HALSwitch` 账户下，请单独安全备份。切勿将私钥提交到仓库或上传到 Release。丢失密钥后，现有用户需要手动安装包含新公钥的版本。

在仓库根目录运行 `swift test` 测试共享逻辑，或在 macOS 14 及以上版本的 Xcode 中按 **⌘U**。文件操作测试使用临时目录中的样本。

[反馈问题](https://github.com/zayvion/HALSwitch/issues) · [联系作者](mailto:me@lzllzl.cn) · [MIT 许可证](LICENSE) · © 2026 Zayvion
