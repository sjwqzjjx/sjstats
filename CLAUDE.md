# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

SJStats：原生 SwiftUI 编写的 macOS 菜单栏系统监控（macOS 14+，Apple Silicon，Swift 6 严格并发，纯 SPM，无 Xcode 工程）。面向用户的说明见 README.md，版本记录见 CHANGE。

## 常用命令

```bash
swift build                                  # 编译
swift test                                   # 全部测试（Swift Testing）
swift test --filter LocalizationTests        # 单个测试套件或测试函数（按名称匹配）
./scripts/build-app.sh                       # release 构建并组装 build/SJStats.app（临时签名）
open build/SJStats.app                       # 以应用身份运行（看网络 / 局域网数据必须这样启动）
./scripts/build-dmg.sh                       # 生成 build/SJStats-<版本>.dmg 并校验
```

没有配置 lint 工具。需要 release 性能数据时用 `swift test -c release -Xswiftc -enable-testing --filter <名称>`。

重启已安装的实例：`pkill -x SJStats; open build/SJStats.app`。导出模式会用 `open -n` 另起实例，结束后自动退出。

## 必须知道的陷阱

**内核按调用方过滤套接字表与 ARP 表。** `net.inet.{tcp,udp}.pcblist_n` 和 `NET_RT_FLAGS` 只对“以独立 .app 启动的进程”返回完整数据：
- 从终端运行 `.build/debug/SJStats` 或 `swift test` 读到的是空表；`NetworkActivityIntegrationTests` 因此会自动跳过。
- 由应用启动的子进程同样被过滤，所以**不要调用 `netstat`、`arp` 命令**，一律在进程内读 sysctl 并解析二进制（`SocketTableParser`、`ARPTableParser`）。
- `/bin/ps` 是 setuid 程序，不受影响，用于读取其他用户进程的 CPU 与 RSS（`ProcessReader.psRecords`）。
- 验证网络相关改动要用导出模式（见下文）以应用身份运行。

**界面验证只能靠导出模式。** 没有屏幕录制权限，`screencapture` 不可用。应用内置导出：

```bash
open -n --env SJSTATS_EXPORT_DIR=/tmp/shots build/SJStats.app          # 中文
open -n --env SJSTATS_EXPORT_DIR=/tmp/shots --env SJSTATS_EXPORT_LANGUAGE=en build/SJStats.app
```

逻辑在 `App/SnapshotExporter.swift`：
- 面板各页用离屏 `NSHostingView` 渲染。离屏视图背景是纯白，**看不出真实弹出面板的材质与透明度**。
- 背景、圆角、箭头要看 `popover-real-*.png`，它截取的是真实 `NSPopover` 的外框视图。
- `List`、`Table`（底层是 NSTableView）离屏不绘制，网络窗口与设置窗口通过临时显示真实窗口再截取（`exportWindows`）。
- 窗口标题栏区域在截图里是白色，属于伪影。
- 新增页面或窗口时，同步加进导出模式。

**本地化。** 所有界面文字写成 `L("中文原文")`，带参数写成 `L("%@ 个进程", String(n))`（只支持 `%@`，参数必须是 String）。英文在 `SJStatsCore/Localization/EnglishStrings.swift` 中按中文原文为键补充。
- `LocalizationTests` 会扫描全部源码，检查每个 `L("…")` 都有译文，并检查对照表没有重复键。字典字面量的重复键只有编译警告，运行时会崩溃。
- 语言可在运行时切换：`L()` 不能出现在 `static let` 等只初始化一次的常量里，也不能作为枚举的 rawValue。
- 窗口根视图通过 `.id(settings.resolvedLanguage)` 在切换语言时整体重建；测试用 `Localizer.$override.withValue(.english) { … }` 隔离语言，不要改全局 `Localizer.language`。

**并发。** Swift 6 严格并发。阻塞的系统调用（如 `getnameinfo`）不能直接放进 TaskGroup，否则会占满协作线程池拖垮整个应用；要放到独立 DispatchQueue（参见 `HostNameResolver.lookupOffPool`）。

**单位口径。** 磁盘容量用 `Format.decimalBytes`（1000 进制，与系统设置一致）；内存、网速、磁盘读写速率用 `Format.bytes` / `Format.rate`（1024 进制，与活动监视器一致）。

## 架构

