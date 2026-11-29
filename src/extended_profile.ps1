param(
    [ValidateSet('Apply', 'Restore', 'PowerOn', 'PowerOff', 'RepairXbox', 'RepairSearch', 'TextInputOn', 'TextInputOff', 'InstallStartAllBack')]
    [string]$Mode = 'Apply',
    [string]$AppDir = '',
    [switch]$RemoveWebView2,
    [switch]$DisableTextInput
)

$ErrorActionPreference = 'Continue'
$root = Join-Path $env:ProgramData 'CodyRainy\ExplorerGameMode'
$statePath = Join-Path $root 'extended-state.json'
$powerStatePath = Join-Path $root 'power-state.json'
$logPath = Join-Path $root 'extended.log'
$progressPath = Join-Path $root 'operation-progress.txt'
New-Item -ItemType Directory -Force -Path $root | Out-Null

function Write-Log([string]$Message) {
    $line = '{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date), $Message
    Add-Content -LiteralPath $logPath -Value $line
}

function Write-ProgressStatus([int]$Percent, [string]$Message) {
    $line = '{0}|{1}' -f $Percent, $Message
    try {
        Set-Content -LiteralPath $progressPath -Value $line -Encoding ASCII -ErrorAction Stop
    } catch { }
    Write-Log ("PROGRESS {0}%: {1}" -f $Percent, $Message)
}

$script:Failures = New-Object System.Collections.Generic.List[string]
$script:RebootRequired = $false
function Add-Failure([string]$Message) {
    $script:Failures.Add($Message)
    Write-Log "ERROR: $Message"
}

function Ensure-WebView2State {
    if ($null -eq $script:state.WebView2) {
        if ($script:state -is [System.Collections.IDictionary]) {
            $script:state['WebView2'] = [ordered]@{ Disabled = $false; Renamed = @() }
        } else {
            $script:state | Add-Member -NotePropertyName WebView2 -NotePropertyValue ([ordered]@{ Disabled = $false; Renamed = @() }) -Force
        }
    }
    if ($null -eq $script:state.WebView2.Renamed) {
        if ($script:state.WebView2 -is [System.Collections.IDictionary]) {
            $script:state.WebView2['Renamed'] = @()
        } else {
            $script:state.WebView2 | Add-Member -NotePropertyName Renamed -NotePropertyValue @() -Force
        }
    }
}

function Ensure-TextInputState {
    if ($null -eq $script:state.TextInput) {
        if ($script:state -is [System.Collections.IDictionary]) {
            $script:state['TextInput'] = [ordered]@{ DisabledByProfile = $false }
        } else {
            $script:state | Add-Member -NotePropertyName TextInput -NotePropertyValue ([ordered]@{ DisabledByProfile = $false }) -Force
        }
    }
}

function Get-WebView2Roots {
    $roots = @()
    $system = 'C:\Program Files (x86)\Microsoft\EdgeWebView\Application'
    if (Test-Path -LiteralPath $system) {
        $roots += $system
    }
    if ($env:LOCALAPPDATA) {
        $user = Join-Path $env:LOCALAPPDATA 'Microsoft\EdgeWebView\Application'
        if (Test-Path -LiteralPath $user) {
            $roots += $user
        }
    }
    return $roots
}

function Disable-WebView2 {
    Ensure-WebView2State
    if ($script:state.WebView2.Disabled) {
        Write-Log 'Edge WebView2 is already disabled by this profile.'
        return
    }

    $roots = @(Get-WebView2Roots)
    if ($roots.Count -eq 0) {
        Write-Log 'Edge WebView2 runtime folder was not found; nothing to disable.'
        return
    }

    Get-Process -Name msedgewebview2 -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 500

    $renamed = New-Object System.Collections.Generic.List[object]
    foreach ($root in $roots) {
        $disabled = "$root.disabled"
        if (Test-Path -LiteralPath $disabled) {
            $disabled = "$root.disabled." + (Get-Date -Format 'yyyyMMddHHmmss')
        }
        try {
            Rename-Item -LiteralPath $root -NewName (Split-Path -Leaf $disabled) -ErrorAction Stop
            $renamed.Add([ordered]@{ Original = $root; Disabled = $disabled })
            Write-Log "Disabled Edge WebView2 runtime at $root."
        } catch {
            Add-Failure "Could not disable Edge WebView2 at ${root}: $($_.Exception.Message)"
        }
    }

    if ($renamed.Count -gt 0) {
        $script:state.WebView2.Renamed = $renamed.ToArray()
        $script:state.WebView2.Disabled = $true
    }
}

function Enable-WebView2 {
    Ensure-WebView2State
    $entries = @($script:state.WebView2.Renamed)
    if ($entries.Count -eq 0) {
        $script:state.WebView2.Disabled = $false
        $script:state.WebView2.Renamed = @()
        return
    }

    $stillDisabled = $false
    foreach ($entry in $entries) {
        $original = [string]$entry.Original
        $disabled = [string]$entry.Disabled
        if ((Test-Path -LiteralPath $disabled) -and -not (Test-Path -LiteralPath $original)) {
            try {
                Rename-Item -LiteralPath $disabled -NewName (Split-Path -Leaf $original) -ErrorAction Stop
                Write-Log "Re-enabled Edge WebView2 runtime at $original."
            } catch {
                $stillDisabled = $true
                Add-Failure "Could not re-enable Edge WebView2 at ${original}: $($_.Exception.Message)"
            }
        } elseif (Test-Path -LiteralPath $original) {
            Write-Log "Edge WebView2 is already enabled at $original."
        } else {
            $stillDisabled = $true
            Write-Log "The disabled Edge WebView2 folder was not found at $disabled."
        }
    }

    if (-not $stillDisabled) {
        $script:state.WebView2.Disabled = $false
        $script:state.WebView2.Renamed = @()
    }
}

function Install-WebView2 {
    $system = 'C:\Program Files (x86)\Microsoft\EdgeWebView\Application'
    if (Test-Path -LiteralPath $system) {
        Write-Log 'Edge WebView2 runtime is already installed.'
        return $true
    }

    Write-Log 'Downloading the Microsoft Edge WebView2 Evergreen Bootstrapper.'
    $installer = Join-Path $env:TEMP 'MicrosoftEdgeWebview2Setup.exe'
    try {
        Invoke-WebRequest -Uri 'https://go.microsoft.com/fwlink/p/?LinkId=2124703' -OutFile $installer -UseBasicParsing -TimeoutSec 120
        $process = Start-Process -FilePath $installer -ArgumentList '/silent', '/install' -Wait -PassThru
        if ($process.ExitCode -notin 0, 3010) {
            Add-Failure "The Edge WebView2 installer exited with code $($process.ExitCode)."
            return $false
        }
    } catch {
        Add-Failure "Could not install Edge WebView2: $($_.Exception.Message)"
        return $false
    }

    if (Test-Path -LiteralPath $system) {
        Write-Log 'Edge WebView2 runtime installed.'
        return $true
    }
    Add-Failure 'The Edge WebView2 installer finished, but the runtime folder was not found.'
    return $false
}

