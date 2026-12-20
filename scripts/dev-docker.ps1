[CmdletBinding()]
param([switch]$Build)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
foreach ($file in @('.env.docker.local', '.env.docker.pg')) {
    if (-not (Test-Path (Join-Path $root $file))) { throw "Arquivo $file ausente. Execute .\scripts\setup-docker.ps1 primeiro." }
}
$compose = Join-Path $root 'compose.dev.yaml'
$dockerCommand = Get-Command docker -ErrorAction SilentlyContinue
if (-not $dockerCommand) { throw 'Docker CLI nao encontrado.' }
$previousComposeEnvFiles = $env:COMPOSE_ENV_FILES
$env:COMPOSE_ENV_FILES = ''
$composeEnvFile = Join-Path $env:TEMP ('acessoja-compose-' + [guid]::NewGuid().ToString('N') + '.env')
[IO.File]::WriteAllText($composeEnvFile, '', (New-Object System.Text.UTF8Encoding($false)))
try {
& $dockerCommand.Source info --format '{{.OSType}}' *> $null
if ($LASTEXITCODE -ne 0) { throw 'Docker Engine indisponivel. Inicie Docker Desktop.' }
if ((& $dockerCommand.Source info --format '{{.OSType}}' 2>$null | Out-String).Trim() -ne 'linux') { throw 'Docker precisa estar em Linux containers/WSL2.' }
& $dockerCommand.Source network inspect acessoja-dev *> $null
if ($LASTEXITCODE -ne 0) {
    & $dockerCommand.Source network create acessoja-dev *> $null
    if ($LASTEXITCODE -ne 0) { throw 'Falha ao criar a rede acessoja-dev.' }
}
foreach ($volumeName in @('acessoja-postgres-dev', 'acessoja-media-dev')) {
    & $dockerCommand.Source volume inspect $volumeName *> $null
    if ($LASTEXITCODE -ne 0) {
        & $dockerCommand.Source volume create $volumeName *> $null
        if ($LASTEXITCODE -ne 0) { throw "Falha ao criar o volume $volumeName." }
    }
}
$imageExists = (& $dockerCommand.Source image inspect acessoja-backend-dev:latest 2>$null)
$upArguments = @('compose', '--env-file', $composeEnvFile, '-f', $compose, 'up', '-d')
if ($Build -or -not $imageExists) { $upArguments += '--build' }
$composeExitCode = 0
Push-Location $root
try {
    & $dockerCommand.Source @upArguments
    $composeExitCode = $LASTEXITCODE
}
finally { Pop-Location }
if ($composeExitCode -ne 0) { throw 'Docker Compose falhou ao iniciar os servicos; consulte a mensagem acima.' }
& $dockerCommand.Source compose --env-file $composeEnvFile -f $compose ps
if ($LASTEXITCODE -ne 0) { throw 'Nao foi possivel consultar o estado dos servicos Docker.' }
try {
    $response = Invoke-WebRequest -Uri 'http://127.0.0.1:8000/health/live/' -UseBasicParsing -TimeoutSec 30
    if ($response.StatusCode -ne 200) { throw 'Healthcheck HTTP retornou status inesperado.' }
} catch { throw 'Servicos iniciados, mas Django nao passou no healthcheck HTTP. Consulte docker compose logs app.' }
Write-Host '[AcessoJa] Servicos saudaveis. API: http://127.0.0.1:8000/api/locais/' -ForegroundColor Green
} finally {
    $env:COMPOSE_ENV_FILES = $previousComposeEnvFiles
    if (Test-Path -LiteralPath $composeEnvFile) { Remove-Item -LiteralPath $composeEnvFile -Force -ErrorAction SilentlyContinue }
}
