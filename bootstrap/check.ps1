<#
.SYNOPSIS
    Verifica claude-harness en un proyecto. No modifica nada.

.DESCRIPTION
    Comprueba herramientas, que lo instalado coincida con el harness, que el CLAUDE.md del
    proyecto importe las reglas, el settings.local.json de la maquina, la cuenta de gh (sin
    imprimir el token), el frontmatter de las skills (BOM y ': ' en la descripcion), que los
    JSON parseen, que los hooks bloqueen de verdad y la exclusion de git.

    Sale con codigo distinto de cero si encuentra alguna falla.

.PARAMETER Target
    Raiz del proyecto. Por defecto, la carpeta actual.
#>
[CmdletBinding()]
param([string] $Target)

$ErrorActionPreference = 'Stop'
$harness = Split-Path -Parent $PSScriptRoot
if (-not $Target) { $Target = (Get-Location).Path }
$Target = (Resolve-Path -LiteralPath $Target).Path
$utf8 = New-Object System.Text.UTF8Encoding $false

# Corre un comando nativo sin que su stderr se vuelva una excepcion: PowerShell 5.1 con
# ErrorActionPreference Stop convierte cualquier linea de stderr redirigida en un error.
function Invoke-Quiet { param([scriptblock] $Block)
    $ErrorActionPreference = 'Continue'
    & $Block 2>$null
}

$fails = 0
function Ok   { param([string] $T) Write-Host "  ok     $T" }
function Fail { param([string] $T) Write-Host "  FALLA  $T" -ForegroundColor Red; $script:fails++ }
function Warn { param([string] $T) Write-Host "  aviso  $T" -ForegroundColor Yellow }

Write-Host ''
Write-Host "claude-harness - verificacion de $Target" -ForegroundColor Cyan

# --- herramientas -------------------------------------------------------------
Write-Host ''; Write-Host 'Herramientas' -ForegroundColor Cyan
if (Get-Command git -ErrorAction SilentlyContinue) { Ok 'git' } else { Fail 'git no esta en el PATH' }
$hasGh = [bool](Get-Command gh -ErrorAction SilentlyContinue)
if ($hasGh) { Ok 'gh' } else { Warn 'gh no esta en el PATH (solo lo usan las skills de gh)' }
# El bash de los hooks es el de Git for Windows. En PowerShell, 'bash' suele resolver al de WSL
# (System32\bash.exe), que no sirve: se busca junto a git.exe.
# git.exe puede resolver a Git\cmd, Git\bin o Git\mingw64\bin segun desde donde se lance, asi
# que se prueba subiendo uno y dos niveles, y despues las ubicaciones estandar.
$gitBash = $null
$roots = @()
$gitCmd = Get-Command git.exe -ErrorAction SilentlyContinue
if ($gitCmd) {
    $one = Split-Path -Parent (Split-Path -Parent $gitCmd.Source)
    $roots += $one
    $roots += Split-Path -Parent $one
}
$roots += @("$env:ProgramFiles\Git", "${env:ProgramFiles(x86)}\Git", "$env:LOCALAPPDATA\Programs\Git")
foreach ($r in $roots) {
    if (-not $r) { continue }
    $p = Join-Path $r 'usr\bin\bash.exe'
    if (Test-Path -LiteralPath $p) { $gitBash = $p; break }
}
if ($gitBash) { Ok "bash de Git for Windows ($gitBash)" } else { Fail 'no se encontro el bash de Git for Windows' }
if (Get-Command jq -ErrorAction SilentlyContinue) { Ok 'jq' }
elseif (Test-Path (Join-Path $env:USERPROFILE '.local\bin\jq.exe')) { Ok 'jq (en ~/.local/bin)' }
else { Fail 'jq no se encuentra: sin jq los hooks dejan pasar todo en silencio' }

# --- lo instalado coincide con el harness ---------------------------------------
Write-Host ''; Write-Host 'Instalacion' -ForegroundColor Cyan
$sources = @(Get-Item -LiteralPath (Join-Path $harness '.claude\settings.json'))
$sources += Get-ChildItem -LiteralPath (Join-Path $harness '.claude') -Recurse -File |
    Where-Object { $_.FullName -notlike '*\.claude\settings.json' -and $_.Name -ne 'settings.local.json' }