function Start-ServiceNonBlocking([string]$Name) {
    $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
    if (-not $svc) {
        return
    }
    if ($svc.Status -eq 'Running') {
        return
    }
    if ($svc.Status -eq 'StartPending') {
        Write-Log "Service $Name is already starting; continuing."
        return
    }

    $sc = Join-Path $env:SystemRoot 'System32\sc.exe'
    try {
        $proc = Start-Process -FilePath $sc -ArgumentList @('start', $Name) -WindowStyle Hidden -PassThru -ErrorAction Stop
        if (-not $proc.WaitForExit(10000)) {
            try { $proc.Kill() } catch { }
            Write-Log "WARNING: $Name is still starting after 10 seconds; continuing."
            return
        }
        if ($proc.ExitCode -eq 0) {
            Write-Log "Requested start for $Name."
        } else {
            Write-Log "WARNING: Could not start ${Name}: sc.exe exit code $($proc.ExitCode)."
        }
    } catch {
        Write-Log "WARNING: Could not start ${Name}: $($_.Exception.Message)"
    }
}

function Wait-ServiceRunning([string]$Name, [int]$Seconds) {
    $deadline = (Get-Date).AddSeconds($Seconds)
    while ((Get-Date) -lt $deadline) {
        $svc = Get-Service -Name $Name -ErrorAction SilentlyContinue
        if ($svc -and $svc.Status -eq 'Running') {
            return $true
        }
        Start-Sleep -Milliseconds 500
    }
    return $false
}

function Set-ServiceStartup([string]$Name, [string]$StartupType) {
    try {
        Set-Service -Name $Name -StartupType $StartupType -ErrorAction Stop
        Write-Log "Set $Name startup to $StartupType."
        return $true
    } catch {
        $startValue = switch ($StartupType) {
            'Automatic' { 2 }
            'Disabled' { 4 }
            default { 3 }
        }
        $key = "HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
        try {
            Set-ItemProperty -LiteralPath $key -Name Start -Value $startValue -Type DWord -ErrorAction Stop
            Write-Log "Set $Name startup to $StartupType in the registry; a reboot is required."
            $script:RebootRequired = $true
            return $true
        } catch {
            Add-Failure "Could not set ${Name} to ${StartupType}: $($_.Exception.Message)"
            return $false
        }
    }
}

function Repair-XboxServices {
    $services = @(
        @{ Name = 'wlidsvc'; Start = 'Manual' },
        @{ Name = 'XblAuthManager'; Start = 'Manual' },
        @{ Name = 'XblGameSave'; Start = 'Manual' },
        @{ Name = 'XboxNetApiSvc'; Start = 'Manual' },
        @{ Name = 'ClipSVC'; Start = 'Manual' },
        @{ Name = 'LicenseManager'; Start = 'Manual' },
        @{ Name = 'AppXSvc'; Start = 'Manual' },
        @{ Name = 'StateRepository'; Start = 'Automatic' },
        @{ Name = 'TokenBroker'; Start = 'Manual' },
        @{ Name = 'GamingServices'; Start = 'Manual' },
        @{ Name = 'GamingServicesNet'; Start = 'Manual' },
        @{ Name = 'camsvc'; Start = 'Manual' },
        @{ Name = 'InstallService'; Start = 'Manual' },
        @{ Name = 'AppReadiness'; Start = 'Manual' },
        @{ Name = 'PushToInstall'; Start = 'Manual' }
    )

    Write-ProgressStatus 25 'Restoring Xbox services...'
    for ($index = 0; $index -lt $services.Count; $index++) {
        $item = $services[$index]
        $name = $item.Name
        $percent = 25 + [int](20 * $index / [Math]::Max(1, $services.Count))
        Write-ProgressStatus $percent "Checking $name..."
        $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
        if (-not $svc) {
            Write-Log "Service $name is not installed."
            continue
        }

        if ($svc.StartType -eq 'Disabled') {
            Set-ServiceStartup $name $item.Start | Out-Null
        }

        $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
        if ($svc -and $svc.StartType -eq 'Disabled') {
            Write-Log "Service $name will start after the next reboot."
            continue
        }
        if ($svc -and $svc.Status -ne 'Running') {
            Start-ServiceNonBlocking $name
        }
    }

    foreach ($name in 'AppXSvc', 'StateRepository', 'camsvc') {
        $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
        if ($svc -and $svc.Status -eq 'Running') {
            continue
        }
        if ($svc -and $svc.StartType -eq 'Disabled') {
            Write-Log "Service $name will start after the next reboot."
            continue
        }
        if (-not (Wait-ServiceRunning $name 10)) {
            Write-Log "WARNING: $name is not running; package repair may fail."
        }
    }
    Write-ProgressStatus 50 'Waiting for Xbox services...'
}

