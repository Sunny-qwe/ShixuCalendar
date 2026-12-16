# 时序 Calendar · iOS 原生工程

根据用户提供的需求文档和拼版原型实现，使用 SwiftUI、SwiftData、UserNotifications、EventKit、MapKit、CloudKit 与 WidgetKit。最低 iOS 17；包含 App、小组件扩展、业务 XCTest 和 UI XCTest 四个 target，没有第三方运行时依赖。

**验证状态：标准 App / Widget 已通过 GitHub macOS 上的 Xcode 构建及 64 项 XCTest（0 失败）。** [成功记录](https://github.com/Sunny-qwe/ShixuCalendar/actions/runs/49753436451)。自签发行包由独立 Release 工作流再次验证后发布；真机安装、系统服务和逐像素 UI 仍需验收。具体覆盖与剩余差距见 [功能清单](docs/FEATURES.md)。

## 下载与自签安装

在 [GitHub Releases](https://github.com/Sunny-qwe/ShixuCalendar/releases) 下载 `ShixuCalendar-版本-Sideload-unsigned.ipa`，使用自己的 Apple 账户或证书重新签名后安装到 iOS 17+ 设备。此 IPA 是 arm64 真机 Release 构建，不能直接点击安装。具体步骤见 [自签安装说明](docs/SIDELOAD.md)。

自签包使用本机数据，未包含 iCloud 同步、CloudKit 共享和桌面小组件；源码中的标准配置保留这些能力，需自行配置开发者权限。发布附件包含源码、校验和与构建信息，没有任何人的签名证书。

## 在 Mac 打开

1. 将整个目录复制到安装完整 Xcode 16 或更新版本的 Mac。
2. 打开 `ShixuCalendar.xcodeproj`，选择 `ShixuCalendar` scheme 和已安装的 iPhone 模拟器。无需 CocoaPods、XcodeGen 或下载 Swift Package。
3. 先运行 `bash scripts/verify_on_macos.sh`，进行 App/Widget 构建和单元测试；也可在 Xcode 使用 Command-R / Command-U。
4. 首次启动写入可删除的示例日程、任务与习惯，时间按首次启动当天生成。天气、通知、通讯录、日历、麦克风与 iCloud 均有主动开启入口。

Windows 不能使用 Xcode 打开和构建此原生工程；可以下载发行包后在本机完成自签。未配置 TestFlight 发布。

## 页面入口

保留原图四个底栏：**日历 / 待办 / 视图 / 我的**。需求文档建议的专注和统计，通过「我的」和效率模块内部导航进入。

- **日历**：月历、农历、中国与世界节日、天气、当天事件；点月份跳转日期/切换视图或开关农历与节日，点日期下方节日摘要查看当天完整列表，长按后拖过日期可创建连续全天安排。
- **待办**：当日日程、智能清单、自定义清单、子任务、批量操作、拖动排序和任务转日程。
- **视图**：日、周、月、年；更多菜单进入议程、综合时间线及 2/3/4/5/7 天视图。时间轴长按拖动事件、拖动底部把手调整时长。
- **我的**：主题、日历与订阅、通知、专注、习惯、目标项目、统计、生日倒计时、通讯录导入、共享、备份和最近删除。

新建日程的「更多设置」包括时区、参与人、标签、隐私、附件等。中文自然语言与离线听写先填入可检查的表单，点击保存才创建记录。「智能计划」使用本机规则寻找空档和拆解任务，无生成式 AI 服务调用。

## 真机签名与系统服务

在 Xcode 为 App 和 Widget 选择你的 Developer Team，并按 Apple 账号下的实际标识修改：

| 项目 | 工程默认值 |
| --- | --- |
| App Bundle ID | `com.shixu.calendar` |
| Widget Bundle ID | `com.shixu.calendar.widgets` |
| App Group | `group.com.shixu.calendar` |
| iCloud container | `iCloud.com.shixu.calendar` |

修改 App Group 时同步修改两个 entitlements、`WidgetBridge.swift` 与 `ShixuWidgets.swift`；修改 CloudKit 容器时同步修改 App entitlements、`Models.swift`、`SharingService.swift` 和 `DataManagementView.swift`。开启 App Groups 与 iCloud/CloudKit capabilities。个人云同步默认关闭，开启后按界面提示重启。核心日历可离线使用。

共享使用 CloudKit 私人邀请，按系统界面设置查看或编辑权限，支持撤销。自定义 record type 为 `ShixuCalendar`，字段 `name` / `color` / `calendarID` / `ics` / `modifiedAt`，查询需要 `recordName` 索引；在开发环境验证后再部署 production schema。共享采用**手动发布和刷新快照**，并发版本会阻止直接覆盖并保留本地副本；没有团队实时推送。附件文件目前通过完整 JSON 备份迁移，尚未跨设备自动同步。

农历与节日默认显示，已明确关闭的偏好会保留。内置离线节日数据覆盖 2020–2035 年、247 个有记录的国家和地区，包含国家及地区公共假日、传统/宗教/民俗节日，以及 245 条联合国国际日和国际周规则。数据约 5.8 MiB，随 App 安装，无需订阅；详见 [节日数据说明](docs/HOLIDAYS.md)。未来临时调休或新设节日需更新数据，不能据此保证收录世界上每一个民间纪念日。

节假日订阅仍接受用户提供的 HTTPS ICS 地址，添加后可手动刷新，用于补充自定义来源。

## 工程结构

```text
ShixuCalendar/
  Core/                 模型、设置、日期引擎、设计系统、共享组件
  Features/
    Calendar/           月历与多视图
    Events/             日程表单、详情、搜索、导入、语音
    Productivity/       任务、习惯、目标、专注、统计、本机规划
    Settings/           权限、主题、多日历、订阅、共享与数据
  Services/             通知、天气、语音、ICS、备份、共享
  Shared/               App 与 Widget 共用的快照结构
  Resources/            图标、壁纸、头像和隐私清单
ShixuWidgets/           主屏幕与锁屏小组件
ShixuCalendarTests/     关键业务 XCTest 源码
ShixuCalendarUITests/   四个主页面的屏幕边界回归与截图
Config/                Info.plist、entitlements
scripts/               工程生成、PBX 结构校验、macOS 构建测试
tools/                 美术资源生成和 Swift 语法校验
docs/                  功能、数据库、验收及原始参考
```

## 静态校验与重新生成

交付中已包含生成好的资源与 `.xcodeproj`，普通打开无需 Python。增加 Swift 文件后重新生成工程：

```powershell
python scripts/generate_project.py
python scripts/validate_project.py
python -m pip install --target tools/vendor -r tools/requirements-validation.txt
python tools/validate_project.py
```

工程生成脚本会重写项目配置，包括默认 Bundle ID 和空 Developer Team；真机签名配置应在生成之后设置。它保留 `xcuserdata`。语法解析与工程结构校验不能替代 Xcode 类型检查、构建或运行测试。

需要重新制作资源时安装 Pillow 并运行 `python tools/generate_art.py`。脚本优先从 `docs/reference/prototype-original.jpg` 裁切用户提供的头像、壁纸和品牌图；拼版缩略图放大不能恢复细节。

进一步说明：[功能清单](docs/FEATURES.md) · [数据库](docs/DATABASE.md) · [测试与验收](docs/TESTING.md) · [UI 对照](docs/UI_REFERENCE.md)
