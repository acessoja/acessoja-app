<#
.SYNOPSIS
    Prepara dependencias locais Windows sem sobrescrever .env ou banco existentes.
.EXAMPLE
    .\scripts\preparar_ambiente_local.ps1
.EXAMPLE
    .\scripts\preparar_ambiente_local.ps1 -PrepararBanco -CarregarCatalogo
#>
[CmdletBinding()]
param(
    [switch]$SemInstalarDependencias,
    [switch]$PrepararBanco,
    [switch]$CarregarCatalogo,
    [switch]$Docker
)
$ErrorActionPreference = 'Stop'
$raiz = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$frontend = Join-Path $raiz 'frontend'
if ($CarregarCatalogo -and -not $PrepararBanco) {
    throw 'Para carregar o catalogo em um banco, use -PrepararBanco -CarregarCatalogo explicitamente.'
}

function New-PrivateCopyIfMissing([string]$Template, [string]$Destination) {
    if (Test-Path -LiteralPath $Destination -PathType Leaf) {
        Write-Host ('[AcessoJa] Arquivo privado existente preservado: ' + [IO.Path]::GetFileName($Destination))
        return
    }
    if (-not (Test-Path -LiteralPath $Template -PathType Leaf)) { throw ('Template ausente: ' + [IO.Path]::GetFileName($Template)) }
    Copy-Item -LiteralPath $Template -Destination $Destination
    Write-Host ('[AcessoJa] Arquivo privado criado: ' + [IO.Path]::GetFileName($Destination)) -ForegroundColor Green
}

function New-SecureToken([int]$Length) {
    $bytes = New-Object byte[] $Length
    $generator = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try { $generator.GetBytes($bytes) } finally { $generator.Dispose() }
    return [Convert]::ToBase64String($bytes).TrimEnd('=').Replace('+','A').Replace('/','B')
}

function Read-EnvValues([string]$Path) {
    $values = @{}
    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)=(.*)$') { $values[$Matches[1]] = $Matches[2] }
    }
    return $values
}

