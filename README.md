<p align="center">
  <img src="docs/images/icon.png" alt="SJStats 图标" width="128">
</p>

<h1 align="center">SJStats</h1>

<p align="center">
  <a href="https://github.com/sjwqzjjx/sjstats/releases/latest"><img src="https://img.shields.io/github/v/release/sjwqzjjx/sjstats?label=%E6%9C%80%E6%96%B0%E7%89%88%E6%9C%AC&color=0a84ff" alt="最新版本"></a>
  <a href="https://github.com/sjwqzjjx/sjstats/releases"><img src="https://img.shields.io/github/downloads/sjwqzjjx/sjstats/total?label=%E4%B8%8B%E8%BD%BD%E6%AC%A1%E6%95%B0&color=30d158" alt="下载次数"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B%20%C2%B7%20Apple%20Silicon-555?logo=apple" alt="macOS 14+ · Apple Silicon">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/sjwqzjjx/sjstats?label=%E8%AE%B8%E5%8F%AF%E8%AF%81" alt="许可证"></a>
</p>

<p align="center">
  <b>简体中文</b> · <a href="README.en.md">English</a>
</p>

原生 SwiftUI 编写的 macOS 菜单栏系统监控工具。抬头看一眼菜单栏，就能知道 CPU、GPU、内存、磁盘、风扇和网络的使用情况；点开面板可以查看进程、按应用的网络流量、局域网设备和连接拓扑，还可以清理内存与磁盘。新版本会自动提醒并一键升级。

当前版本见 [CHANGE.md](CHANGE.md)（[English](CHANGE.en.md)）。

## 下载与安装

