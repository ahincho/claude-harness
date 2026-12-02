# claude-harness

Mi harness de Claude Code: reglas de trabajo, permisos, hooks de git y skills, empaquetados para
instalarse en cualquier proyecto con un comando. Sigue el modelo de repositorio fuente más un script
que lo aplica sobre la raíz del proyecto, sin plugins ni configuración a mano.

Es ligero a propósito: un archivo de reglas, cuatro hooks, seis skills, dos plantillas y los scripts
de instalación para Windows, macOS y Linux.

## Instalar en un proyecto

### macOS y Linux

Desde la raíz del proyecto, una línea:

```bash
curl -fsSL https://raw.githubusercontent.com/ahincho/claude-harness/main/bootstrap/get.sh | bash
```

[`get.sh`](bootstrap/get.sh) baja el tarball de `main` a una carpeta temporal, corre
[`install.sh`](bootstrap/install.sh) desde ahí y la borra; volver a correr la línea **actualiza** el
harness. Los parámetros van en `CLAUDE_HARNESS_ARGS`, con la forma de `install.sh`:

```bash
curl -fsSL https://raw.githubusercontent.com/ahincho/claude-harness/main/bootstrap/get.sh | CLAUDE_HARNESS_ARGS="--dry-run" bash
```

La variable va del lado de `bash`, después del pipe: escrita antes de `curl`, la recibe `curl` y el
install no la ve. Lo mismo con `CLAUDE_HARNESS_REF` (otra rama, tag o commit).

Requisitos: `bash` (sirve el 3.2 de macOS), `git`, `jq` (`brew install jq` o `apt install jq`),
`curl` y `tar`. Los parámetros de `install.sh` son los de la tabla de abajo en forma larga:
`--target`, `--gh-profile`, `--base-branches`, `--branch-pattern`, `--branch-example`,
`--hook-prefix`, `--devsecops`, `--no-exclude` y `--dry-run`. A diferencia de Windows, no toca el
`PATH`: el del sistema ya trae `bash`, `jq` y `git`. La verificación (`check.ps1`) todavía no tiene
versión para macOS y Linux.

Con el repositorio clonado: `bash <ruta-al-harness>/bootstrap/install.sh`.

### Windows

Desde la raíz del proyecto, en PowerShell, una línea. No hace falta `gh`, ni un token, ni clonar:

```powershell
irm https://raw.githubusercontent.com/ahincho/claude-harness/main/bootstrap/get.ps1 | iex
```

Es el mismo patrón que usan Scoop y muchos repositorios de dotfiles. [`get.ps1`](bootstrap/get.ps1)
baja el zip de `main` a una carpeta temporal, corre el install desde ahí y la borra; volver a correr
la línea **actualiza** el harness. Corre en su propio proceso de Windows PowerShell con
`-ExecutionPolicy Bypass`, así que funciona aunque la política de la máquina bloquee los scripts, y
no deja variables en la sesión. Si prefieres leerlo antes de correrlo, abre la URL en el navegador.

Opciones, por variable de entorno antes de la línea (una línea con `iex` no recibe parámetros):

| Variable | Para qué |
|---|---|
| `$env:CLAUDE_HARNESS_CHECK = 1` | verificar en vez de instalar |
| `$env:CLAUDE_HARNESS_ARGS = "-DryRun"` | parámetros del install (ver la tabla de abajo) |
| `$env:CLAUDE_HARNESS_REF = "v1.0.0"` | otra rama, tag o commit |

Requisitos de la máquina: Git for Windows y `jq`, que usan los hooks. `gh` es opcional: solo lo
usan las skills que trabajan con GitHub.

### Windows, con el repositorio clonado

