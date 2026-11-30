# Explorer Game Mode v1.2.0

This update adds two one-click RAM toggles, folds the safe parts of a Windows debloat into Apply, and adds a separate Defender Core Service toggle.

## Background RAM Tweaks

- New single toggle disables optional background services: Windows Search, Connected Devices, Push Notifications, Clipboard History, Now Playing, Diagnostics, Link Tracking, and Windows Backup.
- Saves typically 65-120 MB, depending on which services were running.
- The confirmation lists what each service breaks, including search indexing, notifications, Win+V history, media controls, troubleshooters, compatibility prompts, link tracking, and scheduled backups.
- Before changing anything, the app saves each service's real startup type, delayed-autostart flag, and whether it was running. Missing and already-disabled services are skipped; standalone idle Manual services are left alone.
- Turning it off restores the exact saved startup types and starts the services that were running before.
- Xbox, Bluetooth, Dolby, printing, Defender, firewall, Security Center, and Windows Update are not touched.

## GPU Control Panel Service

- New toggle disables the detected GPU vendor's control-panel service: NVIDIA `NVDisplay.ContainerLocalSystem` (`NVDisplay.Container.exe`) / `NvContainerLocalSystem` (`nvcontainer.exe`), AMD External Events Utility, or Intel Graphics Command Center.
- The item only appears when a supported service is detected.
- The warning names the vendor and service and explains that the control panel, overlay/integration, hotkeys, and some display/color features may stop working while games still render.
- Estimated savings: up to ~120 MB on NVIDIA and ~20 MB on AMD/Intel.
- Turning it back on restores the saved startup type and starts the service. If it was already disabled before the app first touched it, or no saved state exists, turning it on sets the service to Automatic instead.

## Apply LowLatency/RAMTweaks

- Apply now asks whether to disable optional background services, with the same breakage list and 65-120 MB estimate as the standalone toggle.
- Apply now asks whether to apply a safe consumer/telemetry debloat: ads and suggested content, lock-screen Spotlight suggestions, Widgets/News, Copilot, search highlights, the advertising ID, tailored experiences, and telemetry/feedback scheduled tasks. It typically saves 20-50 MB.
- The progress window shows cumulative estimated RAM saved this run after each RAM-saving step.
- Restore puts back the exact previous registry values and re-enables scheduled tasks that were originally enabled. Background RAM restore still restores exact service startup types and starts services that were running.
- Apply can optionally remove the consumer apps from the debloated build: Weather, News, Photos, Calculator, Camera, Clock, Mail/Calendar, Paint, Snipping Tool, Sound Recorder, Media Player, Solitaire, Office Hub, Clipchamp, Teams (consumer), Skype, Maps, People, Feedback Hub, Get Help, Tips, 3D Viewer, Print 3D, Mixed Reality, OneNote, To Do, Phone Link, and Copilot. It keeps Store, Notepad, Xbox, Minecraft, WSL, Hyper-V, hardware control panels, and drivers.
- **Restore cannot reinstall removed apps.** Use the Store if you want them back.
- The registry/task debloat does **not** remove Defender, firewall, Security Center, Windows Update, Xbox, printing, Bluetooth, Wi-Fi, or drivers.

## Windows Security/RAMTweaks (optional, high risk)

- New toggle disables Windows Defender features, SmartScreen, Windows Firewall, telemetry, Exploit Guard, and Windows Security Center.
- Tamper Protection must already be off in Windows Security; the app does not bypass it.
- Current registry values are backed up, and OFF restores them. It **cannot** rebuild a missing Defender payload or repair a damaged Defender installation.
- This reduces system protection. It is not recommended for daily use and has not been live-tested on this PC.

## Defender Core Service (separate, high risk)

- OFF disables `MDCoreSvc` (`Microsoft Defender Core Service`), backs up `C:\Program Files\Windows Defender` to `C:\ProgramData\CodyRainy\ExplorerGameMode\defender-core-backup`, and schedules the folder for deletion at the next restart.
- A one-time SYSTEM startup task removes the folder after the protected `MpDefenderCoreService.exe` process has stopped.
- `MpDefenderCoreService.exe` is a protected process. It can keep using about 20-25 MB until Windows restarts.
- ON cancels the removal task, restores the folder from the backup, restores the saved startup type and delayed-autostart flag, and starts the service.
- The confirmation and result explain that this removes Windows Defender program files and can break Windows Security, Defender scans/updates, and some Windows repair or servicing operations. It is not a supported Microsoft configuration.
- This toggle does not change Windows Update, firewall, or Security Center. The backup is kept so ON can restore the folder; ON cannot rebuild a Defender installation that was already damaged or missing before the backup.
- The service disable is the RAM-saving part. Folder removal is best-effort: if Windows denies access to the protected folder, the service remains disabled and the folder is left in place.
- ON can also fail if Windows protects the `MDCoreSvc` registry key. The app reports the error and leaves the service disabled.
- The toggle is separate from Apply and Restore.

## Fixes

- Text Input RAM savings are counted only when the service is actually disabled; if the search/text host files cannot be renamed, the estimate is reduced instead of claiming the full amount.
- **Text Input + Search UI: ON/OFF** now updates the extended backup, so Apply and Restore know the real state even when the standalone toggle was used.
- Restore can repair a standalone Text Input or Background RAM toggle without requiring a full Apply.
- Safe debloat and consumer-app cleanup do not add their RAM estimate when the run was only partially successful.
- A successful Visual C++ install is now recorded, so Apply does not try to reinstall it every time.
- Background RAM restore progress no longer jumps backward during **Restore previous settings**.
- Windows Security/RAMTweaks now uses valid Defender preference parameters and skips those calls when Defender is not installed. A failed first run keeps its original security backup instead of overwriting it on retry.

## Notes

- All Apply choices remain optional and list what they break.
- Both standalone RAM toggles require administrator rights and show progress in the app's progress window.
- A restart may be required for service changes.
- In this release, **Apply LowLatency/RAMTweaks** leaves the GPU and Defender Core toggles alone. **Restore previous settings** turns Background RAM Tweaks off and restores the saved service startup types; use the menu items for GPU and Defender Core.
