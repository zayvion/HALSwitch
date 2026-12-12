import Foundation

/// Match the app language selected in System Settings.
func tr(_ chinese: String, _ english: String) -> String {
    Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true ? chinese : english
}

extension Block {
    /// Include a next action for each unsafe or unverifiable state.
    var message: String {
        switch self {
        case .host: return tr("无法确认是独立 HAL 音频插件", "Cannot verify a standalone HAL audio plug-in")
        case .mixed: return tr("无法确认所有设备均为独立虚拟声卡", "Cannot verify all devices as virtual")
        case .primary: return tr("请先切换默认声音设备", "Choose a different default audio device")
        case .grouped: return tr("请先在“音频 MIDI 设置”中解除组合", "Remove from aggregate in Audio MIDI Setup")
        case .busy: return tr("请先结束播放或录音", "Stop playback or recording first")
        case .unknown: return tr("无法确认状态，请重新检测", "State uncertain. Scan again")
        case .ambiguous: return tr("插件标识重复，请核对安装来源", "Duplicate plug-in identity. Check installation")
        case .metadata: return tr("Info.plist 权限不安全，请联系厂商", "Unsafe Info.plist permissions. Contact the vendor")
        case .unsafe: return tr("文件权限或路径不安全，建议联系厂商", "Unsafe permissions or path. Contact the vendor")
        case .unsigned: return tr("无法验证签名，请检查安装来源", "Signature unverifiable. Check the installation")
        case .conflict: return tr("原位置已有文件，请核对版本，未覆盖", "Destination occupied. Check versions. Nothing overwritten")
        case .missing: return tr("文件缺失，请从原厂重新安装", "Files missing. Reinstall from the vendor")
        case .damaged: return tr("保管记录与文件不符，请人工核对", "Recovery record mismatch. Inspect both locations")
        case .stale: return tr("设备或文件已变化，请重新确认", "Device or file changed. Review again")
        case .permission: return tr("未获管理员授权", "Administrator authorization denied")
        case .cancelled: return tr("已取消授权，未更改声卡", "Authorization cancelled. No devices changed")
        case .helper: return tr("辅助程序缺失或校验失败，请重新安装 HALSwitch", "Helper missing or invalid. Reinstall HALSwitch")
        case .locked: return tr("另一个操作正在执行，请稍后重新检测", "Another change is in progress. Scan again shortly")
        case .rolledBack: return tr("恢复校验失败，插件已退回保管区，请核对文件", "Restore verification failed. Plug-in returned to storage. Check files.")
        case .volume: return tr("原目录和保管区不在同一卷，未移动文件", "Directories are on different volumes. Nothing moved")
        case .restart: return tr("驱动已放回，请启动所属软件。若设备仍未出现，请重启 Mac。",
                                 "Driver restored. Open the host app. If the device is still missing, restart your Mac.")
        }
    }
}
