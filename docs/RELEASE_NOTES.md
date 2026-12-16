v1.0.1：修复 iPhone 13 Pro 上四个主页面左右超出屏幕的问题。

- 壁纸独立于内容布局，并按可用视口裁剪；保留原有字号、间距、配色和四个底栏入口。
- 加入四个主页面的 UI 边界、底栏点击和月份切换检查，Release 工作流固定使用 iPhone 13 Pro 模拟器并保存截图。
- 提供 iOS 17+、arm64 真机 Release IPA、本机日历/待办/习惯/专注等功能与源码。
- 自签包使用本机数据；未包含 iCloud 同步、CloudKit 共享和桌面小组件。标准源码保留对应开发者配置。
- 发布前重新验证标准 App / Widget 与自签配置的 XCTest，并完成真机归档、IPA 结构和 SHA-256 校验。

下载 `ShixuCalendar-版本-Sideload-unsigned.ipa` 后，用自己的 Apple ID 或证书重新签名安装。Windows 可使用 Sideloadly，详细步骤见附件 `SIDELOAD.md`。此包尚未由项目维护者完成真实设备重签、安装或像素级 UI 验收。

附件：未签名 IPA、完整源码 ZIP、安装说明、`BUILD-INFO.json`、`SHA256SUMS.txt`。已知功能差距见源码 `docs/FEATURES.md`。