$drift = 0
foreach ($s in $sources) {
    $rel = $s.FullName.Substring($harness.Length).TrimStart('\')
    $dst = Join-Path $Target $rel
    if (-not (Test-Path -LiteralPath $dst)) { Fail "falta instalar $rel"; $drift++; continue }
    if ((Get-FileHash -LiteralPath $s.FullName).Hash -ne (Get-FileHash -LiteralPath $dst).Hash) {
        Fail "difiere del harness: $rel (se edito en el proyecto, o falta reinstalar)"; $drift++
    }
}
if ($drift -eq 0) { Ok "$($sources.Count) archivos iguales al harness" }
$vf = Join-Path $Target '.claude\harness\VERSION'
if (Test-Path -LiteralPath $vf) { Ok "version instalada: $((Get-Content -LiteralPath $vf -Raw).Trim())" } else { Warn 'sin .claude\harness\VERSION' }

$claude = Join-Path $Target 'CLAUDE.md'
if (-not (Test-Path -LiteralPath $claude)) { Fail 'el proyecto no tiene CLAUDE.md' }
else {
    $text = [System.IO.File]::ReadAllText($claude, $utf8)
    if ($text -match '(?m)^@\.claude/harness/RULES\.md\s*$') { Ok 'CLAUDE.md importa las reglas del harness' }
    else { Fail 'CLAUDE.md no tiene la linea @.claude/harness/RULES.md' }
    if ($text.Contains('<Una o dos frases')) { Warn 'CLAUDE.md conserva textos de la plantilla sin completar' }
}

$devsec = Join-Path $Target '.claude\devsecops.md'
if (-not (Test-Path -LiteralPath $devsec)) { Warn 'sin .claude\devsecops.md: la skill devsecops aplica solo la linea base' }
elseif ([System.IO.File]::ReadAllText($devsec, $utf8).Contains('Estado: plantilla')) { Warn '.claude\devsecops.md sigue siendo la plantilla: describe el flujo o reinstala con -DevSecOps <ruta o URL>' }
else { Ok 'flujo DevSecOps descrito en .claude\devsecops.md' }

# --- settings.local.json y cuenta de gh -------------------------------------------
Write-Host ''; Write-Host 'Configuracion de la maquina' -ForegroundColor Cyan
$localPath = Join-Path $Target '.claude\settings.local.json'
$local = $null
if (Test-Path -LiteralPath $localPath) {
    try { $local = [System.IO.File]::ReadAllText($localPath, $utf8) | ConvertFrom-Json; Ok 'settings.local.json parsea' }
    catch { Fail 'settings.local.json no es JSON valido' }
} else { Fail 'falta .claude\settings.local.json: corre bootstrap\install.ps1' }
if ($local) {
    if ($local.env -and $local.env.PATH) { Ok 'PATH definido' } else { Fail 'settings.local.json sin env.PATH' }
    $gp = $null; if ($local.env) { $gp = $local.env.HARNESS_GH_PROFILE }
    if ($gp -and -not $hasGh) { Warn "HARNESS_GH_PROFILE = $gp, pero gh no esta instalado" }
    elseif ($gp) {
        $null = (Invoke-Quiet { gh auth token --user $gp })
        if ($LASTEXITCODE -eq 0) { Ok "HARNESS_GH_PROFILE = $gp, con sesion en gh" }
        else { Fail "HARNESS_GH_PROFILE = $gp, pero gh no tiene sesion para esa cuenta" }
    } else { Warn 'HARNESS_GH_PROFILE no esta definido (las skills de gh lo necesitan)' }
}

# --- JSON y frontmatter del harness ------------------------------------------------
Write-Host ''; Write-Host 'Archivos que se parsean' -ForegroundColor Cyan
function Test-Bom { param([string] $P)
    $b = [System.IO.File]::ReadAllBytes($P)
    return ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)
}
$settingsPath = Join-Path $Target '.claude\settings.json'
if (-not (Test-Path -LiteralPath $settingsPath)) { Fail 'falta .claude\settings.json' }
elseif (Test-Bom $settingsPath) { Fail 'settings.json tiene BOM' }
else {
    try { $null = [System.IO.File]::ReadAllText($settingsPath, $utf8) | ConvertFrom-Json; Ok 'settings.json parsea, sin BOM' }
    catch { Fail 'settings.json no es JSON valido' }
}
$skillsDir = Join-Path $Target '.claude\skills'
if (Test-Path -LiteralPath $skillsDir) {
    foreach ($skill in Get-ChildItem -LiteralPath $skillsDir -Directory) {
        $f = Join-Path $skill.FullName 'SKILL.md'; $n = $skill.Name
        if (-not (Test-Path -LiteralPath $f)) { Fail "$n sin SKILL.md"; continue }
        if (Test-Bom $f) { Fail "$n tiene BOM: la skill no se activa"; continue }
        $text = [System.IO.File]::ReadAllText($f, $utf8)
        $m = [regex]::Match($text, '^---\n(.*?)\n---\n', 'Singleline')
        if (-not $m.Success) { Fail "$n sin frontmatter delimitado por --- (o con CRLF)"; continue }
        $front = $m.Groups[1].Value
        $name = [regex]::Match($front, '(?m)^name:\s*(.+)$').Groups[1].Value.Trim()
        $desc = [regex]::Match($front, '(?m)^description:\s*(.+)$').Groups[1].Value.Trim()
        $problems = @()
        if (-not $name) { $problems += 'sin name' } elseif ($name -ne $n) { $problems += "name '$name' distinto de la carpeta" }
        if (-not $desc) { $problems += 'sin description' }
        elseif (-not ($desc.StartsWith('"') -or $desc.StartsWith("'")) -and $desc.Contains(': ')) { $problems += "': ' en la descripcion sin comillas" }
        if ($problems.Count -gt 0) { Fail "$n - $($problems -join '; ')" } else { Ok "skill $n" }
    }
}

