<p align="center">
  <img src="docs/images/icon.png" alt="SJStats icon" width="128">
</p>

<h1 align="center">SJStats</h1>

<p align="center">
  <a href="https://github.com/sjwqzjjx/sjstats/releases/latest"><img src="https://img.shields.io/github/v/release/sjwqzjjx/sjstats?label=release&color=0a84ff" alt="Latest release"></a>
  <a href="https://github.com/sjwqzjjx/sjstats/releases"><img src="https://img.shields.io/github/downloads/sjwqzjjx/sjstats/total?label=downloads&color=30d158" alt="Downloads"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B%20%C2%B7%20Apple%20Silicon-555?logo=apple" alt="macOS 14+ · Apple Silicon">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/sjwqzjjx/sjstats?label=license" alt="License"></a>
</p>

<p align="center">
  <a href="README.md">简体中文</a> · <b>English</b>
</p>

SJStats is a native SwiftUI system monitor that lives in the macOS menu bar. A glance at the menu bar tells you how the CPU, GPU, memory, disk, fans and network are doing. Open the panel for processes, per-app network traffic, LAN devices and the connection topology. It can also free up memory and clean up disk space. New versions are announced in the app and install with one click.

The app is fully localized in Simplified Chinese and English. See [CHANGE.en.md](CHANGE.en.md) for the version history.

## Download and install

