param(
    [Parameter(Mandatory = $true)][string]$PythonExe,
    [int]$IntervalSeconds = 30,
    [switch]$Once
)
$ErrorActionPreference = 'Stop'
$NotificationRoot = Split-Path -Parent $PSScriptRoot
Push-Location $NotificationRoot
try {
    do {
        & $PythonExe manage.py process_notifications --batches 100
        if ($LASTEXITCODE -ne 0) { Write-Warning 'Notification batch failed; retrying on the next interval.' }
        if (-not $Once) { Start-Sleep -Seconds ([Math]::Max(5, $IntervalSeconds)) }
    } while (-not $Once)
} finally { Pop-Location }
