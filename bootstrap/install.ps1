<#
.SYNOPSIS
    Instala claude-harness en un proyecto.

.DESCRIPTION
    Copia al proyecto lo que es del harness y GENERA lo que es de la maquina:

      .claude\settings.json            permisos base, atribucion apagada y hooks   (del harness)
      .claude\hooks\                   verificaciones de git                       (del harness)
      .claude\skills\<skill>\          una carpeta por skill del harness; las skills
                                       propias del proyecto no se tocan            (del harness)
      .claude\harness\RULES.md         reglas generales que importa el CLAUDE.md   (del harness)
      .claude\harness\VERSION          commit del harness instalado                (generado)
      .claude\settings.local.json      PATH, cuenta de gh y variables de los hooks;
                                       las demas claves se conservan               (generado)
      CLAUDE.md                        solo si no existe, desde la plantilla; si existe,
                                       solo se le agrega la linea que importa las reglas
      .claude\devsecops.md             flujo DevSecOps de la organizacion; solo si no
                                       existe, desde la plantilla, o el de -DevSecOps

    Lo que se reemplaza con contenido distinto se respalda en .claude\harness-backups\<fecha>\.
    Por defecto, CLAUDE.md y .claude\ se excluyen de git en .git\info\exclude (local, no se
    versiona). NO toca ~/.claude.json, ni las memorias, ni credenciales, y nunca imprime un token.

.PARAMETER Target
    Raiz del proyecto. Por defecto, la carpeta actual.
.PARAMETER GhProfile
    Cuenta de gh para HARNESS_GH_PROFILE. Por defecto, el duenio del remoto origin si hay
    una sesion de gh con ese nombre.
.PARAMETER BaseBranches
    Ramas base del proyecto, separadas por espacio (HARNESS_BASE_BRANCHES).
.PARAMETER BranchPattern
    Patron ERE que debe cumplir el nombre de una rama (HARNESS_BRANCH_PATTERN).
.PARAMETER BranchExample
    Ejemplo de nombre de rama para los mensajes (HARNESS_BRANCH_EXAMPLE).
.PARAMETER HookPrefix
    Prefijo de los mensajes de rechazo de los hooks (HARNESS_HOOK_PREFIX).
.PARAMETER DevSecOps
    Ruta o URL del flujo DevSecOps de la organizacion. Reemplaza .claude\devsecops.md (con
    respaldo si cambia). Sin este parametro, el archivo se crea desde la plantilla solo si falta.
.PARAMETER NoExclude
    No agrega CLAUDE.md ni .claude\ a .git\info\exclude (para proyectos que los versionan).
.PARAMETER DryRun
    Muestra lo que haria sin escribir nada.

.EXAMPLE
    # desde la raiz del proyecto
    powershell -NoProfile -ExecutionPolicy Bypass -File <ruta-al-harness>\bootstrap\install.ps1
    # si el harness esta clonado dentro del proyecto
    powershell -NoProfile -ExecutionPolicy Bypass -File claude-harness\bootstrap\install.ps1
#>
[CmdletBinding()]
param(
    [string] $Target,
    [string] $GhProfile,
    [string] $BaseBranches,
    [string] $BranchPattern,
    [string] $BranchExample,
    [string] $HookPrefix,
    [string] $DevSecOps,
    [switch] $NoExclude,
    [switch] $DryRun,
    # Commit del harness; lo pasa get.ps1, porque una copia bajada como zip no tiene .git.
    [string] $Version
)

$ErrorActionPreference = 'Stop'

$harness = Split-Path -Parent $PSScriptRoot
if (-not $Target) { $Target = (Get-Location).Path }
$Target = (Resolve-Path -LiteralPath $Target).Path
if ($Target -eq $harness) { throw 'El destino es el propio claude-harness. Corre el install desde la raiz de un proyecto o pasa -Target.' }

$stamp      = Get-Date -Format 'yyyyMMdd-HHmmss'
$backupRoot = Join-Path $Target ".claude\harness-backups\$stamp"
$changed    = 0
$backups    = 0
$utf8       = New-Object System.Text.UTF8Encoding $false

# Corre un comando nativo sin que su stderr se vuelva una excepcion: PowerShell 5.1 con
# ErrorActionPreference Stop convierte cualquier linea de stderr redirigida en un error.
function Invoke-Quiet { param([scriptblock] $Block)
    $ErrorActionPreference = 'Continue'
    & $Block 2>$null
}

function Write-Step { param([string] $Text) Write-Host "  $Text" }

Write-Host ''
Write-Host 'claude-harness' -ForegroundColor Cyan
Write-Host "  origen:  $harness"
Write-Host "  destino: $Target"
if ($DryRun) { Write-Host '  MODO SIMULACION: no se escribe nada' -ForegroundColor Yellow }
Write-Host ''