两个主要 target：
- `SJStatsCore`：全部采集与计算逻辑，可单独测试。计算部分尽量写成纯函数（解析器、汇总器、判定器），系统读取部分与之分离。
- `SJStats`：应用、菜单栏、窗口与 SwiftUI 视图。

另有两个只含头文件的 C target，用来保证私有结构的内存布局：
- `CSocketTable`：摘自 XNU，`#pragma pack(4)`。
- `CSMC`：AppleSMC 参数，80 字节。

**数据流。** `MonitorStore`（`@MainActor @Observable`）是界面唯一的数据源，持有四个 actor，按不同节奏采样：

| actor | 节奏 | 何时运行 |
|---|---|---|
| `SystemMonitor`（CPU / 内存 / 磁盘 / 网卡 / 传感器） | 设置中的刷新间隔（1/2/5 秒）；传感器内部 2 秒、HID 温度 5 秒 | 常驻 |
| `ProcessMonitor` | 1 秒；`ps` 内部节流 2.5 秒 | 仅面板打开时 |
| `NetworkActivityMonitor`（套接字表 → 按应用流量） | 面板或网络窗口打开时 1 秒，否则 3 秒 | 常驻（为了“本次”累计） |
| `LANMonitor`（ARP、主机名反查） | 10 秒 | 仅网络监控窗口打开时 |

网卡概况与公网 IP 也只在面板打开时刷新：5 秒一次，公网 IP 至少间隔 5 分钟。

面板、窗口的开关通过 `setProcessSampling`、`setNetworkDetail(reason:visible:)`、`setLANMonitoring`、`setOverviewMonitoring` 控制采样。新增按需采样时沿用这种模式：界面打开时开启，关闭时停止。

**菜单栏。**
- `StatusBarController` 不在按钮里嵌 SwiftUI 视图：多显示器下系统会为每块屏复制条目，每秒重新布局的开销很大。
- 做法是用离屏 `NSHostingView` + `cacheDisplay` 把 `StatusBarView` 画成模板位图交给按钮，只在显示文字变化时重画。
- 不要改用 `ImageRenderer`，它会常驻约 170 MB 显存。
- 弹出面板内容在打开时创建、关闭时释放（`popoverDidClose`），避免隐藏的面板持续刷新。

**进程归组被多处复用。** `ProcessGrouper.group` 把进程归并为“应用组”或独立进程，并划分应用 / 命令行 / 系统三类。规则依次是：
1. 自身属于运行中的应用 → 归入该应用；
2. bundle 内服务按“责任进程”（私有函数，dlsym 查找）归入运行中的应用；
3. 自身的非系统 bundle → 单独成组。

`NetworkActivityMonitor` 用同一规则把套接字归到应用，以保证面板各处名称、图标一致。

**进程身份 = pid + 启动时间（`ProcessKey`）。** 用于缓存和逐轮比对。结束进程前用 `ProcessIdentity.matches` 再核对一次，防止 pid 被复用后误杀。

**套接字逐轮比对。**
- 以 `so_gencnt` 为编号；为 0 时退回 inpcb 代号（置最高位），再退回内核句柄。
- 编号重复的套接字不写入基数、只记为“已出现”，避免把累计值误当增量（`SocketDeltaCalculator.baseline`）。
- 回环流量不计入应用速率。

**私有接口。** HID 温度、责任进程、隐藏面板箭头都按符号或选择器在运行时查找，缺失时降级而不是崩溃。沿用这种写法。

**偏好设置。** `Preferences` 以 JSON 存在 UserDefaults（`preferences.v1`）。解码时每个字段缺失或非法都回落到默认值，新增字段无需迁移；旧值的兼容映射写在对应类型里，例如 `MenuBarItem(storedValue:)` 把旧的 `temperature` 映射为 `cpuTemperature`。

## 发布

1. 修改 `Resources/Info.plist` 的 `CFBundleShortVersionString` 与 `CFBundleVersion`（构建号每次对外打包加 1）。
2. 在 `CHANGE` 最上方补一条，写明改版本号的原因。
3. `swift test` 通过后运行 `./scripts/build-dmg.sh`。

签名默认是临时签名；设置 `SIGN_IDENTITY` 环境变量可改用 Developer ID（脚本已启用 hardened runtime）。

应用的唯一外部请求是公网 IP 查询（`PublicIPParser.endpoint`，可在设置中关闭）。新增任何联网行为都要在 README 的“数据来源与权限”一节说明。
