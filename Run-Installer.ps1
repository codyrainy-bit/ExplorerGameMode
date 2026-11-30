# Configuration
$RepoOwner = "codyrainy-bit"
$RepoName = "ExplorerGameMode"
$TagName = "1.0" # Matches your release tag
$FileName = "StartAllBack_3.9.23_Setup.exe"

# URLs
$DownloadUrl = "https://github.com/$RepoOwner/$RepoName/releases/download/$TagName/$FileName"

# Create a temporary folder for the download
$TempDir = Join-Path $env:TEMP "StartAllBack_Patch_$([guid]::NewGuid().ToString().Substring(0,8))"
New-Item -ItemType Directory -Force -Path $TempDir | Out-Null

Write-Host "Downloading latest patched installer..." -ForegroundColor Cyan

try {
    # Download the file
    Invoke-WebRequest -Uri $DownloadUrl -OutFile (Join-Path $TempDir $FileName) -UseBasicParsing

    Write-Host "Download complete. Running installer..." -ForegroundColor Green

    # Run the installer and wait for it to finish
    $Process = Start-Process -FilePath (Join-Path $TempDir $FileName) -Wait -PassThru

    # Clean up the temp folder after installation
    Remove-Item -Recurse -Force $TempDir

    if ($Process.ExitCode -eq 0) {
        Write-Host "Installation completed successfully. Restarting File Explorer..." -ForegroundColor Green
        Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 1
        # This script runs elevated. Launch Explorer with a normal-user token so
        # StartAllBack loads into the interactive shell instead of an elevated one.
        $runas = Join-Path $env:SystemRoot 'System32\runas.exe'
        Start-Process -FilePath $runas -ArgumentList '/trustlevel:0x20000', 'C:\Windows\explorer.exe' -WindowStyle Hidden -Wait
        Start-Sleep -Seconds 2
        if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) {
            Start-Process -FilePath (Join-Path $env:WINDIR 'explorer.exe')
        }
        Write-Host "File Explorer restarted." -ForegroundColor Green
    } else {
        Write-Host "Installation failed with exit code: $($Process.ExitCode)" -ForegroundColor Red
    }
} catch {
    Write-Error "Failed to download or run installer: $_"
    # Cleanup on error
    if (Test-Path $TempDir) { Remove-Item -Recurse -Force $TempDir }
}