# Huella de un archivo o de una carpeta entera: ruta relativa y hash de cada archivo.
function Get-TreeHash {
    param([string] $Path)
    if (-not (Test-Path -LiteralPath $Path)) { return '' }
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return (Get-FileHash -LiteralPath $Path).Hash }
    $base = (Resolve-Path -LiteralPath $Path).Path
    $parts = Get-ChildItem -LiteralPath $base -Recurse -File | Sort-Object FullName | ForEach-Object {
        $_.FullName.Substring($base.Length) + '=' + (Get-FileHash -LiteralPath $_.FullName).Hash
    }
    return ($parts -join ';')
}

function Backup-Piece {
    param([string] $Relative)
    $src = Join-Path $Target $Relative
    if (-not (Test-Path -LiteralPath $src)) { return }
    $dst = Join-Path $backupRoot $Relative
    if (-not $DryRun) {
        $parent = Split-Path -Parent $dst
        if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
        Copy-Item -LiteralPath $src -Destination $dst -Recurse -Force
    }
    $script:backups++
}

# Copia una pieza del harness al proyecto, solo si cambio.
function Copy-Piece {
    param([string] $Relative)
    $src = Join-Path $harness $Relative
    $dst = Join-Path $Target $Relative
    if ((Get-TreeHash $src) -eq (Get-TreeHash $dst)) { Write-Step "igual    $Relative"; return }
    Backup-Piece $Relative
    if (-not $DryRun) {
        $parent = Split-Path -Parent $dst
        if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
        if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Recurse -Force }
        Copy-Item -LiteralPath $src -Destination $dst -Recurse -Force
    }
    $script:changed++
    Write-Step "copiado  $Relative"
}

# --- piezas del harness ------------------------------------------------------
Copy-Piece '.claude\settings.json'
Copy-Piece '.claude\hooks'
Copy-Piece '.claude\harness\RULES.md'
foreach ($skill in Get-ChildItem -LiteralPath (Join-Path $harness '.claude\skills') -Directory) {
    Copy-Piece ".claude\skills\$($skill.Name)"
}

$version = $Version
if (-not $version -and (Test-Path -LiteralPath (Join-Path $harness '.git'))) {
    $version = (Invoke-Quiet { git -C $harness rev-parse --short HEAD })
    $dirty = (Invoke-Quiet { git -C $harness status --porcelain })
    if ($version -and $dirty) { $version = "$version+cambios-sin-commitear" }
}
if (-not $version) { $version = 'desconocida' }
$versionFile = Join-Path $Target '.claude\harness\VERSION'
if (-not $DryRun) {
    $vdir = Split-Path -Parent $versionFile
    if (-not (Test-Path -LiteralPath $vdir)) { New-Item -ItemType Directory -Path $vdir -Force | Out-Null }
    [System.IO.File]::WriteAllText($versionFile, "$version`n", $utf8)
}
Write-Step "version  $version"

# --- CLAUDE.md del proyecto --------------------------------------------------
Write-Host ''
Write-Host 'CLAUDE.md del proyecto' -ForegroundColor Cyan
$import = '@.claude/harness/RULES.md'
$claude = Join-Path $Target 'CLAUDE.md'
if (-not (Test-Path -LiteralPath $claude)) {
    $text = [System.IO.File]::ReadAllText((Join-Path $harness 'templates\CLAUDE.md'), $utf8)
    $text = $text.Replace('<Nombre del proyecto>', (Split-Path -Leaf $Target))
    if (-not $DryRun) { [System.IO.File]::WriteAllText($claude, $text, $utf8) }
    $changed++
    Write-Step 'creado   CLAUDE.md desde la plantilla: completa las secciones del proyecto'
} else {
    $text = [System.IO.File]::ReadAllText($claude, $utf8)
    if ($text.Contains($import)) {
        Write-Step 'ya importa las reglas del harness'
    } else {
        Backup-Piece 'CLAUDE.md'
        $lines = [System.Collections.Generic.List[string]]($text -split "`n")
        $at = 0
        if ($lines.Count -gt 0 -and $lines[0].StartsWith('# ')) { $at = 1 }
        $lines.Insert($at, '')
        $lines.Insert($at + 1, $import)
        if (-not $DryRun) { [System.IO.File]::WriteAllText($claude, ($lines -join "`n"), $utf8) }
        $changed++
        Write-Step 'agregada la linea que importa las reglas (el resto del archivo no cambia)'
    }
}