function Assert-DockerEnvPair([string]$LocalPath, [string]$PgPath) {
    if (-not (Test-Path -LiteralPath $LocalPath) -and -not (Test-Path -LiteralPath $PgPath)) {
        $password = New-SecureToken 36
        $secretKey = New-SecureToken 64
        $pgText = [IO.File]::ReadAllText($pgExample).Replace('replace-local-password', $password)
        $localText = [IO.File]::ReadAllText($localExample).Replace('replace-local-password', $password).Replace('replace-local-secret', $secretKey)
        if ($pgText.Contains('replace-local-') -or $localText.Contains('replace-local-')) { throw 'Os templates Docker contem placeholders nao reconhecidos.' }
        [IO.File]::WriteAllText($PgPath, $pgText, (New-Object System.Text.UTF8Encoding($false)))
        try { [IO.File]::WriteAllText($LocalPath, $localText, (New-Object System.Text.UTF8Encoding($false))) }
        catch { Remove-Item -LiteralPath $PgPath -Force -ErrorAction SilentlyContinue; throw 'Nao foi possivel criar o segundo arquivo privado; o arquivo criado nesta tentativa foi removido.' }
        Write-Host '[AcessoJa] Arquivos Docker privados criados com credenciais aleatorias.' -ForegroundColor Green
        return
    }
    if ((Test-Path -LiteralPath $LocalPath) -xor (Test-Path -LiteralPath $PgPath)) {
        throw 'Somente um arquivo .env.docker existe. Por seguranca, nenhum arquivo foi alterado. Restaure o par correspondente ao banco existente ou mova o unico arquivo para backup manual e prepare um banco novo.'
    }
    $pgValues = Read-EnvValues $PgPath
    $localValues = Read-EnvValues $LocalPath
    foreach ($key in @('POSTGRES_DB','POSTGRES_USER','POSTGRES_PASSWORD')) {
        if (-not $pgValues.ContainsKey($key) -or [string]::IsNullOrWhiteSpace($pgValues[$key]) -or $pgValues[$key].StartsWith('replace-local-')) {
            throw ('Configuracao incompleta/invalida em .env.docker.pg (' + $key + '). Nenhum arquivo foi alterado.')
        }
    }
    if ($pgValues['POSTGRES_DB'] -cne 'acessoja_dev' -or $pgValues['POSTGRES_USER'] -cne 'acessoja_dev') {
        throw 'POSTGRES_DB e POSTGRES_USER precisam corresponder ao healthcheck e contratos atuais do Compose. Arquivos preservados.'
    }
    foreach ($key in @('SECRET_KEY','DATABASE_URL','APP_ENV','DJANGO_SETTINGS_MODULE')) {
        if (-not $localValues.ContainsKey($key) -or [string]::IsNullOrWhiteSpace($localValues[$key]) -or $localValues[$key].StartsWith('replace-local-')) {
            throw ('Configuracao incompleta/invalida em .env.docker.local (' + $key + '). Nenhum arquivo foi alterado.')
        }
    }
    $expectedPrefix = 'postgresql://' + $pgValues['POSTGRES_USER'] + ':'
    $expectedSuffix = '@acessoja-postgres-dev:5432/' + $pgValues['POSTGRES_DB']
    $databaseUrl = $localValues['DATABASE_URL']
    if (-not $databaseUrl.StartsWith($expectedPrefix) -or -not $databaseUrl.EndsWith($expectedSuffix)) {
        throw 'DATABASE_URL nao corresponde ao usuario/banco definidos no .env.docker.pg. Arquivos preservados; revise-os sem alterar o volume PostgreSQL.'
    }
    $urlPassword = $databaseUrl.Substring($expectedPrefix.Length, $databaseUrl.Length - $expectedPrefix.Length - $expectedSuffix.Length)
    if ($urlPassword -cne $pgValues['POSTGRES_PASSWORD']) { throw 'As credenciais Django/PostgreSQL nao correspondem. Arquivos preservados; a senha de um volume inicializado exige procedimento manual no banco.' }
    if ($localValues['DJANGO_SETTINGS_MODULE'] -cne 'acessoja.settings' -or $localValues['CACHE_URL'] -notmatch '^rediscache://acessoja-redis-dev:6379/\d+$') {
        throw 'DJANGO_SETTINGS_MODULE ou CACHE_URL nao corresponde ao Compose local. Arquivos preservados.'
    }
    Write-Host '[AcessoJa] Arquivos Docker presentes e coerentes; valores secretos nao foram exibidos.' -ForegroundColor Green
}

$exemplo = Join-Path $frontend 'config\dev.example.json'
$local = Join-Path $frontend 'config\dev.local.json'
New-PrivateCopyIfMissing $exemplo $local