# --- los hooks bloquean de verdad ----------------------------------------------------
Write-Host ''; Write-Host 'Hooks' -ForegroundColor Cyan
$hooks = Join-Path $Target '.claude\hooks'
function Invoke-Hook { param([string] $Script, [string] $Json, [string] $Arg)
    $inputFile = [System.IO.Path]::GetTempFileName()
    $ErrorActionPreference = 'Continue'
    try {
        [System.IO.File]::WriteAllText($inputFile, $Json, $utf8)
        $unixIn = $inputFile -replace '\\', '/'
        $unixScript = (Join-Path $hooks $Script) -replace '\\', '/'
        # Con el PATH que genero el install, que es el que reciben los hooks en Claude Code.
        $savedPath = $env:PATH
        if ($local -and $local.env -and $local.env.PATH) { $env:PATH = $local.env.PATH }
        try { return (& $gitBash -c "bash '$unixScript' $Arg < '$unixIn'" 2>$null) -join '' }
        finally { $env:PATH = $savedPath }
    } finally { Remove-Item -LiteralPath $inputFile -Force -ErrorAction SilentlyContinue }
}
$trailer = 'Co-Auth' + 'ored-By'
$cases = @(
    @{ s = 'branch-name.sh';      a = '';       c = 'git checkout -b Feat/Bad-Name';         want = $true;  label = 'rama con mayusculas se bloquea' },
    @{ s = 'branch-name.sh';      a = '';       c = 'git checkout -b feat/valid-name';       want = $false; label = 'rama valida pasa' },
    @{ s = 'branch-name.sh';      a = '';       c = "echo 'git checkout -b Feat/X'";         want = $false; label = 'un echo que solo menciona el comando pasa' },
    @{ s = 'deny-attribution.sh'; a = 'commit'; c = "git commit -m x -m '${trailer}: bot'";  want = $true;  label = 'commit con atribucion se bloquea' },
    @{ s = 'deny-attribution.sh'; a = 'commit'; c = 'git commit -m "feat: agregar algo"';    want = $false; label = 'commit limpio pasa' },
    @{ s = 'protect-secrets.sh';  a = '';       c = 'cat .env';                              want = $true;  label = 'leer un .env desde la terminal se bloquea' },
    @{ s = 'protect-secrets.sh';  a = '';       c = 'git commit -m "docs: no versionar los .env"'; want = $false; label = 'un commit que menciona .env pasa' },
    @{ s = 'protect-secrets.sh';  a = '';       t = 'Edit'; f = 'file_path'; c = 'apps/api/.env.local';  want = $true;  label = 'editar un .env.local se bloquea' },
    @{ s = 'protect-secrets.sh';  a = '';       t = 'Edit'; f = 'file_path'; c = 'apps/api/.env.example'; want = $false; label = 'editar el .env.example pasa' }
)
if (-not $gitBash) { $cases = @(); Fail 'sin el bash de Git no se pueden probar los hooks' }
foreach ($k in $cases) {
    $tool = 'Bash'; $field = 'command'
    if ($k.t) { $tool = $k.t; $field = $k.f }
    $json = (@{ tool_name = $tool; tool_input = @{ $field = $k.c } } | ConvertTo-Json -Compress)
    $out = Invoke-Hook -Script $k.s -Json $json -Arg $k.a
    $denied = $out -match '"permissionDecision":"deny"'
    if ($denied -eq $k.want) { Ok $k.label } else { Fail "$($k.label) (salida: $out)" }
}

# --- git -------------------------------------------------------------------------------
Write-Host ''; Write-Host 'Git' -ForegroundColor Cyan
$status = (Invoke-Quiet { git -C $Target status --porcelain --untracked-files=all -- CLAUDE.md .claude })
if ($LASTEXITCODE -ne 0) { Warn 'el proyecto no es un repositorio git' }
elseif ($status) { Warn "git ve archivos del harness (normal si el proyecto los versiona): $($status -join ', ')" }
else { Ok 'CLAUDE.md y .claude/ fuera de git, o sin cambios' }

Write-Host ''
if ($fails -gt 0) { Write-Host "Resultado: $fails fallas" -ForegroundColor Red; exit 1 }
Write-Host 'Resultado: todo en orden' -ForegroundColor Green
exit 0
