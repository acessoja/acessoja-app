param(
    [Parameter(Mandatory=$true)][string]$OutputPath,
    [int]$Samples = 6,
    [string]$LoadGeneratorName = 'acessoja-performance-k6-measure'
)

Start-Sleep -Seconds 1
$records = New-Object System.Collections.Generic.List[string]
for ($sample = 1; $sample -le $Samples; $sample++) {
    $stamp = (Get-Date).ToUniversalTime().ToString('o')
    $rows = docker stats --no-stream --format '{{.Name}}|{{.CPUPerc}}|{{.MemUsage}}|{{.NetIO}}' `
        $LoadGeneratorName acessoja-performance-app-1 `
        acessoja-performance-db-1 acessoja-performance-cache-1 2>$null
    $connections = docker exec acessoja-performance-db-1 psql -U acessoja_perf -d acessoja_performance `
        -Atc "SELECT count(*) FROM pg_stat_activity WHERE datname = 'acessoja_performance'" 2>$null
    foreach ($row in $rows) {
        $records.Add("$stamp|$sample|$row|$connections")
    }
    Start-Sleep -Milliseconds 400
}
[System.IO.File]::WriteAllLines((Join-Path (Get-Location) $OutputPath),
    [string[]]$records, [System.Text.UTF8Encoding]::new($false))
