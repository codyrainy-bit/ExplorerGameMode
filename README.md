<p align="center">
  <img src="assets/icon.png" width="256" alt="Explorer Game Mode controller icon">
</p>

# Explorer Game Mode

**with Lower Latency and Extra RAM Tweaks**

A small native Windows utility that lets you stop Windows Explorer manually while gaming, restore it instantly, and tune Windows timer latency from the system tray.

Created by [CodyRainy](https://github.com/codyrainy-bit).

The app is written in **Rust** using direct Win32 APIs. It does not require .NET, an installer, or administrator rights for the normal game-mode hotkeys.

> [!WARNING]
> While game mode is enabled, the desktop, taskbar, system tray, File Explorer shell, and related Windows shell features are unavailable. Some launchers, overlays, Alt+Tab behavior, and shell-dependent features may behave differently.

## Download

Download **`ExplorerGameMode.exe`** from the [latest release](../../releases/latest).

The executable is compiled automatically on **GitHub Actions** using `windows-latest` and stable Rust. It is not necessary to install Rust just to run the app.

## Usage

1. Run `ExplorerGameMode.exe`.
2. Look for the game-controller icon in the system tray or its hidden-icons overflow.
3. Press **Ctrl+Alt+G** to stop Explorer and enter game mode.
4. Press **Ctrl+Alt+G** again to leave game mode and restore Explorer.
5. Press **Ctrl+Alt+E** at any time to restore Explorer immediately.
6. **Right-click the tray icon** to open the **Lower Latency and Extra RAM Tweaks** menu. Hover over a menu item for about two seconds to see a short description in a hint window.

Double-clicking the tray icon also toggles game mode.

## Lower Latency and Extra RAM Tweaks

Right-click the tray icon and open **Lower Latency and Extra RAM Tweaks**:

| Option | What it does | Administrator |
|---|---|---|
| **Enable 0.5 ms timer** | Requests Windows' finest timer resolution (0.5 ms) while Explorer Game Mode is running. | No |
| **Disable 0.5 ms timer** | Releases the app's timer request. | No |
| **Timer at startup** | Downloads `SetTimerResolution.exe` from the CodyRainy GitHub repository when missing, then adds or removes its startup entry at 0.504 ms. | Yes |
| **Steam RAM Tweaks** | Installs NoSteamWebHelper-Reloaded 1.3 beside `steam.exe` and trims the working sets of `steam.exe` and every `steamwebhelper.exe` every 10 seconds while Steam is running. Click to turn both on or off. | Yes for the default Steam folder |
| **Windows Security/RAMTweaks** | ON disables Windows Defender features, SmartScreen, Windows Firewall, telemetry, Exploit Guard, and Windows Security Center; OFF restores the backed-up settings. Tamper Protection must already be off manually. Restart required. **This reduces system protection.** | Yes |
| **Apply LowLatency/RAMTweaks** | Applies the reversible latency profile, process priorities, svchost service-splitting setting, device tweaks, and power plan. Asks whether to remove Edge WebView2, disable the Text Input Service plus taskbar search UI, disable optional background services, apply the safe consumer/telemetry debloat, and optionally remove the consumer apps listed below. The progress window shows cumulative estimated RAM savings, and each choice lists what it breaks. After a successful apply, it also runs `Run-Installer.ps1` from the app folder or project root, with the PowerShell window hidden and its messages shown in the app status window. The script installs **StartAllBack**, a faster, cleaner taskbar with the classic Windows look that is lighter than the Windows 11 taskbar and uses less RAM. A successful StartAllBack installation restarts File Explorer. | Yes |
| **Restore previous settings** | Restores every value saved before the first apply, including Edge WebView2, the Text Input Service plus taskbar search UI, Background RAM Tweaks, and the safe debloat registry values and scheduled tasks. Apps removed by the optional app cleanup are **not** reinstalled. | Yes |
| **Repair Xbox/Minecraft Sign-In** | Re-enables the Xbox and Store services, restores or reinstalls Edge WebView2, and re-registers the Xbox, Gaming Services, Store, and Minecraft packages. A restart may be required. | Yes |
| **Repair Windows Search** | Restores the taskbar Search UI, enables and starts the Windows Search service, resets a damaged search index, restarts the Search processes, and reloads the taskbar. | Yes |
| **Close Xbox Background Helper** | Closes `XboxPcAppFT.exe` after the Xbox app and its tray icon have fully exited. The tray icon is left alone while Xbox is running. | No |
| **Text Input + Search UI** | Toggles the Text Input Management Service and the taskbar Search UI by renaming `TextInputHost.exe` and `SearchHost.exe`. Turning it off saves RAM, typically 150-200 MB, but breaks the taskbar search box, IMEs, the touch keyboard, handwriting, emoji input, and some text input features. Start-menu search still works. | Yes |
| **Background RAM Tweaks** | One-click toggle that disables optional background services: Windows Search, Connected Devices, Push Notifications, Clipboard History, Now Playing, Diagnostics, Link Tracking, and Windows Backup. Saves typically 65–120 MB. The confirmation lists exactly what breaks. Turning it off restores each service's exact saved startup type and starts the services that were running before. Missing and already-disabled services are skipped; standalone idle Manual services are left alone. | Yes |
| **GPU Control Panel Service** | Only shown when a supported GPU service is detected. Toggles the NVIDIA Control Panel container (`NVDisplay.ContainerLocalSystem` / `NvContainerLocalSystem`), AMD External Events Utility, or Intel Graphics Command Center. Saves up to ~120 MB on NVIDIA and ~20 MB on AMD/Intel. Games still render. Turning it back on restores the saved startup type and starts the service (or sets Automatic if it was already disabled or has no saved state). | Yes |
| **Defender Core Service** | OFF disables `MDCoreSvc`, backs up `C:\Program Files\Windows Defender`, and schedules the folder for deletion at the next restart. Saves about 20-25 MB after the restart. ON cancels the removal, restores the folder from the backup, restores the saved startup type, and starts the service. **This removes Windows Defender program files and can break Windows Security, scans/updates, and some repair or servicing operations.** Windows Update, firewall, and Security Center are not changed by this toggle. | Yes |
| **Close Epic Game Launcher RAM Tweak** | Closes `EpicGamesLauncher.exe`, `EpicOnlineServicesUserHelper.exe`, and `FortniteBootstrapper.exe` to free RAM after a game is running. | No |
| **CodyRainy LowLatency Power Plan → Turn on** | Imports the `.pow` from the `powerplans` folder (or the tools folder) and activates it as CodyRainy LowLatency Power Plan. | Yes |
| **CodyRainy LowLatency Power Plan → Turn off (restore previous)** | Restores the plan that was active before the toggle. | Yes |

The recommended profile changes:

- `Win32PrioritySeparation` = 42
- `NetworkThrottlingIndex` = disabled (`0xFFFFFFFF`)
- `SystemResponsiveness` = 10
- Games MMCSS task: priority 6, scheduling category `High`, SFIO `High`
- `GlobalTimerResolutionRequests` = 1 (requires a restart to take effect)
- BCD clock settings: `useplatformtick no`, `disabledynamictick yes`, `useplatformclock` removed
- Windows process priorities (`ApplicationFrameHost`, `csrss`, `dwm`, `lsass`, `services`, `svchost`, `winlogon`, and the other latency-related services)
- `SvcHostSplitThresholdInKB` set to `0xFFFFFFFF` to disable svchost service splitting (requires a restart)
- Selected Device Manager devices disabled (Bluetooth and Wi-Fi are never touched)
- DPC Checker startup entry when `dpclat.exe` is present
- Visual C++ 2015-2022 redistributable installed when missing

The app uses `powerplans\CodyRainy LowLatency Power Plan.pow` first. If no `.pow` file is found, it downloads the plan from the CodyRainy GitHub repository and imports it. Windows' High Performance scheme is only a fallback if the download also fails.

`SetTimerResolution.exe` is downloaded from the `tools` folder in this repository. The original tool and its GPL-3.0 license are credited in `tools\SetTimerResolution-SOURCE.txt`.

### Edge WebView2

When you choose **Apply LowLatency/RAMTweaks**, the app asks whether to disable Microsoft Edge WebView2. Disabling it frees the RAM that WebView2 would otherwise use, but it can break Xbox and Minecraft sign-in, the Xbox app, and other apps that rely on WebView2 until it is restored.

- **Restore previous settings** re-enables WebView2.
- **Repair Xbox/Minecraft Sign-In** restores or reinstalls WebView2 and re-registers the Xbox packages.

### Text Input + Search UI

**Text Input + Search UI** turns off the Text Input Management Service and renames `TextInputHost.exe` and `SearchHost.exe`. This typically saves 150-200 MB of RAM, mostly from `SearchHost.exe`. It breaks the taskbar search box, IMEs, the touch keyboard, handwriting, emoji input, and some text input features. Start-menu search still works.

**Apply LowLatency/RAMTweaks** asks about this alongside Edge WebView2. **Restore previous settings** also restores it. To turn it back on directly, use **Text Input + Search UI** in the menu. If the taskbar search box still does not work, use **Repair Windows Search**.

### Background RAM Tweaks

**Background RAM Tweaks** is one yes/no toggle for optional background services. It targets Windows Search (`WSearch`), Connected Devices (`CDPSvc` / `CDPUserSvc*`), Push Notifications (`WpnService` / `WpnUserService*`), Clipboard History (`cbdhsvc*`), Now Playing (`NPSMSvc*`), Diagnostics & Telemetry (`DiagTrack`, `DPS`, `WdiSystemHost`, `WerSvc`, `PcaSvc`), Link Tracking (`TrkWks`), Windows Backup (`SDRSVC`), and a few small support services. Realistic savings are typically 65–120 MB, depending on which services were running.

The confirmation lists what each service breaks: search indexing and Start/File Explorer search, Phone Link and nearby sharing, toast notifications, Win+V history, media controls, troubleshooters/feedback/error reports, compatibility prompts, link tracking between files and shortcuts, and scheduled backups. Xbox, Bluetooth, Dolby, printing, Defender, firewall, Security Center, and Windows Update are not touched.

Before changing anything, the app saves each service's real startup type, delayed-autostart flag, and whether it was running. It skips missing and already-disabled services, and leaves standalone idle Manual services alone. Turning the toggle off restores the exact saved startup types and starts the services that were running before. **Apply LowLatency/RAMTweaks** asks whether to include this toggle; **Restore previous settings** also turns Background RAM Tweaks off and restores the saved service startup types. You can still use the menu item directly to turn it back on.

### Safe consumer/telemetry debloat

**Apply LowLatency/RAMTweaks** can also apply a conservative consumer/telemetry debloat. It turns off ads and suggested content, lock-screen Spotlight suggestions, Widgets/News, Copilot, search highlights, the advertising ID, tailored experiences, and telemetry/feedback scheduled tasks. It typically saves 20-50 MB.

The registry/task debloat itself does **not** remove apps, Defender, firewall, Security Center, Windows Update, Xbox, printing, Bluetooth, Wi-Fi, or drivers. Restore puts back the exact previous registry values and re-enables scheduled tasks that were originally enabled.

Apply also asks separately whether to remove the optional consumer apps from the debloated build: Weather, News, Photos, Calculator, Camera, Clock, Mail/Calendar, Paint, Snipping Tool, Sound Recorder, Media Player, Solitaire, Office Hub, Clipchamp, Teams (consumer), Skype, Maps, People, Feedback Hub, Get Help, Tips, 3D Viewer, Print 3D, Mixed Reality, OneNote, To Do, Phone Link, and Copilot. It keeps Store, Notepad, Xbox, Minecraft, WSL, Hyper-V, hardware control panels, and drivers. **Restore cannot reinstall removed apps**; use the Store if you want them back. This cleanup mainly removes Start menu clutter and may save a small amount of background RAM.

### GPU Control Panel Service

The **GPU Control Panel Service** item appears only when a supported service exists. It detects NVIDIA first (`NVDisplay.ContainerLocalSystem`, then `NvContainerLocalSystem`), then AMD (`AMD External Events Utility`, then `AMD Crash Defender Service`), then Intel (`igfxCUIService` / `Intel(R) Graphics Command Center Service`).

Turning it off disables and stops the service. Games still render with the installed driver, but the vendor control panel, overlay/integration, hotkeys, and some display/color features may stop working. Estimated savings are up to ~120 MB on NVIDIA and ~20 MB on AMD/Intel. Turning it back on restores the saved startup type and starts the service. If it was already disabled before the app first touched it, or no saved state exists, turning it on sets the service to Automatic instead.

### Defender Core Service

The **Defender Core Service** item appears when `MDCoreSvc` or the Windows Defender folder exists. It is a separate, explicit toggle; **Apply LowLatency/RAMTweaks** and **Restore previous settings** do not change it.

Turning it OFF:

- Saves the current `MDCoreSvc` startup type and whether the service was running.
- Copies `C:\Program Files\Windows Defender` to `C:\ProgramData\CodyRainy\ExplorerGameMode\defender-core-backup` (about 47 MB).
- Sets `MDCoreSvc` to Disabled.
- Creates a one-time SYSTEM startup task that takes ownership of the folder and deletes it at the next restart.

`MpDefenderCoreService.exe` is a protected process. It can keep running and using about 20-25 MB until Windows restarts. The menu shows **OFF (restart to finish)** until the folder is gone.

Turning it ON cancels the removal task, restores the folder from the backup, restores the saved startup type and delayed-autostart flag, and starts the service.

**Warning:** this removes Windows Defender's program files. Windows Security and Defender status, scans, updates, and some Windows repair or servicing operations that expect the Defender folder may fail. It is not a supported Microsoft configuration. This toggle does not change Windows Update, firewall, or Security Center. The backup is kept so ON can restore it, but ON cannot rebuild a Defender installation that was already damaged or missing before the backup.

### Xbox/Minecraft sign-in repair

**Repair Xbox/Minecraft Sign-In** restores the services Xbox and the Microsoft Store need, including AppX deployment, Gaming Services, capability access, and install services. It restores or reinstalls Edge WebView2 and re-registers the Xbox, Gaming Services, Store, and Minecraft packages.

Some protected services cannot be changed while Windows is running. When that happens, the repair records the change and reports that a restart is required.

### Progress window

**Apply LowLatency/RAMTweaks**, **Restore previous settings**, **Repair Xbox/Minecraft Sign-In**, **Repair Windows Search**, **Background RAM Tweaks**, **GPU Control Panel Service**, and **Defender Core Service** show a small progress window with the current step and a percentage. Apply also shows the cumulative estimated RAM saved this run as each RAM-saving step completes. It closes automatically when the operation finishes and then shows the result.

### Steam RAM Tweaks

**Steam RAM Tweaks** combines the NoSteamWebHelper-Reloaded 1.3 mod with periodic working-set trimming for the Steam client.

- On startup, Explorer Game Mode checks the Steam folder and automatically downloads the unmodified mod files from this repository when they are missing or outdated.
- Installs `umpdc.dll` and `umpdc_system.dll` beside `steam.exe`. Restart Steam once to activate the mod.
- The mod parks `steamwebhelper.exe` at below-normal priority, Efficiency Mode, and very-low memory priority during games.
- While enabled, trims the working sets of `steam.exe` and every `steamwebhelper.exe` every 10 seconds.
- The tray item turns both parts on or off. Turning it on installs the files and starts trimming. Turning it off removes the files, stops trimming, closes Steam, and restarts it if it was running.
- Turning the tray item off also disables the automatic install until you turn it back on.
- Existing mismatched files are backed up as `*.explorergamemode.bak` before they are replaced.
- NoSteamWebHelper-Reloaded is distributed under GPL-3.0. Its license and source details are in `tools\steam\LICENSE` and `tools\steam\SOURCE.txt`.
- Activity is logged to `C:\ProgramData\CodyRainy\ExplorerGameMode\steam-tweaks.log`.

Working-set trimming can cause brief page faults or hitches when Steam reloads data. Turn **Steam RAM Tweaks** off if you notice stutter.

Before changing anything, the app saves the previous values under:

```text
HKCU\Software\CodyRainy\ExplorerGameMode\LatencyBackup
C:\ProgramData\CodyRainy\ExplorerGameMode\extended-state.json
```

> [!NOTE]
> Timer resolution is not the same as input-to-display latency. It can help timer-sensitive games, frame limiters, emulators, and audio scheduling, but it will not reduce GPU render time or network ping. A 0.5 ms timer also increases timer interrupts, power use, and heat. Use it while gaming rather than all day.

> [!IMPORTANT]
> **Apply LowLatency/RAMTweaks**, **Restore previous settings**, **Repair Xbox/Minecraft Sign-In**, **Repair Windows Search**, and **Text Input + Search UI** need administrator permission. Windows shows a UAC prompt. The normal game-mode hotkeys do not require administrator rights.

## Emergency recovery

If Explorer does not return, do any of the following:

- Press **Ctrl+Alt+E**.
- Run **`Restore Explorer.cmd`** from the app folder.
- Open Task Manager with **Ctrl+Shift+Esc**, choose **Run new task**, and start `explorer.exe`.

## Build

Requirements:

- Windows 10 or Windows 11
- Stable Rust with the MSVC toolchain

Build from the repository root:

```bat
cargo build --release --locked
```

The executable is written to:

```text
target\release\ExplorerGameMode.exe
```

Or run:

```bat
Build.cmd
```

which copies the executable to `bin\ExplorerGameMode.exe`.

## GitHub Actions

The workflow in `.github/workflows/build.yml`:

1. Checks out the repository.
2. Installs stable Rust.
3. Runs `cargo build --release --locked`.
4. Verifies that `ExplorerGameMode.exe` was created.
5. Uploads the executable as a build artifact.
6. Publishes a GitHub Release when a tag beginning with `v` is pushed.

Create a release by pushing a version tag:

```bat
git tag -a v1.1.2 -m "Explorer Game Mode v1.1.2"
git push origin v1.1.2
```

## Repository contents

| File | Purpose |
|---|---|
| `src/main.rs` | Native Rust application, tray menu, game mode, and latency tweaker |
| `src/extended_profile.ps1` | Embedded PowerShell helper for Apply, Restore, WebView2, Text Input/Search UI, Xbox repair, Windows Search repair, and the power plan |
| `Cargo.toml` / `Cargo.lock` | Rust package and reproducible dependencies |
| `build.rs` | Embeds the icon and version resource at link time |
| `game_mode_icon.ico` | Application icon |
| `app.rc` | Windows icon and version resource definition |
| `game_mode_icon.res` | Precompiled icon and version resource used by the build |
| `Build.cmd` | Local Windows build helper |
| `Restore Explorer.cmd` | Emergency Explorer recovery |
| `.github/workflows/build.yml` | GitHub Actions build and release workflow |
| `RELEASE_NOTES.md` | Release body used by the GitHub Actions release step |
| `assets/icon.png` | README image |
| `tools/steam` | NoSteamWebHelper-Reloaded 1.3 DLLs used by Steam RAM Tweaks, license, and source details |

## Notes

Tested on 64-bit Windows 11. Use game mode only if you are comfortable temporarily losing the Windows desktop shell.

The Lower Latency and Extra RAM Tweaks and Steam RAM Tweaks are optional. The game-mode hotkeys work without changing any latency settings or installing the Steam mod.