# --- flujo DevSecOps de la organizacion ---------------------------------------
Write-Host ''
Write-Host 'Flujo DevSecOps' -ForegroundColor Cyan
$devsecRel = '.claude\devsecops.md'
$devsecPath = Join-Path $Target $devsecRel
$devsecText = $null
if ($DevSecOps) {
    if ($DevSecOps -match '^https?://') {
        $download = [System.IO.Path]::GetTempFileName()
        try {
            Invoke-WebRequest -Uri $DevSecOps -OutFile $download -UseBasicParsing -Headers @{ 'User-Agent' = 'claude-harness' }
            $devsecText = [System.IO.File]::ReadAllText($download, $utf8)
        } finally { Remove-Item -LiteralPath $download -Force -ErrorAction SilentlyContinue }
    } else {
        $devsecText = [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $DevSecOps).Path, $utf8)
    }
    $devsecText = $devsecText.TrimStart([char]0xFEFF).Replace("`r`n", "`n")
    $current = $null
    if (Test-Path -LiteralPath $devsecPath) { $current = [System.IO.File]::ReadAllText($devsecPath, $utf8) }
    if ($current -eq $devsecText) {
        Write-Step "igual    $devsecRel (el de la organizacion)"
    } else {
        Backup-Piece $devsecRel
        if (-not $DryRun) {
            $dir = Split-Path -Parent $devsecPath
            if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
            [System.IO.File]::WriteAllText($devsecPath, $devsecText, $utf8)
        }
        $changed++
        Write-Step "copiado  $devsecRel desde $DevSecOps"
    }
} elseif (-not (Test-Path -LiteralPath $devsecPath)) {
    if (-not $DryRun) {
        $dir = Split-Path -Parent $devsecPath
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        Copy-Item -LiteralPath (Join-Path $harness 'templates\DEVSECOPS.md') -Destination $devsecPath
    }
    $changed++
    Write-Step "creado   $devsecRel desde la plantilla: describe el flujo de la organizacion, o reinstala con -DevSecOps <ruta o URL>"
} else {
    Write-Step "ya existe $devsecRel (es del proyecto; no se toca)"
}

# --- settings.local.json para ESTA maquina ------------------------------------
Write-Host ''
Write-Host '.claude\settings.local.json' -ForegroundColor Cyan

