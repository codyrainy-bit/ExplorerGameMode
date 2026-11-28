<p align="center">
  <img src="assets/icon.png" width="256" alt="Explorer Game Mode controller icon">
</p>

# Explorer Game Mode

**with DPC Latency Tweaker**

A small native Windows utility that lets you stop Windows Explorer manually while gaming, restore it instantly, and tune Windows timer latency from the system tray.

Created by [codyrainy](https://github.com/codyrainy-bit).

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
6. **Right-click the tray icon** to open the **DPC Latency Tweaker** menu.

Double-clicking the tray icon also toggles game mode.

## DPC Latency Tweaker

Right-click the tray icon and open **DPC Latency Tweaker**:

| Option | What it does | Administrator |
|---|---|---|
| **Enable 0.5 ms timer** | Requests Windows' finest timer resolution (0.5 ms) while Explorer Game Mode is running. | No |
| **Disable 0.5 ms timer** | Releases the app's timer request. | No |
| **Apply recommended tweaks** | Applies a small, reversible latency profile. | Yes |
| **Restore previous settings** | Restores the values saved before the first apply. | Yes |

The recommended profile changes:

- `Win32PrioritySeparation` = 40
- `NetworkThrottlingIndex` = disabled (`0xFFFFFFFF`)
- `SystemResponsiveness` = 10
- Games MMCSS task: priority 6, scheduling category `High`, SFIO `High`
- `GlobalTimerResolutionRequests` = 1 (requires a restart to take effect)

Before changing anything, the app saves the previous values under:

```text
HKCU\Software\codyrainy\ExplorerGameMode\LatencyBackup
```

> [!NOTE]
> Timer resolution is not the same as input-to-display latency. It can help timer-sensitive games, frame limiters, emulators, and audio scheduling, but it will not reduce GPU render time or network ping. A 0.5 ms timer also increases timer interrupts, power use, and heat. Use it while gaming rather than all day.

> [!IMPORTANT]
> **Apply recommended tweaks** and **Restore previous settings** need administrator permission. Windows shows a UAC prompt. The normal game-mode hotkeys do not require administrator rights.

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

## Notes

Tested on 64-bit Windows 11. Use game mode only if you are comfortable temporarily losing the Windows desktop shell.

The DPC Latency Tweaker is optional. The game-mode hotkeys work without changing any latency settings.
