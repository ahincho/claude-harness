---
name: pull-request
description: Cómo abrir un pull request para que llegue con la identidad, el título, el cuerpo, las etiquetas, el responsable y la rama destino correctos - el reparto de idiomas entre ramas en inglés y commits y PR en español, el título en infinitivo y sin backticks, el cuerpo por archivo para no romper tildes, el mapeo de etiquetas desde el tipo de commit, el veredicto de checks por exit code y la purga de ramas mergeadas en los dos lados. Usa esta skill cuando la persona pida abrir, preparar, revisar o publicar un PR, cuando una rama esté lista para subir, antes de hacer push y siempre que gh pr create esté en juego.
---

# Pull requests

La identidad la resuelve la skill `gh-cli`: el token se inyecta por comando y nunca se usa
`gh auth switch`.

## Lo primero: el reparto de idiomas

| Artefacto | Idioma |
|---|---|
| rama | inglés, minúscula |
| identificadores y nombres de tests | inglés |
| comentarios de código | español con tildes |
| asunto y cuerpo del commit | español |
| título del PR | español, infinitivo |
| cuerpo del PR | español con tildes |
| textos de UI | español con tildes |

**Lo que se ejecuta va en inglés; lo que lee el equipo, en español.** El detalle y la decisión de
tildes en el título están en `CLAUDE.md`.

### Squash y versionado automático

En un repositorio que mergea solo con squash, **el título del PR se vuelve el asunto del commit**
en la rama principal. Si además una herramienta como release-please o semantic-release calcula la
versión desde ese asunto, el título tiene que **empezar por el tipo**:

```
feat(cart): [PROJ-123] agregar el resumen de crédito disponible   # genera versión
[PROJ-123] feat: agregar el resumen de crédito disponible         # no genera versión
```

Se comprueba la estrategia de merge del repositorio antes de elegir la forma:

```bash
gh api "repos/<owner>/<repo>" --jq '{squash: .allow_squash_merge, merge: .allow_merge_commit, rebase: .allow_rebase_merge}'
```

## Preflight

Cada paso atrapa algo que cuesta mucho más arreglar con el PR abierto.

1. **Identidad.** `GH_TOKEN=$(gh auth token --user "$HARNESS_GH_PROFILE") gh api user --jq .login`
   tiene que imprimir la cuenta esperada.
2. **Nombre de rama.** `<tipo>/<ticket>-<descripcion-corta>`, minúscula. Si ya se empujó con un
   nombre malo, decirlo en vez de renombrar en silencio: el arreglo cambia el remoto.
3. **Commits.** Leerlos: `git log --format='%s' origin/<base>..HEAD`. Español, tipo en inglés, sin
   atribución de IA.
4. **La rama está lista.** El quality gate del repositorio en verde en local (ver la skill
   `pr-quality-gate`).

## Título

```
[PROJ-123] <tipo>: <descripción en infinitivo>
```

- Minúscula después del tipo, sin punto final.
- **Nada de backticks**: la cadena de escapes de PowerShell hacia un ejecutable los maltrata, y
  `gh pr create` no tiene `--title-file`.
- La clave del ticket en mayúscula; la de la subtarea si el trabajo mapea a una subtarea.

## Cuerpo

El repositorio suele traer `.github/pull_request_template.md`: se llena, no se reemplaza. Se lee
primero porque deriva entre repositorios.

| Sección | Qué poner |
|---|---|
| Descripción | qué cambia y por qué, en 2 a 4 líneas, sin repetir el título |
| Motivación | el ticket y el problema concreto |
| Tipo de cambio | **una** casilla |
| Pruebas realizadas | qué se corrió y con qué resultado; "probado" no vale |
| Checklist | solo lo que sea cierto |

Dos cosas que la plantilla no pide y valen la pena:

- **Si se tocó código ajeno, una línea que lo diga.** Un reformateo de 300 líneas sin aviso hace
  perder media hora al revisor.
- **Lo pendiente a propósito, escrito.** Lo que no se dice se lee como olvido.

**El cuerpo se escribe a un archivo y se pasa con `--body-file`.** Inline por el shell se rompen
los backticks y las tildes. Sin atribución de IA en el cuerpo: el hook `deny-attribution.sh` no ve
el contenido de un `--body-file`, así que se revisa antes.

## Etiquetas

Se verifican antes, porque `gh pr create` falla con una etiqueta inexistente:

```bash
gh label list --repo <owner>/<repo>
```

Un mapeo habitual desde el tipo de commit:

| Tipo | Etiqueta |
|---|---|
| `feat` | feature |
| `fix` | fix / bug |
| `docs` | documentation |
| `chore`, `refactor`, `test`, `build`, `ci`, `perf` | maintenance / tech-debt |

Las etiquetas que señalan urgencia (hotfix, expedite) **las decide la persona**, nunca el agente.
Un PR lleva normalmente una sola etiqueta.

## Rama destino

La base se elige por el destino del trabajo. Si la rama se cortó de otra rama de trabajo, el PR
apunta a **esa**, para no saltarse la cola del PR de abajo. Si depende de otro PR sin mergear, se
abre como `--draft` y se dice qué espera.

## Abrirlo

```bash
GH_TOKEN=$(gh auth token --user "$HARNESS_GH_PROFILE") gh pr create \
  --repo <owner>/<repo> \
  --base main \
  --head <rama> \
  --title "[PROJ-123] chore: alinear el repositorio con la plantilla base" \
  --body-file <archivo> \
  --assignee "@me" \
  --label maintenance
```

`gh pr create` debería estar en la lista `ask` de los permisos: es el momento en que el trabajo se
vuelve visible para otros (ver `.claude/settings.json`).

Al abrir el mismo PR en varios repositorios, se abren todos con el mismo título y cuerpo y se
reporta la lista de números en un solo mensaje.

## Después

1. Comentar en el ticket con el enlace al PR y mover su estado si corresponde.
2. **Leer el veredicto de los checks por exit code**, nunca parseando columnas:

```bash
gh pr checks <n> --repo <owner>/<repo> --required; echo "exit=$?"
```

| Exit | Significa |
|---|---|
| 0 | todos los checks requeridos en verde |
| 8 | hay checks pendientes |
| otro | alguno falló |

Cortar la tabla con `awk` falla: el ancho y el orden de las columnas cambian, y una tabla vacía
(ningún check arrancó todavía) se parsea igual de bien que una llena.

## Una vez mergeado: purgar la rama en los dos lados

- **Remoto**: muchos repositorios borran la rama al mergear (`delete_branch_on_merge`). Se comprueba
  con `gh api repos/<owner>/<repo> --jq .delete_branch_on_merge`. Si es `false`, se borra a mano.
  Activar esa opción es un cambio de repositorio que afecta a todos: se propone, no se aplica.
- **Local**: `git fetch --prune` solo borra la referencia remota; la rama local queda para siempre.
  El script que acompaña a esta skill barre uno o varios clones:

```bash
bash "${CLAUDE_SKILL_DIR}/prune-merged-branches.sh"                   # en seco
bash "${CLAUDE_SKILL_DIR}/prune-merged-branches.sh" --apply --switch  # aplica
```

Borra solo si se cumplen las cuatro condiciones: no es una rama base, está contenida de verdad en
una base remota (`merge-base --is-ancestor`), su remoto ya no existe, y no es la rama activa salvo
con `--switch` y árbol limpio. Usa `git branch -d`, nunca `-D`, para que git tenga el último veto.

**El borrado es masivo y destructivo**: primero en seco, se muestran los conteos y se espera el sí.