function Repair-XboxPackages {
    Write-ProgressStatus 60 'Re-registering Xbox packages...'
    $appx = Get-Service -Name AppXSvc -ErrorAction SilentlyContinue
    if (-not $appx -or $appx.Status -ne 'Running') {
        Write-Log 'AppXSvc is not running yet; package registration will complete after the next reboot.'
        Write-ProgressStatus 90 'Restart required to finish.'
        $script:RebootRequired = $true
        return
    }

    $names = @(
        'Microsoft.GamingServices',
        'Microsoft.GamingApp',
        'Microsoft.XboxApp',
        'Microsoft.XboxIdentityProvider',
        'Microsoft.XboxGameCallableUI',
        'Microsoft.MinecraftUWP',
        'Microsoft.WindowsStore',
        'Microsoft.StorePurchaseApp'
    )

    Write-Log 'Closing Xbox and Store processes so packages can be re-registered.'
    foreach ($processName in 'XboxPcApp', 'XboxPcAppFT', 'XboxGameBarWidgets', 'GameBar', 'GameBarFTServer', 'WinStore.App', 'Store') {
        Get-Process -Name $processName -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    }
    Start-Sleep -Seconds 2

    try {
        $packages = @(Get-AppxPackage -ErrorAction Stop | Where-Object { $names -contains $_.Name })
    } catch {
        Add-Failure "Could not enumerate Xbox/Minecraft app packages: $($_.Exception.Message)"
        return
    }

    if ($packages.Count -eq 0) {
        Write-Log 'No Xbox/Minecraft app packages were found for the current user.'
        return
    }

    for ($index = 0; $index -lt $packages.Count; $index++) {
        $pkg = $packages[$index]
        $percent = 60 + [int](30 * $index / [Math]::Max(1, $packages.Count))
        Write-ProgressStatus $percent "Re-registering $($pkg.Name)..."
        $manifest = Join-Path $pkg.InstallLocation 'AppxManifest.xml'
        if (-not (Test-Path -LiteralPath $manifest)) {
            Write-Log "Manifest not found for $($pkg.Name)."
            continue
        }
        try {
            Add-AppxPackage -DisableDevelopmentMode -Register $manifest -ErrorAction Stop
            Write-Log "Re-registered $($pkg.Name)."
        } catch {
            $message = $_.Exception.Message
            if ($message -match '0x80073D02') {
                Write-Log "Package $($pkg.Name) is in use; closing its processes and retrying."
                foreach ($processName in 'XboxPcApp', 'XboxPcAppFT', 'XboxGameBarWidgets', 'GameBar', 'GameBarFTServer', 'WinStore.App', 'Store') {
                    Get-Process -Name $processName -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
                }
                Start-Sleep -Seconds 3
                try {
                    Add-AppxPackage -DisableDevelopmentMode -Register $manifest -ErrorAction Stop
                    Write-Log "Re-registered $($pkg.Name) on retry."
                    continue
                } catch {
                    $message = $_.Exception.Message
                }
            }
            if ($pkg.Name -in 'Microsoft.WindowsStore', 'Microsoft.StorePurchaseApp') {
                Write-Log "WARNING: Could not re-register $($pkg.Name): $message"
            } else {
                Add-Failure "Could not re-register $($pkg.Name): $message"
            }
        }
    }
    Write-ProgressStatus 95 'Finishing repair...'

    foreach ($name in $names) {
        if (-not ($packages | Where-Object { $_.Name -eq $name })) {
            Write-Log "Package $name is not installed for the current user."
        }
    }
}

function Invoke-RepairXbox {
    Write-Log 'Repairing Xbox/Minecraft sign-in.'
    Write-ProgressStatus 0 'Starting repair...'
    $hadState = Test-Path -LiteralPath $statePath
    if ($hadState) {
        try {
            $script:state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
        } catch {
            Add-Failure "The extended backup could not be read: $($_.Exception.Message)"
            return
        }
        Write-ProgressStatus 10 'Restoring Edge WebView2...'
        Ensure-WebView2State
        Enable-WebView2
        ($script:state | ConvertTo-Json -Depth 6) | Set-Content -LiteralPath $statePath -Encoding UTF8
        Write-ProgressStatus 20 'Edge WebView2 is ready.'
    } else {
        $script:state = [ordered]@{ WebView2 = [ordered]@{ Disabled = $false; Renamed = @() } }
        Write-ProgressStatus 20 'Edge WebView2 is ready.'
    }

    $system = 'C:\Program Files (x86)\Microsoft\EdgeWebView\Application'
    if (-not (Test-Path -LiteralPath $system)) {
        Write-ProgressStatus 15 'Installing Edge WebView2...'
        Install-WebView2 | Out-Null
        Write-ProgressStatus 20 'Edge WebView2 is ready.'
    } else {
        Write-Log 'Edge WebView2 runtime is present.'
    }

    Repair-XboxServices
    Start-Sleep -Seconds 2
    Repair-XboxPackages

    if ($script:RebootRequired) {
        Write-Log 'A reboot is required to finish applying protected Xbox service changes.'
        Write-ProgressStatus 100 'Repair complete. Restart Windows to finish.'
    } else {
        Write-ProgressStatus 100 'Repair complete.'
    }

    if ($hadState) {
        ($script:state | ConvertTo-Json -Depth 6) | Set-Content -LiteralPath $statePath -Encoding UTF8
    }
}

function Get-RegValue([string]$Path, [string]$Name) {
    try {
        $key = Get-Item -LiteralPath $Path -ErrorAction Stop
        return $key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    } catch { return $null }
}

function Test-RegValue([string]$Path, [string]$Name) {
    try {
        $key = Get-Item -LiteralPath $Path -ErrorAction Stop
        return ($key.GetValueNames() -contains $Name)
    } catch { return $false }
}

function Set-RegDword([string]$Path, [string]$Name, [long]$Value) {
    if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force | Out-Null }
    New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType DWord -Force | Out-Null
}

function Get-BcdValue([string]$Name) {
    $output = & bcdedit /enum '{current}' 2>$null
    foreach ($line in $output) {
        if ($line -match ('^\s*' + [regex]::Escape($Name) + '\s+(\S+)')) { return $Matches[1] }
    }
    return $null
}

function Get-SchemeGuid([string]$Name) {
    foreach ($line in (& powercfg /list)) {
        if ($line -match '([0-9a-fA-F-]{36})\s+\((.+)\)') {
            if ($Matches[2].Trim() -eq $Name) { return $Matches[1] }
        }
    }
    return $null
}

function Rename-LegacyPowerSchemes {
    $target = 'CodyRainy LowLatency Power Plan'

    foreach ($oldName in @(
        'CodyRainy Ultimate Performance',
        'CodyRainy Ultimate Performance (Imported)',
        'CodyRainy LowLatency Powerplan',
        'CodyRainy LowLatency Powerplan (Imported)'
    )) {
        $oldGuid = Get-SchemeGuid $oldName
        if (-not $oldGuid) { continue }
        if (Get-SchemeGuid $target) {
            & powercfg /changename $oldGuid ($target + ' (Imported)') | Out-Null
            Write-Log "Renamed duplicate legacy scheme to $target (Imported)"
        } else {
            & powercfg /changename $oldGuid $target | Out-Null
            Write-Log "Renamed legacy scheme to $target"
        }
    }

    foreach ($idleName in @('CodyRainy Ultimate Performance Idle Off')) {
        $idleGuid = Get-SchemeGuid $idleName
        if (-not $idleGuid) { continue }
        if ((Get-ActiveSchemeGuid) -eq $idleGuid) {
            & powercfg /setactive '381b4222-f694-41f0-9685-ff5bb260df2e' | Out-Null
        }
        & powercfg /delete $idleGuid 2>$null | Out-Null
        Write-Log "Removed Idle Off power scheme $idleName"
    }
}

function Get-ActiveSchemeGuid {
    return ((powercfg /getactivescheme) -replace '.*GUID:\s*([0-9a-fA-F-]{36}).*', '$1')
}

