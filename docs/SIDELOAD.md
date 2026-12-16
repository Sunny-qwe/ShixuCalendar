# 时序 Calendar 自签安装

下载地址：https://github.com/Sunny-qwe/ShixuCalendar/releases

选择附件 `ShixuCalendar-版本-Sideload-unsigned.ipa`。这是 iOS 17+、arm64 真机的 Release 包，需要先用你自己的 Apple 账户或证书签名。源码 ZIP 与 XCTest 报告不能安装到 iPhone。

## Windows 使用 Sideloadly

1. 从 https://sideloadly.io/ 安装 Sideloadly，并按其官网说明安装 Apple 设备驱动。
2. 用数据线连接 iPhone，解锁并选择“信任此电脑”，在工具中选中设备。
3. 把下载的 `.ipa` 拖入 Sideloadly，填入你自己的 Apple ID，点击 Start，按工具提示完成认证与安装。Apple 账户只在你选择的签名工具中使用，无需交给本项目或上传至 GitHub。
4. 若系统要求，在 iPhone“设置 → 隐私与安全性 → 开发者模式”开启并重启；在“设置 → 通用 → VPN 与设备管理”信任相应开发者。具体提示随 iOS 版本和签名方式变化。
5. 打开“时序日历”，先检查新建日程、完成待办、关闭重开后的数据保留，再按需授权通知、语音、位置或通讯录。

签名有有效期，请按工具提示定期续签。更新或续签时尽量保持相同 Apple ID 和应用标识，并先在 App 内导出完整 JSON 备份；删除 App 会移除其本机数据。

## 能力范围

| 项目 | 自签包 | 标准源码配置 |
| --- | --- | --- |
| 本机日历、待办、习惯、目标、专注与统计 | 包含 | 包含 |
| JSON / ICS / CSV、附件、系统权限入口 | 包含，仍需设备授权 | 包含 |
| iCloud 个人同步与共享 | 关闭，使用本机存储 | 需要自己的开发者账户与 CloudKit 容器 |
| 桌面 / 锁屏小组件 | 未嵌入扩展 | 需要扩展签名与 App Groups 配置 |

自签包不请求 iCloud 或 App Groups 权限，进入相关页面会显示能力说明。即使旧设置启用了云同步，此配置仍使用本机数据库。完整需求差距见源码中的 `docs/FEATURES.md`。

本项目没有替你完成真实设备重签、安装或 UI 验收。Release 中的构建记录证明两种配置通过模拟器测试，并完成了真机架构归档与包结构检查。

## 检查下载与重新构建

Release 附件 `SHA256SUMS.txt` 提供文件校验和，`BUILD-INFO.json` 包含提交号、版本、架构和 Xcode 信息。Windows 可运行：

```powershell
Get-FileHash .\ShixuCalendar-1.0.0-Sideload-unsigned.ipa -Algorithm SHA256
```

有 Mac 时可自行生成同一自签配置：

```bash
bash scripts/verify_on_macos.sh --sideload
RELEASE_TAG=v1.0.0 bash scripts/build_ipa.sh
```

归档无须把证书存进仓库。若要使用标准配置和云服务，先运行 `python3 scripts/generate_project.py`，再按 README 在 Xcode 配置自己的 Team、Bundle IDs、App Groups 和 CloudKit 容器。