if ($Docker) {
    $dockerCommand = Get-Command docker -ErrorAction SilentlyContinue
    if (-not $dockerCommand) { throw 'Docker CLI nao encontrado. Instale Docker Desktop e habilite integracao WSL2.' }
    $version = (& $dockerCommand.Source compose version --short 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) { throw 'Docker Compose plugin nao esta disponivel.' }
    if ($version -notmatch '^v?(\d+)\.(\d+)') { throw 'Nao foi possivel identificar a versao do Docker Compose.' }
    $composeMajor = [int]$Matches[1]; $composeMinor = [int]$Matches[2]
    if ($composeMajor -lt 2 -or ($composeMajor -eq 2 -and $composeMinor -lt 30)) { throw ('Docker Compose 2.30+ necessario para env_file format raw; encontrado: ' + $version) }
    & $dockerCommand.Source info --format '{{.OSType}}' *> $null
    if ($LASTEXITCODE -ne 0) { throw 'Docker Desktop nao esta iniciado ou o engine WSL2 nao esta acessivel.' }
    $osType = (& $dockerCommand.Source info --format '{{.OSType}}' 2>$null | Out-String).Trim()
    if ($osType -ne 'linux') { throw 'O Docker engine precisa estar em modo Linux containers (WSL2).' }
    Write-Host ('[AcessoJa] Docker engine Linux e Compose ' + $version + ' detectados.') -ForegroundColor Green
    $pgExample = Join-Path $raiz '.env.docker.pg.example'
    $localExample = Join-Path $raiz '.env.docker.local.example'
    $pgFile = Join-Path $raiz '.env.docker.pg'
    $localFile = Join-Path $raiz '.env.docker.local'
    Assert-DockerEnvPair $localFile $pgFile
    $android = Get-Command adb -ErrorAction SilentlyContinue
    if (-not $android) { throw 'ADB nao encontrado. Instale Android SDK Platform-Tools e configure PATH ou ANDROID_SDK_ROOT.' }
    Write-Host '[AcessoJa] ADB detectado.' -ForegroundColor Green
    Write-Host '[AcessoJa] Ative WSL2 e a integracao da distribuicao em Docker Desktop > Settings > Resources > WSL Integration.'
    Write-Host '[AcessoJa] Para Android, habilite Opcoes do desenvolvedor e Depuracao USB no telefone.'
    return
}
$python = $null
foreach ($candidato in @((Join-Path $raiz '.venv\Scripts\python.exe'), (Join-Path $raiz 'venv\Scripts\python.exe'))) {
    if (Test-Path -LiteralPath $candidato -PathType Leaf) { $python = $candidato; break }
}
if (-not $python) {
    $venv = Join-Path $raiz '.venv'
    $launcher = Get-Command py -ErrorAction SilentlyContinue
    if ($launcher) {
        & py -3.12 -m venv $venv
        if ($LASTEXITCODE -ne 0) { throw 'Python 3.12 nao encontrado. Instale Python 3.12 e execute novamente.' }
    } else {
        $pyCmd = Get-Command python -ErrorAction SilentlyContinue
        if (-not $pyCmd) { throw 'Instale Python 3.12 (comando py ou python) antes de continuar.' }
        $ver = (& python -c 'import sys; print(str(sys.version_info[0])+chr(46)+str(sys.version_info[1]))').Trim()
        if ($ver -ne '3.12') { throw ('Python 3.12 requerido para criar o ambiente; encontrado: ' + $ver) }
        & python -m venv $venv
        if ($LASTEXITCODE -ne 0) { throw 'Falha ao criar o ambiente virtual Python.' }
    }
    $python = Join-Path $venv 'Scripts\python.exe'
    Write-Host '[AcessoJa] Ambiente Python local criado.' -ForegroundColor Green
} else {
    Write-Host '[AcessoJa] Ambiente virtual existente preservado.'
}
$versaoPython = (& $python -c 'import sys; print(str(sys.version_info[0])+chr(46)+str(sys.version_info[1]))').Trim()
if ($LASTEXITCODE -ne 0) { throw 'Nao foi possivel executar o Python do ambiente virtual.' }
if ($versaoPython -ne '3.12') {
    Write-Warning ('Ambiente virtual usa Python ' + $versaoPython + '. O projeto documenta Python 3.12; dependencias e Graphify podem falhar em outra versao. O ambiente nao sera removido.')
}
if (-not $SemInstalarDependencias) {
    Push-Location $raiz
    try {
        & $python -m pip install -r 'backend/requirements.txt'
        if ($LASTEXITCODE -ne 0) { throw 'pip install falhou. Verifique sua versao Python e o requirements.' }
    } finally { Pop-Location }
} else {
    Write-Host '[AcessoJa] Instalacao de dependencias Python dispensada.'
}