function Save-PowerState([string]$Previous) {
    if (Test-Path -LiteralPath $powerStatePath) {
        try {
            $existing = Get-Content -LiteralPath $powerStatePath -Raw | ConvertFrom-Json
            if ($existing.Active) { return }
        } catch { }
    }
    if (-not $Previous) { return }
    [ordered]@{ Previous = $Previous; Active = $true } |
        ConvertTo-Json | Set-Content -LiteralPath $powerStatePath -Encoding UTF8
}

function Clear-PowerState {
    if (-not (Test-Path -LiteralPath $powerStatePath)) { return }
    try {
        $state = Get-Content -LiteralPath $powerStatePath -Raw | ConvertFrom-Json
        $state.Active = $false
        ($state | ConvertTo-Json) | Set-Content -LiteralPath $powerStatePath -Encoding UTF8
    } catch { }
}

$ifeoValues = @(
    @{ Exe = 'ApplicationFrameHost.exe'; Name = 'CpuPriorityClass'; Value = 1 },
    @{ Exe = 'csrss.exe'; Name = 'CpuPriorityClass'; Value = 4 },
    @{ Exe = 'csrss.exe'; Name = 'IoPriority'; Value = 3 },
    @{ Exe = 'dllhost.exe'; Name = 'CpuPriorityClass'; Value = 1 },
    @{ Exe = 'dwm.exe'; Name = 'IoPriority'; Value = 3 },
    @{ Exe = 'fontdrvhost.exe'; Name = 'CpuPriorityClass'; Value = 1 },
    @{ Exe = 'lsass.exe'; Name = 'CpuPriorityClass'; Value = 1 },
    @{ Exe = 'lsass.exe'; Name = 'IoPriority'; Value = 0 },
    @{ Exe = 'lsass.exe'; Name = 'PagePriority'; Value = 1 },
    @{ Exe = 'SearchIndexer.exe'; Name = 'CpuPriorityClass'; Value = 1 },
    @{ Exe = 'SearchIndexer.exe'; Name = 'IoPriority'; Value = 0 },
    @{ Exe = 'services.exe'; Name = 'CpuPriorityClass'; Value = 1 },
    @{ Exe = 'sihost.exe'; Name = 'CpuPriorityClass'; Value = 1 },
    @{ Exe = 'smss.exe'; Name = 'CpuPriorityClass'; Value = 1 },
    @{ Exe = 'StartMenu.exe'; Name = 'CpuPriorityClass'; Value = 1 },
    @{ Exe = 'svchost.exe'; Name = 'MinimumStackCommitInBytes'; Value = 32768 },
    @{ Exe = 'svchost.exe'; Name = 'CpuPriorityClass'; Value = 1 },
    @{ Exe = 'svchost.exe'; Name = 'IoPriority'; Value = 0 },
    @{ Exe = 'TrustedInstaller.exe'; Name = 'CpuPriorityClass'; Value = 1 },
    @{ Exe = 'TrustedInstaller.exe'; Name = 'IoPriority'; Value = 0 },
    @{ Exe = 'wininit.exe'; Name = 'CpuPriorityClass'; Value = 1 },
    @{ Exe = 'winlogon.exe'; Name = 'CpuPriorityClass'; Value = 1 },
    @{ Exe = 'WMIADAP.exe'; Name = 'CpuPriorityClass'; Value = 1 },
    @{ Exe = 'WmiPrvSE.exe'; Name = 'CpuPriorityClass'; Value = 1 },
    @{ Exe = 'wuauclt.exe'; Name = 'CpuPriorityClass'; Value = 1 },
    @{ Exe = 'wuauclt.exe'; Name = 'IoPriority'; Value = 0 }
)

# Bluetooth and Wi-Fi are deliberately absent from this list.
$deviceNames = @(
    'Microsoft GS Wavetable Synth',
    'NDIS Virtual Network Adapter Enumerator',
    'Composite Bus Enumerator',
    'Microsoft Virtual Drive Enumerator',
    'Remote Desktop Device Redirector Bus',
    'Microsoft RRAS Root Enumerator',
    'Microsoft Print to PDF',
    'Root Print Queue',
    'Intel(R) Management Engine Interface #1',
    'Intel(R) SPI (Flash) Controller - 7AA4',
    'Intel(R) SMBus - 7AA3',
    'UMBus Root Bus Enumerator',
    'Microsoft Hypervisor Service',
    'Microsoft Device Association Root Enumerator',
    'Microsoft Hyper-V Virtualization Infrastructure Driver',
    'NVIDIA High Definition Audio'
)

function Get-DownloadedPowerPlan {
    $url = 'https://raw.githubusercontent.com/codyrainy-bit/ExplorerGameMode/main/powerplans/CodyRainy%20LowLatency%20Power%20Plan.pow'
    $dest = 'C:\Explorer Game Mode Tools\Power Plan\CodyRainy LowLatency Power Plan.pow'

    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        New-Item -ItemType Directory -Force -Path (Split-Path $dest) | Out-Null
        Invoke-WebRequest -Uri $url -OutFile $dest -UseBasicParsing -TimeoutSec 60

        if ($AppDir) {
            $appPlans = Join-Path $AppDir 'powerplans'
            New-Item -ItemType Directory -Force -Path $appPlans | Out-Null
            Copy-Item -LiteralPath $dest -Destination (Join-Path $appPlans 'CodyRainy LowLatency Power Plan.pow') -Force
        }

        Write-Log 'Downloaded the CodyRainy LowLatency Power Plan from GitHub.'
        return $dest
    } catch {
        Write-Log "WARNING: Could not download the power plan: $($_.Exception.Message)"
        return $null
    }
}

function Import-PowerScheme([string]$File, [string]$Name, [switch]$CreateIfMissing) {
    $guid = Get-SchemeGuid $Name
    if ($guid) { return $guid }

    $folders = @()
    if ($AppDir) { $folders += (Join-Path $AppDir 'powerplans') }
    $folders += 'C:\Explorer Game Mode Tools\Power Plan'

    $source = $null
    foreach ($folder in $folders) {
        foreach ($candidateName in @($File, 'CodyRainy LowLatency Power Plan.pow', 'CodyRainy LowLatency Powerplan.pow')) {
            $candidate = Join-Path $folder $candidateName
            if (Test-Path -LiteralPath $candidate) {
                $source = $candidate
                break
            }
        }
        if ($source) { break }
    }

    if (-not $source) {
        $source = Get-DownloadedPowerPlan
    }

    if (-not $source) {
        if (-not $CreateIfMissing) { return $null }

        $output = & powercfg -duplicatescheme 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c
        if ($output -match '([0-9a-fA-F-]{36})') {
            $guid = $Matches[1]
            & powercfg /changename $guid $Name | Out-Null
            $script:state.Power.Created += $guid
            Write-Log "Created power scheme $Name from High Performance ($guid)"
            return $guid
        }
        Add-Failure "Could not create the $Name power scheme."
        return $null
    }

    $output = & powercfg /import $source
    if ($output -match '([0-9a-fA-F-]{36})') {
        $guid = $Matches[1]
        & powercfg /changename $guid $Name | Out-Null
        $script:state.Power.Created += $guid
        Write-Log "Imported power scheme $Name ($guid)"
        return $guid
    }
    Add-Failure "Could not import power scheme from $source."
    return $null
}

