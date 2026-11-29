# Explorer Game Mode v1.1.2

This update makes **Apply LowLatency/RAMTweaks** install StartAllBack automatically, adds optional Text Input/Search UI RAM savings with a one-click search repair, and keeps installer output hidden in the app's status window.

## StartAllBack taskbar

- **Apply LowLatency/RAMTweaks** now installs StartAllBack after the tweaks succeed.
- StartAllBack is a faster, cleaner taskbar with the classic Windows look. It is lighter than the Windows 11 taskbar, so it uses less RAM and keeps the desktop feeling snappy.
- The patched installer is downloaded and run with a hidden PowerShell window; progress appears in the app's status window.
- A successful install restarts File Explorer automatically.
- The old official StartAllBack menu item was removed. The Apply flow is now the single place that installs it.

## Text Input + Search UI

- New **Text Input + Search UI** toggle disables the Text Input Management Service and renames `TextInputHost.exe` and `SearchHost.exe` to save RAM, typically 150-200 MB.
- This breaks the taskbar search box, IMEs, the touch keyboard, handwriting, emoji input, and some text input features. Start-menu search still works.
- Apply now asks whether to disable it alongside Edge WebView2.
- **Restore previous settings** brings it back, and the toggle can be turned on directly from the menu.
- New **Repair Windows Search** restores the Search UI, enables and starts the Windows Search service, resets a damaged search index, restarts the Search processes, and reloads the taskbar.

## Hover hints

- The Apply hint now explains the StartAllBack install and its benefits.
- New hints describe **Text Input + Search UI** and **Repair Windows Search**.

## Notes

- Apply, Restore, Repair, and the new toggles require administrator rights.
- A restart may be required for some changes.
- The normal game-mode hotkeys do not require administrator rights.
