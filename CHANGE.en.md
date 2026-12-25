# Version History

[简体中文](CHANGE.md) · **English**

Every time the version number changes, record here **why it changed** and what the version contains. The newest version is at the top.

Versioning rules:

- `CFBundleShortVersionString` (the displayed version, such as `1.0.1`): major.minor.patch.
  - Patch: fixes, display adjustments and other changes that do not change what the app can do.
  - Minor: new features.
  - Major: large incompatible changes, such as a settings format change that needs a migration that cannot be done automatically.
- `CFBundleVersion` (the build number, such as `2`): increase it by 1 for every public build. It only ever goes up.

Both values are set in `Resources/Info.plist`. After changing them, add an entry to [CHANGE.md](CHANGE.md) and to this file, then package the app following the README.

---

## 1.5.0 (build 13) — 2026-12-25

**Why the version changed:** the menu bar can now show the IP location. This is a new feature, so the minor version goes up.

- The menu bar can show the country and city of your current public exit, right next to the network speed; with a proxy on, it shows where the proxy exit is. It is off by default. Turn it on in **Settings › Menu Bar**; **Show public IP** must be on.
- When enabled, the public IP and its location are looked up in the background every 5 minutes, and right away when a proxy is switched on or off. The external services are the same as before. When it is off, lookups still happen only while the panel is open.
- Failed lookups are retried after 30 seconds, doubling each time up to 5 minutes. Previously the next attempt was always 5 minutes later.
- After a proxy is switched on or off, lookups no longer reuse an old connection, which could show the previous exit.
- Hong Kong and Macao are shown without the “SAR China” suffix.

## 1.4.5 (build 12) — 2026-12-23

**Why the version changed:** fixes how the menu bar hover tooltip behaved without changing what the app can do, so the patch number goes up.

- Removed the hover tooltip on the menu bar item. It repeated the menu bar text, and because the values change every second it kept popping up again at the current pointer position, so it seemed to follow the mouse. VoiceOver still reads the same values.

## 1.4.4 (build 11) — 2026-12-18

**Why the version changed:** fixes misaligned columns in the Processes page and adds a GPU usage hint, with no change to what the app can do, so the patch number goes up.

- When the system always shows scroll bars (for example with a mouse connected), the Processes header no longer drifts out of line with the CPU, GPU and memory columns.
- The menu bar shows overall GPU usage. When the GPU is mostly used by a process under CLI or System, the Processes page now says which one at the top; click **Show** to switch to that category sorted by GPU.
- The GPU header tooltip now notes that when several processes use the GPU at once, their sum can exceed overall usage.

## 1.4.3 (build 10) — 2026-12-18

**Why the version changed:** the Processes page gains a GPU usage column. By the rules a new feature would bump the minor number; this release is numbered 1.4.3 as requested.

- Each row in the Processes page shows GPU usage next to CPU and memory, and the list can be sorted by GPU. A group's value is the sum of its processes.
- The data is the accumulated GPU time of each client of the GPU accelerator in IOKit, the same source as Activity Monitor's "% GPU". The column is hidden if it can't be read.
- Adjusted column widths so "N processes" no longer wraps onto two lines in English.

## 1.4.2 (build 9) — 2026-12-18

**Why the version changed:** adds location and proxy exit details to the existing public IP display and fixes text that was too faint in light mode. These are display changes, so the patch number goes up.

- The public IP in the Network tab now shows its approximate location (country · city). Hover for the full location and ISP.
- With a proxy on (TUN, VPN or system proxy), the public IP box shows the proxy exit, and a row below shows the real exit IP and location, looked up while bypassing the proxy. It refreshes right away when the proxy is switched on or off.
- The new external requests (`api.ip.sb` location lookup and AliDNS DNS-over-HTTPS) follow the "Show public IP" setting. See "Data sources and permissions" in the README.
- The version number at the bottom of the panel and the PIDs in the process list were too faint in light mode; they now use a clearer color.

## 1.4.1 (build 8) — 2026-12-18

**Why the version changed:** fixes to network and disk statistics plus lower background overhead, with no change to what the app can do, so the patch number goes up.

- Fixed per-app download speed showing twice the real value: on some macOS versions the system socket table reports twice the received bytes. SJStats now calibrates this automatically using on-device loopback connections.
- With a proxy in TUN mode or a VPN on, the proxy's internal forwarding connections are no longer counted again. Apps routed through it are tagged "Via proxy" and the proxy process is tagged "Proxy".
- Disk read and write speed no longer counts mounted disk images (such as dmg files) a second time.
- Lower background CPU use (about half in testing): the list of running apps is cached, the menu bar is drawn directly, sensors are read only when the menu bar, an alert or the panel needs them, and background network sampling no longer builds per-connection details.
- The connection table's "Show loopback" option is now "Show on-device connections", covering loopback and proxy-internal forwarding.

## 1.4.0 (build 7) — 2026-12-03

**Why the version changed:** the new **Battery** tab in the panel and the battery menu bar item are new features, so the minor version goes up.

- New **Battery** tab in the panel: charge level and charging state, estimated time to full or remaining, and the power adapter; health (max capacity / design capacity, with **Service Recommended** below 80%), cycle count and max capacity; temperature, voltage, current and power.
- New **Battery Level** menu bar item showing the charge percentage, labeled CHG while charging.
- The Battery tab and menu bar item appear only on Macs with a built-in battery; desktops don't show them.
- Battery information is read from the system's AppleSmartBattery, refreshed every 5 seconds only while the Battery tab is open, and needs no extra permission.

## 1.3.0 (build 6) — 2026-12-03

**Why the version changed:** the new **Uninstall** page in the Cleanup window is a new feature, so the minor version goes up.