function Invoke-Apply {
    Write-ProgressStatus 0 'Starting LowLatency/RAMTweaks...'
    $state = $null
    $runKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
    if (Test-Path -LiteralPath $statePath) {
        try {
            $existing = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
            if ($existing.Applied) {
                Write-Log 'Keeping the original extended backup from the first apply.'
                $state = $existing
            }
        } catch { Write-Log 'Existing extended backup could not be read; creating a new one.' }
    }

    if (-not $state) {
        $state = [ordered]@{
            Applied  = $false
            Bcd      = [ordered]@{ useplatformclock = $null; useplatformtick = $null; disabledynamictick = $null }
            SvcHost  = [ordered]@{ Exists = $false; Value = $null }
            Ifeo     = @()
            Devices  = @()
            Power    = [ordered]@{ Previous = $null; Created = @(); Renamed = @() }
            DpcRun   = [ordered]@{ Exists = $false; Value = $null }
            VcInstalled = $false
            WebView2 = [ordered]@{ Disabled = $false; Renamed = @() }
            TextInput = [ordered]@{ DisabledByProfile = $false }
        }

        foreach ($name in 'useplatformclock', 'useplatformtick', 'disabledynamictick') {
            $state.Bcd[$name] = Get-BcdValue $name
        }

        $svcKey = 'HKLM:\SYSTEM\CurrentControlSet\Control'
        $state.SvcHost.Exists = Test-RegValue $svcKey 'SvcHostSplitThresholdInKB'
        $state.SvcHost.Value = Get-RegValue $svcKey 'SvcHostSplitThresholdInKB'

        $runKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
        $state.DpcRun.Exists = Test-RegValue $runKey 'DPC Checker'
        $state.DpcRun.Value = Get-RegValue $runKey 'DPC Checker'

        $vcKey = 'HKLM:\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64'
        $state.VcInstalled = ((Get-RegValue $vcKey 'Installed') -eq 1)

        foreach ($item in $ifeoValues) {
            $path = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\$($item.Exe)\PerfOptions"
            $state.Ifeo += [ordered]@{
                Path   = $path
                Name   = $item.Name
                Exists = (Test-RegValue $path $item.Name)
                Value  = (Get-RegValue $path $item.Name)
            }
        }

        $state.Power.Previous = ((powercfg /getactivescheme) -replace '.*GUID:\s*([0-9a-fA-F-]{36}).*', '$1')
        $state.Applied = $true
        ($state | ConvertTo-Json -Depth 6) | Set-Content -LiteralPath $statePath -Encoding UTF8
        Write-Log 'Captured extended backup.'
    }
    Write-ProgressStatus 10 'Saved the previous settings.'

    $script:state = $state
    Ensure-WebView2State
    Ensure-TextInputState
    Write-ProgressStatus 15 'Configuring Edge WebView2...'

    if ($RemoveWebView2) {
        Disable-WebView2
    } elseif ($state.WebView2.Disabled) {
        Write-Log 'Edge WebView2 was previously disabled; re-enabling because removal was declined.'
        Enable-WebView2
    }
    Write-ProgressStatus 25 'Edge WebView2 configured.'

    if ($DisableTextInput) {
        Write-ProgressStatus 30 'Disabling text input and taskbar search for RAM savings...'
        Write-Log 'Disabling Text Input Management Service, TextInputHost.exe, and SearchHost.exe.'
        Disable-TextInput
        $state.TextInput.DisabledByProfile = $true
    }

    Write-Log 'Applying BCD clock settings.'
    & bcdedit /deletevalue useplatformclock 2>$null | Out-Null
    & bcdedit /set useplatformtick no | Out-Null
    & bcdedit /set disabledynamictick yes | Out-Null

    Write-ProgressStatus 35 'Applying process priority overrides...'
    Write-Log 'Applying process priority overrides.'
    foreach ($item in $ifeoValues) {
        $path = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\$($item.Exe)\PerfOptions"
        Set-RegDword $path $item.Name $item.Value
    }

    Write-ProgressStatus 45 'Configuring svchost service splitting...'
    Write-Log 'Disabling svchost service splitting.'
    try {
        Set-RegDword 'HKLM:\SYSTEM\CurrentControlSet\Control' 'SvcHostSplitThresholdInKB' 4294967295
    } catch {
        Add-Failure "Could not disable svchost service splitting: $($_.Exception.Message)"
    }

    Write-ProgressStatus 55 'Disabling selected devices...'
    Write-Log 'Disabling selected non-network devices.'
    foreach ($name in $deviceNames) {
        $devices = Get-PnpDevice -FriendlyName $name -ErrorAction SilentlyContinue
        foreach ($device in $devices) {
            if ($device.Status -eq 'OK') {
                $state.Devices += [ordered]@{ InstanceId = $device.InstanceId; Name = $device.FriendlyName }
                try {
                    Disable-PnpDevice -InstanceId $device.InstanceId -Confirm:$false -ErrorAction Stop
                    Write-Log "Disabled $($device.FriendlyName)"
                } catch {
                    Write-Log "WARNING: Could not disable $($device.FriendlyName): $($_.Exception.Message)"
                }
            }
        }
    }

    Write-ProgressStatus 70 'Applying the power plan...'
    Write-Log 'Importing and activating power plans.'
    Rename-LegacyPowerSchemes
    $powerBefore = Get-ActiveSchemeGuid
    if ($powerBefore -eq (Get-SchemeGuid 'CodyRainy LowLatency Power Plan')) {
        $powerBefore = $null
    }
    $normal = Import-PowerScheme 'CodyRainy LowLatency Power Plan.pow' 'CodyRainy LowLatency Power Plan' -CreateIfMissing
    if ($normal) { & powercfg /setactive $normal | Out-Null }
    Save-PowerState $powerBefore

    Write-ProgressStatus 80 'Adding the DPC Checker startup entry...'
    Write-Log 'Adding DPC Checker startup entry.'
    if (Test-Path -LiteralPath 'C:\Explorer Game Mode Tools\DPC Checker\dpclat.exe') {
        New-ItemProperty -LiteralPath $runKey -Name 'DPC Checker' -Value 'C:\Explorer Game Mode Tools\DPC Checker\dpclat.exe' -PropertyType String -Force | Out-Null
    } else {
        Write-Log 'DPC Checker was not found; skipping its startup entry.'
    }

    if (-not $state.VcInstalled) {
        Write-ProgressStatus 85 'Installing the Visual C++ redistributable...'
        Write-Log 'Installing the Visual C++ 2015-2022 redistributable.'
        try {
            $installer = Join-Path $env:TEMP 'vc_redist.x64.exe'
            Invoke-WebRequest -Uri 'https://aka.ms/vs/17/release/vc_redist.x64.exe' -OutFile $installer -UseBasicParsing
            $process = Start-Process -FilePath $installer -ArgumentList '/install', '/quiet', '/norestart' -Wait -PassThru
            if ($process.ExitCode -notin 0, 3010, 1638) {
                Add-Failure "The Visual C++ installer exited with code $($process.ExitCode)."
            }
        } catch {
            Add-Failure "The Visual C++ redistributable could not be installed: $($_.Exception.Message)"
        }
    } else {
        Write-Log 'Visual C++ 2015-2022 redistributable is already installed.'
    }

    ($state | ConvertTo-Json -Depth 6) | Set-Content -LiteralPath $statePath -Encoding UTF8
    Write-ProgressStatus 100 'LowLatency/RAMTweaks applied.'
}

