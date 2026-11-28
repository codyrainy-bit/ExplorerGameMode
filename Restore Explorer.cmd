@echo off
rem Emergency recovery: stop the guard, then restart the Windows shell if needed.
taskkill /IM ExplorerGameMode.exe /F >nul 2>&1
tasklist /FI "IMAGENAME eq explorer.exe" | find /I "explorer.exe" >nul || start "" explorer.exe
