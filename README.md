# SJStats

原生 SwiftUI 编写的 macOS 菜单栏系统监控工具。抬头看一眼菜单栏，就能知道 CPU、GPU、内存、磁盘、风扇和网络的使用情况；点开面板可以查看进程、按应用的网络流量、局域网设备和连接拓扑。

当前版本见 [CHANGE](CHANGE)。

## 截图

<p>
  <img src="docs/images/overview.png" alt="菜单栏与概览" width="260">
  <img src="docs/images/processes.png" alt="进程" width="260">
  <img src="docs/images/network.png" alt="网络" width="260">
</p>

**菜单栏与概览**（左）

- 顶部菜单栏是 SJStats 的条目：CPU 与 GPU 各占一格，同时显示使用率和温度；其后依次是内存、SSD、风扇转速、上下行网速。
- 面板头部显示芯片、机型、内存总量、已运行时长和系统热状态。
- 概览页包含：
  - CPU 卡片：总使用率（用户 / 系统）、60 秒趋势、平均负载、按核心类别分组的每核负载、CPU 温度。
  - 占用最高：CPU 与内存各列前三名，系统进程带“系统”标记。
  - 内存卡片：已用总量与构成（App、联动、已压缩），可用量、已使用交换、内存压力。
  - 网络卡片：实时上下行速率、趋势、本次启动的累计流量。
  - 磁盘卡片：使用率、已用容量（十进制，与系统设置一致）、读写速率。
  - 传感器卡片：GPU 使用率与温度、系统功耗、风扇转速。
- 左下角是版本号；右下角是设置和退出。

**进程**（中）

- 顶部按“应用 / 命令行 / 系统 / 全部”筛选，数字为各类数量。
- 同一应用的辅助进程合并为一行，显示进程数；点击可展开查看每个子进程。
- 可按名称、CPU、内存排序。
- 行尾的“⋯”菜单可以结束或强制结束进程、在访达中显示、拷贝路径或 PID；带锁图标的应用含有其他用户的进程，无法从这里结束。

**网络**（右）

- 顶部是已连接网卡的卡片：名称、实时上下行速率、链路速率、类型。
- 下方是连接路径：本机内网 IP → 路由器 → 公网 IP。
- 列表按应用显示实时下载与上传速率，以及连接数和本次累计流量（不含本机回环）。
- 右上角“网络监控”打开下面的独立窗口。

<p>
  <img src="docs/images/network-monitor.png" alt="网络监控窗口" width="800">
</p>

**网络监控窗口**

- 左侧边栏切换五个页面：应用、连接、端口、局域网、拓扑。底部显示监控状态、更新时间，以及当前连接数与监听数。
- 截图中是“应用”页：
  - 中间列出所有有网络活动的应用，可搜索，可用“系统”勾选框决定是否显示系统进程。
  - 右侧是选中应用的详情：下载 / 上传速率、本次累计、活跃连接数。
  - “最近 60 次采样”柱状图显示该应用的流量变化。
  - “目的地”列出它的每条连接：远端地址、服务、范围（本机 / 局域网 / 公网）、状态和收发字节。截图中 Chrome 的连接大多指向 `127.0.0.1:7897`，说明它的流量经由本机代理转发。

## 功能

**菜单栏**

- CPU、GPU（使用率与温度合并为一格）、内存、SSD、风扇转速、上下行网速。
- 每一项都可以在设置中单独开关。
- 以模板图片渲染，自动适配深色和浅色菜单栏；点击时高亮。

**弹出面板**

- **概览**
  - CPU：总使用率、用户与系统占比、按核心类别分组的每核负载、平均负载、温度。
  - 占用最高：CPU 与内存各列前三名。
  - 内存：App、联动、已压缩、可用、已使用交换，以及内存压力。
  - 网络：上下行速率、趋势、本次启动的累计流量。
  - 磁盘：容量与读写速率。
  - 传感器：GPU、功耗、风扇、电池。
- **进程**
  - 分为应用、命令行、系统三类，同一应用的辅助进程合并为一组。
  - 可按名称、CPU、内存排序，可展开查看子进程。
  - 支持结束或强制结束进程；结束前会核对进程身份，防止 pid 被复用后误杀。
- **网络**
  - 已连接的网卡：名称、实时上下行速率、链路速率（Wi-Fi 为发送速率）、类型或频段。
  - 连接路径：本机内网 IP → 路由器 → 公网 IP。
  - 按应用的实时网速，以及进入网络监控窗口的入口。

**网络监控窗口**

- **应用**：每个应用的速率、本次累计、最近 60 次采样的柱状图，以及目的地列表。
- **连接**：全部活跃连接，可搜索、按协议筛选、显示或隐藏本机回环，可按列排序。
- **端口**：所有监听端口；当前用户的进程可在此结束。
- **局域网**：本机网络信息与在线设备（IP、MAC、主机名、随机 MAC 标记），以及本机与各设备之间的流量。可手动扫描网段。
- **拓扑**：应用 → 本机 → 目的地（网关、局域网设备、互联网主机），连线粗细表示流量大小。