function Invoke-Restore {
    Write-ProgressStatus 0 'Restoring previous settings...'
    if (-not (Test-Path -LiteralPath $statePath)) {
        Write-Log 'No extended backup found; nothing to restore.'
        Write-ProgressStatus 100 'Nothing to restore.'
        return
    }

    try {
        $state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
    } catch {
        Add-Failure "The extended backup could not be read: $($_.Exception.Message)"
        return
    }
    if (-not $state.Applied) {
        Write-Log 'The extended backup is already restored.'
        Write-ProgressStatus 100 'Already restored.'
        return
    }

    $script:state = $state
    Ensure-WebView2State
    Ensure-TextInputState
    Write-ProgressStatus 10 'Restoring Edge WebView2...'
    Write-Log 'Restoring Edge WebView2.'
    Enable-WebView2

    if ($state.TextInput.DisabledByProfile) {
        Write-ProgressStatus 15 'Restoring text input and taskbar search...'
        Write-Log 'Restoring text input and taskbar search disabled by the profile.'
        Enable-TextInput
        $state.TextInput.DisabledByProfile = $false
    }

    Write-ProgressStatus 20 'Restoring BCD clock settings...'
    Write-Log 'Restoring BCD clock settings.'
    foreach ($name in 'useplatformclock', 'useplatformtick', 'disabledynamictick') {
        $prior = $state.Bcd.$name
        if ($null -eq $prior -or $prior -eq '') {
            & bcdedit /deletevalue $name 2>$null | Out-Null
        } else {
            & bcdedit /set $name $prior | Out-Null
        }
    }

    Write-ProgressStatus 35 'Restoring process priority overrides...'
    Write-Log 'Restoring process priority overrides.'
    foreach ($entry in $state.Ifeo) {
        if ($entry.Exists) {
            Set-RegDword $entry.Path $entry.Name ([long]$entry.Value)
        } else {
            Remove-ItemProperty -LiteralPath $entry.Path -Name $entry.Name -ErrorAction SilentlyContinue
        }
    }

    Write-ProgressStatus 50 'Restoring the svchost setting...'
    Write-Log 'Restoring the svchost service splitting setting.'
    $svcKey = 'HKLM:\SYSTEM\CurrentControlSet\Control'
    if ($state.SvcHost.Exists) {
        Set-RegDword $svcKey 'SvcHostSplitThresholdInKB' ([long]$state.SvcHost.Value)
    } else {
        Remove-ItemProperty -LiteralPath $svcKey -Name 'SvcHostSplitThresholdInKB' -ErrorAction SilentlyContinue
    }

    Write-ProgressStatus 60 'Re-enabling devices...'
    Write-Log 'Re-enabling devices disabled by the profile.'
    foreach ($device in $state.Devices) {
        try {
            Enable-PnpDevice -InstanceId $device.InstanceId -Confirm:$false -ErrorAction Stop
            Write-Log "Enabled $($device.Name)"
        } catch {
            Add-Failure "Could not re-enable $($device.Name): $($_.Exception.Message)"
        }
    }

    Write-ProgressStatus 75 'Restoring the previous power plan...'
    Write-Log 'Restoring the previous power plan.'
    if ($state.Power.Previous) {
        & powercfg /setactive $state.Power.Previous | Out-Null
    }
    Clear-PowerState
    foreach ($rename in $state.Power.Renamed) {
        if ($rename.Guid) { & powercfg /changename $rename.Guid $rename.OldName | Out-Null }
    }
    foreach ($guid in $state.Power.Created) {
        if ($guid) { & powercfg /delete $guid 2>$null | Out-Null }
    }

    Write-ProgressStatus 90 'Restoring the DPC Checker startup entry...'
    Write-Log 'Restoring the DPC Checker startup entry.'
    $runKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
    if ($state.DpcRun.Exists) {
        New-ItemProperty -LiteralPath $runKey -Name 'DPC Checker' -Value $state.DpcRun.Value -PropertyType String -Force | Out-Null
    } else {
        Remove-ItemProperty -LiteralPath $runKey -Name 'DPC Checker' -ErrorAction SilentlyContinue
    }

    $state.Applied = $false
    ($state | ConvertTo-Json -Depth 6) | Set-Content -LiteralPath $statePath -Encoding UTF8
    Write-Log 'Extended profile restored. The Visual C++ redistributable is left installed.'
    Write-ProgressStatus 100 'Previous latency settings restored.'
}

function Invoke-PowerOn([string]$File, [string]$Name) {
    Rename-LegacyPowerSchemes
    $current = Get-ActiveSchemeGuid
    if ($current -eq (Get-SchemeGuid 'CodyRainy LowLatency Power Plan')) {
        $current = $null
    }

    $script:state = [ordered]@{ Power = [ordered]@{ Created = @(); Renamed = @() } }
    $guid = Import-PowerScheme $File $Name -CreateIfMissing
    if (-not $guid) {
        Add-Failure "Could not find or import $Name. Place the .pow file in C:\Explorer Game Mode Tools\Power Plan."
        return
    }

    Save-PowerState $current
    & powercfg /setactive $guid | Out-Null
    Write-Log "Activated $Name ($guid)"
}

