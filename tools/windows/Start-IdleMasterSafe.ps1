[CmdletBinding()]
param(
    [ValidateRange(0, 3600)]
    [int]$MonitorSeconds = 180,

    [ValidateRange(1, 60)]
    [int]$PollSeconds = 5,

    [switch]$StatusOnly
)

$ErrorActionPreference = 'Stop'
$idleMasterExe = Join-Path $env:LOCALAPPDATA 'Programs\IdleMasterExtended\IdleMasterExtended.exe'
$idleMasterDir = Split-Path -Parent $idleMasterExe

function Get-IdleMasterProcess {
    foreach ($process in @(Get-Process -Name 'IdleMasterExtended' -ErrorAction SilentlyContinue)) {
        try {
            if ([string]::Equals($process.Path, $idleMasterExe, [StringComparison]::OrdinalIgnoreCase)) {
                $process
            }
        }
        catch { }
    }
}

function Get-IdleHelperCounts {
    param([int[]]$MainProcessIds)
    try {
        # Select only IDs; never request command-line arguments.
        $helpers = @(Get-CimInstance -Query "SELECT ProcessId, ParentProcessId FROM Win32_Process WHERE Name='steam-idle.exe'" -ErrorAction Stop)
        [pscustomobject]@{
            Total = $helpers.Count
            Owned = @($helpers | Where-Object { $MainProcessIds -contains $_.ParentProcessId }).Count
        }
    }
    catch {
        [pscustomobject]@{ Total = @(Get-Process -Name 'steam-idle' -ErrorAction SilentlyContinue).Count; Owned = $null }
    }
}

if (-not (Test-Path -LiteralPath $idleMasterExe)) {
    throw "Idle Master Extended not found: $idleMasterExe"
}

$mainProcesses = @(Get-IdleMasterProcess)
if ($StatusOnly -or $MonitorSeconds -eq 0) {
    $counts = Get-IdleHelperCounts -MainProcessIds @($mainProcesses | ForEach-Object { $_.Id })
    Write-Host ("Steam processes: {0}" -f @(Get-Process -Name 'steam' -ErrorAction SilentlyContinue).Count)
    Write-Host ("Idle Master processes: {0}" -f $mainProcesses.Count)
    foreach ($process in $mainProcesses) {
        Write-Host ("Responding: {0}; main window handle present: {1}" -f $process.Responding, ($process.MainWindowHandle -ne 0))
    }
    Write-Host ("Helpers total: {0}; owned by this Idle Master: {1}" -f $counts.Total, $counts.Owned)
    Write-Host 'Login state, UI running count and remaining drops are not available from process checks.'
    exit 0
}

if (@(Get-Process -Name 'steam' -ErrorAction SilentlyContinue).Count -eq 0) {
    Write-Warning 'Start Steam and sign in before starting Idle Master.'
    exit 2
}

if ($mainProcesses.Count -eq 0) {
    Write-Host 'Starting Idle Master Extended...'
    Start-Process -FilePath $idleMasterExe -WorkingDirectory $idleMasterDir

    $launchDeadline = [DateTime]::UtcNow.AddSeconds(15)
    do {
        Start-Sleep -Milliseconds 500
        $mainProcesses = @(Get-IdleMasterProcess)
    } while ($mainProcesses.Count -eq 0 -and [DateTime]::UtcNow -lt $launchDeadline)
}

if ($mainProcesses.Count -eq 0) {
    throw 'Idle Master Extended did not start within 15 seconds.'
}

$main = $mainProcesses[0]
Write-Host ("Main window handle present: {0}" -f ($main.MainWindowHandle -ne 0))
Write-Host ("Responding: {0}" -f $main.Responding)

Write-Host 'For the local sign-in window, use Launch-IdleMasterLocal.cmd in this folder.'
Write-Host 'Official login guide: https://github.com/jonas-med-ett-s/idle_master_extended/wiki/Login-methods'
Write-Host ("Waiting up to {0} seconds for card idling to start..." -f $MonitorSeconds)

$monitorDeadline = [DateTime]::UtcNow.AddSeconds($MonitorSeconds)
$lastHelperCount = -1
$stableSince = $null

do {
    $mainProcesses = @(Get-IdleMasterProcess)
    if ($mainProcesses.Count -eq 0) {
        throw 'Idle Master Extended exited while waiting.'
    }

    $counts = Get-IdleHelperCounts -MainProcessIds @($mainProcesses | ForEach-Object { $_.Id })
    $helperCount = $counts.Owned
    if ($helperCount -ne $lastHelperCount) {
        Write-Host ("Helpers total: {0}; owned by this Idle Master: {1}" -f $counts.Total, $helperCount)
        $lastHelperCount = $helperCount
    }

    if ($null -ne $helperCount -and $helperCount -gt 0 -and @($mainProcesses | Where-Object { $_.Responding }).Count -gt 0) {
        if ($null -eq $stableSince) { $stableSince = [DateTime]::UtcNow }
        if (([DateTime]::UtcNow - $stableSince).TotalSeconds -ge 15) {
            Write-Host 'Owned idling helpers have remained running for 15 seconds.'
            Write-Host 'Actual card drops still require confirmation from Idle Master or Steam.'
            exit 0
        }
    }
    else { $stableSince = $null }

    Start-Sleep -Seconds $PollSeconds
} while ([DateTime]::UtcNow -lt $monitorDeadline)

Write-Warning 'Helper activity was not verified. Check login, remaining drops, pause state, badge refresh and helper errors in Idle Master.'
exit 1