$entries = @()
foreach ($block in @([Environment]::GetEnvironmentVariable('Path', 'User'),
                     [Environment]::GetEnvironmentVariable('Path', 'Machine'))) {
    if (-not $block) { continue }
    foreach ($e in $block.Split(';')) {
        $clean = $e.Trim().TrimEnd('\')
        if ($clean -and ($entries -notcontains $clean)) { $entries += $clean }
    }
}
# Git for Windows: los hooks usan bash, grep, awk, sed y stat, que viven en Git\usr\bin, y el
# registro suele traer solo Git\cmd. Se agregan y van primero.
$gitRoot = $null
$gitCmd = Get-Command git.exe -ErrorAction SilentlyContinue
if ($gitCmd) { $gitRoot = Split-Path -Parent (Split-Path -Parent $gitCmd.Source) }
if (-not $gitRoot -or -not (Test-Path -LiteralPath (Join-Path $gitRoot 'usr\bin'))) {
    foreach ($c in @("$env:ProgramFiles\Git", "${env:ProgramFiles(x86)}\Git", "$env:LOCALAPPDATA\Programs\Git")) {
        if (Test-Path -LiteralPath (Join-Path $c 'usr\bin')) { $gitRoot = $c; break }
    }
}
$gitDirs = @()
if ($gitRoot) {
    foreach ($sub in @('usr\bin', 'mingw64\bin', 'bin', 'cmd')) {
        $p = Join-Path $gitRoot $sub
        if (Test-Path -LiteralPath $p) { $gitDirs += $p.TrimEnd('\') }
    }
}
$localBin = Join-Path $env:USERPROFILE '.local\bin'
if ((Test-Path -LiteralPath (Join-Path $localBin 'jq.exe')) -and ($entries -notcontains $localBin)) { $entries += $localBin }
$rest = @(); foreach ($e in $entries) { if ($gitDirs -notcontains $e) { $rest += $e } }
$finalPath = @($gitDirs + $rest)
if ($gitDirs.Count -eq 0) { Write-Warning 'No se encontro Git for Windows: los hooks necesitan bash, grep, awk, sed y stat.' }

if (-not $GhProfile -and (Get-Command gh -ErrorAction SilentlyContinue)) {
    $remote = (Invoke-Quiet { git -C $Target remote get-url origin })
    if ($remote -match '[:/]([^/:]+)/[^/]+?(\.git)?$') {
        $owner = $Matches[1]
        $null = (Invoke-Quiet { gh auth token --user $owner })
        if ($LASTEXITCODE -eq 0) { $GhProfile = $owner }
    }
}

$localPath = Join-Path $Target '.claude\settings.local.json'
$previous = $null
$settings = [pscustomobject]@{}
if (Test-Path -LiteralPath $localPath) {
    $previous = [System.IO.File]::ReadAllText($localPath, $utf8)
    try { $settings = $previous | ConvertFrom-Json } catch { throw "settings.local.json existe pero no es JSON valido: $localPath" }
}
if (-not $settings.PSObject.Properties['$schema']) {
    $settings | Add-Member -NotePropertyName '$schema' -NotePropertyValue 'https://json.schemastore.org/claude-code-settings.json'
}
if (-not $settings.PSObject.Properties['env']) { $settings | Add-Member -NotePropertyName env -NotePropertyValue ([pscustomobject]@{}) }
function Set-Env { param([string] $Name, [string] $Value)
    if (-not $Value) { return }
    $settings.env | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force
}
Set-Env 'PATH' ($finalPath -join ';')
Set-Env 'HARNESS_GH_PROFILE' $GhProfile
Set-Env 'HARNESS_BASE_BRANCHES' $BaseBranches
Set-Env 'HARNESS_BRANCH_PATTERN' $BranchPattern
Set-Env 'HARNESS_BRANCH_EXAMPLE' $BranchExample
Set-Env 'HARNESS_HOOK_PREFIX' $HookPrefix

$json = $settings | ConvertTo-Json -Depth 10
if ($previous -eq $json) {
    Write-Step 'igual    (solo se actualizan PATH, cuenta de gh y variables de los hooks; el resto se conserva)'
} else {
    Backup-Piece '.claude\settings.local.json'
    if (-not $DryRun) {
        $dir = Split-Path -Parent $localPath
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        [System.IO.File]::WriteAllText($localPath, $json, $utf8)
    }
    $changed++
    Write-Step 'generado (PATH, cuenta de gh y variables de los hooks; el resto de las claves se conserva)'
}
Write-Step "PATH: $($finalPath.Count) entradas (Git for Windows: $($gitDirs.Count))"
if ($GhProfile) { Write-Step "HARNESS_GH_PROFILE: $GhProfile" } else { Write-Step 'HARNESS_GH_PROFILE: sin definir (solo lo usan las skills de gh; se fija con -GhProfile <cuenta>)' }

# --- exclusion local de git --------------------------------------------------
Write-Host ''
Write-Host 'git' -ForegroundColor Cyan
$gitDir = (Invoke-Quiet { git -C $Target rev-parse --absolute-git-dir })
if ($LASTEXITCODE -ne 0 -or -not $gitDir) {
    Write-Step 'el proyecto no es un repositorio git'
} else {
    # Lo de la maquina y los respaldos nunca se versionan; CLAUDE.md y .claude\, salvo -NoExclude.
    $wanted = @('/.claude/settings.local.json', '/.claude/harness-backups/')
    # Si el harness vive dentro del proyecto (<proyecto>\claude-harness), es otro repositorio: se ignora.
    if ($harness.StartsWith($Target + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
        $wanted += ('/' + $harness.Substring($Target.Length + 1).Replace('\', '/') + '/')
    }
    if ($NoExclude) { Write-Step 'sin exclusion de CLAUDE.md ni .claude\ (-NoExclude)' }
    else { $wanted += @('/CLAUDE.md', '/.claude/') }
    $excludeFile = Join-Path $gitDir 'info\exclude'
    $current = @(); if (Test-Path -LiteralPath $excludeFile) { $current = Get-Content -LiteralPath $excludeFile }
    $toAdd = @(); foreach ($w in $wanted) { if ($current -notcontains $w) { $toAdd += $w } }
    if ($toAdd.Count -gt 0) {
        if (-not $DryRun) {
            $dir = Split-Path -Parent $excludeFile
            if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
            $lines = @('', '# claude-harness (bootstrap\install.ps1)') + $toAdd
            [System.IO.File]::AppendAllText($excludeFile, (($lines -join "`n") + "`n"), $utf8)
        }
        foreach ($w in $toAdd) { Write-Step "excluido $w (en .git\info\exclude, local)" }
    } else { Write-Step 'todo lo que corresponde ya estaba excluido' }
}

# --- resumen ---------------------------------------------------------------------
Write-Host ''
Write-Host "Resumen: $changed cambios" -ForegroundColor Cyan
if ($backups -gt 0) { Write-Step "respaldos: $backups en .claude\harness-backups\$stamp" }
if ($changed -gt 0) { Write-Step 'Reinicia Claude Code en el proyecto: settings y hooks se leen al arrancar.' }
if ($PSBoundParameters.ContainsKey('Version')) { Write-Step 'Verificar: la misma linea con $env:CLAUDE_HARNESS_CHECK = 1 antes' }
else { Write-Step "Verificar: powershell -NoProfile -ExecutionPolicy Bypass -File `"$harness\bootstrap\check.ps1`" -Target `"$Target`"" }
Write-Host ''
