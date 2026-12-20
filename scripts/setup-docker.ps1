[CmdletBinding()]
param([switch]$SemDependencias)
$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot 'preparar_ambiente_local.ps1') -Docker -SemInstalarDependencias:$SemDependencias -ErrorAction Stop
Write-Host '[AcessoJa] Preparacao concluida. Revise .env.docker.local e .env.docker.pg antes de subir os servicos.' -ForegroundColor Green
