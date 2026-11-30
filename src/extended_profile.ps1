param(
    [ValidateSet('Apply', 'Restore', 'PowerOn', 'PowerOff', 'RepairXbox', 'RepairSearch', 'TextInputOn', 'TextInputOff', 'InstallStartAllBack', 'BackgroundRamOn', 'BackgroundRamOff', 'GpuPanelOff', 'GpuPanelOn', 'SecurityOn', 'SecurityOff', 'DefenderCoreOn', 'DefenderCoreOff')]
    [string]$Mode = 'Apply',
    [string]$AppDir = '',
    [switch]$RemoveWebView2,
    [switch]$DisableTextInput,
    [switch]$DisableBackgroundRam,
    [switch]$SafeDebloat,
    [switch]$RemoveConsumerApps
)

$ErrorActionPreference = 'Continue'
$root = Join-Path $env:ProgramData 'CodyRainy\ExplorerGameMode'
$statePath = Join-Path $root 'extended-state.json'
$powerStatePath = Join-Path $root 'power-state.json'
$gpuStatePath = Join-Path $root 'gpu-panel-state.json'
$defenderCoreStatePath = Join-Path $root 'defender-core-state.json'
$defenderCoreBackupPath = Join-Path $root 'defender-core-backup'
$defenderCoreFolder = 'C:\Program Files\Windows Defender'
$defenderCoreRemoveScript = Join-Path $root 'remove-defender-core.ps1'
$defenderCoreTaskName = '\CodyRainy\RemoveDefenderCore'
$logPath = Join-Path $root 'extended.log'
$progressPath = Join-Path $root 'operation-progress.txt'
New-Item -ItemType Directory -Force -Path $root | Out-Null

function Write-Log([string]$Message) {
    $line = '{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date), $Message
    Add-Content -LiteralPath $logPath -Value $line
}

function Write-ProgressStatus([int]$Percent, [string]$Message) {
    if ($script:ApplyRamMeterActive -and $script:ApplyEstimatedRamMB -gt 0 -and $Message -notmatch 'Est\. RAM saved this run') {
        $Message = '{0} - Est. RAM saved this run: ~{1} MB.' -f $Message.TrimEnd(), $script:ApplyEstimatedRamMB
    }
    $line = '{0}|{1}' -f $Percent, $Message
    try {
        Set-Content -LiteralPath $progressPath -Value $line -Encoding ASCII -ErrorAction Stop
    } catch { }
    Write-Log ("PROGRESS {0}%: {1}" -f $Percent, $Message)
}

$script:Failures = New-Object System.Collections.Generic.List[string]
$script:ApplyRamMeterActive = $false
$script:ApplyEstimatedRamMB = 0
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

function Ensure-BackgroundRamState {
    if ($null -eq $script:state.BackgroundRam) {
        $value = [ordered]@{
            Prepared     = $false
            Applied      = $false
            EstimatedMB  = 0
            AppliedAt    = $null
            RestoredAt   = $null
            Services     = @()
        }
        if ($script:state -is [System.Collections.IDictionary]) {
            $script:state['BackgroundRam'] = $value
        } else {
            $script:state | Add-Member -NotePropertyName BackgroundRam -NotePropertyValue $value -Force
        }
    }
    $defaults = [ordered]@{
        Prepared    = $false
        Applied     = $false
        EstimatedMB = 0
        AppliedAt   = $null
        RestoredAt  = $null
        Services    = @()
    }
    foreach ($name in $defaults.Keys) {
        $has = if ($script:state.BackgroundRam -is [System.Collections.IDictionary]) {
            $script:state.BackgroundRam.Contains($name)
        } else {
            $null -ne $script:state.BackgroundRam.PSObject.Properties[$name]
        }
        if (-not $has) {
            if ($script:state.BackgroundRam -is [System.Collections.IDictionary]) {
                $script:state.BackgroundRam[$name] = $defaults[$name]
            } else {
                $script:state.BackgroundRam | Add-Member -NotePropertyName $name -NotePropertyValue $defaults[$name] -Force
            }
        }
    }
    if ($null -eq $script:state.BackgroundRam.Services) {
        if ($script:state.BackgroundRam -is [System.Collections.IDictionary]) {
            $script:state.BackgroundRam['Services'] = @()
        } else {
            $script:state.BackgroundRam | Add-Member -NotePropertyName Services -NotePropertyValue @() -Force
        }
    }
}

function Ensure-DebloatState {
    if ($null -eq $script:state.Debloat) {
        $value = [ordered]@{ Applied = $false; RamMB = 0; Values = @(); Tasks = @() }
        if ($script:state -is [System.Collections.IDictionary]) {
            $script:state['Debloat'] = $value
        } else {
            $script:state | Add-Member -NotePropertyName Debloat -NotePropertyValue $value -Force
        }
    }
    foreach ($name in 'Values', 'Tasks') {
        if ($null -eq $script:state.Debloat.$name) {
            if ($script:state.Debloat -is [System.Collections.IDictionary]) {
                $script:state.Debloat[$name] = @()
            } else {
                $script:state.Debloat | Add-Member -NotePropertyName $name -NotePropertyValue @() -Force
            }
        }
    }
    if ($null -eq $script:state.Debloat.RamMB) {
        if ($script:state.Debloat -is [System.Collections.IDictionary]) {
            $script:state.Debloat['RamMB'] = 0
        } else {
            $script:state.Debloat | Add-Member -NotePropertyName RamMB -NotePropertyValue 0 -Force
        }
    }
}

function Ensure-AppCleanupState {
    if ($null -eq $script:state.AppCleanup) {
        $value = [ordered]@{ Applied = $false; RamMB = 0; Removed = @() }
        if ($script:state -is [System.Collections.IDictionary]) {
            $script:state['AppCleanup'] = $value
        } else {
            $script:state | Add-Member -NotePropertyName AppCleanup -NotePropertyValue $value -Force
        }
    }
    if ($null -eq $script:state.AppCleanup.Removed) {
        if ($script:state.AppCleanup -is [System.Collections.IDictionary]) {
            $script:state.AppCleanup['Removed'] = @()
        } else {
            $script:state.AppCleanup | Add-Member -NotePropertyName Removed -NotePropertyValue @() -Force
        }
    }
    if ($null -eq $script:state.AppCleanup.RamMB) {
        if ($script:state.AppCleanup -is [System.Collections.IDictionary]) {
            $script:state.AppCleanup['RamMB'] = 0
        } else {
            $script:state.AppCleanup | Add-Member -NotePropertyName RamMB -NotePropertyValue 0 -Force
        }
    }
}

