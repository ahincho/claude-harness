---
name: gh-cli
description: Referencia del GitHub CLI con selección de cuenta por comando para máquinas con varias cuentas de GitHub - el token inyectado en cada invocación en vez de gh auth switch, la variable de perfil por proyecto, la matriz de scopes, la salida JSON, el escape gh api y las trampas de Windows y Git Bash (la barra inicial que MSYS reescribe, los backticks y las tildes en cuerpos inline). Incluye recetas para diagnosticar un run fallido, donde el id que da un PR no es el id del run. Usa esta skill al trabajar con repositorios, pull requests, issues, workflows, secretos, rulesets o releases desde la línea de comandos, y siempre que aparezca gh.
---

# GitHub CLI con varias cuentas

## 1. Selección de cuenta: por comando, nunca global

**Nunca `gh auth switch`.** Cambia el estado global del CLI y reapunta en silencio los comandos
siguientes, incluidos los de la terminal de la persona y los de otras sesiones. Ver
la sección *Lecciones* de `CLAUDE.md`.

La cuenta se elige **inyectando el token en cada invocación**. El nombre del perfil se guarda en una
variable, `HARNESS_GH_PROFILE`, definida por proyecto. Lo más cómodo es el bloque `env` del
`.claude/settings.local.json` del proyecto, que no se versiona:

```json
{ "env": { "HARNESS_GH_PROFILE": "mi-cuenta-de-gh" } }
```

Así cada workspace usa su cuenta sin tocar el estado de `gh`. Si la variable no está definida, se
pregunta a la persona qué cuenta usar; no se adivina.

### En Claude Code el entorno no sobrevive entre llamadas

Las herramientas Bash y PowerShell reinician las variables de entorno en cada llamada. La
asignación del token va **en el mismo comando** que `gh`:

```bash
# Bash: prefijo por comando, acotado a un solo proceso
GH_TOKEN=$(gh auth token --user "$HARNESS_GH_PROFILE") gh api user --jq .login
```

```powershell
# PowerShell: asignar y llamar en la misma línea
$env:GH_TOKEN = $(gh auth token --user $env:HARNESS_GH_PROFILE); gh api user --jq .login
```

Para un bucle, se resuelve el token una vez al inicio del mismo comando:

```bash
T=$(gh auth token --user "$HARNESS_GH_PROFILE")
for r in api web; do GH_TOKEN=$T gh api "repos/acme/$r" --jq .default_branch; done
```

Reglas:

- **Nunca imprimir el token**: ni `echo $GH_TOKEN` ni `gh auth token` suelto.
- `gh auth status` no acepta `--user`; informa sobre `$GH_TOKEN` si está definido.
- Antes de cualquier escritura, comprobar quién actúa con `gh api user --jq .login`.
- **Anunciar la cuenta activa** al empezar trabajo con `gh`, para que la persona sepa qué identidad
  actúa.

## 2. Matriz de scopes

| Comando | Scopes clásicos | Equivalente fine-grained |
|---|---|---|
| `issue`, `label` | `repo` | Issues R/W |
| `pr` | `repo` | Pull requests R/W |
| `repo` | `repo`, `delete_repo` | Administration y Contents R/W |
| `workflow` | `workflow` | Actions R/W |
| `run`, `cache` | `repo` | Actions R o R/W |
| `secret`, `variable` | `repo` (de organización: `admin:org`) | Secrets o Variables R/W |
| `ruleset` | `repo` | Administration R/W |
| `release` | `repo` | Contents R/W |
| `org` | `admin:org`, `read:org` | Organization R/W |
| `project` | `project`, `read:org` | Projects R/W |

**Se comprueban antes de prometer una operación.** Los scopes reales del token se leen de la
cabecera de respuesta, no de la memoria:

```bash
GH_TOKEN=$(gh auth token --user "$HARNESS_GH_PROFILE") gh api -i user | grep -i '^x-oauth-scopes'
```

Una nota vieja que diga "esta cuenta no tiene el scope X" es una afirmación que hay que reverificar.

## 3. Salida JSON

```bash
gh pr list --json number,title,state,author
gh run list --json databaseId,name,status,conclusion --limit 5
gh issue list --label bug --json number,title --jq '.[] | "\(.number): \(.title)"'
```

`gh api` es la salida de emergencia para todo lo que no tiene subcomando:

```bash
gh api repos/<owner>/<repo>/rulesets --jq '.[] | [.id, .name, .enforcement] | @tsv'
gh api graphql -f query='{ viewer { login } }'
```

## 4. Trampas de Windows y Git Bash

- **La barra inicial en `gh api`**: la capa MSYS de Git for Windows reescribe rutas POSIX absolutas.
  `gh api /orgs/acme/teams` termina como `C:/Program Files/Git/orgs/acme/teams`. **Se omite la
  barra**: `gh api orgs/acme/teams`.
- **Cuerpos con backticks o tildes** (`--body`, `git commit -m`): nunca inline desde PowerShell.
  Se escriben a un archivo UTF-8 y se pasan con `--body-file`, `-F` o `git commit -F`.
- **Títulos**: no hay `--title-file`. Sin backticks en el título.
- **PowerShell 5.1**: no hay `&&` ni `||`; se usa `;` o `if ($?) { }`. Los filtros `--jq` van entre
  comillas simples para que PowerShell no expanda `$`.
- `gh` puede no estar en el `PATH` del shell de Bash aunque sí esté en PowerShell. "command not
  found" es el `PATH`, no una instalación faltante.

## 5. Diagnosticar un run fallido

**El id que da un PR no es el id de un run.** El `detailsUrl` de `statusCheckRollup` lleva un id de
*check run*; pasarlo a `gh run view` devuelve un 404 que parece de permisos y no lo es. Se va por la
rama:

```bash
BR=$(gh pr view <n> --repo <owner>/<repo> --json headRefName --jq .headRefName)
RUN=$(gh run list --repo <owner>/<repo> --branch "$BR" --json databaseId --jq '.[0].databaseId')
```

**Leer en qué paso murió**, no solo el color:

```bash
gh run view "$RUN" --repo <owner>/<repo> --json jobs \
  --jq '.jobs[].steps[] | "\(.conclusion)\t\(.name)"'
```

**`--log-failed` no siempre muestra el fallo.** Corta el log por pasos, y una herramienta que emite
sus propios marcadores de grupo (`docker buildx`, Gradle) lo confunde: sale la limpieza posterior y
el error real no aparece. Entonces se baja el log completo del job y se busca:

```bash
gh api "repos/<owner>/<repo>/actions/jobs/<job-id>/logs" > job.log
grep -nE 'ERROR|error:|##\[error\]|denied|failed to' job.log | head -30
```

El `<job-id>` sale de `actions/runs/<run-id>/jobs`.

**Un rerun no toma arreglos nuevos de una receta reutilizable.** Ver
la sección *Lecciones* de `CLAUDE.md`.

## 6. Limpiar referencias después de cerrar un PR

```bash
gh pr close <n> --delete-branch
git remote prune origin
```

`git branch -d` se niega a borrar una rama con commits fuera de su upstream; después de cerrar **sin
merge** esos commits no están en la base, y hace falta `-D`, con la confirmación de la persona.