function Invoke-PowerOff {
    $previous = $null
    if (Test-Path -LiteralPath $powerStatePath) {
        try {
            $previous = (Get-Content -LiteralPath $powerStatePath -Raw | ConvertFrom-Json).Previous
        } catch { }
    }
    if (-not $previous) { $previous = '381b4222-f694-41f0-9685-ff5bb260df2e' }

    & powercfg /setactive $previous | Out-Null
    Clear-PowerState
    Write-Log "Activated previous power scheme $previous"
}

function Get-ShellPackageDirectories {
    $dirs = New-Object System.Collections.Generic.List[string]
    foreach ($packageName in @('MicrosoftWindows.Client.CBS', 'Microsoft.Windows.Search')) {
        try {
            $package = Get-AppxPackage -Name $packageName -ErrorAction Stop | Select-Object -First 1
            if ($package -and $package.InstallLocation -and (Test-Path -LiteralPath $package.InstallLocation)) {
                $dirs.Add($package.InstallLocation)
            }
        } catch { }
    }
    foreach ($fallback in @(
        'C:\Windows\SystemApps\MicrosoftWindows.Client.CBS_cw5n1h2txyewy',
        'C:\Windows\SystemApps\Microsoft.Windows.Search_cw5n1h2txyewy'
    )) {
        if ((Test-Path -LiteralPath $fallback) -and -not $dirs.Contains($fallback)) {
            $dirs.Add($fallback)
        }
    }
    return $dirs.ToArray()
}

function Restore-ShellExecutable {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string[]]$Directories
    )
    foreach ($dir in $Directories) {
        $active = Join-Path $dir $Name
        if (Test-Path -LiteralPath $active) { return $true }
        $disabled = Get-ChildItem -LiteralPath $dir -Filter "$Name.disabled*" -File -Force -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $disabled) { continue }
        try {
            Move-Item -LiteralPath $disabled.FullName -Destination $active -Force -ErrorAction Stop
            Write-Log "Restored $active from $($disabled.Name)."
            return $true
        } catch {
            Add-Failure "Could not restore ${active}: $($_.Exception.Message)"
            return $false
        }
    }
    Write-Log "No disabled copy of $Name was found."
    return $false
}

function Disable-ShellExecutable {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string[]]$Directories
    )
    foreach ($dir in $Directories) {
        $active = Join-Path $dir $Name
        if (-not (Test-Path -LiteralPath $active)) {
            $alreadyDisabled = Get-ChildItem -LiteralPath $dir -Filter "$Name.disabled*" -File -Force -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($alreadyDisabled) {
                Write-Log "$active is already disabled."
                return $true
            }
            continue
        }
        $disabled = Join-Path $dir "$Name.disabled"
        try {
            Move-Item -LiteralPath $active -Destination $disabled -Force -ErrorAction Stop
            Write-Log "Renamed $active to $disabled."
            return $true
        } catch {
            Add-Failure "Could not disable ${active}: $($_.Exception.Message)"
            return $false
        }
    }
    Write-Log "Could not find $Name to disable."
    return $false
}

function Disable-TextInput {
    $name = 'TextInputManagementService'
    $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
    if (-not $svc) {
        Add-Failure 'The Text Input Management Service is not installed.'
        return
    }
    if ($svc.Status -eq 'Running') {
        try {
            Stop-Service -Name $name -Force -ErrorAction Stop
            Write-Log 'Stopped Text Input Management Service.'
        } catch {
            Write-Log "WARNING: Could not stop ${name}: $($_.Exception.Message)"
        }
    }
    Set-ServiceStartup $name 'Disabled' | Out-Null
    Get-Process -Name 'SearchHost', 'SearchApp', 'TextInputHost' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    $packageDirs = Get-ShellPackageDirectories
    if (-not (Disable-ShellExecutable -Name 'TextInputHost.exe' -Directories $packageDirs)) {
        Write-Log 'WARNING: Could not rename TextInputHost.exe.'
    }
    if (-not (Disable-ShellExecutable -Name 'SearchHost.exe' -Directories $packageDirs)) {
        Write-Log 'WARNING: Could not rename SearchHost.exe.'
    }
}

function Enable-TextInput {
    $name = 'TextInputManagementService'
    $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
    if (-not $svc) {
        Add-Failure 'The Text Input Management Service is not installed.'
        return
    }
    Get-Process -Name 'SearchHost', 'SearchApp', 'TextInputHost' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    $packageDirs = Get-ShellPackageDirectories
    if (-not (Restore-ShellExecutable -Name 'TextInputHost.exe' -Directories $packageDirs)) {
        Write-Log 'WARNING: TextInputHost.exe is missing and no disabled copy was found.'
    }
    if (-not (Restore-ShellExecutable -Name 'SearchHost.exe' -Directories $packageDirs)) {
        Write-Log 'WARNING: SearchHost.exe is missing and no disabled copy was found.'
    }
    Set-ServiceStartup $name 'Manual' | Out-Null
    $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -ne 'Running') {
        try {
            Start-Service -Name $name -ErrorAction Stop
            Write-Log 'Started Text Input Management Service.'
        } catch {
            Write-Log "WARNING: Could not start ${name}: $($_.Exception.Message)"
            $script:RebootRequired = $true
        }
    }
}

