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
6. **Right-click the tray icon** to open the **Lower Latency and Extra RAM Tweaks** menu.

Double-clicking the tray icon also toggles game mode.

## Lower Latency and Extra RAM Tweaks

Right-click the tray icon and open **Lower Latency and Extra RAM Tweaks**:

| Option | What it does | Administrator |
|---|---|---|
| **Enable 0.5 ms timer** | Requests Windows' finest timer resolution (0.5 ms) while Explorer Game Mode is running. | No |
| **Disable 0.5 ms timer** | Releases the app's timer request. | No |
| **Timer at startup** | Downloads `SetTimerResolution.exe` from the CodyRainy GitHub repository when missing, then adds or removes its startup entry at 0.504 ms. | Yes |
| **Steam WebHelper mod** | Automatically installs NoSteamWebHelper-Reloaded 1.3 beside `steam.exe` so Steam WebHelper is parked at low priority during games. Click to install or remove it manually. | Yes for the default Steam folder |
| **Apply LowLatencyTweaks** | Applies the reversible latency profile, process priorities, svchost service-splitting setting, device tweaks, and power plan. | Yes |
| **Close Epic Games Launcher** | Closes `EpicGamesLauncher.exe`, `EpicOnlineServicesUserHelper.exe`, and `FortniteBootstrapper.exe` to free RAM after a game is running. | No |
| **Restore previous settings** | Restores every value saved before the first apply. | Yes |
| **CodyRainy power plan → Turn on LowLatency Powerplan** | Imports the `.pow` from the `powerplans` folder (or the tools folder) and activates it as CodyRainy LowLatency Power Plan. | Yes |
| **CodyRainy power plan → Turn off** | Restores the plan that was active before the toggle. | Yes |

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

### Steam WebHelper mod

The **Steam WebHelper mod** is enabled by default. On startup, Explorer Game Mode checks the Steam folder and, when the two mod files are missing or outdated, downloads the unmodified NoSteamWebHelper-Reloaded 1.3 files from this repository and installs them beside `steam.exe`.

- Installs `umpdc.dll` and `umpdc_system.dll` into the Steam folder.
- If Steam is running, restart Steam once to activate the mod.
- The tray item installs or removes the files manually. Removing them closes Steam first and restarts it afterward.
- Turning the tray item off also disables the automatic install until you turn it back on.
- Existing mismatched files are backed up as `*.explorergamemode.bak` before they are replaced.
- NoSteamWebHelper-Reloaded is distributed under GPL-3.0. Its license and source details are in `tools\steam\LICENSE` and `tools\steam\SOURCE.txt`.

Before changing anything, the app saves the previous values under:

```text
HKCU\Software\CodyRainy\ExplorerGameMode\LatencyBackup
C:\ProgramData\CodyRainy\ExplorerGameMode\extended-state.json
```

> [!NOTE]
> Timer resolution is not the same as input-to-display latency. It can help timer-sensitive games, frame limiters, emulators, and audio scheduling, but it will not reduce GPU render time or network ping. A 0.5 ms timer also increases timer interrupts, power use, and heat. Use it while gaming rather than all day.

> [!IMPORTANT]
> **Apply LowLatencyTweaks** and **Restore previous settings** need administrator permission. Windows shows a UAC prompt. The normal game-mode hotkeys do not require administrator rights.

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
git tag -a v1.1.0 -m "Explorer Game Mode v1.1.0"
git push origin v1.1.0
```

## Repository contents

| File | Purpose |
|---|---|
| `src/main.rs` | Native Rust application, tray menu, game mode, and latency tweaker |
| `Cargo.toml` / `Cargo.lock` | Rust package and reproducible dependencies |
| `build.rs` | Embeds the icon and version resource at link time |
| `game_mode_icon.ico` | Application icon |
| `app.rc` | Windows icon and version resource definition |
| `game_mode_icon.res` | Precompiled icon and version resource used by the build |
| `Build.cmd` | Local Windows build helper |
| `Restore Explorer.cmd` | Emergency Explorer recovery |
| `.github/workflows/build.yml` | GitHub Actions build and release workflow |
| `assets/icon.png` | README image |
| `tools/steam` | NoSteamWebHelper-Reloaded 1.3 files, license, and source details |

## Notes

Tested on 64-bit Windows 11. Use game mode only if you are comfortable temporarily losing the Windows desktop shell.

The Lower Latency and Extra RAM Tweaks and the Steam WebHelper mod are optional. The game-mode hotkeys work without changing any latency settings or installing the Steam mod.
