param(
    [ValidateSet('Apply', 'Restore', 'PowerOn', 'PowerOff')]
    [string]$Mode = 'Apply',
    [string]$AppDir = ''
)

$ErrorActionPreference = 'Continue'
$root = Join-Path $env:ProgramData 'CodyRainy\ExplorerGameMode'
$statePath = Join-Path $root 'extended-state.json'
$powerStatePath = Join-Path $root 'power-state.json'
$logPath = Join-Path $root 'extended.log'
New-Item -ItemType Directory -Force -Path $root | Out-Null

function Write-Log([string]$Message) {
    $line = '{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date), $Message
    Add-Content -LiteralPath $logPath -Value $line
}

$script:Failures = New-Object System.Collections.Generic.List[string]
function Add-Failure([string]$Message) {
    $script:Failures.Add($Message)
    Write-Log "ERROR: $Message"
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

function Set-RegDword([string]$Path, [string]$Name, [int]$Value) {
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
        'Quaked Ultimate Performance',
        'CodyRainy Ultimate Performance',
        'Quaked Ultimate Performance (Imported)',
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

    foreach ($idleName in 'Quaked Ultimate Performance Idle Off', 'CodyRainy Ultimate Performance Idle Off') {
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
    $dest = 'C:\Delay Destroyer Tools\Power Plan\CodyRainy LowLatency Power Plan.pow'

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

    $legacy = Get-SchemeGuid ($Name -replace '^CodyRainy', 'Quaked')
    if ($legacy) {
        & powercfg /changename $legacy $Name | Out-Null
        $script:state.Power.Renamed += [ordered]@{
            Guid    = $legacy
            OldName = ($Name -replace '^CodyRainy', 'Quaked')
        }
        Write-Log "Renamed existing power scheme to $Name ($legacy)"
        return $legacy
    }

    $folders = @()
    if ($AppDir) { $folders += (Join-Path $AppDir 'powerplans') }
    $folders += 'C:\Delay Destroyer Tools\Power Plan'

    $source = $null
    foreach ($folder in $folders) {
        foreach ($candidateName in @($File, 'CodyRainy LowLatency Power Plan.pow', 'CodyRainy LowLatency Powerplan.pow', 'Quaked Ultimate Performance.pow')) {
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

    $script:state = $state

    Write-Log 'Applying BCD clock settings.'
    & bcdedit /deletevalue useplatformclock 2>$null | Out-Null
    & bcdedit /set useplatformtick no | Out-Null
    & bcdedit /set disabledynamictick yes | Out-Null

    Write-Log 'Applying process priority overrides.'
    foreach ($item in $ifeoValues) {
        $path = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\$($item.Exe)\PerfOptions"
        Set-RegDword $path $item.Name $item.Value
    }

    Write-Log 'Grouping svchost processes by installed RAM.'
    try {
        $ramKb = [int]((Get-CimInstance Win32_PhysicalMemory | Measure-Object -Property Capacity -Sum).Sum / 1KB)
        Set-RegDword 'HKLM:\SYSTEM\CurrentControlSet\Control' 'SvcHostSplitThresholdInKB' $ramKb
    } catch {
        Add-Failure "Could not calculate installed RAM: $($_.Exception.Message)"
    }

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

    Write-Log 'Importing and activating power plans.'
    Rename-LegacyPowerSchemes
    $powerBefore = Get-ActiveSchemeGuid
    if ($powerBefore -eq (Get-SchemeGuid 'CodyRainy LowLatency Power Plan')) {
        $powerBefore = $null
    }
    $normal = Import-PowerScheme 'Quaked Ultimate Performance.pow' 'CodyRainy LowLatency Power Plan' -CreateIfMissing
    if ($normal) { & powercfg /setactive $normal | Out-Null }
    Save-PowerState $powerBefore

    Write-Log 'Adding DPC Checker startup entry.'
    if (Test-Path -LiteralPath 'C:\Delay Destroyer Tools\DPC Checker\dpclat.exe') {
        New-ItemProperty -LiteralPath $runKey -Name 'DPC Checker' -Value 'C:\Delay Destroyer Tools\DPC Checker\dpclat.exe' -PropertyType String -Force | Out-Null
    } else {
        Write-Log 'DPC Checker was not found; skipping its startup entry.'
    }

    if (-not $state.VcInstalled) {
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
}

function Invoke-Restore {
    if (-not (Test-Path -LiteralPath $statePath)) {
        Write-Log 'No extended backup found; nothing to restore.'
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
        return
    }

    Write-Log 'Restoring BCD clock settings.'
    foreach ($name in 'useplatformclock', 'useplatformtick', 'disabledynamictick') {
        $prior = $state.Bcd.$name
        if ($null -eq $prior -or $prior -eq '') {
            & bcdedit /deletevalue $name 2>$null | Out-Null
        } else {
            & bcdedit /set $name $prior | Out-Null
        }
    }

    Write-Log 'Restoring process priority overrides.'
    foreach ($entry in $state.Ifeo) {
        if ($entry.Exists) {
            Set-RegDword $entry.Path $entry.Name ([int]$entry.Value)
        } else {
            Remove-ItemProperty -LiteralPath $entry.Path -Name $entry.Name -ErrorAction SilentlyContinue
        }
    }

    Write-Log 'Restoring svchost grouping.'
    $svcKey = 'HKLM:\SYSTEM\CurrentControlSet\Control'
    if ($state.SvcHost.Exists) {
        Set-RegDword $svcKey 'SvcHostSplitThresholdInKB' ([int]$state.SvcHost.Value)
    } else {
        Remove-ItemProperty -LiteralPath $svcKey -Name 'SvcHostSplitThresholdInKB' -ErrorAction SilentlyContinue
    }

    Write-Log 'Re-enabling devices disabled by the profile.'
    foreach ($device in $state.Devices) {
        try {
            Enable-PnpDevice -InstanceId $device.InstanceId -Confirm:$false -ErrorAction Stop
            Write-Log "Enabled $($device.Name)"
        } catch {
            Add-Failure "Could not re-enable $($device.Name): $($_.Exception.Message)"
        }
    }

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
        Add-Failure "Could not find or import $Name. Place the .pow file in C:\Delay Destroyer Tools\Power Plan."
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

try {
    switch ($Mode) {
        'Apply' { Invoke-Apply }
        'Restore' { Invoke-Restore }
        'PowerOn' { Invoke-PowerOn 'Quaked Ultimate Performance.pow' 'CodyRainy LowLatency Power Plan' }
        'PowerOff' { Invoke-PowerOff }
    }
} catch {
    Add-Failure "Unexpected error: $($_.Exception.Message)"
}

if ($script:Failures.Count -gt 0) {
    Write-Log ('Finished with {0} error(s).' -f $script:Failures.Count)
    exit 1
}
Write-Log 'Finished successfully.'
exit 0
