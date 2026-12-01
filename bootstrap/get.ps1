<#
.SYNOPSIS
    Instala claude-harness en el proyecto actual con una linea, sin gh, sin token y sin clonar.

.DESCRIPTION
    Desde la raiz del proyecto:

      irm https://raw.githubusercontent.com/ahincho/claude-harness/main/bootstrap/get.ps1 | iex

    Baja el zip de la referencia pedida a una carpeta temporal, corre bootstrap\install.ps1 (o
    check.ps1) en un proceso de Windows PowerShell con -ExecutionPolicy Bypass, y borra la carpeta
    temporal. Volver a correrlo actualiza el harness. No deja nada fuera del proyecto.

    Todo corre dentro de un bloque & { }: no deja variables ni cambia $ErrorActionPreference en la
    sesion de quien lo invoca.

    Opciones por variable de entorno, porque una linea con iex no recibe parametros:
      CLAUDE_HARNESS_ARGS    parametros de install.ps1, por ejemplo "-DryRun" o "-HookPrefix 'Mi equipo'"
      CLAUDE_HARNESS_CHECK   si vale 1, corre check.ps1 en vez de install.ps1
      CLAUDE_HARNESS_REF     rama, tag o commit (por defecto main)
#>
& {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'   # la barra de progreso de PS 5.1 hace lenta la descarga
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    $repo = 'ahincho/claude-harness'
    $ref = if ($env:CLAUDE_HARNESS_REF) { $env:CLAUDE_HARNESS_REF } else { 'main' }
    $target = (Get-Location).Path

    $work = Join-Path ([IO.Path]::GetTempPath()) ('claude-harness-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $work | Out-Null
    try {
        Write-Host "claude-harness: bajando $repo@$ref"
        $zip = Join-Path $work 'harness.zip'
        try {
            Invoke-WebRequest -Uri "https://api.github.com/repos/$repo/zipball/$ref" -OutFile $zip `
                -UseBasicParsing -Headers @{ 'User-Agent' = 'claude-harness-get' }
        } catch {
            throw "No se pudo bajar $repo@$ref : $($_.Exception.Message)"
        }
        Expand-Archive -LiteralPath $zip -DestinationPath $work
        # La carpeta del zip se llama <duenio>-<repo>-<commit corto>.
        $dir = Get-ChildItem -LiteralPath $work -Directory | Select-Object -First 1
        if (-not $dir) { throw 'El zip descargado no trae ninguna carpeta.' }
        $version = $dir.Name -replace '^.*-', ''

        # Windows PowerShell 5.1 siempre, con Bypass: la politica por defecto de Windows (Restricted)
        # bloquea cualquier .ps1, y es la version con la que se prueba el harness.
        $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $q = { param($s) "'" + $s.Replace("'", "''") + "'" }
        if ($env:CLAUDE_HARNESS_CHECK -eq '1') {
            # check.ps1 termina con exit 0 o 1.
            $cmd = "& $(& $q (Join-Path $dir.FullName 'bootstrap\check.ps1')) -Target $(& $q $target); exit `$LASTEXITCODE"
        } else {
            # install.ps1 lanza una excepcion si falla, y -Command sale entonces con 1.
            $cmd = "& $(& $q (Join-Path $dir.FullName 'bootstrap\install.ps1')) -Target $(& $q $target) -Version $(& $q $version) $env:CLAUDE_HARNESS_ARGS"
        }
        & $ps -NoProfile -ExecutionPolicy Bypass -Command $cmd
        if ($LASTEXITCODE -ne 0) { Write-Host "claude-harness: termino con codigo $LASTEXITCODE" -ForegroundColor Red }
    } finally {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    }
}