1. 打开 [最新版本发布页](https://github.com/sjwqzjjx/sjstats/releases/latest)，下载 `SJStats-<版本号>.dmg`。
2. 打开 dmg，把 SJStats 拖进“应用程序”文件夹。
3. 首次打开：安装包使用自签名证书，没有经过 Apple 公证，系统会提示“无法验证开发者”。在“应用程序”中右键点击 SJStats，选择“打开”，再确认一次即可；之后正常双击打开。也可以在终端执行：

   ```bash
   xattr -dr com.apple.quarantine /Applications/SJStats.app
   ```

4. 菜单栏出现 SJStats 的条目即为启动成功，点击它打开面板。SJStats 没有程序坞图标，退出请用面板右下角的电源按钮。

需要 macOS 14 或更高版本，以及 Apple Silicon 芯片的 Mac。

**升级**：从 1.2.0 起，SJStats 每天最多检查一次更新。发现新版本时，面板底部会出现“有新版本”，同时发一条系统通知，点击即可查看更新内容并安装。也可以在“设置 › 更新”中立即检查，或开启自动下载并安装。1.2.0 之前的版本没有自动更新，需要手动下载安装一次新版本。

首次使用部分功能时，系统会请求权限：
- 清理“下载”文件夹中的安装包，需要允许访问“下载”文件夹；
- 清空废纸篓，需要允许控制“访达”；
- 卸载从 App Store 安装的应用时，需要输入管理员密码；移走沙盒容器时，系统可能询问是否允许访问其他 App 的数据。

拒绝不影响其他功能。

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
- 内存卡片下方的“优化内存…”和磁盘卡片下方的“清理磁盘…”打开清理窗口。
- 左下角是版本号（有新版本时这里会出现“有新版本”按钮）；右下角是设置和退出。

**进程**（中）

- 顶部按“应用 / 命令行 / 系统 / 全部”筛选，数字为各类数量。
- 同一应用的辅助进程合并为一行，显示进程数；点击可展开查看每个子进程。
- 每行显示 CPU、GPU、内存占用，可按名称、CPU、GPU、内存排序；应用组的数值为各子进程之和。GPU 与活动监视器的“% GPU”同一口径，读不到时不显示该列。
- 行尾的“⋯”菜单可以结束或强制结束进程、在访达中显示、拷贝路径或 PID；带锁图标的应用含有其他用户的进程，无法从这里结束。

**网络**（右）

- 顶部是已连接网卡的卡片：名称、实时上下行速率、链路速率、类型。
- 下方是连接路径：本机内网 IP → 路由器 → 公网 IP 及大致位置（截图中已打码）。开着代理（TUN、VPN 或系统代理）时，公网一格显示代理出口，下方另起一行显示绕过代理查到的真实出口 IP 与位置。
- 列表按应用显示实时下载与上传速率，以及连接数和本次累计流量（不含本机回环）。
- 开着代理的 TUN 模式或 VPN 时，经它转发的应用标为“经代理”，代理或 VPN 进程标为“代理出口”。同一份流量会在这两处各算一次，所以列表合计会多于网卡总量；网卡总量以菜单栏和网卡卡片为准。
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
  - “目的地”列出它的每条连接：远端地址、服务、范围（本机 / 局域网 / 公网）、状态和收发字节（截图中的远端地址已打码）。

<p>
  <img src="docs/images/cleanup-memory.png" alt="清理窗口：内存优化" width="420">
  <img src="docs/images/cleanup-disk.png" alt="清理窗口：磁盘清理" width="420">
</p>

**清理窗口**（左：内存，右：磁盘）

- 左侧边栏切换内存、磁盘、大文件、卸载、历史五个页面；开启高级操作后还有“高级”页。
- 内存页：先给出内存状态结论，再列出已用、压力、已压缩、交换、文件缓存。
  - 下方列出占用内存最多的应用，勾选后可正常退出。
- 磁盘页：按类别列出可安全清理的缓存、日志与安装包，勾选后移到废纸篓。
  - 正在运行的应用的缓存标注“运行中”，默认不勾选。
  - 底部显示已选数量与大小。

<p align="center">
  <img src="docs/images/cleanup-uninstall.png" alt="清理窗口：卸载应用" width="640">
</p>

**卸载**

- 左侧列出已安装的第三方应用，显示大小与最近使用时间，可搜索、排序。
- 右侧是选中应用本身和它在资源库中的残留，按类别分组。
  - 按 bundle id 匹配的项目默认勾选；只按名称匹配的标“需确认”，默认不勾选。
  - 确认后连同应用一起移到废纸篓，可以恢复（截图中偏好设置文件名里的硬件标识已打码）。

## 功能

**菜单栏**

- CPU、GPU（使用率与温度合并为一格）、内存、SSD、风扇转速、电池电量（仅带电池的 Mac）、上下行网速、IP 所在地。
- IP 所在地紧挨网速，显示当前公网出口的国家与城市，连接代理时显示代理出口的所在地。默认关闭，在“设置 › 菜单栏”中打开。
- 每一项都可以在设置中单独开关。
- 以模板图片渲染，自动适配深色和浅色菜单栏；点击时高亮。

**弹出面板**

- **概览**
  - CPU：总使用率、用户与系统占比、按核心类别分组的每核负载、平均负载、温度。
  - 占用最高：CPU 与内存各列前三名。
  - 内存：App、联动、已压缩、可用、已使用交换，以及内存压力；可进入内存优化页。
  - 网络：上下行速率、趋势、本次启动的累计流量。
  - 磁盘：容量与读写速率，以及进入清理窗口的入口。
  - 传感器：GPU、功耗、风扇、电池。
- **进程**
  - 分为应用、命令行、系统三类，同一应用的辅助进程合并为一组。
  - 显示 CPU、GPU、内存占用，可按名称、CPU、GPU、内存排序，可展开查看子进程。
  - 支持结束或强制结束进程；结束前会核对进程身份，防止 pid 被复用后误杀。
- **网络**
  - 已连接的网卡：名称、实时上下行速率、链路速率（Wi-Fi 为发送速率）、类型或频段。
  - 连接路径：本机内网 IP → 路由器 → 公网 IP 及大致位置；开着代理时同时显示代理出口与真实出口。
  - 按应用的实时网速，以及进入网络监控窗口的入口。
- **电池**（仅带内置电池的 Mac 显示）
  - 电量、充电状态、预计充满或剩余时间、电源适配器。
  - 健康度（最大容量 / 设计容量，低于 80% 提示建议维修）、循环次数、最大容量。
  - 温度、电压、电流、功率；只在这一页打开时每 5 秒刷新一次。

**网络监控窗口**

- **应用**：每个应用的速率、本次累计、最近 60 次采样的柱状图，以及目的地列表。
- **连接**：全部活跃连接，可搜索、按协议筛选、显示或隐藏本机内部连接（回环与代理内部转发），可按列排序。
- **端口**：所有监听端口；当前用户的进程可在此结束。
- **局域网**：本机网络信息与在线设备（IP、MAC、主机名、随机 MAC 标记），以及本机与各设备之间的流量。可手动扫描网段。
- **拓扑**：应用 → 本机 → 目的地（网关、局域网设备、互联网主机），连线粗细表示流量大小。

**清理窗口**

- **内存**：不提供“一键释放内存”——macOS 会把空闲内存用作缓存，强行清空只会让系统重新读盘。
  - 根据内存压力与交换用量给出结论和建议，并显示已用、压力、已压缩、交换、文件缓存。
  - 列出占用内存最多的应用（不含系统核心服务和其他用户的应用），勾选后正常退出；应用会自行提示保存文档。
  - 5 秒后显示已用内存的前后变化；仍未退出的应用可以单独强制退出（需再次确认）。
  - 点击“内存压力”告警通知会直接打开这一页，点击“磁盘将满”告警会打开磁盘页。
- **磁盘**：扫描可安全清理的内容，按类别分组列出，勾选后移到废纸篓。
  - 类别：应用缓存（`~/Library/Caches`，不含 `com.apple.*`）、超过 7 天未更新的日志与崩溃报告、包管理器下载缓存（Homebrew、npm、pnpm、pip、Yarn、Go、Gradle、Cargo）、开发工具（Xcode DerivedData、Archives、iOS DeviceSupport、模拟器缓存）、Go 模块缓存、“下载”文件夹中超过 30 天的安装包（dmg、pkg、zip、xip、iso）。
  - 日志保留天数、安装包天数可在设置的“清理”分区调整；右键某项可选“不再显示此项”，排除列表也在设置中管理。
  - 只扫描内置白名单位置，不会触碰文档和系统文件；扫描只读取，不跟随符号链接。
  - 对应应用正在运行的缓存标注“运行中”，“需确认”级别的项目（pnpm 存储、Go 模块）都默认不勾选。
  - 执行前逐项复核：仍是扫描时的同一个文件（卷号 + inode）、不是符号链接、真实路径仍在白名单目录内，任何一项不符就跳过并说明原因。
  - 默认移到废纸篓；设置中可开启“安全项目直接删除”，“需确认”级别的项目仍然移到废纸篓。
  - “清空废纸篓…”通过“访达”执行，首次使用需在“系统设置 › 隐私与安全性 › 自动化”中允许。
- **大文件**：点击“开始查找”后，在个人文件夹中找出不小于阈值（100 MB、500 MB、1 GB、5 GB）的文件，按大小排序。
  - 不查找资源库、应用程序、隐藏文件夹、软件包内部（如照片图库）以及 `node_modules`、`Pods` 等依赖目录。
  - 都是你自己的文件，因此一律不默认勾选；移走时同样逐项复核，并且始终移到废纸篓，不受“直接删除”设置影响。
- **高级**（默认隐藏，在“设置 › 清理 › 显示高级操作”中开启）：需要管理员密码，由系统弹出授权窗口。
  - 清除文件缓存：运行 `/usr/sbin/purge`，并显示前后文件缓存的变化。通常没有必要，界面上会提示副作用。
  - 时间机器本地快照：列出启动磁盘上的本地快照（`tmutil listlocalsnapshots /`），勾选后用 `tmutil deletelocalsnapshots` 删除。
- **卸载**：列出“应用程序”文件夹（含 `~/Applications`）中的应用，显示大小与最近使用时间，可按名称、大小、最近使用排序。不包括 Apple 自带的应用。
  - 选中一个应用后，在资源库中查找它留下的应用支持文件、缓存、偏好设置、沙盒与共享容器、窗口状态、网页数据、日志与崩溃报告、启动项、应用脚本。
  - 按 bundle id 精确匹配的项目默认勾选；只按应用名称匹配的项目和启动项标为“需确认”，默认不勾选；同时属于其他已安装应用的文件夹会被排除。
  - 应用正在运行时先请求它正常退出；应用本身没能移走时，残留一律保留。启动项先从 launchd 卸载再移走。
  - 全部移到废纸篓，可以恢复；root 拥有的应用（如 App Store 安装的）交给“访达”移到废纸篓，由系统请求管理员密码。
- **历史**：记录每次磁盘清理、卸载与退出应用的时间、数量和释放的空间（保存在 `~/Library/Application Support/SJStats/cleanup-history.json`，最多 100 条）。
  - 移到废纸篓可以恢复；清空废纸篓后才会释放空间。

**设置**

- 语言：跟随系统、简体中文、English，切换后立即生效。
- 主题：跟随系统、浅色、深色。
- 菜单栏显示项、刷新频率（1、2、5 秒）、登录时启动、是否显示公网 IP。
- 更新：自动检查更新（默认开启，每天最多一次）、自动下载并安装（默认关闭）、立即检查。
- 告警：CPU 过高、内存压力、温度过高、磁盘将满。可设阈值、持续时长和提醒间隔，通过系统通知推送。

## 系统要求

- macOS 14 或更高版本。
- Apple Silicon。核心分组、HID 温度传感器、SMC 键名均按 Apple Silicon 编写，在 M5 Max（Mac Studio）上验证过。
- 开发环境：Xcode 27 / Swift 6（启用严格并发检查）。

## 数据来源与权限

所有系统数据都在本机读取，不需要 root 权限，不安装特权 helper，也不上报任何数据。只有清理窗口“高级”页的两个操作（默认隐藏）需要管理员密码，每次都由系统弹窗确认。

应用只有两类外部请求，都可以在设置中关闭：

- **公网 IP 查询**：面板打开，或菜单栏开启了“IP 所在地”（默认关闭）时，每 5 分钟（代理开关变化时立即；失败后 30 秒起重试，间隔逐次加倍）查询一次，只用于显示出口 IP 与大致位置。可在“设置 › 通用 › 显示公网 IP”中关闭，关闭后以下请求都不会发出：
  - 向 `https://api.ipify.org` 发送不带参数的 GET 请求，取得公网 IP；
  - 向 `https://api.ip.sb/geoip/<该 IP>` 查询它的国家、地区、城市与运营商；
  - 检测到代理（带地址的 utun 等隧道网卡，或系统设置里的 HTTP / HTTPS / SOCKS / 自动代理）时，绑定物理网卡、不经系统代理，向 `https://api.ip.sb/geoip` 查询真实出口。TUN 模式下系统 DNS 会被代理接管，所以这个域名先经物理网卡通过阿里公共 DNS 的 HTTPS 接口（`https://223.5.5.5/resolve`，不可用时改用 `https://1.1.1.1/dns-query`）解析。
- **检查更新**：每天最多一次，从 `https://github.com/sjwqzjjx/sjstats/releases/latest/download/appcast.xml` 读取更新清单；有新版本并经你同意（或开启了自动安装）时，再从同一个 GitHub Release 下载 dmg。不上报系统信息（`SUEnableSystemProfiling` 关闭）。可在“设置 › 更新 › 自动检查更新”中关闭。

两项都关闭后，SJStats 不会发出任何外部请求。

| 数据 | 来源 | 说明 |
|---|---|---|
| CPU 使用率 | `host_processor_info` | 两次采样的 tick 差值 |
| 内存 | `host_statistics64`、`vm.swapusage` | 口径与活动监视器一致 |
| 磁盘 | `URLResourceValues`、IOKit `IOBlockStorageDriver` | 容量按十进制显示，与系统设置一致 |
| 网卡流量与链路速率 | sysctl `NET_RT_IFLIST2` | 只统计物理网卡，避免 VPN 隧道重复计数 |
| 网卡名称与类型 | SystemConfiguration | 例如“Ethernet”“Wi-Fi” |
| Wi-Fi 发送速率与频段 | CoreWLAN | 未连接或系统未提供时不显示 |
| 公网 IP 与位置 | `https://api.ipify.org`、`https://api.ip.sb/geoip`；开着代理时经物理网卡直连查询，域名经 `223.5.5.5` DoH 解析 | 可在设置中关闭 |
| 检查更新 | GitHub Release 中的 `appcast.xml`（Sparkle 2） | 更新包需通过 EdDSA 签名校验；可在设置中关闭 |
| 本用户进程 | `sysctl KERN_PROC_ALL`、`proc_pid_rusage` | 每秒精确读取 |
| 其他用户进程 | 系统自带的 setuid 程序 `/bin/ps` | 每 2.5 秒一次；内存为 RSS |
| 各进程 GPU 占用 | IOKit 中 GPU 加速器（`IOAccelerator`）各用户客户端的 `AppUsage.accumulatedGPUTime` | 两次采样之差除以经过时间，与活动监视器同源；仅在面板或内存优化页打开时读取 |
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

**清理功能涉及的文件访问**

- 清理只在你点击“移到废纸篓”并确认后才会修改文件，且只限用户主目录下的白名单位置：`~/Library/Caches`、`~/Library/Logs`、`~/.npm/_cacache`、`~/Library/pnpm/store`、`~/.gradle/caches`、`~/.cargo/registry/cache`、`~/go/pkg/mod`、`~/Library/Developer` 下的 Xcode 与模拟器缓存、`~/Downloads` 中的旧安装包。
- 首次扫描“下载”文件夹时系统会询问是否允许访问；拒绝后只是不显示安装包一类。
- “大文件”查找会读取主目录下的各个文件夹（“桌面”“文稿”等首次会询问授权），只在你点击“开始查找”后进行；移到废纸篓前需要确认。
- “高级”页的操作通过 AppleScript `do shell script … with administrator privileges` 执行，命令固定为 `/usr/sbin/purge` 与 `/usr/bin/tmutil deletelocalsnapshots <日期>`，日期参数逐个校验格式。读取快照列表运行 `/usr/bin/tmutil listlocalsnapshots /`，不需要密码。
- 清空废纸篓需要“自动化”授权（控制“访达”），应用为此带有 `com.apple.security.automation.apple-events` 授权。
- “卸载”读取 `/Applications`、`~/Applications` 与 `~/Library` 下的固定子文件夹，只在你确认后把选中的项目移到废纸篓。为了不触发“访问其他 App 的数据”的询问，沙盒容器不统计大小；卸载启动项时运行 `/bin/launchctl bootout gui/<uid> <plist>`。
- 不需要“完全磁盘访问”权限，不安装特权 helper。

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
│   │   ├── Cleanup/           清理规则、只读扫描、清理计划与复核执行
│   │   ├── Uninstall/         已安装应用扫描、残留查找、卸载执行
│   │   ├── Preferences/       偏好设置模型
│   │   ├── Localization/      运行时多语言（中文原文为键，英文对照表）
│   │   └── Support/           格式化、sysctl、命令执行等工具
│   └── SJStats/               应用与界面
│       ├── App/               入口、菜单栏、数据仓库、设置、通知、结束进程
│       ├── Cleanup/           清理窗口与磁盘清理页
│       └── Views/             面板、进程、网络窗口、设置等视图
├── Tests/SJStatsCoreTests/    单元测试与真实系统采样测试
├── docs/images/               README 中的截图
├── scripts/
│   ├── build-app.sh           构建并组装 SJStats.app（含 Sparkle.framework）并签名
│   ├── build-dmg.sh           构建 dmg 安装包
│   ├── release.sh             发布：检查、测试、打包、生成签名的 appcast、上传 GitHub Release
│   ├── test-update.sh         自动升级的本机端到端测试
│   ├── create-signing-cert.sh 创建固定的自签名代码签名证书
│   └── lib/                   签名与 appcast 的公共函数
├── README.en.md               英文版说明
├── CHANGE.md                  版本变更记录
├── CHANGE.en.md               版本变更记录（英文版）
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

1. 以 release 配置构建，组装成 `build/SJStats.app`（内含 Sparkle.framework），并签名（签名身份见下文）。
2. 把应用和“应用程序”文件夹的快捷方式放进一个临时目录，用系统自带的 `hdiutil` 生成压缩镜像。
3. 校验镜像完整性。

产物为 `build/SJStats-<版本号>.dmg`。打开后把 SJStats 拖进“应用程序”即可安装。

只想生成 .app 而不打 dmg：

```bash
./scripts/build-app.sh
```

### 签名身份

自动升级与系统授权都依赖**固定的签名身份**：新旧版本的签名身份一致，Sparkle 才会安装更新，系统才会保留“下载”文件夹、控制“访达”等授权。临时签名（ad-hoc）的身份是二进制哈希，每次构建都不同，因此不能用于对外发布。

没有 Apple 开发者账号时，使用自签名证书。只需在构建用的 Mac 上创建一次：

```bash
./scripts/create-signing-cert.sh
```

- 证书名为“SJStats Signing”，保存在登录钥匙串，有效期 20 年。之后 `build-app.sh` 会自动使用它；首次签名时系统会询问是否允许 codesign 使用密钥，输入登录密码并点“始终允许”。
- **务必备份**：在“钥匙串访问” › 登录 › 我的证书中，把“SJStats Signing”导出为 .p12 并离线保存。证书丢失后，已安装的版本就无法再自动升级。换一台 Mac 构建时导入这个 .p12 即可。
- 签名身份的选择顺序：环境变量 `SIGN_IDENTITY`（填 Developer ID，或填 `-` 强制临时签名）→ “SJStats Signing”证书 → 临时签名（会给出警告）。
- 钥匙串中有多个同名证书时脚本会报错退出，避免签名身份不确定。
- hardened runtime 的库验证要求框架与主程序属于同一开发者团队，自签名和临时签名都没有团队编号，因此 `SJStats.entitlements` 带有 `com.apple.security.cs.disable-library-validation`，否则无法加载 Sparkle。改用 Developer ID 后可以去掉。

### 发布新版本

首次发布前的一次性准备（换一台 Mac 时导入备份即可）：

1. `./scripts/create-signing-cert.sh` 创建签名证书（见上文“签名身份”）。
2. 生成 Sparkle 更新签名密钥，公钥已写在 `Info.plist` 的 `SUPublicEDKey`：

   ```bash
   .build/artifacts/sparkle/Sparkle/bin/generate_keys --account sjstats      # 已生成过则只显示公钥
   .build/artifacts/sparkle/Sparkle/bin/generate_keys --account sjstats -x ~/sjstats-sparkle-private.key   # 导出备份
   ```

   **私钥务必离线备份**（导出后从磁盘移走）。私钥丢失后，已安装的用户将无法再收到更新。
3. 安装并登录 GitHub 命令行工具（只在用 `--publish` 自动上传时需要）：`brew install gh && gh auth login`。

每次发布：

1. 修改 `Resources/Info.plist`：
   - `CFBundleShortVersionString`：显示版本，如 `1.2.0`。
   - `CFBundleVersion`：构建号，每次对外发布加 1。Sparkle 按它判断新旧，必须大于线上版本。
2. 在 [CHANGE.md](CHANGE.md) 最上方补一条 `## <版本号>（构建号 <N>）— <日期>` 的记录，这一节会作为更新说明显示给用户；同时在 [CHANGE.en.md](CHANGE.en.md) 补上对应的英文记录，标题写成 `## <版本号> (build <N>) — <日期>`。
3. 提交并推送，然后运行：

```bash
./scripts/release.sh            # 检查、测试、打包，生成 build/release/<版本号>/ 下的 dmg、appcast.xml、更新说明
./scripts/release.sh --publish  # 确认无误后创建 GitHub Release 并上传
```

`release.sh` 会检查：CHANGE.md 与 CHANGE.en.md 中都有这一版的记录；构建号大于线上 appcast 中的最新版本；签名身份固定；钥匙串中的 Sparkle 公钥与 `Info.plist` 一致。没有 `gh` 时按脚本提示在网页上手动创建 Release：上传 dmg 与 `appcast.xml` 两个附件，并且不要标为 pre-release（否则 `latest` 地址不会指向它）。

改动打包或更新相关代码后，可以在本机跑一遍端到端升级测试（不联网，不影响正在使用的 SJStats）：

```bash
./scripts/build-app.sh && ./scripts/test-update.sh
```

可以用以下命令修改版本号，也可以直接编辑文件：

```bash
/usr/libexec/PlistBuddy -c 'Set :CFBundleShortVersionString 1.2.0' Resources/Info.plist
/usr/libexec/PlistBuddy -c 'Set :CFBundleVersion 5' Resources/Info.plist
```

### 在其他 Mac 上安装

见上文“下载与安装”。安装包使用自签名证书、没有经过 Apple 公证，首次打开需要右键“打开”放行一次。

### 正式签名与公证（需要 Apple 开发者账号）

要让用户双击就能直接打开，需要用 Developer ID 证书签名并提交 Apple 公证。`build-app.sh` 已启用 hardened runtime，支持通过环境变量指定证书：

```bash
# 1. 用 Developer ID 证书构建并签名
SIGN_IDENTITY="Developer ID Application: 你的名字 (TEAMID)" ./scripts/build-dmg.sh

# 2. 提交公证（首次需用 notarytool store-credentials 保存凭据）
xcrun notarytool submit build/SJStats-<版本号>.dmg --keychain-profile "你的凭据名" --wait

# 3. 把公证结果装订到 dmg
xcrun stapler staple build/SJStats-<版本号>.dmg
```

### 注意事项

- 在本机安装 dmg 版本后，如果之前在 `build/` 版本里开启过“登录时启动”，登录项仍指向旧位置。请在设置中关闭再打开一次。
- 同时运行 `build/` 版本和已安装的版本，菜单栏会出现两个条目。运行其中一个前，先退出另一个。

## 参考与致谢

- [exelban/stats](https://github.com/exelban/stats)（MIT）：模块划分与传感器读取思路。
- [kennss/SiliconScope](https://github.com/kennss/SiliconScope)（MIT）：Apple Silicon 采集方式与菜单栏实现思路。
- [rana-gmbh/NetFluss](https://github.com/rana-gmbh/NetFluss)（GPL-3.0）：只参考了网络统计的思路，**没有使用其代码**。
- 内核套接字表结构摘自 Apple XNU 开源代码（APSL 2.0）。