1. Open the [latest release](https://github.com/sjwqzjjx/sjstats/releases/latest) and download `SJStats-<version>.dmg`.
2. Open the dmg and drag SJStats into the Applications folder.
3. First launch: the app is signed with a self-signed certificate and is not notarized by Apple, so macOS says it cannot verify the developer. In Applications, right-click SJStats, choose **Open**, and confirm once. After that it opens normally. Alternatively, run:

   ```bash
   xattr -dr com.apple.quarantine /Applications/SJStats.app
   ```

4. SJStats is running once its item appears in the menu bar. Click the item to open the panel. SJStats has no Dock icon; to quit, use the power button in the bottom-right corner of the panel.

Requires macOS 14 or later on a Mac with Apple Silicon.

**Updating:** starting with 1.2.0, SJStats checks for updates at most once a day. When a new version is available, an **Update** button appears at the bottom of the panel and a notification is posted. Click either to see what's new and install. You can also check manually, or turn on automatic download and install, in **Settings › Updates**. Versions before 1.2.0 cannot update themselves; download and install the new version once by hand.

macOS asks for permission the first time you use some features:
- To clean up installers in the Downloads folder, allow access to the Downloads folder.
- To empty the Trash, allow SJStats to control Finder.
- Uninstalling an app installed from the App Store needs an administrator password; moving sandbox containers may make macOS ask whether SJStats can access data from other apps.

Declining does not affect anything else.

## Screenshots

<p>
  <img src="docs/images/en/overview.png" alt="Menu bar and Overview" width="260">
  <img src="docs/images/en/processes.png" alt="Processes" width="260">
  <img src="docs/images/en/network.png" alt="Network" width="260">
</p>

**Menu bar and Overview** (left)

- The SJStats item at the top of the screen shows:
  - CPU and GPU, each with usage and temperature in one cell;
  - then memory, SSD, fan speed, and upload/download speed.
- The panel header shows the chip, Mac model, total memory, uptime and thermal state.
- The Overview page has these cards:
  - **CPU**: total usage (user / system), a 60-second trend, load average, per-core load grouped by core type, and CPU temperature.
  - **Top usage**: the top three processes by CPU and by memory; system processes are tagged **System**.
  - **Memory**: memory used and what it consists of (App, Wired, Compressed), plus available memory, swap used and memory pressure.
  - **Network**: live download and upload speed, a trend graph, and traffic since SJStats started.
  - **Disk**: usage, space used (in decimal units, matching System Settings), and read/write speed.
  - **Sensors**: GPU usage and temperature, system power, and fan speed.
- **Optimize Memory…** under the Memory card and **Clean Up Disk…** under the Disk card open the Cleanup window.
- The bottom-left corner shows the version, and an **Update** button when a new version is available. Settings and Quit are in the bottom-right corner.

**Processes** (middle)

- Filter at the top: Apps / CLI / System / All. Each number is the count in that group.
- An app's helper processes are merged into one row that shows the process count. Click the row to expand it.
- Each row shows CPU, GPU and memory usage; sort by name, CPU, GPU or memory. A group's values are the sum of its processes. GPU uses the same measure as Activity Monitor's "% GPU"; the column is hidden if it can't be read.
- The **⋯** menu at the end of each row can:
  - quit or force quit the process;
  - show it in Finder;
  - copy its path or PID.

  Apps marked with a lock include processes owned by other users and cannot be quit from here.

**Network** (right)

- At the top is a card for each connected interface: its name, live upload and download speed, link speed, and type.
- Below that is the connection path: local IP → router → public IP with its approximate location. The IPs are blurred in the screenshot. With a proxy on (TUN, VPN or system proxy), the public IP box shows the proxy exit, and a row below it shows the real exit IP and location, looked up while bypassing the proxy.
- The list shows live download and upload speed per app, plus its connection count and traffic this session (loopback traffic is excluded).
- When a proxy in TUN mode or a VPN is on, apps routed through it are tagged "Via proxy" and the proxy or VPN process is tagged "Proxy". The same traffic is counted in both places, so the list adds up to more than the interface total; the menu bar and the interface card show the interface total.
- **Network Monitor** in the top-right corner opens the window shown below.

<p>
  <img src="docs/images/en/network-monitor.png" alt="Network Monitor window" width="800">
</p>

**Network Monitor window**

- The sidebar switches between five pages: Apps, Connections, Ports, LAN and Topology. At the bottom is the monitoring status, the last update time, and the current connection and listening counts.
- The screenshot shows the Apps page:
  - The middle column lists every app with network activity. You can search it, and the **System** checkbox controls whether system processes are shown.
  - The right side shows details for the selected app: download and upload speed, traffic this session, and active connections.
  - The **Last 60 samples** chart shows the app's traffic over time.
  - **Destinations** lists each of its connections: remote address, service, scope (Local host / LAN / Internet), state, and bytes received and sent. Remote addresses are blurred in the screenshot.

<p>
  <img src="docs/images/en/cleanup-memory.png" alt="Cleanup window: Memory" width="420">
  <img src="docs/images/en/cleanup-disk.png" alt="Cleanup window: Disk" width="420">
</p>

**Cleanup window** (left: Memory, right: Disk)

- The sidebar switches between Memory, Disk, Large Files, Uninstall and History. An **Advanced** page appears when advanced actions are turned on.
- Memory page: first a verdict on the memory state, then memory used, pressure, compressed memory, swap and file cache.
  - Below that is a list of the apps using the most memory. Select any of them to quit them normally.
- Disk page: caches, logs and installers that are safe to remove, grouped by category. Selected items are moved to the Trash.
  - Caches of apps that are running are tagged **Running** and are not selected by default.
  - The bottom bar shows how many items are selected and their total size.

<p align="center">
  <img src="docs/images/en/cleanup-uninstall.png" alt="Cleanup window: Uninstall" width="640">
</p>

**Uninstall**

- The left side lists installed third-party apps with their size and last-used date; you can search and sort them.
- The right side shows the selected app and the leftovers it has in Library, grouped by category.
  - Items matched by bundle ID are selected by default; items matched only by name are marked **Review** and not selected.
  - After you confirm, they are moved to the Trash together with the app and can be restored. (In the screenshot, the hardware identifier in a preferences file name is blurred.)

## Features

**Menu bar**

- CPU and GPU (usage and temperature in one cell each), memory, SSD, fan speed, battery level (Macs with a battery only), upload/download speed, and IP location.
- IP location sits right next to the network speed and shows the country and city of your current public exit; with a proxy on, that is the proxy exit. It is off by default; turn it on in **Settings › Menu Bar**.
- Each item can be turned on or off in Settings.
- Rendered as template images, so it adapts to light and dark menu bars and highlights when clicked.

**Panel**

- **Overview**
  - CPU: total usage, user and system share, per-core load grouped by core type, load average, temperature.
  - Top usage: the top three processes by CPU and by memory.
  - Memory: App, Wired, Compressed, available and swap used, plus memory pressure; links to the Memory page of the Cleanup window.
  - Network: download and upload speed, trend, and traffic since SJStats started.
  - Disk: capacity and read/write speed, plus a link to the Cleanup window.
  - Sensors: GPU, power, fans, battery.
- **Processes**
  - Grouped into Apps, CLI and System; an app's helper processes are merged into one group.
  - Shows CPU, GPU and memory usage; sort by name, CPU, GPU or memory; expand a group to see its child processes.
  - Quit or force quit processes. Before doing so, SJStats checks the process identity again, so a reused PID is never killed by mistake.
- **Network**
  - Connected interfaces: name, live upload and download speed, link speed (the transmit rate for Wi-Fi), and type or band.
  - Connection path: local IP → router → public IP with its approximate location; with a proxy on, both the proxy exit and the real exit are shown.
  - Live speed per app, plus a link to the Network Monitor window.
- **Battery** (shown only on Macs with a built-in battery)
  - Charge level, charging state, estimated time to full or remaining, and the power adapter.
  - Health (max capacity / design capacity, with **Service Recommended** below 80%), cycle count and max capacity.
  - Temperature, voltage, current and power; refreshed every 5 seconds only while this tab is open.

**Network Monitor window**

- **Apps**: each app's speed and traffic this session, a chart of the last 60 samples, and a list of destinations.
- **Connections**: every active connection. You can search, filter by protocol, show or hide on-device connections (loopback and proxy-internal forwarding), and sort by any column.
- **Ports**: every listening port. Processes owned by the current user can be quit from here.
- **LAN**: details of this Mac's network, and the devices currently online (IP, MAC, hostname, and a tag for randomized MAC addresses). Also shows traffic between this Mac and each device. You can scan the subnet on demand.
- **Topology**: apps → this Mac → destinations (gateway, LAN devices, internet hosts). Line thickness shows traffic volume.

**Cleanup window**

- **Memory**: there is no "free up memory" button on purpose. macOS uses spare memory as cache, and forcibly clearing it only makes the system read from disk again.
  - Gives a verdict and advice based on memory pressure and swap usage, and shows memory used, pressure, compressed memory, swap and file cache.
  - Lists the apps using the most memory, excluding core system services and other users' apps. Selected apps are quit normally, so each app can ask you to save your documents.
  - After 5 seconds, shows how memory used changed. Apps that have not quit can be force quit one by one, after a second confirmation.
  - Clicking a **memory pressure** alert opens this page; clicking a **disk almost full** alert opens the Disk page.
- **Disk**: scans for content that is safe to remove, grouped by category. Selected items are moved to the Trash.
  - Categories:
    - app caches (`~/Library/Caches`, excluding `com.apple.*`);
    - logs and crash reports not updated for 7 days;
    - package manager download caches: Homebrew, npm, pnpm, pip, Yarn, Go, Gradle, Cargo;
    - developer tools: Xcode DerivedData, Archives, iOS DeviceSupport, simulator caches;
    - the Go module cache;
    - installers older than 30 days in Downloads (dmg, pkg, zip, xip, iso).
  - The log and installer retention periods can be changed in the Cleanup section of Settings. Right-click an item and choose **Don't Show This Item Again** to exclude it; the exclusion list is also managed in Settings.
  - Only built-in allow-listed locations are scanned, so documents and system files are never touched. Scanning only reads, and never follows symbolic links.
  - Items that are not selected by default:
    - caches of apps that are running, tagged **Running**;
    - items rated **Review**: the pnpm store and Go modules.
  - Before anything is removed, each item is checked again:
    - it is still the same file that was scanned (volume and inode);
    - it is not a symbolic link;
    - its real path is still inside the allow-listed location.

    If any check fails, the item is skipped and the reason is shown.
  - Items are moved to the Trash by default. Settings can turn on deleting safe items directly; items rated **Review** still go to the Trash.
  - **Empty Trash…** works through Finder. The first time, allow it in **System Settings › Privacy & Security › Automation**.
- **Large Files**: click **Find** to list files in your home folder at or above a size threshold (100 MB, 500 MB, 1 GB or 5 GB), sorted by size.
  - Skipped: the Library and Applications folders, hidden folders, package contents (such as the Photos library), and dependency folders such as `node_modules` and `Pods`.
  - These are your own files, so none is selected by default. Each one is checked again before it is moved, and it always goes to the Trash, regardless of the delete-directly setting.
- **Advanced** (hidden by default; turn on **Settings › Cleanup › Show advanced actions**): these actions need an administrator password, entered in a system authorization dialog.
  - Purge the file cache: runs `/usr/sbin/purge` and shows how the file cache changed. This is rarely useful, and the page explains the side effects.
  - Time Machine local snapshots: lists the local snapshots on the startup disk (`tmutil listlocalsnapshots /`); selected snapshots are deleted with `tmutil deletelocalsnapshots`.
- **Uninstall**: lists the apps in the Applications folders (including `~/Applications`) with their size and last-used date, sortable by name, size or last used. Apple's built-in apps are not included.
  - Select an app to look for what it left in Library: application support files, caches, preferences, sandbox and group containers, saved window state, web data, logs and crash reports, launch agents and application scripts.
  - Items matched exactly by bundle ID are selected by default. Items matched only by app name, and launch agents, are marked **Review** and not selected. Folders that also belong to another installed app are excluded.
  - A running app is asked to quit normally first. If the app itself cannot be removed, all leftovers are kept. Launch agents are unloaded from launchd before they are moved.
  - Everything goes to the Trash and can be restored. Apps owned by root (such as App Store apps) are moved to the Trash through Finder, and macOS asks for an administrator password.
- **History**: records the time, item count and space freed for every disk cleanup, every uninstall and every time apps are quit. It is stored in `~/Library/Application Support/SJStats/cleanup-history.json`, up to 100 entries.
  - Items moved to the Trash can be restored. The space is only freed once the Trash is emptied.

**Settings**

- Language: follow the system, Simplified Chinese, or English. Takes effect immediately.
- Theme: follow the system, light, or dark.
- Menu bar items, refresh interval (1, 2 or 5 seconds), launch at login, and whether to show the public IP.
- Updates:
  - automatically check for updates (on by default, at most once a day);
  - automatically download and install updates (off by default);
  - check now.
- Alerts: high CPU, memory pressure, high temperature and disk almost full. Each has its own threshold, duration and reminder interval, and alerts arrive as system notifications.

## Requirements

- macOS 14 or later.
- Apple Silicon. Core grouping, the HID temperature sensors and the SMC key names are all written for Apple Silicon, and were tested on an M5 Max (Mac Studio).
- Development: Xcode 27 / Swift 6, with strict concurrency checking on.

## Data sources and permissions

All system data is read locally. SJStats needs no root access, installs no privileged helper, and does not collect or send any data. Only the two actions on the Cleanup window's **Advanced** page (hidden by default) need an administrator password, and macOS asks for it every time.

The app makes only two kinds of network requests, and both can be turned off in Settings:

- **Public IP lookup**: while the panel is open, or when IP location is enabled in the menu bar (off by default), runs every 5 minutes (right away when a proxy is switched on or off; failed attempts are retried after 30 seconds, doubling each time), only to show the exit IP and its approximate location. Turn it off in **Settings › General › Show public IP**; none of these requests are sent then:
  - A GET request with no parameters to `https://api.ipify.org` to get the public IP.
  - `https://api.ip.sb/geoip/<that IP>` for its country, region, city and ISP.
  - When a proxy is detected (a tunnel interface such as utun with an address, or an HTTP / HTTPS / SOCKS / auto proxy in System Settings), a request to `https://api.ip.sb/geoip` bound to the physical interface and bypassing the system proxy, to find the real exit. In TUN mode the proxy takes over system DNS, so that hostname is first resolved over the physical interface through AliDNS DNS-over-HTTPS (`https://223.5.5.5/resolve`, falling back to `https://1.1.1.1/dns-query`).
- **Update check**: at most once a day, reads the update feed from `https://github.com/sjwqzjjx/sjstats/releases/latest/download/appcast.xml`.
  - When a new version exists and you agree (or automatic install is on), it downloads the dmg from the same GitHub release.
  - No system information is sent (`SUEnableSystemProfiling` is off).
  - Turn it off in **Settings › Updates › Automatically check for updates**.

With both turned off, SJStats makes no network requests at all.

| Data | Source | Notes |
|---|---|---|
| CPU usage | `host_processor_info` | Tick delta between two samples |
| Memory | `host_statistics64`, `vm.swapusage` | Matches Activity Monitor |
| Disk | `URLResourceValues`, IOKit `IOBlockStorageDriver` | Capacity in decimal units, matching System Settings |
| Interface traffic and link speed | sysctl `NET_RT_IFLIST2` | Physical interfaces only, so VPN tunnels are not double-counted |
| Interface name and type | SystemConfiguration | For example "Ethernet" or "Wi-Fi" |
| Wi-Fi transmit rate and band | CoreWLAN | Hidden when not connected or unavailable |
| Public IP and location | `https://api.ipify.org`, `https://api.ip.sb/geoip`; with a proxy on, a direct lookup over the physical interface, resolved through `223.5.5.5` DoH | Can be turned off in Settings |
| Update check | `appcast.xml` in the GitHub release (Sparkle 2) | Updates must pass EdDSA signature verification; can be turned off in Settings |
| Current user's processes | `sysctl KERN_PROC_ALL`, `proc_pid_rusage` | Read exactly, every second |
| Other users' processes | The system's setuid `/bin/ps` | Every 2.5 seconds; memory is RSS |
| Per-process GPU usage | `AppUsage.accumulatedGPUTime` of each user client under the GPU accelerator (`IOAccelerator`) in IOKit | Delta between two samples divided by elapsed time, same source as Activity Monitor; read only while the panel or the memory cleanup page is open |
| Per-app traffic, connections, ports | sysctl `net.inet.{tcp,udp}.pcblist_n` | Same source as netstat, covers all processes; parsed in-process |
| LAN devices | sysctl `NET_RT_FLAGS` (ARP table), SystemConfiguration | Parsed in-process |
| CPU temperature | HID temperature sensors (`PMU tdie*`) | Private API, looked up by symbol at runtime |
| GPU temperature, power, fans | AppleSMC (`Tg*`, `PSTR`, `F*Ac`) | Read-only |
| GPU usage | IORegistry `IOAccelerator` | |
| Battery | IOPowerSources | Hidden on Macs without a battery |

**Known limitations**

- The kernel filters the socket table and ARP table for programs launched from a child process or a terminal. SJStats therefore reads them in-process, and **must be launched as an app** (double-click or `open`) to show network and LAN data. Run the executable directly from a terminal and those pages stay empty.
- SJStats uses private APIs (HID temperature, SMC), so it cannot be distributed through the App Store, only directly.
- CPU usage for system processes appears only after two `ps` samples, about 2.5 seconds after the panel opens.

**File access by the cleanup features**

- Cleanup changes files only after you click **Move to Trash** and confirm. It touches only these allow-listed locations in your home folder:
  - `~/Library/Caches`, `~/Library/Logs`;
  - `~/.npm/_cacache`, `~/Library/pnpm/store`, `~/.gradle/caches`, `~/.cargo/registry/cache`, `~/go/pkg/mod`;
  - Xcode and simulator caches under `~/Library/Developer`;
  - old installers in `~/Downloads`.
- macOS asks for access the first time the Downloads folder is scanned. If you decline, the installers category is simply not shown.
- **Large Files** reads the folders in your home folder; Desktop, Documents and others ask for permission the first time. It runs only after you click **Find**, and moving files to the Trash needs your confirmation.
- The **Advanced** page runs its actions through AppleScript `do shell script … with administrator privileges`.
  - The commands are fixed: `/usr/sbin/purge` and `/usr/bin/tmutil deletelocalsnapshots <date>`, and every date argument is validated.
  - Listing snapshots runs `/usr/bin/tmutil listlocalsnapshots /` and needs no password.
- Emptying the Trash needs the Automation permission to control Finder. The app carries the `com.apple.security.automation.apple-events` entitlement for this.
- **Uninstall** reads `/Applications`, `~/Applications` and fixed subfolders of `~/Library`, and moves the selected items to the Trash only after you confirm. To avoid the "access data from other apps" prompt, sandbox containers are not measured. Unloading launch agents runs `/bin/launchctl bootout gui/<uid> <plist>`.
- No Full Disk Access is needed, and no privileged helper is installed.

## Project structure

```
sjstats/
├── Package.swift              Swift package (pure SPM, no Xcode project)
├── Resources/
│   ├── Info.plist             App info; the version number lives here
│   ├── AppIcon.icns           App icon
│   └── Glyphs/                UI icons (24 pt, 1x / 2x template images)
├── Sources/
│   ├── CSocketTable/          Kernel socket table structs (from XNU, APSL 2.0)
│   ├── CSMC/                  AppleSMC parameter structs
│   ├── SJStatsCore/           Data collection and logic (testable on its own)
│   │   ├── Samplers/          CPU, memory, disk, interfaces
│   │   ├── Processes/         Process reading, grouping, sorting
│   │   ├── Network/           Socket table, traffic totals, LAN, topology
│   │   ├── Sensors/           SMC, HID temperature, GPU, battery
│   │   ├── Alerts/            Alert rules
│   │   ├── Cleanup/           Cleanup rules, read-only scan, cleanup plan and checked execution
│   │   ├── Uninstall/         Installed app scan, leftover lookup, uninstall execution
│   │   ├── Preferences/       Preferences model
│   │   ├── Localization/      Runtime localization (Chinese source text as keys, English table)
│   │   └── Support/           Formatting, sysctl, command execution and other helpers
│   └── SJStats/               App and UI
│       ├── App/               Entry point, menu bar, data store, settings, notifications, quitting processes
│       ├── Cleanup/           Cleanup window and its pages
│       └── Views/             Panel, processes, Network Monitor, settings and other views
├── Tests/SJStatsCoreTests/    Unit tests and tests that sample the real system
├── docs/images/               Screenshots used in the README
├── scripts/
│   ├── build-app.sh           Builds and assembles SJStats.app (with Sparkle.framework) and signs it
│   ├── build-dmg.sh           Builds the dmg installer
│   ├── release.sh             Release: checks, tests, packaging, signed appcast, GitHub release upload
│   ├── test-update.sh         Local end-to-end test of automatic updates
│   ├── create-signing-cert.sh Creates the fixed self-signed code-signing certificate
│   └── lib/                   Shared signing and appcast functions
├── README.en.md               This file (English README)
├── CHANGE.md                  Version history (Chinese)
├── CHANGE.en.md               Version history (English)
├── LICENSE                    MIT license
└── build/                     Build output (not under version control)
```

## Development

```bash
# Build
swift build

# Run all tests
swift test

# Build the .app and launch it as an app (needed to read network and LAN data)
./scripts/build-app.sh && open build/SJStats.app
```

Conventions:

- Data collection and calculations go in `SJStatsCore`, written as pure functions where possible and covered by unit tests. `SJStats` only handles the UI and system interaction.
- **New UI text**: always write it as `L("中文原文")` (Chinese source text), or `L("%@ 个进程", n)` with arguments. Add the English translation to `Sources/SJStatsCore/Localization/EnglishStrings.swift` at the same time. `LocalizationTests` scans all source files, so a missing translation fails the tests.

### Snapshot export mode

Screenshots cannot rely on the Screen Recording permission, so the app has a built-in export mode. It renders the menu bar, every panel page, the Network Monitor window and the Settings window to PNG files in the given folder, then quits:

```bash
open -n --env SJSTATS_EXPORT_DIR=/tmp/sjstats-shots build/SJStats.app
```

Add `--env SJSTATS_EXPORT_LANGUAGE=en` to export the English UI. A few windows flash on screen briefly during the export.

## Packaging

### Build the dmg installer

```bash
./scripts/build-dmg.sh
```

The script:

1. Builds in release configuration, assembles `build/SJStats.app` (including Sparkle.framework) and signs it (see the signing identity below).
2. Puts the app and a shortcut to the Applications folder in a temporary folder, and creates a compressed image with the built-in `hdiutil`.
3. Verifies the image.

The result is `build/SJStats-<version>.dmg`. Open it and drag SJStats into Applications to install.

To build only the .app, without a dmg:

```bash
./scripts/build-app.sh
```

### Signing identity

Automatic updates and system permissions both depend on a **fixed signing identity**. Only when the old and new versions share the same identity will Sparkle install the update and macOS keep permissions such as access to Downloads and control of Finder. An ad-hoc signature's identity is a hash of the binary and changes with every build, so ad-hoc builds cannot be released.

Without an Apple Developer account, use a self-signed certificate. Create it once on the Mac you build on:

```bash
./scripts/create-signing-cert.sh
```

- The certificate is named "SJStats Signing", stored in the login keychain, and valid for 20 years. `build-app.sh` uses it automatically from then on. The first time it signs, macOS asks whether codesign may use the key; enter your login password and click **Always Allow**.
- **Back it up**: in Keychain Access › login › My Certificates, export "SJStats Signing" as a .p12 file and keep it offline. If the certificate is lost, installed copies can no longer update automatically. To build on another Mac, import the .p12 file there.
- The signing identity is chosen in this order:
  1. the `SIGN_IDENTITY` environment variable (a Developer ID, or `-` to force ad-hoc signing);
  2. the "SJStats Signing" certificate;
  3. ad-hoc signing, with a warning.
- If the keychain contains several certificates with that name, the script stops with an error so the identity is never ambiguous.
- Under the hardened runtime, library validation requires frameworks to come from the same developer team as the app. Self-signed and ad-hoc signatures have no Team ID, so `SJStats.entitlements` includes `com.apple.security.cs.disable-library-validation`; without it Sparkle cannot be loaded. It can be removed once a Developer ID is used.

### Releasing a new version

One-time setup before the first release (on another Mac, import the backups instead):

1. Run `./scripts/create-signing-cert.sh` to create the signing certificate (see "Signing identity" above).
2. Generate the Sparkle update signing key. The public key is already in `SUPublicEDKey` in `Info.plist`:

   ```bash
   .build/artifacts/sparkle/Sparkle/bin/generate_keys --account sjstats      # Only prints the public key if it already exists
   .build/artifacts/sparkle/Sparkle/bin/generate_keys --account sjstats -x ~/sjstats-sparkle-private.key   # Export a backup
   ```

   **Back up the private key offline**, and move the exported file off the disk. If the private key is lost, installed copies will never receive updates again.
3. Install and sign in to the GitHub CLI (needed only for automatic upload with `--publish`): `brew install gh && gh auth login`.

For each release:

1. Edit `Resources/Info.plist`:
   - `CFBundleShortVersionString`: the displayed version, such as `1.2.0`.
   - `CFBundleVersion`: the build number. Increase it by 1 for every public release. Sparkle compares versions by this number, so it must be higher than the released version.
2. Add an entry `## <version>（构建号 <N>）— <date>` at the top of [CHANGE.md](CHANGE.md). This section is shown to users as the release notes. Keep the heading format exactly as shown: `release.sh` looks for it. Add the matching English entry to [CHANGE.en.md](CHANGE.en.md), with the heading `## <version> (build <N>) — <date>`.
3. Commit and push, then run:

```bash
./scripts/release.sh            # Checks, tests and packages; writes the dmg, appcast.xml and release notes to build/release/<version>/
./scripts/release.sh --publish  # Once everything looks right, creates the GitHub release and uploads the files
```

`release.sh` checks that:
- CHANGE.md and CHANGE.en.md both have an entry for this version;
- the build number is higher than the newest one in the published appcast;
- the signing identity is fixed;
- the Sparkle public key in the keychain matches `Info.plist`.

Without `gh`, follow the script's instructions to create the release on the web. Upload the dmg and `appcast.xml` as the two assets, and do not mark the release as a pre-release, or the `latest` URL will not point to it.

After changing packaging or update code, run the local end-to-end update test. It works offline and does not affect the copy of SJStats you are using:

```bash
./scripts/build-app.sh && ./scripts/test-update.sh
```

To change the version number, use these commands or edit the file directly:

```bash
/usr/libexec/PlistBuddy -c 'Set :CFBundleShortVersionString 1.2.0' Resources/Info.plist
/usr/libexec/PlistBuddy -c 'Set :CFBundleVersion 5' Resources/Info.plist
```

### Installing on other Macs

See "Download and install" above. The installer is self-signed and not notarized by Apple, so the first launch needs a right-click › **Open**.

### Signing and notarizing with a Developer ID (requires an Apple Developer account)

For the app to open with a plain double-click, sign it with a Developer ID certificate and submit it to Apple for notarization. `build-app.sh` already enables the hardened runtime and accepts a certificate through an environment variable:

```bash
# 1. Build and sign with a Developer ID certificate
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./scripts/build-dmg.sh

# 2. Submit for notarization (store credentials first with notarytool store-credentials)
xcrun notarytool submit build/SJStats-<version>.dmg --keychain-profile "your-profile" --wait

# 3. Staple the notarization ticket to the dmg
xcrun stapler staple build/SJStats-<version>.dmg
```

### Notes

- After installing the dmg version on the Mac you build on, if you had turned on **Launch SJStats at login** in the `build/` copy, the login item still points to the old location. Turn the setting off and on again.
- Running the `build/` copy and the installed copy at the same time puts two items in the menu bar. Quit one before running the other.

## Acknowledgements

- [exelban/stats](https://github.com/exelban/stats) (MIT): module layout and how sensors are read.
- [kennss/SiliconScope](https://github.com/kennss/SiliconScope) (MIT): how data is collected on Apple Silicon, and how the menu bar item is built.
- [rana-gmbh/NetFluss](https://github.com/rana-gmbh/NetFluss) (GPL-3.0): only the approach to network statistics was referenced; **none of its code is used**.
- The kernel socket table structs are taken from Apple's open-source XNU code (APSL 2.0).