**设置**

- 语言：跟随系统、简体中文、English，切换后立即生效。
- 主题：跟随系统、浅色、深色。
- 菜单栏显示项、刷新频率（1、2、5 秒）、登录时启动、是否显示公网 IP。
- 告警：CPU 过高、内存压力、温度过高、磁盘将满。可设阈值、持续时长和提醒间隔，通过系统通知推送。

## 系统要求

- macOS 14 或更高版本。
- Apple Silicon。核心分组、HID 温度传感器、SMC 键名均按 Apple Silicon 编写，在 M5 Max（Mac Studio）上验证过。
- 开发环境：Xcode 27 / Swift 6（启用严格并发检查）。

## 数据来源与权限

所有系统数据都在本机读取，不需要 root 权限，不安装特权 helper，也不上报任何数据。

唯一的外部请求是**公网 IP 查询**：网络面板打开时，最多每 5 分钟向 `https://api.ipify.org` 发送一次不带参数的 GET 请求，只用于显示本机的公网 IP。可在“设置 › 通用 › 显示公网 IP”中关闭，关闭后不会发出任何外部请求。

| 数据 | 来源 | 说明 |
|---|---|---|
| CPU 使用率 | `host_processor_info` | 两次采样的 tick 差值 |
| 内存 | `host_statistics64`、`vm.swapusage` | 口径与活动监视器一致 |
| 磁盘 | `URLResourceValues`、IOKit `IOBlockStorageDriver` | 容量按十进制显示，与系统设置一致 |
| 网卡流量与链路速率 | sysctl `NET_RT_IFLIST2` | 只统计物理网卡，避免 VPN 隧道重复计数 |
| 网卡名称与类型 | SystemConfiguration | 例如“Ethernet”“Wi-Fi” |
| Wi-Fi 发送速率与频段 | CoreWLAN | 未连接或系统未提供时不显示 |
| 公网 IP | `https://api.ipify.org` | 可在设置中关闭 |
| 本用户进程 | `sysctl KERN_PROC_ALL`、`proc_pid_rusage` | 每秒精确读取 |
| 其他用户进程 | 系统自带的 setuid 程序 `/bin/ps` | 每 2.5 秒一次；内存为 RSS |
| 按应用的网络流量、连接、端口 | sysctl `net.inet.{tcp,udp}.pcblist_n` | 与 netstat 同源，覆盖全部进程；在进程内解析 |
| 局域网设备 | sysctl `NET_RT_FLAGS`（ARP 表）、SystemConfiguration | 在进程内解析 |
| CPU 温度 | HID 温度传感器（`PMU tdie*`） | 私有接口，运行时按符号查找 |
| GPU 温度、功耗、风扇 | AppleSMC（`Tg*`、`PSTR`、`F*Ac`） | 只读 |
| GPU 使用率 | IORegistry `IOAccelerator` | |
| 电池 | IOPowerSources | 没有电池的机型不显示 |

**已知限制**

- 内核会过滤从子进程或终端启动的程序读到的套接字表和 ARP 表。因此 SJStats 在进程内直接读取，并且**必须以 .app 方式启动**（双击或 `open`）才能看到网络和局域网数据。直接在终端运行可执行文件时，这些页面是空的。
- 用到了私有接口（HID 温度、SMC），无法上架 App Store，只能直接分发。
- 系统进程的 CPU 要等两次 `ps` 采样之后才有数值，面板打开后约需 2.5 秒。

## 目录结构

```
sjstats/
├── Package.swift              Swift 包定义（纯 SPM，无 Xcode 工程）
├── Resources/
│   ├── Info.plist             应用信息，版本号在这里改
│   ├── AppIcon.icns           应用图标
│   └── Glyphs/                界面图标（24pt，1x / 2x 模板图）
├── Sources/
│   ├── CSocketTable/          内核套接字表结构（摘自 XNU，APSL 2.0）
│   ├── CSMC/                  AppleSMC 参数结构
│   ├── SJStatsCore/           采集与业务逻辑（可单独测试）
│   │   ├── Samplers/          CPU、内存、磁盘、网卡
│   │   ├── Processes/         进程读取、归组、排序
│   │   ├── Network/           套接字表、流量汇总、局域网、拓扑
│   │   ├── Sensors/           SMC、HID 温度、GPU、电池
│   │   ├── Alerts/            告警判定
│   │   ├── Preferences/       偏好设置模型
│   │   ├── Localization/      运行时多语言（中文原文为键，英文对照表）
│   │   └── Support/           格式化、sysctl、命令执行等工具
│   └── SJStats/               应用与界面
│       ├── App/               入口、菜单栏、数据仓库、设置、通知、结束进程
│       └── Views/             面板、进程、网络窗口、设置等视图
├── Tests/SJStatsCoreTests/    单元测试与真实系统采样测试
├── docs/images/               README 中的截图
├── scripts/
│   ├── build-app.sh           构建并组装 SJStats.app
│   └── build-dmg.sh           构建 dmg 安装包
├── CHANGE                     版本变更记录
├── LICENSE                    MIT 许可证
└── build/                     打包产物（不纳入版本控制）
```

