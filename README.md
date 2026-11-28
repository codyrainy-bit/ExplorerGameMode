<p align="center">
  <img src="assets/icon.png" width="128" alt="Explorer Game Mode controller icon">
</p>

# Explorer Game Mode

A small native Windows utility that lets you stop Windows Explorer manually while gaming and restore it instantly when you are finished.

The app is written in **Rust** using direct Win32 APIs. It does not require .NET, installation, or administrator rights.

> [!WARNING]
> While game mode is enabled, the desktop, taskbar, system tray, File Explorer shell, and related Windows shell features are unavailable. Some launchers, overlays, Alt+Tab behavior, and shell-dependent features may behave differently.

## Download

Download **`ExplorerGameMode.exe`** from the [latest release](../../releases/latest).

The executable is compiled automatically on **GitHub Actions** using `windows-latest` and stable Rust. It is not necessary to install Rust just to run the app.

## Usage

1. Run `ExplorerGameMode.exe`.
2. Look for the game-controller icon in the system tray or its hidden-icons overflow.
3. Press **Ctrl+Alt+G** to enable game mode.
   - Windows Explorer is stopped.
   - The app keeps Explorer stopped until you disable game mode.
4. Press **Ctrl+Alt+G** again to restore Explorer.
5. Press **Ctrl+Alt+E** at any time to leave game mode and restore Explorer immediately.

You can also double-click the tray icon to toggle game mode or use its right-click menu. Exiting the app, signing out, or shutting down restores Explorer.

### Important behavior

- Game detection is **manual**. The app does not inspect or detect running games.
- The tray icon disappears while Explorer is stopped, but the global hotkeys continue working.
- The icon is embedded in the executable; no separate `.ico` file is required.
- Only `explorer.exe` is stopped. Games and other applications are not closed.
- The app restores Explorer when it exits normally or encounters an unexpected error.

## Emergency recovery

If the hotkeys do not work:

1. Press **Ctrl+Shift+Esc** to open Task Manager.
2. Select **File → Run new task**.
3. Enter `explorer.exe` and press **Enter**.

Alternatively, run **`Restore Explorer.cmd`** from this repository. It stops the game-mode app and restarts Explorer if needed.

## Memory usage

The native Rust version has been measured at approximately:

- **9–10 MB working set**
- **2–3 MB private memory**

Usage varies by Windows version and system state. Any net memory saving also depends on how much RAM Explorer is using before game mode is enabled.

## Build on Windows

### Prerequisites

- 64-bit Windows
- [Rust and Cargo](https://rustup.rs/) installed through `rustup`

### Build

```powershell
cargo build --release --locked
```

The compiled executable is created at:

```text
target\release\ExplorerGameMode.exe
```

You can also run `Build.cmd`, which builds the app and copies the executable to `bin\ExplorerGameMode.exe`.

### Application icon

`game_mode_icon.ico` is embedded into the executable as a Win32 resource. The repository includes the precompiled `game_mode_icon.res` file, and `build.rs` links it automatically.

If you replace the icon, update `app.rc` if necessary and regenerate the resource with the Windows SDK Resource Compiler:

```powershell
rc.exe /nologo /fo game_mode_icon.res app.rc
```

## GitHub Actions builds

The workflow in `.github/workflows/build.yml`:

- Runs on `windows-latest`
- Installs stable Rust
- Builds with `cargo build --release --locked`
- Verifies the executable exists
- Uploads `ExplorerGameMode.exe` as a build artifact
- Creates a GitHub Release with the executable when a version tag such as `v1.0.0` is pushed

You can also start a build manually from the repository's **Actions** tab. Manual builds provide an artifact but do not create a release.

## Repository contents

| File | Purpose |
|---|---|
| `src/main.rs` | Native Rust application and Win32 behavior |
| `Cargo.toml` / `Cargo.lock` | Rust package and reproducible dependencies |
| `build.rs` | Embeds the icon resource at link time |
| `game_mode_icon.ico` | Original application icon |
| `app.rc` | Windows resource definition |
| `game_mode_icon.res` | Precompiled icon resource used by the build |
| `Build.cmd` | Local Windows build helper |
| `Restore Explorer.cmd` | Emergency Explorer recovery |
| `.github/workflows/build.yml` | GitHub Actions build and release workflow |

## Notes

Tested on 64-bit Windows 11. Use game mode only if you are comfortable temporarily losing the Windows desktop shell.
