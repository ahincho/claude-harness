<#
.SYNOPSIS
    Instala claude-harness en el proyecto actual sin clonar el repositorio.

.DESCRIPTION
    Pensado para correrse en una linea desde la raiz del proyecto:

      gh api repos/ahincho/claude-harness/contents/bootstrap/get.ps1 -H "Accept: application/vnd.github.raw" | Out-String | iex

    Resuelve el commit de la rama pedida, baja ese commit como zip a una cache local
    (%LOCALAPPDATA%\claude-harness\<sha>) solo si no esta ya, borra las versiones viejas de esa
    cache y corre bootstrap\install.ps1 desde ahi. Volver a correrlo actualiza el harness.

    La autenticacion usa el token de gh (la cuenta activa, o la de CLAUDE_HARNESS_GH_PROFILE). El
    token vive solo en una variable de este script: no se imprime ni queda en el entorno.

    Opciones por variable de entorno, porque una linea con iex no recibe parametros:
      CLAUDE_HARNESS_REF          rama, tag o commit (por defecto main)
      CLAUDE_HARNESS_GH_PROFILE   cuenta de gh con acceso al repositorio
      CLAUDE_HARNESS_ARGS         parametros extra para install.ps1, por ejemplo "-DryRun"
      CLAUDE_HARNESS_CHECK        si vale 1, corre check.ps1 en vez de install.ps1
#>
[CmdletBinding()]
param(
    [string] $Repo = 'ahincho/claude-harness',
    [string] $Ref = $(if ($env:CLAUDE_HARNESS_REF) { $env:CLAUDE_HARNESS_REF } else { 'main' }),
    [string] $Target = (Get-Location).Path,
    [switch] $Check = ($env:CLAUDE_HARNESS_CHECK -eq '1')
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# --- autenticacion: token de gh, solo en memoria -------------------------------------------
$headers = @{ 'User-Agent' = 'claude-harness-get'; 'X-GitHub-Api-Version' = '2022-11-28' }
if (Get-Command gh -ErrorAction SilentlyContinue) {
    $token = $null
    if ($env:CLAUDE_HARNESS_GH_PROFILE) { $token = (& gh auth token --user $env:CLAUDE_HARNESS_GH_PROFILE 2>$null) }
    else { $token = (& gh auth token 2>$null) }
    if ($token) { $headers['Authorization'] = "Bearer $token" }
}

# --- commit de la referencia ---------------------------------------------------------------
$api = "https://api.github.com/repos/$Repo"
try {
    $commit = Invoke-RestMethod -Uri "$api/commits/$Ref" -Headers $headers
} catch {
    throw "No se pudo leer $Repo@$Ref. Si el repositorio es privado, gh tiene que tener sesion con una cuenta con acceso (o define CLAUDE_HARNESS_GH_PROFILE)."
}
$sha   = $commit.sha
$short = $sha.Substring(0, 7)

# --- cache local -----------------------------------------------------------------------------
$cacheRoot = Join-Path $env:LOCALAPPDATA 'claude-harness'
$dir = Join-Path $cacheRoot $sha
if (-not (Test-Path -LiteralPath (Join-Path $dir 'bootstrap\install.ps1'))) {
    New-Item -ItemType Directory -Path $cacheRoot -Force | Out-Null
    $stage = Join-Path $cacheRoot ("download-" + [guid]::NewGuid().ToString('N'))
    $zip = "$stage.zip"
    try {
        Write-Host "claude-harness: bajando $Repo@$short"
        Invoke-WebRequest -Uri "$api/zipball/$sha" -Headers $headers -OutFile $zip -UseBasicParsing
        Expand-Archive -LiteralPath $zip -DestinationPath $stage -Force
        $inner = Get-ChildItem -LiteralPath $stage -Directory | Select-Object -First 1
        if (-not $inner) { throw 'El zip descargado no trae ninguna carpeta.' }
        if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
        Move-Item -LiteralPath $inner.FullName -Destination $dir
    } finally {
        if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
        if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
    }
} else {
    Write-Host "claude-harness: $Repo@$short ya esta en la cache"
}

# Solo se borran versiones viejas de esta misma cache: carpetas con nombre de commit completo.
Get-ChildItem -LiteralPath $cacheRoot -Directory |
    Where-Object { $_.Name -match '^[0-9a-f]{40}$' -and $_.Name -ne $sha } |
    ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force }

# --- instalar o verificar -------------------------------------------------------------------
$extra = @()
if ($env:CLAUDE_HARNESS_ARGS) { $extra = $env:CLAUDE_HARNESS_ARGS -split '\s+' | Where-Object { $_ } }
if ($Check) {
    & (Join-Path $dir 'bootstrap\check.ps1') -Target $Target
} else {
    $cmd = "& '$((Join-Path $dir 'bootstrap\install.ps1').Replace("'", "''"))' -Target '$($Target.Replace("'", "''"))' -Version '$short' $($extra -join ' ')"
    Invoke-Expression $cmd
}