## 开发

```bash
# 编译
swift build

# 运行全部测试
swift test

# 构建 .app 并以应用方式启动（网络与局域网数据需要这样启动才能读到）
./scripts/build-app.sh && open build/SJStats.app
```

编写代码时请遵守以下约定：

- 采集与计算逻辑放在 `SJStatsCore`，尽量写成纯函数并配单元测试；`SJStats` 只负责界面与系统交互。
- **新增界面文字**：统一写成 `L("中文原文")`，带参数时写成 `L("%@ 个进程", n)`；同时在 `Sources/SJStatsCore/Localization/EnglishStrings.swift` 中补英文翻译。`LocalizationTests` 会扫描全部源码，漏翻会直接测试失败。

### 调试导出模式

界面截图无法依赖屏幕录制权限，所以应用内置了导出模式。它会把菜单栏、面板各页、网络监控窗口、设置窗口渲染成 PNG，写入指定目录后自动退出：

```bash
open -n --env SJSTATS_EXPORT_DIR=/tmp/sjstats-shots build/SJStats.app
```

加上 `--env SJSTATS_EXPORT_LANGUAGE=en` 可以导出英文界面。导出过程中屏幕上会短暂出现几个窗口。

## 打包

### 生成 dmg 安装包

```bash
./scripts/build-dmg.sh
```

脚本依次完成：

1. 以 release 配置构建，组装成 `build/SJStats.app`，并用临时签名（ad-hoc）签名。
2. 把应用和“应用程序”文件夹的快捷方式放进一个临时目录，用系统自带的 `hdiutil` 生成压缩镜像。
3. 校验镜像完整性。

产物为 `build/SJStats-<版本号>.dmg`。打开后把 SJStats 拖进“应用程序”即可安装。

只想生成 .app 而不打 dmg：

```bash
./scripts/build-app.sh
```

### 发布新版本

1. 修改 `Resources/Info.plist`：
   - `CFBundleShortVersionString`：显示版本，如 `1.0.2`。
   - `CFBundleVersion`：构建号，每次对外打包加 1。
2. 在 [CHANGE](CHANGE) 最上方补一条记录，写明改版本号的原因和这一版的变化。
3. 运行 `swift test` 确认测试全部通过。
4. 运行 `./scripts/build-dmg.sh` 打包。
5. （可选）挂载检查内容与签名：

```bash
hdiutil attach build/SJStats-1.0.1.dmg -nobrowse -readonly
codesign --verify --strict /Volumes/SJStats\ 1.0.1/SJStats.app
```

可以用以下命令修改版本号，也可以直接编辑文件：

```bash
/usr/libexec/PlistBuddy -c 'Set :CFBundleShortVersionString 1.0.2' Resources/Info.plist
/usr/libexec/PlistBuddy -c 'Set :CFBundleVersion 3' Resources/Info.plist
```

### 在其他 Mac 上安装

目前的安装包只有临时签名，没有经过 Apple 公证，在其他 Mac 上首次打开会提示“无法验证开发者”。可以任选一种方式放行：

- 在“应用程序”中右键点击 SJStats，选择“打开”，再确认一次。
- 或在终端执行：

```bash
xattr -dr com.apple.quarantine /Applications/SJStats.app
```

### 正式签名与公证（需要 Apple 开发者账号）

要让用户双击就能直接打开，需要用 Developer ID 证书签名并提交 Apple 公证。`build-app.sh` 已启用 hardened runtime，支持通过环境变量指定证书：

```bash
# 1. 用 Developer ID 证书构建并签名
SIGN_IDENTITY="Developer ID Application: 你的名字 (TEAMID)" ./scripts/build-dmg.sh

# 2. 提交公证（首次需用 notarytool store-credentials 保存凭据）
xcrun notarytool submit build/SJStats-1.0.1.dmg --keychain-profile "你的凭据名" --wait

# 3. 把公证结果装订到 dmg
xcrun stapler staple build/SJStats-1.0.1.dmg
```

### 注意事项

- 在本机安装 dmg 版本后，如果之前在 `build/` 版本里开启过“登录时启动”，登录项仍指向旧位置。请在设置中关闭再打开一次。
- 同时运行 `build/` 版本和已安装的版本，菜单栏会出现两个条目。运行其中一个前，先退出另一个。

## 参考与致谢

- [exelban/stats](https://github.com/exelban/stats)（MIT）：模块划分与传感器读取思路。
- [kennss/SiliconScope](https://github.com/kennss/SiliconScope)（MIT）：Apple Silicon 采集方式与菜单栏实现思路。
- [rana-gmbh/NetFluss](https://github.com/rana-gmbh/NetFluss)（GPL-3.0）：只参考了网络统计的思路，**没有使用其代码**。
- 内核套接字表结构摘自 Apple XNU 开源代码（APSL 2.0）。
