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
| **Apply LowLatency/RAMTweaks** | Applies the reversible latency profile, process priorities, svchost service-splitting setting, device tweaks, and power plan. Asks whether to disable Edge WebView2 and whether to disable the Text Input Service plus taskbar search UI for extra RAM. After a successful apply, it also runs `Run-Installer.ps1` from the app folder or project root, with the PowerShell window hidden and its messages shown in the app status window. The script installs **StartAllBack**, a faster, cleaner taskbar with the classic Windows look that is lighter than the Windows 11 taskbar and uses less RAM. A successful StartAllBack installation restarts File Explorer. | Yes |
| **Restore previous settings** | Restores every value saved before the first apply, including Edge WebView2 and the Text Input Service plus taskbar search UI. | Yes |
| **Repair Xbox/Minecraft Sign-In** | Re-enables the Xbox and Store services, restores or reinstalls Edge WebView2, and re-registers the Xbox, Gaming Services, Store, and Minecraft packages. A restart may be required. | Yes |
| **Repair Windows Search** | Restores the taskbar Search UI, enables and starts the Windows Search service, resets a damaged search index, restarts the Search processes, and reloads the taskbar. | Yes |
| **Close Xbox Background Helper** | Closes `XboxPcAppFT.exe` after the Xbox app and its tray icon have fully exited. The tray icon is left alone while Xbox is running. | No |
| **Text Input + Search UI** | Toggles the Text Input Management Service and the taskbar Search UI by renaming `TextInputHost.exe` and `SearchHost.exe`. Turning it off saves RAM, typically 150-200 MB, but breaks the taskbar search box, IMEs, the touch keyboard, handwriting, emoji input, and some text input features. Start-menu search still works. | Yes |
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

### Xbox/Minecraft sign-in repair

**Repair Xbox/Minecraft Sign-In** restores the services Xbox and the Microsoft Store need, including AppX deployment, Gaming Services, capability access, and install services. It restores or reinstalls Edge WebView2 and re-registers the Xbox, Gaming Services, Store, and Minecraft packages.

Some protected services cannot be changed while Windows is running. When that happens, the repair records the change and reports that a restart is required.

### Progress window

**Apply LowLatency/RAMTweaks**, **Restore previous settings**, **Repair Xbox/Minecraft Sign-In**, and **Repair Windows Search** show a small progress window with the current step and a percentage. It closes automatically when the operation finishes and then shows the result.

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