Para trabajar en el harness mismo, se clona y se corre el install desde el clon:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File <ruta-al-harness>\bootstrap\install.ps1
```

Si el clon vive dentro del proyecto donde se instala (por ejemplo `<proyecto>\claude-harness`), es
otro repositorio: el install agrega su carpeta a `.git/info/exclude` del proyecto, y conviene
ignorarla también en su `.gitignore` si el proyecto lo comparte con otras personas.

Con `-DryRun` muestra lo que haría sin escribir nada. Para otro proyecto sin moverse de carpeta,
`-Target <ruta>`. Se puede correr las veces que haga falta: solo cambia lo que cambió, y lo que
reemplaza queda en `.claude\harness-backups\<fecha>\`.

Después hay que reiniciar Claude Code en el proyecto, porque los settings y los hooks se leen al
arrancar.

### Qué deja en el proyecto

| Ruta | De quién es | Qué pasa al reinstalar |
|---|---|---|
| `.claude/settings.json` | del harness | se reemplaza |
| `.claude/hooks/` | del harness | se reemplaza |
| `.claude/skills/<skill>/` | del harness, una carpeta por skill | se reemplaza; **las skills propias del proyecto no se tocan** |
| `.claude/harness/RULES.md` | del harness | se reemplaza |
| `.claude/harness/VERSION` | generado | commit del harness instalado |
| `.claude/settings.local.json` | de la máquina | se actualizan `PATH`, `HARNESS_GH_PROFILE` y las variables de los hooks que se pasen; **el resto de las claves se conserva** |
| `CLAUDE.md` | del proyecto | se crea desde la plantilla solo si no existe; si existe, solo se le agrega la línea que importa las reglas |
| `.claude/devsecops.md` | del proyecto o de la organización | se crea desde la plantilla solo si no existe; con `-DevSecOps` se reemplaza por el de la organización |

`CLAUDE.md` importa las reglas generales con la línea `@.claude/harness/RULES.md`. Así cada
proyecto escribe solo lo suyo (qué hay dentro, comandos, convenciones, trampas) y las reglas comunes
se actualizan en todos con un reinstall.

Por defecto, `CLAUDE.md` y `.claude/` se agregan a `.git/info/exclude` del proyecto, que es local y no
se versiona: el repositorio del proyecto no cambia. Si el proyecto sí quiere versionarlos,
`-NoExclude`.

### Parámetros

| Parámetro | Para qué |
|---|---|
| `-Target <ruta>` | raíz del proyecto; por defecto, la carpeta actual |
| `-GhProfile <cuenta>` | cuenta de `gh` del proyecto; por defecto, el dueño del remoto `origin` si hay sesión con ese nombre |
| `-BaseBranches "main develop"` | ramas base que sugieren los hooks |
| `-BranchPattern "<ERE>"` | patrón que debe cumplir el nombre de una rama |
| `-BranchExample "<rama>"` | ejemplo de rama en los mensajes |
| `-HookPrefix "<texto>"` | prefijo de los mensajes de rechazo |
| `-DevSecOps <ruta o URL>` | flujo DevSecOps de la organización que se copia a `.claude/devsecops.md` |
| `-NoExclude` | no excluir `CLAUDE.md` ni `.claude/` de git |
| `-DryRun` | simular |

Lo que es propio de un proyecto y no del harness (permisos de su gestor de paquetes, comandos que
mutan código) va en su `.claude/settings.local.json`, que el install conserva.

## Verificar

```powershell
$env:CLAUDE_HARNESS_CHECK = 1; irm https://raw.githubusercontent.com/ahincho/claude-harness/main/bootstrap/get.ps1 | iex; Remove-Item env:CLAUDE_HARNESS_CHECK
```

Con el repositorio clonado, `powershell -NoProfile -ExecutionPolicy Bypass -File <ruta-al-harness>\bootstrap\check.ps1`.

No modifica nada. Comprueba herramientas (incluido el bash de Git for Windows y `jq`, sin el cual
los hooks dejan pasar todo en silencio), que lo instalado sea igual al harness, que `CLAUDE.md`
importe las reglas, el `settings.local.json`, que la cuenta de `gh` tenga sesión (sin imprimir el
token), el frontmatter de las skills, que los hooks bloqueen de verdad y la exclusión de git. Sale con
código distinto de cero si algo falla.

## Qué trae

| Pieza | Qué aporta |
|---|---|
| `.claude/harness/RULES.md` | cómo se trabaja, git, idioma, deuda técnica, infraestructura ajena, trampas y lecciones |
| `.claude/settings.json` | permisos base (lectura permitida, force push y `gh auth switch` denegados, `.env` reales y llaves denegados, push y PR con confirmación), atribución de IA apagada y los hooks conectados |
| `.claude/hooks/deny-attribution.sh` | bloquea un `git commit` o `gh pr` con trailers o firmas de una herramienta de IA |
| `.claude/hooks/branch-name.sh` | bloquea crear o renombrar una rama con mayúsculas o fuera del patrón |
| `.claude/hooks/require-fresh-fetch.sh` | bloquea cortar una rama si el último `fetch` es más viejo que el umbral |
| `.claude/hooks/protect-secrets.sh` | bloquea leer o modificar `.env` reales, llaves, certificados y credenciales, con las herramientas de archivos y desde la terminal; las plantillas (`.env.example`) pasan |
| `.claude/skills/` | `pull-request`, `gh-cli`, `pr-quality-gate`, `technical-debt`, `ci-pipelines`, `devsecops` |
| `templates/CLAUDE.md` | la plantilla del `CLAUDE.md` de un proyecto |
| `templates/DEVSECOPS.md` | la plantilla del flujo DevSecOps: recorrido, controles con su comando local, umbrales, excepciones, secretos, autonomía del asistente y revisión |

### Flujo DevSecOps

Cada organización describe su flujo una vez en un archivo con la forma de
[`templates/DEVSECOPS.md`](templates/DEVSECOPS.md) y lo instala en sus proyectos:

```powershell
$env:CLAUDE_HARNESS_ARGS = "-DevSecOps 'https://example.com/acme/devsecops.md'"; irm https://raw.githubusercontent.com/ahincho/claude-harness/main/bootstrap/get.ps1 | iex; Remove-Item env:CLAUDE_HARNESS_ARGS
```

Con ese archivo, la skill `devsecops` sabe qué controles correr según lo que toca el cambio, qué
umbral bloquea, qué corrige por su cuenta y qué pregunta, y reporta una revisión de seguridad antes
de cada push o PR. Sin él, aplica una línea base: secretos, auditoría de dependencias y revisión del
diff.

### Archivos de secretos

`protect-secrets.sh` protege por nombre de archivo, configurable en `settings.local.json`:

| Variable | Por defecto |
|---|---|
| `HARNESS_PROTECTED_FILES` | `.env` y `.env.*`, `*.pem`, `*.key`, `*.p12`, `*.pfx`, `*.jks`, llaves SSH, `*.tfvars`, `credentials`, `.npmrc`, `.pypirc`, `.netrc` |
| `HARNESS_PROTECTED_ALLOW` | lo que termina en `.example`, `.sample`, `.template`, `.dist` o `.defaults` |

En la terminal, un texto entre comillas cuenta como un solo token y los cuerpos de heredocs no se
miran: un mensaje de commit que menciona `.env` pasa. `ls`, `test`, `stat`, `git check-ignore`,
`git ls-files`, `git status` y `--env-file` de docker compose solo nombran el archivo y también pasan.

Los hooks fallan abierto: ante una duda, dejan pasar. Solo reconocen `git` al inicio de un comando,
así que un `echo` o un `grep` que mencionan el texto no los disparan.

## Qué NO trae, a propósito

- **Ningún token ni credencial.** La cuenta de `gh` se guarda por nombre, nunca su token.
- **Nada específico de un proyecto.** Eso vive en el `CLAUDE.md` y el `settings.local.json` de cada uno.
- **Las memorias del asistente**: son personales.

## Cómo se cambia algo

Se edita aquí, se commitea y se reinstala en cada proyecto. Editar la copia de un proyecto funciona
hasta la próxima instalación, y `check.ps1` lo reporta como diferencia.

## Dos comprobaciones que parecen menores y no lo son

- **Un BOM o un `: ` en el `description:` de una skill** rompen el frontmatter: la skill nunca se
  activa sola, y el archivo se ve bien al abrirlo.
- **En PowerShell, `bash` suele ser el de WSL**, no el de Git. Los hooks necesitan el de Git, y el
  install lo pone primero en el `PATH` que reciben.