$envLocal = Join-Path $raiz '.env'
if (-not (Test-Path -LiteralPath $envLocal -PathType Leaf)) {
    $secret = (& $python -c 'import secrets; print(secrets.token_urlsafe(64))').Trim()
    if ($LASTEXITCODE -ne 0 -or -not $secret) { throw 'Falha ao gerar SECRET_KEY local.' }
    $linhas = @(
        ('SECRET_KEY=' + $secret),
        'DEBUG=True',
        'APP_ENV=local',
        'DATABASE_URL=sqlite:///./.venv/acessoja_local.sqlite3',
        'ALLOWED_HOSTS=localhost,127.0.0.1,10.0.2.2',
        'CORS_ALLOWED_ORIGINS=http://localhost:7357,http://127.0.0.1:7357',
        'CSRF_TRUSTED_ORIGINS=http://localhost:7357,http://127.0.0.1:7357',
        'EMAIL_BACKEND=django.core.mail.backends.console.EmailBackend'
    )
    [IO.File]::WriteAllText($envLocal, ($linhas -join "`r`n") + "`r`n", (New-Object System.Text.UTF8Encoding($false)))
    Write-Host '[AcessoJa] .env local criado com chave nova e banco SQLite separado em .venv/. Nunca publique esse arquivo.' -ForegroundColor Green
} else {
    Write-Host '[AcessoJa] .env existente preservado integralmente.'
}

$fvm = Get-Command fvm -ErrorAction SilentlyContinue
$flutter = Get-Command flutter -ErrorAction SilentlyContinue
if ($fvm) { $flutterExe = $fvm.Source; $prefixo = @('flutter') }
elseif ($flutter) { $flutterExe = $flutter.Source; $prefixo = @() }
else { $flutterExe = $null; $prefixo = @() }
if (-not $flutterExe) {
    Write-Warning 'Flutter nao detectado. Instale Flutter 3.47.x ou FVM para preparar o frontend.'
} elseif (-not $SemInstalarDependencias) {
    $versaoArgs = @($prefixo) + @('--version')
    $versaoFlutter = (& $flutterExe @versaoArgs 2>&1 | Out-String)
    if ($LASTEXITCODE -ne 0 -or $versaoFlutter -notmatch 'Flutter\s+3\.47\.\d+(?:\s|$)') {
        throw 'Este repositorio aceita Flutter 3.47.x; o FVM permanece fixado em 3.47.4. Ajuste Flutter/FVM antes de instalar dependencias.'
    }
    Push-Location $frontend
    try {
        $pubArgs = @($prefixo) + @('pub', 'get')
        & $flutterExe @pubArgs
        if ($LASTEXITCODE -ne 0) { throw 'flutter pub get falhou.' }
    } finally { Pop-Location }
}
if ($PrepararBanco) {
    Write-Warning 'Opcao explicita: aplicar migrations no banco identificado pelo .env atual. Verifique o DATABASE_URL e tenha backup antes de continuar.'
    Push-Location $raiz
    try {
        & $python manage.py check
        if ($LASTEXITCODE -ne 0) { throw 'Django check falhou.' }
        & $python manage.py migrate --noinput
        if ($LASTEXITCODE -ne 0) { throw 'Falha nas migrations. Nenhum comando de limpeza foi executado.' }
        if ($CarregarCatalogo) {
            $catalogo = Join-Path $raiz 'dados_iniciais\catalogo_anapolis.json'
            if (-not (Test-Path -LiteralPath $catalogo -PathType Leaf)) { throw 'Catalogo de demonstracao ausente; nao ha o que carregar.' }
            & $python manage.py carregar_catalogo_demo --arquivo $catalogo
            if ($LASTEXITCODE -ne 0) { throw 'Falha ao carregar catalogo de demonstracao. Verifique logs e banco.' }
        }
    } finally { Pop-Location }
} else {
    Write-Host '[AcessoJa] Banco preservado; migrations/carga nao foram executadas. Para banco NOVO use -PrepararBanco -CarregarCatalogo.'
}
Write-Host '[AcessoJa] Preparacao concluida conforme as etapas acima.' -ForegroundColor Green