function Invoke-RepairSearch {
    Write-Log 'Repairing Windows Search.'
    Write-ProgressStatus 0 'Starting Windows Search repair...'
    $name = 'WSearch'
    $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
    if (-not $svc) {
        Add-Failure 'The Windows Search service is not installed.'
        return
    }

    Write-ProgressStatus 15 'Stopping Windows Search...'
    if ($svc.Status -eq 'Running') {
        try {
            Stop-Service -Name $name -Force -ErrorAction Stop
            Write-Log 'Stopped Windows Search.'
        } catch {
            Write-Log "WARNING: Could not stop ${name}: $($_.Exception.Message)"
        }
    }

    Write-ProgressStatus 30 'Closing Search processes...'
    foreach ($processName in 'SearchHost', 'SearchApp', 'TextInputHost', 'SearchIndexer', 'SearchProtocolHost', 'SearchFilterHost') {
        Get-Process -Name $processName -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    }
    Start-Sleep -Seconds 2

    Write-ProgressStatus 45 'Restoring the Search UI...'
    $packageDirs = Get-ShellPackageDirectories
    if (-not (Restore-ShellExecutable -Name 'SearchHost.exe' -Directories $packageDirs)) {
        Write-Log 'WARNING: SearchHost.exe is missing and no disabled copy was found.'
    }
    if (-not (Restore-ShellExecutable -Name 'TextInputHost.exe' -Directories $packageDirs)) {
        Write-Log 'WARNING: TextInputHost.exe is missing and no disabled copy was found.'
    }

    Write-ProgressStatus 55 'Resetting the search index...'
    $indexDir = Join-Path $env:ProgramData 'Microsoft\Search\Data\Applications\Windows'
    $found = $false
    foreach ($indexName in 'Windows.db', 'Windows.edb') {
        $index = Join-Path $indexDir $indexName
        if (-not (Test-Path -LiteralPath $index)) { continue }
        $found = $true
        foreach ($suffix in '', '-shm', '-wal') {
            $path = "$index$suffix"
            if (-not (Test-Path -LiteralPath $path)) { continue }
            $backup = "$path.old"
            try {
                if (Test-Path -LiteralPath $backup) { Remove-Item -LiteralPath $backup -Force -ErrorAction SilentlyContinue }
                Move-Item -LiteralPath $path -Destination $backup -Force -ErrorAction Stop
                Write-Log "Moved the search index file $path to $backup."
            } catch {
                Add-Failure "Could not reset the search index file ${path}: $($_.Exception.Message)"
            }
        }
    }
    if (-not $found) {
        Write-Log 'No existing search index database; Windows will create a new one.'
    }

    Write-ProgressStatus 70 'Enabling Windows Search...'
    if (-not (Set-ServiceStartup $name 'Automatic')) { return }
    & sc.exe config $name start= delayed-auto | Out-Null

    Write-ProgressStatus 80 'Starting Windows Search...'
    try {
        Start-Service -Name $name -ErrorAction Stop
        Write-Log 'Started Windows Search.'
    } catch {
        Add-Failure "Could not start Windows Search: $($_.Exception.Message)"
    }

    Write-ProgressStatus 90 'Restarting the taskbar...'
    $explorer = Get-Process -Name explorer -ErrorAction SilentlyContinue
    if ($explorer) {
        $explorer | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2
        Start-Process -FilePath 'explorer.exe'
        Write-Log 'Restarted Windows Explorer.'
    }

    Write-ProgressStatus 100 'Windows Search repaired. Indexing will rebuild in the background.'
}

function Invoke-TextInputOn {
    Remove-Item -LiteralPath (Join-Path $root 'reboot-required.txt') -ErrorAction SilentlyContinue
    Write-ProgressStatus 0 'Enabling text input and search UI...'
    Write-ProgressStatus 15 'Restoring the text input and search hosts...'
    Enable-TextInput
    if ($script:RebootRequired) {
        Write-ProgressStatus 100 'Text input service enabled. Restart Windows to finish.'
    } else {
        Write-ProgressStatus 100 'Text input service enabled.'
    }
}

function Invoke-TextInputOff {
    Remove-Item -LiteralPath (Join-Path $root 'reboot-required.txt') -ErrorAction SilentlyContinue
    Write-ProgressStatus 0 'Disabling text input and search UI...'
    Write-ProgressStatus 30 'Disabling the text input and search hosts...'
    Disable-TextInput
    if ($script:RebootRequired) {
        Write-ProgressStatus 100 'Text input disabled. Restart Windows to finish.'
    } else {
        Write-ProgressStatus 100 'Text input disabled.'
    }
}

function Invoke-InstallStartAllBack {
    $url = 'https://www.startallback.com/download.php'
    $out = Join-Path $root 'StartAllBack_Setup.exe'
    $installer = $null

    if (Test-Path -LiteralPath $out) {
        $existing = Get-AuthenticodeSignature -LiteralPath $out
        if ($existing.Status -eq 'Valid' -and $existing.SignerCertificate.Subject -match 'Zinukhov Stanislav') {
            $installer = $out
            Write-ProgressStatus 0 'Using the existing official StartAllBack installer...'
        } else {
            Write-Log 'The local StartAllBack installer failed signature verification; downloading a fresh copy.'
            Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue
        }
    }

    if (-not $installer) {
        Write-ProgressStatus 0 'Downloading the official StartAllBack installer...'
        try {
            Invoke-WebRequest -Uri $url -OutFile $out -UseBasicParsing -MaximumRedirection 10 -ErrorAction Stop
        } catch {
            Add-Failure "Could not download the official StartAllBack installer: $($_.Exception.Message)"
            return
        }
        $downloaded = Get-AuthenticodeSignature -LiteralPath $out
        if ($downloaded.Status -ne 'Valid' -or $downloaded.SignerCertificate.Subject -notmatch 'Zinukhov Stanislav') {
            Add-Failure 'The downloaded StartAllBack installer failed signature verification.'
            return
        }
        $installer = $out
    }

    Write-ProgressStatus 60 'Starting the official StartAllBack installer...'
    try {
        Start-Process -FilePath $installer
    } catch {
        Add-Failure "Could not start the official StartAllBack installer: $($_.Exception.Message)"
        return
    }
    Write-ProgressStatus 100 'Official StartAllBack installer launched. Complete setup and activation there.'
}

try {
    switch ($Mode) {
        'Apply' { Invoke-Apply }
        'Restore' { Invoke-Restore }
        'PowerOn' { Invoke-PowerOn 'CodyRainy LowLatency Power Plan.pow' 'CodyRainy LowLatency Power Plan' }
        'PowerOff' { Invoke-PowerOff }
        'RepairXbox' { Invoke-RepairXbox }
        'RepairSearch' { Invoke-RepairSearch }
        'TextInputOn' { Invoke-TextInputOn }
        'TextInputOff' { Invoke-TextInputOff }
        'InstallStartAllBack' { Invoke-InstallStartAllBack }
    }
} catch {
    Add-Failure "Unexpected error: $($_.Exception.Message)"
}

$rebootMarkerPath = Join-Path $root 'reboot-required.txt'
if ($script:RebootRequired) {
    Set-Content -LiteralPath $rebootMarkerPath -Value '1' -Encoding ASCII
} else {
    Remove-Item -LiteralPath $rebootMarkerPath -ErrorAction SilentlyContinue
}

if ($script:Failures.Count -gt 0) {
    if ($Mode -eq 'RepairXbox') {
        Write-ProgressStatus 100 'Repair finished with errors. See the message.'
    } elseif ($Mode -eq 'Apply') {
        Write-ProgressStatus 100 'LowLatency/RAMTweaks finished with errors.'
    } elseif ($Mode -eq 'Restore') {
        Write-ProgressStatus 100 'Restore finished with errors.'
    }
    Write-Log ('Finished with {0} error(s).' -f $script:Failures.Count)
    exit 1
}
Write-Log 'Finished successfully.'
exit 0
