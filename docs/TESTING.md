# 验证与验收

## 当前实际执行

当前 Windows 没有 Swift/Xcode/iOS SDK。已执行工程生成、Swift tree-sitter 语法分析、plist 解析、资源和源文件引用检查。它们不能验证 Apple SDK 类型、SwiftUI 编译或运行结果。

XCTest 源码已编写，尚未执行。当前不代表编译成功、真机可运行或像素级验收通过。

2026 年 12 月 16 日的最终静态检查记录：

| 检查 | 实际结果 |
| --- | --- |
| Xcode 工程生成 | 46 个 App、2 个 Widget、6 个测试源文件成员；共享结构体属于两个 target |
| PBX 引用与 target 配置 | 155 个对象、plist、扩展嵌入、scheme 检查通过 |
| Swift 语法树、资源与源文件覆盖 | 53 个实际 Swift 文件，0 个问题 |
| XCTest | 64 个测试函数已编写，未执行 |
| Apple SDK 类型检查与构建 | 未执行；当前无 Swift/Xcode/iOS SDK |
| 模拟器、真机、像素比对、双设备同步 | 未执行 |

Windows 静态检查：

    python scripts/generate_project.py
    python scripts/validate_project.py
    python -m pip install --target tools/vendor -r tools/requirements-validation.txt
    python tools/validate_project.py

## macOS 编译与测试

在已安装 iPhone 模拟器的 Mac 运行：

    bash scripts/verify_on_macos.sh

脚本生成工程、选择可用模拟器、编译 App/Widget 并执行 XCTest。结果保存在 build 目录的 xcresult 文件。也可在 Xcode 选 ShixuCalendar scheme 后 Command-U。CI 工作流已提供配置，未在远端运行。

## 自动化测试范围

测试涉及重复规则/间隔、月末/闰年、DST、跨午夜、全天排他边界、所选时区表单、系列移动及单次例外、时间轴重叠、冲突、ICS 转义/折行/单次覆盖/异常、订阅来源隔离、中文日期、重复任务撤销/子任务、附件批次失败回滚和引用保护、习惯暂停/连续记录/每周累计/月率分母/首周豁免、生日、专注后台恢复/幂等、统计边界、本机排期、JSON 往返和提醒时间组成。

## 必须补做的真机验收

1. 对照原图检查多种 iPhone 屏幕的字号、间距、圆角、卡片与键盘；检查深浅色、动态字体及 VoiceOver。
2. 新建跨午夜/月/年的普通、全天与重复日程；编辑/删除单次和整个系列。
3. 重叠冲突、月历长按连续范围、拖动日期/时间/时长、跨 DST 系列移动、清单排序、任务完成撤销和子任务。
4. 强制关闭重开后，数据、专注剩余/暂停、目标进度保留；专注时长不重复计入。
5. 通知允许/拒绝、后台/锁屏、多个提醒、静音、通知内完成/稍后、删除取消、旅行时区。
6. JSON 导出→清空→恢复及新安装目录的三类附件；ICS 与 Apple 日历交叉导入导出、通过分享菜单打开 ICS、HTTPS 订阅更新和取消。
7. 配置 App Groups 后添加桌面和锁屏组件，检查次日与隐私显示。
8. 同账号双设备测试个人 iCloud；不同账号测试共享邀请、读写权限、手动发布/刷新及撤销。
9. 拒绝定位/语音/通讯录/日历权限和断网，确认错误说明及核心离线操作。

## 发布前条件

真实 Apple Developer Team、唯一 Bundle IDs、App Group 与 CloudKit 容器。CloudKit schema 需从开发环境验证后部署生产。共享使用 ShixuCalendar record type，字段 name/color/calendarID/ics/modifiedAt，recordName 需可查询索引。隐私清单、天气服务条款和 App Store 信息应按最终配置核对。
