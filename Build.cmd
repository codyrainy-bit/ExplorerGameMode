@echo off
setlocal
cargo build --release
if errorlevel 1 (
    echo Build failed.
    pause
    exit /b 1
)
if not exist "bin" mkdir "bin"
copy /Y "target\release\ExplorerGameMode.exe" "bin\ExplorerGameMode.exe" >nul
echo Built native Rust bin\ExplorerGameMode.exe successfully.