function Invoke-SafeDebloat([int]$ProgressStart = 40, [int]$ProgressEnd = 44) {
    $scale = {
        param([int]$Value)
        return $ProgressStart + [int](($ProgressEnd - $ProgressStart) * $Value / 100)
    }
    Ensure-DebloatState
    if ($script:state.Debloat.Applied) {
        Write-ProgressStatus (& $scale 100) 'Safe consumer/telemetry debloat is already applied.'
        return
    }

    $values = @(
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name = 'ContentDeliveryAllowed'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name = 'OemPreInstalledAppsEnabled'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name = 'PreInstalledAppsEnabled'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name = 'SilentInstalledAppsEnabled'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name = 'SoftLandingEnabled'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name = 'SystemPaneSuggestionsEnabled'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name = 'RotatingLockScreenEnabled'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name = 'RotatingLockScreenOverlayEnabled'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name = 'SubscribedContent-338388Enabled'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name = 'SubscribedContent-338389Enabled'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name = 'SubscribedContent-338393Enabled'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name = 'SubscribedContent-353694Enabled'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name = 'SubscribedContent-353696Enabled'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; Name = 'SubscribedContent-310093Enabled'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'Start_IrisRecommendations'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'Start_AccountNotifications'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'ShowSyncProviderNotifications'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'TaskbarMn'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'TaskbarDa'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; Name = 'ShowCopilotButton'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search'; Name = 'SearchHighlightsEnabled'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search'; Name = 'BingSearchEnabled'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo'; Name = 'Enabled'; Value = 0 }
        @{ Path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy'; Name = 'TailoredExperiencesWithDiagnosticDataEnabled'; Value = 0 }
        @{ Path = 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot'; Name = 'TurnOffWindowsCopilot'; Value = 1 }
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot'; Name = 'TurnOffWindowsCopilot'; Value = 1 }
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh'; Name = 'AllowNewsAndInterests'; Value = 0 }
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'; Name = 'AllowCortana'; Value = 0 }
    )

    $tasks = @(
        @{ Path = '\Microsoft\Windows\Application Experience\'; Name = 'Microsoft Compatibility Appraiser' }
        @{ Path = '\Microsoft\Windows\Application Experience\'; Name = 'ProgramDataUpdater' }
        @{ Path = '\Microsoft\Windows\Customer Experience Improvement Program\'; Name = 'Consolidator' }
        @{ Path = '\Microsoft\Windows\Customer Experience Improvement Program\'; Name = 'UsbCeip' }
        @{ Path = '\Microsoft\Windows\Feedback\Siuf\'; Name = 'DmClient' }
        @{ Path = '\Microsoft\Windows\Feedback\Siuf\'; Name = 'DmClientOnScenarioDownload' }
        @{ Path = '\Microsoft\Windows\DiskDiagnostic\'; Name = 'Microsoft-Windows-DiskDiagnosticDataCollector' }
        @{ Path = '\Microsoft\Windows\Autochk\'; Name = 'Proxy' }
        @{ Path = '\Microsoft\Windows\Maintenance\'; Name = 'WinSAT' }
        @{ Path = '\Microsoft\Windows\Windows Error Reporting\'; Name = 'QueueReporting' }
        @{ Path = '\Microsoft\Windows\PI\'; Name = 'Sqm-Tasks' }
    )

    $capturedValues = New-Object System.Collections.Generic.List[object]
    foreach ($item in $values) {
        $exists = Test-RegValue $item.Path $item.Name
        $oldValue = $null
        $kind = 'DWord'
        if ($exists) {
            $oldValue = Get-RegValue $item.Path $item.Name
            try {
                $key = Get-Item -LiteralPath $item.Path -ErrorAction Stop
                $kind = $key.GetValueKind($item.Name).ToString()
            } catch { }
        }
        $capturedValues.Add([ordered]@{
            Path    = $item.Path
            Name    = $item.Name
            Existed = [bool]$exists
            Value   = $oldValue
            Kind    = $kind
        })
    }

    $capturedTasks = New-Object System.Collections.Generic.List[object]
    foreach ($item in $tasks) {
        $task = Get-ScheduledTask -TaskPath $item.Path -TaskName $item.Name -ErrorAction SilentlyContinue
        if ($null -eq $task) { continue }
        $capturedTasks.Add([ordered]@{
            TaskPath      = $item.Path
            TaskName      = $item.Name
            OriginalState = [string]$task.State
            Changed       = $false
        })
    }

    $script:state.Debloat.Values = $capturedValues.ToArray()
    $script:state.Debloat.Tasks = $capturedTasks.ToArray()
    # Mark applied before changing anything so Restore can repair a partial run.
    $script:state.Debloat.Applied = $true
    if (-not (Save-ExtendedState)) {
        $script:state.Debloat.Applied = $false
        Add-Failure 'Could not save the safe debloat backup; no debloat changes were made.'
        Write-ProgressStatus (& $scale 100) 'Could not save the safe debloat backup; nothing was changed.'
        return
    }
    Write-ProgressStatus (& $scale 10) 'Saved previous consumer/telemetry settings.'

    $partial = $false
    $index = 0
    foreach ($item in $values) {
        $index++
        try {
            Set-RegDword $item.Path $item.Name ([long]$item.Value)
        } catch {
            $partial = $true
            Add-Failure "Could not set $($item.Name): $($_.Exception.Message)"
        }
        $percent = & $scale (10 + [int](60 * $index / [Math]::Max(1, $values.Count)))
        Write-ProgressStatus $percent "Applied consumer setting $($item.Name)."
    }

    $index = 0
    foreach ($task in $capturedTasks) {
        $index++
        if ($task.OriginalState -ne 'Disabled') {
            try {
                Disable-ScheduledTask -TaskPath $task.TaskPath -TaskName $task.TaskName -ErrorAction Stop | Out-Null
                $task.Changed = $true
            } catch {
                $partial = $true
                Write-Log "WARNING: Could not disable task $($task.TaskPath)$($task.TaskName): $($_.Exception.Message)"
            }
        }
        $percent = & $scale (70 + [int](20 * $index / [Math]::Max(1, $capturedTasks.Count)))
        Write-ProgressStatus $percent "Checked telemetry task $($task.TaskName)."
    }

    $script:state.Debloat.Applied = $true
    $script:state.Debloat.RamMB = if ($partial) { 0 } else { 35 }
    Save-ExtendedState
    if ($partial) {
        Write-ProgressStatus (& $scale 100) 'Safe consumer/telemetry debloat partially applied; some settings failed.'
    } else {
        Write-ProgressStatus (& $scale 100) 'Safe consumer/telemetry debloat applied.'
    }
}

function Restore-SafeDebloat {
    if ($null -eq $script:state.Debloat -or -not $script:state.Debloat.Applied) {
        return
    }
    $failuresBefore = $script:Failures.Count
    foreach ($item in @($script:state.Debloat.Values)) {
        try {
            if ($item.Existed) {
                if (-not (Test-Path -LiteralPath $item.Path)) {
                    New-Item -Path $item.Path -Force | Out-Null
                }
                $key = Get-Item -LiteralPath $item.Path -ErrorAction Stop
                $kind = [Microsoft.Win32.RegistryValueKind]$item.Kind
                $key.SetValue($item.Name, $item.Value, $kind)
            } else {
                Remove-ItemProperty -LiteralPath $item.Path -Name $item.Name -ErrorAction SilentlyContinue
            }
        } catch {
            Add-Failure "Could not restore $($item.Name): $($_.Exception.Message)"
        }
    }
    foreach ($task in @($script:state.Debloat.Tasks)) {
        if ($task.OriginalState -eq 'Disabled') { continue }
        try {
            Enable-ScheduledTask -TaskPath $task.TaskPath -TaskName $task.TaskName -ErrorAction Stop | Out-Null
        } catch {
            Add-Failure "Could not re-enable task $($task.TaskName): $($_.Exception.Message)"
        }
    }
    if ($script:Failures.Count -eq $failuresBefore) {
        $script:state.Debloat.Applied = $false
        $script:state.Debloat.RamMB = 0
    }
}

function Remove-ConsumerApps([int]$ProgressStart = 47, [int]$ProgressEnd = 52) {
    $scale = {
        param([int]$Value)
        return $ProgressStart + [int](($ProgressEnd - $ProgressStart) * $Value / 100)
    }
    Ensure-AppCleanupState
    if ($script:state.AppCleanup.Applied) {
        Write-ProgressStatus (& $scale 100) 'Optional consumer apps were already removed.'
        return
    }

    $names = @(
        'Microsoft.BingWeather'
        'Microsoft.BingNews'
        'Microsoft.Windows.Photos'
        'Microsoft.WindowsCalculator'
        'Microsoft.WindowsCamera'
        'Microsoft.WindowsAlarms'
        'Microsoft.WindowsCommunicationsApps'
        'Microsoft.Paint'
        'Microsoft.ScreenSketch'
        'Microsoft.WindowsSoundRecorder'
        'Microsoft.ZuneMusic'
        'Microsoft.MicrosoftSolitaireCollection'
        'Microsoft.MicrosoftOfficeHub'
        'Clipchamp.Clipchamp'
        'MicrosoftTeams'
        'Microsoft.SkypeApp'
        'Microsoft.WindowsMaps'
        'Microsoft.People'
        'Microsoft.WindowsFeedbackHub'
        'Microsoft.GetHelp'
        'Microsoft.Getstarted'
        'Microsoft.Microsoft3DViewer'
        'Microsoft.Print3D'
        'Microsoft.MixedReality.Portal'
        'Microsoft.Office.OneNote'
        'Microsoft.Todos'
        'Microsoft.YourPhone'
        'Microsoft.Copilot'
    )

    $removed = New-Object System.Collections.Generic.List[object]
    $removalFailed = $false
    Write-ProgressStatus (& $scale 5) 'Removing optional consumer apps...'

    $index = 0
    foreach ($name in $names) {
        $index++
        $packages = @(Get-AppxPackage -Name $name -ErrorAction SilentlyContinue)
        foreach ($package in $packages) {
            try {
                Remove-AppxPackage -Package $package.PackageFullName -ErrorAction Stop
                $removed.Add([ordered]@{
                    Name            = $package.Name
                    PackageFullName = $package.PackageFullName
                })
                Write-Log "Removed optional app $($package.Name)."
            } catch {
                $removalFailed = $true
                Add-Failure "Could not remove $($package.Name): $($_.Exception.Message)"
            }
        }
        $percent = & $scale (5 + [int](90 * $index / [Math]::Max(1, $names.Count)))
        Write-ProgressStatus $percent "Checked $name."
    }

    $script:state.AppCleanup.Removed = $removed.ToArray()
    $script:state.AppCleanup.Applied = ($removed.Count -gt 0 -or -not $removalFailed)
    $script:state.AppCleanup.RamMB = if ($removed.Count -gt 0 -and -not $removalFailed) { 10 } else { 0 }
    Save-ExtendedState
    if ($removalFailed) {
        Write-ProgressStatus (& $scale 100) "Optional app cleanup finished with errors. Removed $($removed.Count) package(s)."
    } else {
        Write-ProgressStatus (& $scale 100) "Optional app cleanup finished. Removed $($removed.Count) package(s)."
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

function Get-ServiceStartInfo([string]$Name) {
    $key = "HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
    if (-not (Test-Path -LiteralPath $key)) { return $null }
    $start = Get-RegValue $key 'Start'
    if ($null -eq $start) { return $null }
    $delayed = Get-RegValue $key 'DelayedAutostart'
    return [pscustomobject]@{
        Exists           = $true
        Start            = [int]$start
        DelayedAutoStart = if ($null -ne $delayed) { [int]$delayed } else { $null }
        DelayedExists    = ($null -ne $delayed)
    }
}

function Set-ServiceStartExact([string]$Name, [int]$Start, $DelayedAutoStart, [bool]$DelayedExists) {
    $key = "HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
    if (-not (Test-Path -LiteralPath $key)) { return $false }
    $startArg = switch ($Start) {
        0 { 'boot' }
        1 { 'system' }
        2 { if ($DelayedExists -and [int]$DelayedAutoStart -eq 1) { 'delayed-auto' } else { 'auto' } }
        3 { 'demand' }
        4 { 'disabled' }
        default { $null }
    }
    if ($null -eq $startArg) { return $false }
    try {
        $sc = Join-Path $env:SystemRoot 'System32\sc.exe'
        & $sc config $Name start= $startArg 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) {
            Set-ItemProperty -LiteralPath $key -Name 'Start' -Value $Start -Type DWord -Force -ErrorAction Stop
            $script:RebootRequired = $true
        }
    } catch {
        Add-Failure "Could not set ${Name} startup to $Start`: $($_.Exception.Message)"
        return $false
    }
    try {
        if ($DelayedExists) {
            Set-ItemProperty -LiteralPath $key -Name 'DelayedAutostart' -Value ([int]$DelayedAutoStart) -Type DWord -Force -ErrorAction Stop
        } else {
            Remove-ItemProperty -LiteralPath $key -Name 'DelayedAutostart' -ErrorAction SilentlyContinue
        }
    } catch {
        Add-Failure "Could not restore the delayed autostart flag for ${Name}: $($_.Exception.Message)"
        return $false
    }
    $current = Get-RegValue $key 'Start'
    $delayedNow = Get-RegValue $key 'DelayedAutostart'
    $delayedOk = if ($DelayedExists) {
        $null -ne $delayedNow -and [int]$delayedNow -eq [int]$DelayedAutoStart
    } else {
        $null -eq $delayedNow
    }
    return ($null -ne $current -and [int]$current -eq $Start -and $delayedOk)
}

function Save-ExtendedState {
    try {
        $json = $script:state | ConvertTo-Json -Depth 8
        $tmp = "$statePath.tmp"
        Set-Content -LiteralPath $tmp -Value $json -Encoding UTF8 -ErrorAction Stop
        Move-Item -LiteralPath $tmp -Destination $statePath -Force -ErrorAction Stop
        return $true
    } catch {
        Add-Failure "Could not save the extended backup: $($_.Exception.Message)"
        return $false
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

function Get-BackgroundRamServiceCatalog {
    return @(
        [pscustomobject]@{ Name = 'WSearch';        DisplayName = 'Windows Search';                 EstimateMB = 55; Breaks = 'search indexing, Start menu search, File Explorer search, and StartAllBack search' }
        [pscustomobject]@{ Name = 'CDPSvc';         DisplayName = 'Connected Devices Platform';     EstimateMB = 5;  Breaks = 'Phone Link, nearby sharing, and some connected-device features' }
        [pscustomobject]@{ Name = 'CDPUserSvc*';    DisplayName = 'Connected Devices (user)';       EstimateMB = 8;  Breaks = 'Phone Link, nearby sharing, and some connected-device features' }
        [pscustomobject]@{ Name = 'WpnService';     DisplayName = 'Push Notifications';             EstimateMB = 3;  Breaks = 'toast notifications and some app notifications' }
        [pscustomobject]@{ Name = 'WpnUserService*';DisplayName = 'Push Notifications (user)';      EstimateMB = 8;  Breaks = 'toast notifications and some app notifications' }
        [pscustomobject]@{ Name = 'cbdhsvc*';       DisplayName = 'Clipboard History';              EstimateMB = 8;  Breaks = 'Win+V clipboard history and clipboard sync; normal copy/paste still works' }
        [pscustomobject]@{ Name = 'NPSMSvc*';       DisplayName = 'Now Playing';                    EstimateMB = 5;  Breaks = 'media controls in Quick Settings; audio still plays' }
        [pscustomobject]@{ Name = 'DiagTrack';      DisplayName = 'Diagnostics & Telemetry';        EstimateMB = 8;  Breaks = 'feedback, diagnostics, and telemetry' }
        [pscustomobject]@{ Name = 'SDRSVC';         DisplayName = 'Windows Backup';                 EstimateMB = 3;  Breaks = 'scheduled Windows Backup jobs' }
        [pscustomobject]@{ Name = 'TrkWks';         DisplayName = 'Distributed Link Tracking';      EstimateMB = 5;  Breaks = 'tracking links between files and shortcuts' }
        [pscustomobject]@{ Name = 'PcaSvc';         DisplayName = 'Program Compatibility Assistant'; EstimateMB = 3; Breaks = 'compatibility prompts and automatic compatibility fixes' }
        [pscustomobject]@{ Name = 'DPS';            DisplayName = 'Diagnostic Policy Service';      EstimateMB = 5;  Breaks = 'troubleshooters and automatic problem detection' }
        [pscustomobject]@{ Name = 'WdiSystemHost';  DisplayName = 'Diagnostic System Host';         EstimateMB = 2;  Breaks = 'diagnostic troubleshooting sessions' }
        [pscustomobject]@{ Name = 'WerSvc';         DisplayName = 'Windows Error Reporting';        EstimateMB = 2;  Breaks = 'automatic error reports and crash reporting' }
    )
}

function Test-BackgroundRamServiceName([string]$Name) {
    if (-not $Name) { return $false }
    $exact = @(
        'WSearch', 'CDPSvc', 'WpnService', 'DiagTrack', 'SDRSVC', 'TrkWks',
        'PcaSvc', 'DPS', 'WdiSystemHost', 'WerSvc',
        'CDPUserSvc', 'WpnUserService', 'cbdhsvc', 'NPSMSvc'
    )
    if ($exact -contains $Name) { return $true }
    foreach ($prefix in 'CDPUserSvc_', 'WpnUserService_', 'cbdhsvc_', 'NPSMSvc_') {
        if ($Name.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    }
    return $false
}

function Disable-BackgroundRamServices([int]$ProgressStart = 0, [int]$ProgressEnd = 100) {
    $scale = {
        param([int]$Value)
        return $ProgressStart + [int](($ProgressEnd - $ProgressStart) * $Value / 100)
    }
    if ($script:state.BackgroundRam.Prepared -and @($script:state.BackgroundRam.Services).Count -gt 0) {
        if (-not $script:state.BackgroundRam.Applied) {
            Add-Failure 'A previous Background RAM run did not finish. Turn Background RAM Tweaks OFF to restore the saved services, then turn it ON again.'
            Write-ProgressStatus (& $scale 100) 'Background RAM is incomplete. Turn it OFF to restore, then ON again.'
            return
        }
        $estimated = [int]$script:state.BackgroundRam.EstimatedMB
        Set-RegDword 'HKLM:\SOFTWARE\CodyRainy\ExplorerGameMode' 'BackgroundRamApplied' 1
        if ([int](Get-RegValue 'HKLM:\SOFTWARE\CodyRainy\ExplorerGameMode' 'BackgroundRamApplied') -ne 1) {
            Add-Failure 'Could not set the Background RAM state marker.'
            Write-ProgressStatus (& $scale 100) 'Could not set the Background RAM state marker.'
            return
        }
        Write-Log 'Background RAM Tweaks were already prepared; keeping the original backup.'
        Write-ProgressStatus (& $scale 100) "Background RAM Tweaks are already ON. Estimated RAM savings: ~$estimated MB. Turn them OFF to restore the original startup types."
        return
    }

    $catalog = Get-BackgroundRamServiceCatalog
    $entries = New-Object System.Collections.Generic.List[object]
    $estimated = 0

    foreach ($item in $catalog) {
        $services = @(Get-Service -Name $item.Name -ErrorAction SilentlyContinue)
        if ($services.Count -eq 0) {
            $entries.Add([ordered]@{
                Name = $item.Name
                DisplayName = $item.DisplayName
                Existed = $false
                OriginalStart = $null
                OriginalDelayedAutoStart = $null
                OriginalDelayedExists = $false
                WasRunning = $false
                Changed = $false
                Result = 'Not installed; skipped'
                EstimateMB = 0
            })
            continue
        }

        $patternCounted = $false
        $isUserPattern = $item.Name.Contains('*')
        if ($isUserPattern) {
            $templateName = $item.Name.TrimEnd('*')
            $templateInfo = Get-ServiceStartInfo $templateName
            if ($templateInfo -and -not ($services.Name -contains $templateName)) {
                $entries.Add([ordered]@{
                    Name = $templateName
                    DisplayName = "$($item.DisplayName) (template)"
                    Existed = $true
                    OriginalStart = [int]$templateInfo.Start
                    OriginalDelayedAutoStart = $templateInfo.DelayedAutoStart
                    OriginalDelayedExists = [bool]$templateInfo.DelayedExists
                    WasRunning = $false
                    Changed = ([int]$templateInfo.Start -ne 4)
                    Result = ''
                    EstimateMB = 0
                })
            }
        }
        foreach ($svc in $services) {
            $info = Get-ServiceStartInfo $svc.Name
            if (-not $info) { continue }
            $wasRunning = ($svc.Status -eq 'Running')
            $changed = ($info.Start -ne 4) -and ($isUserPattern -or -not ($info.Start -eq 3 -and -not $wasRunning))
            $countEstimate = $changed -and ($wasRunning -or $info.Start -in @(0, 1, 2))
            $entryEstimate = 0
            if ($countEstimate -and -not $patternCounted) {
                $entryEstimate = [int]$item.EstimateMB
                $estimated += $entryEstimate
                $patternCounted = $true
            }
            $entries.Add([ordered]@{
                Name = $svc.Name
                DisplayName = $item.DisplayName
                Existed = $true
                OriginalStart = [int]$info.Start
                OriginalDelayedAutoStart = $info.DelayedAutoStart
                OriginalDelayedExists = [bool]$info.DelayedExists
                WasRunning = $wasRunning
                Changed = $changed
                Result = ''
                EstimateMB = $entryEstimate
            })
        }
    }

    $script:state.BackgroundRam.Prepared = $true
    $script:state.BackgroundRam.Applied = $false
    $script:state.BackgroundRam.EstimatedMB = $estimated
    $script:state.BackgroundRam.Services = $entries.ToArray()
    if (-not (Save-ExtendedState)) {
        Write-ProgressStatus (& $scale 100) 'Could not save the background RAM backup; no services were changed.'
        return
    }
    Set-RegDword 'HKLM:\SOFTWARE\CodyRainy\ExplorerGameMode' 'BackgroundRamApplied' 1
    if ([int](Get-RegValue 'HKLM:\SOFTWARE\CodyRainy\ExplorerGameMode' 'BackgroundRamApplied') -ne 1) {
        Add-Failure 'Could not set the Background RAM state marker; no services were changed.'
        Write-ProgressStatus (& $scale 100) 'Could not set the Background RAM state marker; no services were changed.'
        return
    }
    Write-ProgressStatus (& $scale 10) "Saved original startup types. Estimated RAM savings: ~$estimated MB."

    $failed = $false
    $index = 0
    foreach ($entry in $entries) {
        $index++
        $percent = & $scale (20 + [int](60 * $index / [Math]::Max(1, $entries.Count)))
        if (-not $entry.Existed) {
            $entry.Result = 'Not installed; skipped'
            continue
        }
        if (-not (Test-BackgroundRamServiceName $entry.Name)) {
            $entry.Result = 'Unexpected service name; skipped'
            Write-Log "WARNING: Ignoring unexpected service name in the background RAM backup: $($entry.Name)"
            continue
        }
        if (-not $entry.Changed) {
            $entry.Result = 'Already disabled or idle; left unchanged'
            continue
        }

        Write-ProgressStatus $percent "Disabling $($entry.DisplayName)... Estimated RAM savings: ~$estimated MB."
        $ok = Set-ServiceStartExact $entry.Name 4 $null $false
        if (-not $ok) {
            $entry.Result = 'Could not disable'
            $failed = $true
            Add-Failure "Could not disable $($entry.Name)."
            continue
        }

        $svc = Get-Service -Name $entry.Name -ErrorAction SilentlyContinue
        if ($svc -and $svc.Status -ne 'Stopped') {
            try {
                Stop-Service -Name $entry.Name -Force -ErrorAction Stop
                Write-Log "Stopped $($entry.Name)."
            } catch {
                Write-Log "WARNING: Could not stop $($entry.Name): $($_.Exception.Message)"
                $script:RebootRequired = $true
            }
        }
        $entry.Result = 'Disabled'
    }

    if ($failed) {
        $script:state.BackgroundRam.Applied = $false
        Save-ExtendedState
        Write-ProgressStatus (& $scale 100) 'Background RAM is incomplete. Turn it OFF to restore the saved services, then ON again.'
        return
    }

    $script:state.BackgroundRam.Applied = $true
    $script:state.BackgroundRam.AppliedAt = (Get-Date).ToUniversalTime().ToString('o')
    Save-ExtendedState
    if ($script:RebootRequired) {
        Write-ProgressStatus (& $scale 100) "Background RAM Tweaks ON. Estimated RAM savings: ~$estimated MB. Restart Windows to finish."
    } else {
        Write-ProgressStatus (& $scale 100) "Background RAM Tweaks ON. Estimated RAM savings: ~$estimated MB."
    }
}

function Enable-BackgroundRamServices([int]$ProgressStart = 0, [int]$ProgressEnd = 100) {
    $scale = {
        param([int]$Value)
        return $ProgressStart + [int](($ProgressEnd - $ProgressStart) * $Value / 100)
    }
    $entries = @($script:state.BackgroundRam.Services)
    if (-not $script:state.BackgroundRam.Prepared) {
        Write-Log 'No saved background RAM backup; nothing to restore.'
        Add-Failure 'No saved Background RAM Tweaks backup was found; no services were restored.'
        Write-ProgressStatus (& $scale 100) 'No saved Background RAM Tweaks backup; nothing was changed.'
        try { Remove-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\CodyRainy\ExplorerGameMode' -Name 'BackgroundRamApplied' -ErrorAction SilentlyContinue } catch { }
        return
    }
    if ($entries.Count -eq 0) {
        $script:state.BackgroundRam.Prepared = $false
        $script:state.BackgroundRam.Applied = $false
        $null = Save-ExtendedState
        try { Remove-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\CodyRainy\ExplorerGameMode' -Name 'BackgroundRamApplied' -ErrorAction SilentlyContinue } catch { }
        Add-Failure 'The Background RAM Tweaks backup is empty; the toggle was reset. Turn it ON again to recapture the services.'
        Write-ProgressStatus (& $scale 100) 'The Background RAM Tweaks backup is empty. The toggle was reset to OFF.'
        return
    }

    $index = 0
    $restoreFailed = $false
    foreach ($entry in $entries) {
        $index++
        if (-not $entry.Existed) { continue }
        if (-not (Test-BackgroundRamServiceName $entry.Name)) {
            Write-Log "WARNING: Ignoring unexpected service name in the background RAM backup: $($entry.Name)"
            continue
        }
        $originalStart = [int]$entry.OriginalStart
        if ($originalStart -notin 2, 3, 4) {
            Write-Log "WARNING: Invalid saved startup type for $($entry.Name); skipped."
            Add-Failure "Invalid saved startup type for $($entry.Name)."
            $restoreFailed = $true
            continue
        }
        $originalDelayed = $entry.OriginalDelayedAutoStart
        if ($null -ne $originalDelayed -and [int]$originalDelayed -notin 0, 1) { $originalDelayed = 0 }
        if (-not (Test-Path -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$($entry.Name)")) {
            Write-Log "WARNING: $($entry.Name) is no longer installed; skipped."
            continue
        }
        $percent = & $scale (10 + [int](80 * $index / [Math]::Max(1, $entries.Count)))
        Write-ProgressStatus $percent "Restoring $($entry.DisplayName)..."
        $ok = Set-ServiceStartExact $entry.Name $originalStart $originalDelayed ([bool]$entry.OriginalDelayedExists)
        if (-not $ok) {
            Add-Failure "Could not restore $($entry.Name)."
            $restoreFailed = $true
            continue
        }
        if ([bool]$entry.WasRunning -and $originalStart -ne 4) {
            $svc = Get-Service -Name $entry.Name -ErrorAction SilentlyContinue
            if ($svc -and $svc.Status -ne 'Running') {
                try {
                    Start-Service -Name $entry.Name -ErrorAction Stop
                    Write-Log "Started $($entry.Name)."
                } catch {
                    Write-Log "WARNING: Could not start $($entry.Name): $($_.Exception.Message)"
                    Add-Failure "Could not start $($entry.Name) after restoring its startup type."
                    $script:RebootRequired = $true
                    $restoreFailed = $true
                }
            }
        } elseif ($originalStart -eq 4 -and -not [bool]$entry.WasRunning) {
            Stop-Service -Name $entry.Name -Force -ErrorAction SilentlyContinue
        }
    }

    if ($restoreFailed) {
        $script:state.BackgroundRam.Prepared = $true
        $script:state.BackgroundRam.Applied = $true
        Save-ExtendedState
        Set-RegDword 'HKLM:\SOFTWARE\CodyRainy\ExplorerGameMode' 'BackgroundRamApplied' 1
        Write-ProgressStatus (& $scale 100) 'Background RAM Tweaks OFF could not restore every service. The backup was kept; try again or check the log.'
        return
    }

    $script:state.BackgroundRam.Prepared = $false
    $script:state.BackgroundRam.Applied = $false
    $script:state.BackgroundRam.RestoredAt = (Get-Date).ToUniversalTime().ToString('o')
    if (-not (Save-ExtendedState)) {
        Write-ProgressStatus (& $scale 100) 'Services were restored, but the backup could not be updated. The toggle was left ON so you can retry.'
        return
    }
    try { Remove-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\CodyRainy\ExplorerGameMode' -Name 'BackgroundRamApplied' -ErrorAction SilentlyContinue } catch { }
    Write-ProgressStatus (& $scale 100) 'Background RAM Tweaks OFF. Original startup types restored and services that were running before were started again.'
}

function Get-GpuPanelTarget {
    $candidates = @(
        [pscustomobject]@{ Vendor = 'NVIDIA'; Service = 'NVDisplay.ContainerLocalSystem'; Label = 'NVIDIA Control Panel'; ProcessNames = @('NVDisplay.Container'); TypicalMB = 120 }
        [pscustomobject]@{ Vendor = 'NVIDIA'; Service = 'NvContainerLocalSystem'; Label = 'NVIDIA Container'; ProcessNames = @('nvcontainer'); TypicalMB = 80 }
        [pscustomobject]@{ Vendor = 'AMD'; Service = 'AMD External Events Utility'; Label = 'AMD Radeon Software'; ProcessNames = @('atiesrxx'); TypicalMB = 20 }
        [pscustomobject]@{ Vendor = 'AMD'; Service = 'AMD Crash Defender Service'; Label = 'AMD Graphics Service'; ProcessNames = @('amdfendrsr'); TypicalMB = 10 }
        [pscustomobject]@{ Vendor = 'Intel'; Service = 'igfxCUIService'; Label = 'Intel Graphics Command Center'; ProcessNames = @('igfxCUIService'); TypicalMB = 20 }
        [pscustomobject]@{ Vendor = 'Intel'; Service = 'Intel(R) Graphics Command Center Service'; Label = 'Intel Graphics Command Center'; ProcessNames = @('igfxCUIService'); TypicalMB = 20 }
    )
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$($candidate.Service)") {
            return $candidate
        }
    }
    return $null
}

function Test-GpuPanelServiceName([string]$Name) {
    if (-not $Name) { return $false }
    $known = @(
        'NVDisplay.ContainerLocalSystem',
        'NvContainerLocalSystem',
        'AMD External Events Utility',
        'AMD Crash Defender Service',
        'igfxCUIService',
        'Intel(R) Graphics Command Center Service'
    )
    return ($known -contains $Name)
}

function Get-GpuPanelMemoryMB($Target) {
    $total = 0
    foreach ($name in $Target.ProcessNames) {
        Get-Process -Name $name -ErrorAction SilentlyContinue | ForEach-Object { $total += $_.WorkingSet64 }
    }
    $mb = [math]::Round($total / 1MB, 0)
    if ($mb -le 0) { $mb = [int]$Target.TypicalMB }
    return [int]$mb
}

function Disable-GpuPanelService {
    $target = Get-GpuPanelTarget
    if (-not $target) {
        Add-Failure 'No supported GPU control panel service was found.'
        return
    }
    $info = Get-ServiceStartInfo $target.Service
    if (-not $info) {
        Add-Failure "Could not read the $($target.Service) service."
        return
    }
    $existingGpuState = $null
    if (Test-Path -LiteralPath $gpuStatePath) {
        try { $existingGpuState = Get-Content -LiteralPath $gpuStatePath -Raw | ConvertFrom-Json } catch { $existingGpuState = $null }
    }
    if ($existingGpuState -and $existingGpuState.Applied -and [int]$info.Start -eq 4) {
        $existingEstimate = [int]$existingGpuState.EstimatedMB
        Write-Log 'GPU control panel service is already disabled; keeping the original state.'
        Write-ProgressStatus 100 "GPU control panel service is already OFF. Estimated RAM savings: ~$existingEstimate MB. Turn it ON to restore $($target.Label)."
        return
    }
    $svc = Get-Service -Name $target.Service -ErrorAction SilentlyContinue
    $estimated = Get-GpuPanelMemoryMB $target
    $gpuState = [ordered]@{
        Applied                 = $true
        Vendor                  = $target.Vendor
        Label                   = $target.Label
        Service                 = $target.Service
        OriginalStart           = [int]$info.Start
        OriginalDelayedAutoStart = $info.DelayedAutoStart
        OriginalDelayedExists   = [bool]$info.DelayedExists
        WasRunning              = [bool]($svc -and $svc.Status -eq 'Running')
        EstimatedMB             = $estimated
        DisabledAt              = (Get-Date).ToUniversalTime().ToString('o')
    }
    try {
        Set-Content -LiteralPath $gpuStatePath -Value ($gpuState | ConvertTo-Json -Depth 5) -Encoding UTF8 -ErrorAction Stop
    } catch {
        Add-Failure "Could not save the GPU control panel backup: $($_.Exception.Message)"
        Write-ProgressStatus 100 'Could not save the GPU backup; no service was changed.'
        return
    }

    Write-ProgressStatus 30 "Disabling $($target.Label) service... Estimated RAM savings: ~$estimated MB."
    if (-not (Set-ServiceStartExact $target.Service 4 $null $false)) {
        Add-Failure "Could not disable $($target.Service)."
        return
    }
    if ($svc -and $svc.Status -ne 'Stopped') {
        try {
            Stop-Service -Name $target.Service -Force -ErrorAction Stop
            Write-Log "Stopped $($target.Service)."
        } catch {
            Write-Log "WARNING: Could not stop $($target.Service): $($_.Exception.Message)"
            $script:RebootRequired = $true
        }
    }
    Write-ProgressStatus 100 "GPU control panel service OFF. Estimated RAM savings: ~$estimated MB. Games still render; turn it ON to restore $($target.Label)."
}

function Enable-GpuPanelService {
    $target = Get-GpuPanelTarget
    $gpuState = $null
    if (Test-Path -LiteralPath $gpuStatePath) {
        try { $gpuState = Get-Content -LiteralPath $gpuStatePath -Raw | ConvertFrom-Json } catch { $gpuState = $null }
    }
    if ($gpuState -and $gpuState.Service -and -not (Test-GpuPanelServiceName $gpuState.Service)) {
        Write-Log "WARNING: Ignoring unexpected GPU service name in the backup: $($gpuState.Service)"
        $gpuState = $null
    }
    $service = if ($gpuState -and $gpuState.Service) { $gpuState.Service } elseif ($target) { $target.Service } else { $null }
    if (-not $service) {
        Add-Failure 'No supported GPU control panel service was found.'
        return
    }
    if (-not (Test-Path -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\$service")) {
        if ($target -and $target.Service -ne $service) {
            Write-Log "Saved GPU service $service is gone; using $($target.Service)."
            $gpuState = $null
            $service = $target.Service
        } else {
            Add-Failure "The $service service is no longer installed."
            return
        }
    }

    if ($gpuState -and $gpuState.Service) {
        $restoreStart = [int]$gpuState.OriginalStart
        if ($restoreStart -notin 2, 3, 4) { $restoreStart = 2 }
        $restoreDelayed = $gpuState.OriginalDelayedAutoStart
        $restoreDelayedExists = [bool]$gpuState.OriginalDelayedExists
        if ($restoreStart -eq 4) {
            # The service was already disabled before the app first touched it.
            # Clicking ON is an explicit request to enable it, so use Automatic.
            $restoreStart = 2
            $restoreDelayed = $null
            $restoreDelayedExists = $false
        }
        $ok = Set-ServiceStartExact $gpuState.Service $restoreStart $restoreDelayed $restoreDelayedExists
        if (-not $ok) {
            Add-Failure "Could not restore $($gpuState.Service)."
            return
        }
        $svc = Get-Service -Name $gpuState.Service -ErrorAction SilentlyContinue
        if ($restoreStart -ne 4 -and $svc -and $svc.Status -ne 'Running') {
            try {
                Start-Service -Name $gpuState.Service -ErrorAction Stop
                Write-Log "Started $($gpuState.Service)."
            } catch {
                Write-Log "WARNING: Could not start $($gpuState.Service): $($_.Exception.Message)"
                Add-Failure "Could not start $($gpuState.Service) after restoring its startup type."
                $script:RebootRequired = $true
            }
        }
    } else {
        $info = Get-ServiceStartInfo $service
        if (-not $info) {
            Add-Failure "Could not read the $service service."
            return
        }
        if ([int]$info.Start -eq 4) {
            if (-not (Set-ServiceStartExact $service 2 $null $false)) {
                Add-Failure "Could not enable $service."
                return
            }
        }
        $svc = Get-Service -Name $service -ErrorAction SilentlyContinue
        if ($svc -and $svc.Status -ne 'Running') {
            try {
                Start-Service -Name $service -ErrorAction Stop
                Write-Log "Started $service."
            } catch {
                Write-Log "WARNING: Could not start ${service}: $($_.Exception.Message)"
                Add-Failure "Could not start $service."
                $script:RebootRequired = $true
            }
        }
    }

    Remove-Item -LiteralPath $gpuStatePath -ErrorAction SilentlyContinue
    Write-ProgressStatus 100 'GPU control panel service ON. The control panel service was restored and started.'
}

function Invoke-Apply {
    $script:ApplyRamMeterActive = $true
    $script:ApplyEstimatedRamMB = 0
    Write-ProgressStatus 0 'Starting LowLatency/RAMTweaks...'
    $state = $null
    $existingRam = $null
    $existingTextInput = $null
    $runKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
    if (Test-Path -LiteralPath $statePath) {
        try {
            $existing = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
            if ($existing.BackgroundRam) { $existingRam = $existing.BackgroundRam }
            if ($existing.TextInput) { $existingTextInput = $existing.TextInput }
            if ($existing.Applied) {
                Write-Log 'Keeping the original extended backup from the first apply.'
                $state = $existing
            }
        } catch {
            Add-Failure 'The existing extended backup could not be read; no changes were made.'
            Write-ProgressStatus 100 'The extended backup could not be read; nothing was changed.'
            return
        }
    }

    if (-not $state) {
        $ramState = $existingRam
        if (-not $ramState) {
            $ramState = [ordered]@{
                Prepared    = $false
                Applied     = $false
                EstimatedMB = 0
                AppliedAt   = $null
                RestoredAt  = $null
                Services    = @()
            }
        }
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
            TextInput = if ($existingTextInput) { $existingTextInput } else { [ordered]@{ DisabledByProfile = $false } }
            BackgroundRam = $ramState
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
        $script:state = $state
        if (-not (Save-ExtendedState)) {
            Write-ProgressStatus 100 'Could not save the extended backup; no tweaks were applied.'
            return
        }
        Write-Log 'Captured extended backup.'
    }
    Write-ProgressStatus 10 'Saved the previous settings.'

    $script:state = $state
    Ensure-WebView2State
    Ensure-TextInputState
    Ensure-BackgroundRamState
    Ensure-DebloatState
    Ensure-AppCleanupState
    $webviewWasDisabled = [bool]$state.WebView2.Disabled
    $textInputWasDisabled = [bool]$state.TextInput.DisabledByProfile
    $ramWasPrepared = [bool]$state.BackgroundRam.Prepared
    $debloatWasApplied = [bool]$state.Debloat.Applied
    $appCleanupWasApplied = [bool]$state.AppCleanup.Applied
    Write-ProgressStatus 15 'Configuring Edge WebView2...'

    if ($RemoveWebView2) {
        Disable-WebView2
        if (-not $webviewWasDisabled -and $state.WebView2.Disabled) {
            $script:ApplyEstimatedRamMB += 75
        }
    } elseif ($state.WebView2.Disabled) {
        Write-Log 'Edge WebView2 was previously disabled; re-enabling because removal was declined.'
        Enable-WebView2
    }
    Write-ProgressStatus 25 'Edge WebView2 configured.'

    if ($DisableTextInput) {
        Write-ProgressStatus 30 'Disabling text input and taskbar search for RAM savings...'
        Write-Log 'Disabling Text Input Management Service, TextInputHost.exe, and SearchHost.exe.'
        $textInputRam = Disable-TextInput
        if ($textInputRam -gt 0) {
            $state.TextInput.DisabledByProfile = $true
            if (-not $textInputWasDisabled) {
                $script:ApplyEstimatedRamMB += $textInputRam
            }
            Write-ProgressStatus 32 "Text input and taskbar search disabled. Estimated savings: ~$textInputRam MB."
        } else {
            Write-ProgressStatus 32 'Text input could not be disabled; no RAM estimate was added.'
        }
    }

    if ($DisableBackgroundRam) {
        Write-ProgressStatus 33 'Disabling optional background services for RAM...'
        Write-Log 'Disabling optional background RAM services as part of Apply.'
        Disable-BackgroundRamServices -ProgressStart 33 -ProgressEnd 35
        if (-not $ramWasPrepared -and $state.BackgroundRam.Applied) {
            $script:ApplyEstimatedRamMB += [int]$state.BackgroundRam.EstimatedMB
        }
        Write-ProgressStatus 36 'Background RAM services configured.'
    }

    Write-Log 'Applying BCD clock settings.'
    & bcdedit /deletevalue useplatformclock 2>$null | Out-Null
    & bcdedit /set useplatformtick no | Out-Null
    & bcdedit /set disabledynamictick yes | Out-Null

    Write-ProgressStatus 38 'Applying process priority overrides...'
    Write-Log 'Applying process priority overrides.'
    foreach ($item in $ifeoValues) {
        $path = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\$($item.Exe)\PerfOptions"
        Set-RegDword $path $item.Name $item.Value
    }

    if ($SafeDebloat) {
        Write-ProgressStatus 39 'Applying safe consumer/telemetry debloat...'
        Write-Log 'Applying safe consumer/telemetry debloat.'
        Invoke-SafeDebloat -ProgressStart 40 -ProgressEnd 43
        if (-not $debloatWasApplied -and $state.Debloat.Applied) {
            $debloatRam = [int]$state.Debloat.RamMB
            if ($debloatRam -gt 0) {
                $script:ApplyEstimatedRamMB += $debloatRam
            }
        }
        Write-ProgressStatus 44 'Safe consumer/telemetry debloat configured.'
    }

    Write-ProgressStatus 45 'Configuring svchost service splitting...'
    Write-Log 'Disabling svchost service splitting.'
    try {
        Set-RegDword 'HKLM:\SYSTEM\CurrentControlSet\Control' 'SvcHostSplitThresholdInKB' 4294967295
    } catch {
        Add-Failure "Could not disable svchost service splitting: $($_.Exception.Message)"
    }

    if ($RemoveConsumerApps) {
        Write-ProgressStatus 46 'Removing optional consumer apps...'
        Write-Log 'Removing optional consumer apps.'
        Remove-ConsumerApps -ProgressStart 47 -ProgressEnd 52
        if (-not $appCleanupWasApplied -and $state.AppCleanup.Applied) {
            $appCleanupRam = [int]$state.AppCleanup.RamMB
            if ($appCleanupRam -gt 0) {
                $script:ApplyEstimatedRamMB += $appCleanupRam
            }
        }
        if ($state.AppCleanup.Applied) {
            Write-ProgressStatus 53 'Optional consumer app cleanup complete.'
        } else {
            Write-ProgressStatus 53 'Optional consumer app cleanup was skipped or failed.'
        }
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
            if ($process.ExitCode -in 0, 3010, 1638) {
                $state.VcInstalled = $true
                if ($process.ExitCode -eq 3010) {
                    $script:RebootRequired = $true
                }
            } else {
                Add-Failure "The Visual C++ installer exited with code $($process.ExitCode)."
            }
        } catch {
            Add-Failure "The Visual C++ redistributable could not be installed: $($_.Exception.Message)"
        }
    } else {
        Write-Log 'Visual C++ 2015-2022 redistributable is already installed.'
    }

    $script:state = $state
    $null = Save-ExtendedState
    $totalRam = [int]$script:ApplyEstimatedRamMB
    $script:ApplyRamMeterActive = $false
    if ($totalRam -gt 0) {
        Write-ProgressStatus 100 "LowLatency/RAMTweaks applied. Estimated RAM saved this run: ~$totalRam MB."
    } else {
        Write-ProgressStatus 100 'LowLatency/RAMTweaks applied.'
    }
}

function Invoke-Restore {
    $script:ApplyRamMeterActive = $false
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
    $script:state = $state
    Ensure-WebView2State
    Ensure-TextInputState
    Ensure-BackgroundRamState
    Ensure-DebloatState
    Ensure-AppCleanupState
    $restoreFailuresBefore = $script:Failures.Count
    if (-not $state.Applied) {
        $restoredStandalone = $false
        if ($state.TextInput.DisabledByProfile) {
            Write-ProgressStatus 10 'Restoring text input and taskbar search...'
            Write-Log 'Restoring text input disabled by the separate toggle.'
            if (Enable-TextInput) {
                $state.TextInput.DisabledByProfile = $false
                $restoredStandalone = $true
            }
        }
        if ($state.BackgroundRam.Prepared) {
            Write-ProgressStatus 20 'Restoring background RAM services...'
            Write-Log 'Restoring background RAM services from the separate toggle.'
            $failuresBefore = $script:Failures.Count
            Enable-BackgroundRamServices -ProgressStart 20 -ProgressEnd 90
            if ($script:Failures.Count -gt $failuresBefore) {
                Write-ProgressStatus 100 'Background RAM restore failed; see the message.'
                return
            }
            $restoredStandalone = $true
        }
        if ($script:Failures.Count -gt $restoreFailuresBefore) {
            Write-ProgressStatus 100 'Restore incomplete; see the message.'
            return
        }
        if ($restoredStandalone) {
            $script:state = $state
            $null = Save-ExtendedState
            Write-Log 'Standalone toggles restored.'
            Write-ProgressStatus 100 'Standalone toggles restored.'
            return
        }
        Write-Log 'The extended backup is already restored.'
        Write-ProgressStatus 100 'Already restored.'
        return
    }
    Write-ProgressStatus 10 'Restoring Edge WebView2...'
    Write-Log 'Restoring Edge WebView2.'
    Enable-WebView2

    if ($state.TextInput.DisabledByProfile) {
        Write-ProgressStatus 15 'Restoring text input and taskbar search...'
        Write-Log 'Restoring text input and taskbar search disabled by the profile.'
        if (Enable-TextInput) {
            $state.TextInput.DisabledByProfile = $false
        } else {
            Write-Log 'WARNING: Text input restore failed; keeping the backup for a retry.'
        }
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

    if ($state.Debloat.Applied) {
        Write-ProgressStatus 91 'Restoring safe consumer/telemetry debloat...'
        Write-Log 'Restoring safe consumer/telemetry debloat.'
        Restore-SafeDebloat
    }

    if ($state.BackgroundRam.Prepared) {
        Write-ProgressStatus 92 'Restoring background RAM services...'
        Write-Log 'Restoring background RAM services.'
        Enable-BackgroundRamServices -ProgressStart 92 -ProgressEnd 96
    }

    if ($state.AppCleanup.Applied) {
        Write-Log 'Optional consumer apps removed by Apply are not reinstalled by Restore; use the Store to reinstall them.'
    }

    if ($script:Failures.Count -gt $restoreFailuresBefore) {
        $state.Applied = $true
        $script:state = $state
        $null = Save-ExtendedState
        Write-Log 'Restore incomplete; keeping the extended backup for another restore attempt.'
        Write-ProgressStatus 100 'Restore incomplete. The backup was kept; retry Restore or see the message.'
        return
    }

    $state.Applied = $false
    $script:state = $state
    $null = Save-ExtendedState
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
        return 0
    }
    if ($svc.Status -eq 'Running') {
        try {
            Stop-Service -Name $name -Force -ErrorAction Stop
            Write-Log 'Stopped Text Input Management Service.'
        } catch {
            Write-Log "WARNING: Could not stop ${name}: $($_.Exception.Message)"
        }
    }
    if (-not (Set-ServiceStartup $name 'Disabled')) {
        return 0
    }
    Get-Process -Name 'SearchHost', 'SearchApp', 'TextInputHost' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    $packageDirs = Get-ShellPackageDirectories
    $hostsDisabled = 0
    if (Disable-ShellExecutable -Name 'TextInputHost.exe' -Directories $packageDirs) {
        $hostsDisabled++
    } else {
        Write-Log 'WARNING: Could not rename TextInputHost.exe.'
    }
    if (Disable-ShellExecutable -Name 'SearchHost.exe' -Directories $packageDirs) {
        $hostsDisabled++
    } else {
        Write-Log 'WARNING: Could not rename SearchHost.exe.'
    }
    if ($hostsDisabled -ge 2) { return 175 }
    if ($hostsDisabled -eq 1) { return 120 }
    return 50
}

function Enable-TextInput {
    $name = 'TextInputManagementService'
    $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
    if (-not $svc) {
        Add-Failure 'The Text Input Management Service is not installed.'
        return $false
    }
    Get-Process -Name 'SearchHost', 'SearchApp', 'TextInputHost' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    $packageDirs = Get-ShellPackageDirectories
    if (-not (Restore-ShellExecutable -Name 'TextInputHost.exe' -Directories $packageDirs)) {
        Write-Log 'WARNING: TextInputHost.exe is missing and no disabled copy was found.'
    }
    if (-not (Restore-ShellExecutable -Name 'SearchHost.exe' -Directories $packageDirs)) {
        Write-Log 'WARNING: SearchHost.exe is missing and no disabled copy was found.'
    }
    if (-not (Set-ServiceStartup $name 'Manual')) {
        return $false
    }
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
    return $true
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

function Load-TextInputState {
    if (Test-Path -LiteralPath $statePath) {
        try {
            $script:state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
        } catch {
            Add-Failure 'The extended backup could not be read; no text input changes were made.'
            return $false
        }
    } else {
        $script:state = [ordered]@{ Applied = $false }
    }
    Ensure-TextInputState
    return $true
}

function Invoke-TextInputOn {
    Remove-Item -LiteralPath (Join-Path $root 'reboot-required.txt') -ErrorAction SilentlyContinue
    Write-ProgressStatus 0 'Enabling text input and search UI...'
    if (-not (Load-TextInputState)) {
        Write-ProgressStatus 100 'The extended backup could not be read; nothing was changed.'
        return
    }
    Write-ProgressStatus 15 'Restoring the text input and search hosts...'
    if (-not (Enable-TextInput)) {
        Write-ProgressStatus 100 'Text input could not be enabled. See the message.'
        return
    }
    $script:state.TextInput.DisabledByProfile = $false
    $null = Save-ExtendedState
    if ($script:RebootRequired) {
        Write-ProgressStatus 100 'Text input service enabled. Restart Windows to finish.'
    } else {
        Write-ProgressStatus 100 'Text input service enabled.'
    }
}

function Invoke-TextInputOff {
    Remove-Item -LiteralPath (Join-Path $root 'reboot-required.txt') -ErrorAction SilentlyContinue
    Write-ProgressStatus 0 'Disabling text input and search UI...'
    if (-not (Load-TextInputState)) {
        Write-ProgressStatus 100 'The extended backup could not be read; nothing was changed.'
        return
    }
    Write-ProgressStatus 30 'Disabling the text input and search hosts...'
    if (-not (Disable-TextInput)) {
        Write-ProgressStatus 100 'Text input could not be disabled. See the message.'
        return
    }
    $script:state.TextInput.DisabledByProfile = $true
    $null = Save-ExtendedState
    if ($script:RebootRequired) {
        Write-ProgressStatus 100 'Text input disabled. Restart Windows to finish.'
    } else {
        Write-ProgressStatus 100 'Text input disabled.'
    }
}

function Invoke-BackgroundRamOn {
    Remove-Item -LiteralPath (Join-Path $root 'reboot-required.txt') -ErrorAction SilentlyContinue
    Write-ProgressStatus 0 'Checking background services...'
    $script:state = [ordered]@{}
    if (Test-Path -LiteralPath $statePath) {
        try {
            $script:state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
        } catch {
            Add-Failure 'The extended backup could not be read; no background RAM services were changed.'
            Write-ProgressStatus 100 'The extended backup could not be read; nothing was changed.'
            return
        }
    }
    Ensure-BackgroundRamState
    Disable-BackgroundRamServices
    if ($script:RebootRequired) {
        Write-ProgressStatus 100 "Background RAM Tweaks ON. Estimated RAM savings: ~$($script:state.BackgroundRam.EstimatedMB) MB. Restart Windows to finish."
    }
}

function Invoke-BackgroundRamOff {
    Remove-Item -LiteralPath (Join-Path $root 'reboot-required.txt') -ErrorAction SilentlyContinue
    Write-ProgressStatus 0 'Restoring background services...'
    if (-not (Test-Path -LiteralPath $statePath)) {
        Write-ProgressStatus 100 'No saved Background RAM Tweaks backup; nothing was changed.'
        try { Remove-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\CodyRainy\ExplorerGameMode' -Name 'BackgroundRamApplied' -ErrorAction SilentlyContinue } catch { }
        return
    }
    try {
        $script:state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
    } catch {
        Write-ProgressStatus 100 'The extended backup could not be read; nothing was changed.'
        return
    }
    Ensure-BackgroundRamState
    Enable-BackgroundRamServices
    if ($script:RebootRequired) {
        Write-ProgressStatus 100 'Background RAM Tweaks OFF. Restart Windows to finish restoring everything.'
    }
}

function Invoke-GpuPanelOff {
    Remove-Item -LiteralPath (Join-Path $root 'reboot-required.txt') -ErrorAction SilentlyContinue
    Write-ProgressStatus 0 'Checking the GPU control panel service...'
    Disable-GpuPanelService
    if ($script:RebootRequired) {
        Write-ProgressStatus 100 'GPU control panel service OFF. Restart Windows to finish.'
    }
}

function Invoke-GpuPanelOn {
    Remove-Item -LiteralPath (Join-Path $root 'reboot-required.txt') -ErrorAction SilentlyContinue
    Write-ProgressStatus 0 'Restoring the GPU control panel service...'
    Enable-GpuPanelService
    if ($script:RebootRequired) {
        Write-ProgressStatus 100 'GPU control panel service ON. Restart Windows to finish.'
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

$securityStatePath = Join-Path $root 'security-state.json'
$securityMarkerPath = 'HKCU:\Software\CodyRainy\ExplorerGameMode'

function Get-SecurityRegistryChanges {
    $changes = New-Object System.Collections.Generic.List[hashtable]
    $add = {
        param([string]$Path, [string]$Name, [string]$Type, $Value)
        $changes.Add(@{ Path = $Path; Name = $Name; Type = $Type; Value = $Value })
    }

    # Windows Defender policy and real-time protection (Batuhania/windows-defender-toggle, MIT).
    & $add 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender' 'DisableAntiSpyware' 'DWord' 1
    & $add 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender' 'DisableRealtimeMonitoring' 'DWord' 1
    & $add 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender' 'DisableIOAVProtection' 'DWord' 1
    $rtp = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection'
    foreach ($name in @('DisableRealtimeMonitoring', 'DisableBehaviorMonitoring', 'DisableBlockAtFirstSeen', 'DisableOnAccessProtection', 'DisableScanOnRealtimeEnable', 'DisableScriptScanning', 'DisableIOAVProtection', 'DisableIntrusionPreventionSystem', 'DisableNetworkProtection', 'DisableCloudProtection')) {
        & $add $rtp $name 'DWord' 1
    }
    & $add 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Spynet' 'SpynetReporting' 'DWord' 0
    & $add 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Spynet' 'SubmitSamplesConsent' 'DWord' 2
    & $add 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender Security Center\Notifications' 'DisableNotifications' 'DWord' 1
    & $add 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender Security Center\Systray' 'HideSystray' 'DWord' 1

    # SmartScreen.
    & $add 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer' 'SmartScreenEnabled' 'String' 'Off'
    & $add 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppHost' 'EnableWebContentEvaluation' 'DWord' 0

    # Windows Firewall profiles.
    foreach ($profile in @('DomainProfile', 'StandardProfile', 'PublicProfile')) {
        $path = "HKLM:\SYSTEM\CurrentControlSet\Services\SharedAccess\Parameters\FirewallPolicy\$profile"
        & $add $path 'EnableFirewall' 'DWord' 0
        & $add $path 'DisableNotifications' 'DWord' 1
    }

    # Telemetry, Exploit Guard, and the security services.
    & $add 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' 'AllowTelemetry' 'DWord' 0
    & $add 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Windows Defender Exploit Guard' 'EnableExploitProtection' 'DWord' 0
    foreach ($service in @('WinDefend', 'SecurityHealthService', 'wscsvc')) {
        & $add "HKLM:\SYSTEM\CurrentControlSet\Services\$service" 'Start' 'DWord' 4
    }
    return $changes
}

function Save-SecurityBackup {
    if (Test-Path -LiteralPath $securityStatePath) {
        Write-Log 'Keeping the existing security backup from the first run.'
        return
    }
    $entries = New-Object System.Collections.Generic.List[hashtable]
    foreach ($change in Get-SecurityRegistryChanges) {
        $exists = $false
        $value = $null
        try {
            $current = Get-ItemProperty -LiteralPath $change.Path -Name $change.Name -ErrorAction Stop
            $value = $current.($change.Name)
            $exists = $true
        } catch { }
        $entries.Add([ordered]@{
            Path = $change.Path
            Name = $change.Name
            Type = $change.Type
            Exists = $exists
            Value = $value
        })
    }
    $entries | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $securityStatePath -Encoding UTF8
}

function Restore-SecurityBackup {
    $entries = Get-Content -LiteralPath $securityStatePath -Raw | ConvertFrom-Json
    foreach ($entry in @($entries)) {
        try {
            if ($entry.Exists) {
                $value = if ($entry.Type -eq 'String') { [string]$entry.Value } else { [int]$entry.Value }
                New-Item -Path $entry.Path -Force | Out-Null
                New-ItemProperty -LiteralPath $entry.Path -Name $entry.Name -PropertyType $entry.Type -Value $value -Force | Out-Null
            } else {
                Remove-ItemProperty -LiteralPath $entry.Path -Name $entry.Name -ErrorAction SilentlyContinue
            }
        } catch {
            Add-Failure "Could not restore $($entry.Path) $($entry.Name): $($_.Exception.Message)"
        }
    }
}

function Set-SecurityPreference([string]$Name, $Value) {
    if (-not (Get-Service -Name WinDefend -ErrorAction SilentlyContinue)) {
        Write-Log "Windows Defender is not installed; skipped preference $Name."
        return
    }
    $command = Get-Command Set-MpPreference -ErrorAction SilentlyContinue
    if (-not $command) {
        Write-Log "Set-MpPreference is not available; skipped preference $Name."
        return
    }
    if ($command.Parameters.Keys -notcontains $Name) {
        Write-Log "Set-MpPreference does not support $Name on this Windows build; skipped."
        return
    }
    try {
        $parameters = @{}
        $parameters[$Name] = $Value
        Set-MpPreference @parameters -ErrorAction Stop
    } catch {
        Add-Failure "Could not set Defender preference ${Name}: $($_.Exception.Message)"
    }
}

function Set-SecurityScheduledTasks([bool]$Enabled) {
    foreach ($name in @('Defender Scheduled Scan', 'Defender Cache Maintenance', 'Defender Cleanup', 'Defender Verification')) {
        $task = Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue
        if (-not $task) { continue }
        try {
            if ($Enabled) { $task | Enable-ScheduledTask -ErrorAction Stop | Out-Null }
            else { $task | Disable-ScheduledTask -ErrorAction Stop | Out-Null }
        } catch {
            Add-Failure "Could not change scheduled task ${name}: $($_.Exception.Message)"
        }
    }
}

function Set-SecurityFirewall([bool]$Enabled) {
    $state = if ($Enabled) { 'on' } else { 'off' }
    & netsh advfirewall set allprofiles state $state | Out-Null
    if ($LASTEXITCODE -ne 0) { Add-Failure "Could not turn the Windows Firewall $state." }
}

function Invoke-SecurityOn {
    Remove-Item -LiteralPath (Join-Path $root 'reboot-required.txt') -ErrorAction SilentlyContinue
    Write-ProgressStatus 0 'Checking Windows Tamper Protection...'
    $status = $null
    try { $status = Get-MpComputerStatus -ErrorAction Stop } catch {
        Add-Failure "Could not read Windows Defender status: $($_.Exception.Message)"
        Write-ProgressStatus 100 'Windows Security/RAMTweaks could not read Defender status; nothing was changed.'
        return
    }
    if ($status.IsTamperProtected -eq $true) {
        Add-Failure 'Tamper Protection is on. Open Windows Security > Virus & threat protection > Manage settings, turn Tamper Protection off, then retry.'
        Write-ProgressStatus 100 'Tamper Protection is still on; nothing was changed.'
        return
    }

    Write-ProgressStatus 10 'Backing up the current security settings...'
    try { Save-SecurityBackup } catch {
        Add-Failure "Could not back up the current security settings: $($_.Exception.Message)"
        Write-ProgressStatus 100 'The security settings could not be backed up; nothing was changed.'
        return
    }

    $failuresBefore = $script:Failures.Count
    $defenderInstalled = $null -ne (Get-Service -Name WinDefend -ErrorAction SilentlyContinue)
    if ($defenderInstalled) {
        Write-ProgressStatus 25 'Disabling Windows Defender features...'
        foreach ($name in @('DisableRealtimeMonitoring', 'DisableBehaviorMonitoring', 'DisableBlockAtFirstSeen', 'DisableIOAVProtection', 'DisableScriptScanning', 'DisableIntrusionPreventionSystem', 'DisablePrivacyMode')) {
            Set-SecurityPreference $name $true
        }
        Set-SecurityPreference 'MAPSReporting' 0
        Set-SecurityPreference 'SubmitSamplesConsent' 2
    } else {
        Write-Log 'Windows Defender is not installed; skipping Defender preference changes.'
        Write-ProgressStatus 25 'Windows Defender is not installed; skipping Defender preferences.'
    }

    Write-ProgressStatus 45 'Disabling SmartScreen, Firewall, telemetry, and Exploit Guard...'
    foreach ($change in Get-SecurityRegistryChanges) {
        try {
            New-Item -Path $change.Path -Force | Out-Null
            New-ItemProperty -LiteralPath $change.Path -Name $change.Name -PropertyType $change.Type -Value $change.Value -Force | Out-Null
        } catch {
            Add-Failure "Could not set $($change.Path) $($change.Name): $($_.Exception.Message)"
        }
    }
    Set-SecurityFirewall $false

    Write-ProgressStatus 65 'Disabling Defender scheduled tasks and security services...'
    Set-SecurityScheduledTasks $false
    foreach ($name in @('wscsvc', 'SecurityHealthService', 'WinDefend')) {
        Stop-Service -Name $name -Force -ErrorAction SilentlyContinue
    }

    if ($script:Failures.Count -eq $failuresBefore) {
        New-Item -Path $securityMarkerPath -Force | Out-Null
        New-ItemProperty -LiteralPath $securityMarkerPath -Name 'WindowsSecurityTweaksEnabled' -PropertyType DWord -Value 1 -Force | Out-Null
        Write-ProgressStatus 100 'Windows Security/RAMTweaks ON. Restart Windows to finish.'
    } else {
        Write-ProgressStatus 100 'Windows Security/RAMTweaks finished with errors. The backup was kept for restore.'
    }
}

function Save-DefenderCoreState($State) {
    try {
        $State | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $defenderCoreStatePath -Encoding UTF8 -ErrorAction Stop
        return $true
    } catch {
        Add-Failure "Could not save the Defender Core state: $($_.Exception.Message)"
        return $false
    }
}

function Backup-DefenderCoreFolder {
    if (-not (Test-Path -LiteralPath $defenderCoreFolder)) { return $false }
    if (Test-Path -LiteralPath $defenderCoreBackupPath) {
        $existing = @(Get-ChildItem -LiteralPath $defenderCoreBackupPath -Recurse -Force -ErrorAction SilentlyContinue)
        if ($existing.Count -gt 0) { return $true }
    }
    New-Item -ItemType Directory -Force -Path $defenderCoreBackupPath | Out-Null
    $robocopy = Join-Path $env:SystemRoot 'System32\robocopy.exe'
    & $robocopy $defenderCoreFolder $defenderCoreBackupPath /E /COPY:DAT /R:1 /W:1 /NFL /NDL /NP /NJH /NJS | Out-Null
    if ($LASTEXITCODE -ge 8) {
        Add-Failure "Could not back up $defenderCoreFolder (robocopy exit $LASTEXITCODE)."
        return $false
    }
    return $true
}

function Remove-DefenderCoreRemovalTask {
    $schtasks = Join-Path $env:SystemRoot 'System32\schtasks.exe'
    & $schtasks /Delete /TN $defenderCoreTaskName /F 2>$null | Out-Null
    Remove-Item -LiteralPath $defenderCoreRemoveScript -Force -ErrorAction SilentlyContinue
}

function Install-DefenderCoreRemovalTask {
    $script = @'
$folder = 'C:\Program Files\Windows Defender'
$log = 'C:\ProgramData\CodyRainy\ExplorerGameMode\defender-core-remove.log'
try {
    if (Test-Path -LiteralPath $folder) {
        & takeown.exe /F $folder /R /D Y 2>&1 | Out-Null
        & icacls.exe $folder /grant '*S-1-5-18:(OI)(CI)F' /T /C 2>&1 | Out-Null
        Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction Stop
        Add-Content -LiteralPath $log -Value ("{0} Removed {1}" -f (Get-Date -Format o), $folder)
    }
} catch {
    Add-Content -LiteralPath $log -Value ("{0} Failed: {1}" -f (Get-Date -Format o), $_.Exception.Message)
}
& schtasks.exe /Delete /TN '\CodyRainy\RemoveDefenderCore' /F 2>&1 | Out-Null
Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
'@
    try {
        Set-Content -LiteralPath $defenderCoreRemoveScript -Value $script -Encoding UTF8 -ErrorAction Stop
        $action = New-ScheduledTaskAction -Execute (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -Argument ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}"' -f $defenderCoreRemoveScript)
        $trigger = New-ScheduledTaskTrigger -AtStartup
        $principal = New-ScheduledTaskPrincipal -UserId 'NT AUTHORITY\SYSTEM' -LogonType ServiceAccount -RunLevel Highest
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
        Register-ScheduledTask -TaskName 'RemoveDefenderCore' -TaskPath '\CodyRainy\' -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
        return $true
    } catch {
        Add-Failure "Could not schedule the Defender folder removal: $($_.Exception.Message)"
        return $false
    }
}

function Disable-DefenderCoreService {
    Write-ProgressStatus 10 'Backing up the Windows Defender folder...'
    $state = $null
    if (Test-Path -LiteralPath $defenderCoreStatePath) {
        try { $state = Get-Content -LiteralPath $defenderCoreStatePath -Raw | ConvertFrom-Json } catch { }
    }
    if (-not $state) {
        $info = Get-ServiceStartInfo 'MDCoreSvc'
        $svc = Get-Service -Name 'MDCoreSvc' -ErrorAction SilentlyContinue
        $state = [ordered]@{
            Service          = 'MDCoreSvc'
            Folder           = $defenderCoreFolder
            Backup           = $defenderCoreBackupPath
            OriginalStart    = if ($info) { [int]$info.Start } else { 2 }
            OriginalDelayed  = if ($info) { $info.DelayedAutoStart } else { $null }
            DelayedExists    = if ($info) { [bool]$info.DelayedExists } else { $false }
            WasRunning       = [bool]($svc -and $svc.Status -eq 'Running')
            ServiceMissing   = (-not $info)
            RemovalScheduled = $false
            AppliedAt        = (Get-Date).ToUniversalTime().ToString('o')
        }
        if (-not (Save-DefenderCoreState $state)) { return }
    }
    if (Test-Path -LiteralPath $defenderCoreFolder) {
        if (-not (Backup-DefenderCoreFolder)) { return }
    }
    if (-not $state.ServiceMissing) {
        if (-not (Set-ServiceStartExact 'MDCoreSvc' 4 $null $false)) {
            Add-Failure 'Could not disable the Microsoft Defender Core Service startup.'
            return
        }
    }
    Write-ProgressStatus 45 'Scheduling the folder removal for the next restart...'
    if (-not (Install-DefenderCoreRemovalTask)) { return }
    $state.RemovalScheduled = $true
    if (-not (Save-DefenderCoreState $state)) { return }
    $script:RebootRequired = $true
    if (Test-Path -LiteralPath $defenderCoreFolder) {
        Write-ProgressStatus 100 'Defender Core Service is OFF. Restart Windows to stop MpDefenderCoreService.exe and remove the folder.'
    } else {
        Write-ProgressStatus 100 'Defender Core Service is OFF. The Windows Defender folder is gone.'
    }
}

function Enable-DefenderCoreService {
    Write-ProgressStatus 10 'Restoring the Windows Defender folder...'
    Remove-DefenderCoreRemovalTask
    $state = $null
    if (Test-Path -LiteralPath $defenderCoreStatePath) {
        try { $state = Get-Content -LiteralPath $defenderCoreStatePath -Raw | ConvertFrom-Json } catch { }
    }
    if (-not (Test-Path -LiteralPath $defenderCoreFolder)) {
        if (-not (Test-Path -LiteralPath $defenderCoreBackupPath)) {
            Add-Failure 'No Windows Defender backup was found; the folder cannot be restored.'
            return
        }
        $robocopy = Join-Path $env:SystemRoot 'System32\robocopy.exe'
        & $robocopy $defenderCoreBackupPath $defenderCoreFolder /E /COPY:DAT /R:1 /W:1 /NFL /NDL /NP /NJH /NJS | Out-Null
        if ($LASTEXITCODE -ge 8) {
            Add-Failure "Could not restore the Windows Defender folder (robocopy exit $LASTEXITCODE)."
            return
        }
    }
    $start = 2
    $delayed = $null
    $delayedExists = $false
    if ($state) {
        $start = [int]$state.OriginalStart
        $delayed = $state.OriginalDelayed
        $delayedExists = [bool]$state.DelayedExists
    }
    if (-not (Set-ServiceStartExact 'MDCoreSvc' $start $delayed $delayedExists)) {
        Add-Failure 'Could not restore the Microsoft Defender Core Service startup type.'
        return
    }
    $svc = Get-Service -Name 'MDCoreSvc' -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -ne 'Running') {
        try {
            Start-Service -Name 'MDCoreSvc' -ErrorAction Stop
        } catch {
            Add-Failure "Could not start the Microsoft Defender Core Service: $($_.Exception.Message)"
            $script:RebootRequired = $true
        }
    }
    Remove-Item -LiteralPath $defenderCoreStatePath -Force -ErrorAction SilentlyContinue
    Write-ProgressStatus 100 'Defender Core Service is ON. The folder was restored and the service was started.'
}

function Invoke-DefenderCoreOff {
    Remove-Item -LiteralPath (Join-Path $root 'reboot-required.txt') -ErrorAction SilentlyContinue
    Write-ProgressStatus 0 'Disabling Microsoft Defender Core Service...'
    Disable-DefenderCoreService
}

function Invoke-DefenderCoreOn {
    Remove-Item -LiteralPath (Join-Path $root 'reboot-required.txt') -ErrorAction SilentlyContinue
    Write-ProgressStatus 0 'Restoring Microsoft Defender Core Service...'
    Enable-DefenderCoreService
}

function Invoke-SecurityOff {
    Remove-Item -LiteralPath (Join-Path $root 'reboot-required.txt') -ErrorAction SilentlyContinue
    Write-ProgressStatus 0 'Restoring Windows security settings...'
    if (-not (Test-Path -LiteralPath $securityStatePath)) {
        Add-Failure 'No Windows Security/RAMTweaks backup was found; nothing was restored.'
        Write-ProgressStatus 100 'No saved security backup was found; nothing was changed.'
        return
    }

    $failuresBefore = $script:Failures.Count
    $defenderInstalled = $null -ne (Get-Service -Name WinDefend -ErrorAction SilentlyContinue)
    if ($defenderInstalled) {
        Write-ProgressStatus 20 'Re-enabling Windows Defender features...'
        foreach ($name in @('DisableRealtimeMonitoring', 'DisableBehaviorMonitoring', 'DisableBlockAtFirstSeen', 'DisableIOAVProtection', 'DisableScriptScanning', 'DisableIntrusionPreventionSystem', 'DisablePrivacyMode')) {
            Set-SecurityPreference $name $false
        }
        Set-SecurityPreference 'MAPSReporting' 2
        Set-SecurityPreference 'SubmitSamplesConsent' 0
    } else {
        Write-Log 'Windows Defender is not installed; skipping Defender preference changes.'
        Write-ProgressStatus 20 'Windows Defender is not installed; skipping Defender preferences.'
    }
    Set-SecurityScheduledTasks $true

    Write-ProgressStatus 45 'Restoring SmartScreen, Firewall, telemetry, and Exploit Guard...'
    Set-SecurityFirewall $true
    try { Restore-SecurityBackup } catch {
        Add-Failure "Could not read the security backup: $($_.Exception.Message)"
    }

    Write-ProgressStatus 75 'Starting Windows security services...'
    foreach ($name in @('WinDefend', 'SecurityHealthService', 'wscsvc')) {
        Start-Service -Name $name -ErrorAction SilentlyContinue
    }

    if ($script:Failures.Count -eq $failuresBefore) {
        Remove-ItemProperty -LiteralPath $securityMarkerPath -Name 'WindowsSecurityTweaksEnabled' -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $securityStatePath -Force -ErrorAction SilentlyContinue
        Write-ProgressStatus 100 'Windows Security/RAMTweaks OFF. Restart Windows to finish restoring.'
    } else {
        Write-ProgressStatus 100 'Security restore finished with errors. The backup was kept so you can retry.'
    }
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
        'BackgroundRamOn' { Invoke-BackgroundRamOn }
        'BackgroundRamOff' { Invoke-BackgroundRamOff }
        'GpuPanelOff' { Invoke-GpuPanelOff }
        'GpuPanelOn' { Invoke-GpuPanelOn }
        'InstallStartAllBack' { Invoke-InstallStartAllBack }
        'SecurityOn' { Invoke-SecurityOn }
        'SecurityOff' { Invoke-SecurityOff }
        'DefenderCoreOn' { Invoke-DefenderCoreOn }
        'DefenderCoreOff' { Invoke-DefenderCoreOff }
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
    } elseif ($Mode -eq 'BackgroundRamOn' -or $Mode -eq 'BackgroundRamOff') {
        Write-ProgressStatus 100 'Background RAM Tweaks finished with errors. See the message.'
    } elseif ($Mode -eq 'GpuPanelOn' -or $Mode -eq 'GpuPanelOff') {
        Write-ProgressStatus 100 'GPU control panel service finished with errors. See the message.'
    } elseif ($Mode -eq 'SecurityOn' -or $Mode -eq 'SecurityOff') {
        Write-ProgressStatus 100 'Windows Security/RAMTweaks finished with errors. See the message.'
    } elseif ($Mode -eq 'DefenderCoreOn' -or $Mode -eq 'DefenderCoreOff') {
        Write-ProgressStatus 100 'Defender Core Service finished with errors. See the message.'
    }
    Write-Log ('Finished with {0} error(s).' -f $script:Failures.Count)
    exit 1
}
Write-Log 'Finished successfully.'
exit 0