- Uninstall apps: lists third-party apps in the Applications folders (including `~/Applications`) with their size and last-used date; search them and sort by name, size or last used.
- Select an app to find what it left in Library: application support files, caches, preferences, sandbox and group containers, saved window state, web data, logs and crash reports, launch agents and application scripts.
- Items matched exactly by bundle ID are selected by default. Items matched only by name, launch agents, and App Groups whose owner cannot be confirmed are marked **Review** and not selected. Items that belong to another installed app are excluded.
- A running app is asked to quit normally first. If the app itself cannot be removed, all leftovers are kept. Launch agents are unloaded from launchd before they are moved.
- Everything goes to the Trash and can be restored. Apps owned by root (such as App Store apps) are moved through Finder, and macOS asks for an administrator password.
- Cleanup history records uninstalls.

## 1.2.0 (build 5) — 2026-12-03

**Why the version changed:** automatic updates are a new feature, so the minor version goes up. From this version on, the app is signed with a fixed self-signed certificate. 1.1.0 and earlier therefore need 1.2.0 installed by hand once; every later version can update automatically.

- Automatic updates (Sparkle 2): checks at most once a day and reads the update feed from the GitHub release. An update is installed only after its EdDSA signature is verified.
- When an update is found in the background, no window pops up. Instead, the bottom of the panel shows an **Update** button and a notification is posted; click either to see what's new and install.
- New **Updates** section in Settings: automatically check for updates, automatically download and install, last check time, and Check Now.
- Signing now uses the fixed self-signed certificate "SJStats Signing", so system permissions (the Downloads folder, control of Finder) no longer reset after an update.
- New release script `scripts/release.sh` and end-to-end update test `scripts/test-update.sh`.

## 1.1.0 (build 4) — 2026-12-02

**Why the version changed:** the new Cleanup window (memory optimization, disk cleanup, large files, advanced actions, cleanup history) is a new feature, so the minor version goes up.

- Memory: gives a verdict based on memory pressure and swap usage, and lists the apps using the most memory. Selected apps are quit normally, and the change in memory use is shown. There is no "free up memory" button.
- Disk: scans allow-listed locations and moves the selected items to the Trash, checking each item again before it is moved. The locations are:
  - app caches;
  - old logs;
  - package manager and developer tool caches;
  - old installers in Downloads.

  The Trash can be emptied from here, which needs the Automation permission.
- Large Files: finds large files in your home folder; you confirm each one before it is moved to the Trash.
- Advanced (hidden by default): purge the file cache and delete Time Machine local snapshots. Both need an administrator password.
- History: records the result of every cleanup and every time apps are quit.
- New **Cleanup** section in Settings:
  - how long logs and installers are kept;
  - deleting safe items directly;
  - showing advanced actions;
  - items you chose not to show.
- Clicking a memory pressure or disk almost full alert opens the matching page of the Cleanup window.
- The app's signature now includes the `com.apple.security.automation.apple-events` entitlement, used to empty the Trash.

## 1.0.2 (build 3) — 2026-12-02

**Why the version changed:** the Network panel gained an interface overview and the public IP. Under the rules above a new feature usually raises the minor version, but the maintainer chose to raise only the patch version, making it 1.0.2.

- New interface cards at the top of the Network panel. Each shows a connected interface's:
  - name;
  - live upload and download speed;
  - link speed (the transmit rate for Wi-Fi);
  - type or band.
- New connection path: local IP → router → public IP.
- The public IP is looked up from `https://api.ipify.org` at most once every 5 minutes while the panel is open. It can be turned off in **Settings › General › Show public IP**. At the time, this was the app's only network request.
- The subtitle of each app row in the Network panel is limited to one line and no longer wraps.

## 1.0.1 (build 2) — 2026-12-02

**Why the version changed:** fixed the units used for disk capacity and added the version number to the panel. These are display fixes with no new features, so only the patch version goes up.

- Disk capacity now uses decimal units (1 GB = 1000³ bytes), matching **System Settings › Storage** and Finder. Before, it used binary units, so the same disk showed as 926 GB instead of the system's 994.61 GB.
  - Now decimal: total and used space on the Disk card, and the free space in the low disk space alert.
  - Still binary: memory, network speed and disk read/write speed, matching Activity Monitor.
- The bottom-left corner of the panel shows the version number, for example `SJStats 1.0.1 (2)`.

## 1.0.0 (build 1) — 2026-12-02

**Why the version changed:** the first dmg installer distributed publicly. Development milestones M1–M4 were all complete, and the LAN and Topology pages of the Network Monitor window were finished. The feature set met the bar for a first release, so the version went from the development version 0.1.0 to 1.0.0.

- Menu bar: CPU, GPU (usage and temperature in one cell), memory, SSD, fan speed, upload/download speed; each item can be turned on or off in Settings.
- Panel:
  - Overview: CPU, top usage, memory, network, disk, sensors.
  - Processes: grouped by app, with sorting and quitting processes.
  - Network: live speed per app.
- Network Monitor window: Apps, Connections, Ports (can quit processes), LAN (device list and scan), Topology.
- Sensors: CPU temperature, GPU usage and temperature, system power, fan speed, battery.
- Settings: language (Chinese / English), theme (system / light / dark), menu bar items, refresh interval, launch at login, alert thresholds.
- Alerts: high CPU, memory pressure, high temperature and disk almost full, delivered as system notifications.
- Windows close with ⌘W and minimize with ⌘M.

## 0.1.0 — development version

**Note:** the initial version number when the project was created. It was used only for local development and never distributed. The milestones completed during this time:

- M1: the menu bar item and the Overview panel (CPU, memory, disk, network).
- M2: the Processes page and Top usage.
- M3: per-app network traffic and the Network Monitor window (Apps, Connections, Ports).
- M4: sensors, settings, launch at login, alerts, and localization and themes.
