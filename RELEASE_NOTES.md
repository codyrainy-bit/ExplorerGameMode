# Explorer Game Mode v1.1.0

This update moves the tools to the Explorer Game Mode folder and keeps timer-resolution startup and the low-latency power plan available directly from the app.

## Tool folder

- The app and batch now use `C:\Explorer Game Mode Tools` for the timer tool and power plan.
- The timer startup entry points to the new folder automatically.

## Highlights

- **CodyRainy LowLatency Power Plan** is now included and can be turned on or off from the tray menu.
- **Timer at startup** toggle runs `SetTimerResolution.exe` at **0.504 ms** every time you sign in.
- The timer tool now downloads automatically from the CodyRainy GitHub repository if it is missing.
- Expanded Lower Latency and Extra RAM profile with reversible registry, service, process, and device tweaks.
- Automatic backup and restore for every change.

## Timer resolution at startup

The tray menu now has a **Timer at startup: ON/OFF** item.

- **ON** installs `SetTimerResolution.exe` to `C:\Explorer Game Mode Tools\Timer Resolution`, adds it to the Windows startup entry, and starts it immediately at **0.504 ms**.
- **OFF** removes the startup entry and stops the timer tool.
- If the tool is not present, the app downloads it from this repository automatically.
- The existing **Enable 0.5 ms timer** and **Disable 0.5 ms timer** items still control the timer for the current session.

## Steam WebHelper mod

- Adds **Steam WebHelper mod: ON/OFF** to the Lower Latency and Extra RAM Tweaks menu.
- On startup, the app checks the Steam folder and automatically downloads the unmodified NoSteamWebHelper-Reloaded 1.3 files from this repository when they are missing or outdated.
- Installs `umpdc.dll` and `umpdc_system.dll` beside `steam.exe`. Restart Steam once to activate the mod.
- The mod parks `steamwebhelper.exe` at below-normal priority, Efficiency Mode, very-low memory priority, and trims its working set during games.
- Turning the tray item off disables the automatic install and removes both files. Steam is closed and restarted automatically when needed.
- Existing mismatched files are backed up as `*.explorergamemode.bak`.
- NoSteamWebHelper-Reloaded is GPL-3.0; license and source details are in `tools\steam`.

## Epic Games Launcher cleanup

- New **Close Epic Games Launcher** tray item closes `EpicGamesLauncher.exe`, `EpicOnlineServicesUserHelper.exe`, and `FortniteBootstrapper.exe`.
- Frees the launcher's RAM after Fortnite or another Epic game is already running.
- The game itself is not closed.

## CodyRainy LowLatency Power Plan

- The app imports and activates the **CodyRainy LowLatency Power Plan** from the `powerplans` folder.
- If the plan file is missing, it downloads the plan from the CodyRainy GitHub repository and imports it.
- The tray submenu lets you turn the plan on or restore the previously active plan.
- Windows High Performance is used only as a fallback if the plan cannot be downloaded.

## Lower Latency and Extra RAM profile

The recommended profile includes:

- `Win32PrioritySeparation` = 42
- `NetworkThrottlingIndex` disabled
- `SystemResponsiveness` = 10
- Games MMCSS task priority 6, `High` scheduling category, and `High` SFIO
- `GlobalTimerResolutionRequests` = 1
- BCD clock settings: `useplatformtick no`, `disabledynamictick yes`, and `useplatformclock` removed
- Tuned Windows process priorities
- `SvcHostSplitThresholdInKB` set to `0xFFFFFFFF` to disable svchost service splitting (requires a restart)
- Selected Device Manager devices disabled for lower DPC latency
- DPC Checker startup entry when `dpclat.exe` is present
- Visual C++ 2015-2022 redistributable installed when missing

## Reliability and restore

- Every registry value, service setting, process priority, device state, and power plan change is recorded before it is applied.
- **Restore previous settings** puts the saved values back.
- The batch and the app use the same paths and settings, so either can be used.
- The batch no longer requires the timer tool to be pre-installed; it downloads the tool from GitHub when needed.

## Notes

- Administrator approval is required for system-level tweaks, the timer startup entry, and installing the Steam mod into the default Program Files Steam folder.
- `GlobalTimerResolutionRequests` requires a restart to take effect.
- The timer tool is distributed under GPL-3.0; source and license details are in `tools\SetTimerResolution-SOURCE.txt`.
- NoSteamWebHelper-Reloaded is distributed under GPL-3.0; source and license details are in `tools\steam\LICENSE` and `tools\steam\SOURCE.txt`.
- A Steam update may replace the mod files. Explorer Game Mode checks again on its next startup.
