# Explorer Game Mode v1.1.1

This update adds an optional Edge WebView2 removal step for extra RAM savings, a one-click Xbox/Minecraft sign-in repair, and a progress window for the long-running tweak operations. It also adds a cleanup option for the Xbox background helper.

## Lower Latency and Extra RAM Tweaks

- **Apply LowLatency/RAMTweaks** now asks whether to disable Microsoft Edge WebView2. This is recommended for maximum RAM savings, but it can break Xbox and Minecraft sign-in, the Xbox app, and other WebView2-based apps until it is restored.
- **Restore previous settings** re-enables Edge WebView2 along with the rest of the saved profile.
- **Repair Xbox/Minecraft Sign-In** restores the services Xbox and the Microsoft Store need, restores or reinstalls Edge WebView2, and re-registers the Xbox, Gaming Services, Store, and Minecraft packages.
- Protected services that cannot be changed while Windows is running are recorded and reported as requiring a restart.

## Progress window

**Apply LowLatency/RAMTweaks**, **Restore previous settings**, and **Repair Xbox/Minecraft Sign-In** now show a small progress window with the current step and a percentage. It closes automatically and then shows the result.

## Xbox background helper

- New **Close Xbox Background Helper** toggle under **Lower Latency and Extra RAM Tweaks**.
- Closes `XboxPcAppFT.exe` about 20 seconds after the Xbox app and its tray icon have fully exited.
- The Xbox tray icon is left alone while Xbox is running. The helper is required by the tray, so removing it while Xbox is open would crash the app.

## Notes

- Apply, Restore, and Repair require administrator rights.
- A restart may be required after repairing protected Xbox services.
- The normal game-mode hotkeys do not require administrator rights.
