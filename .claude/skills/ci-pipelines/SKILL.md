---
name: ci-pipelines
description: Cómo se diseña un pipeline de GitHub Actions - la separación entre CI (corre en el PR y bloquea el merge) y CD (corre después del merge y publica), las tres capas de un pipeline (reusable de organización, receta del proyecto, caller del repositorio), cuándo dejar de llamar a un reusable ajeno y escribir la receta autocontenida, cuándo usar una composite action en vez de un reusable workflow, las reglas de nombres en inglés y kebab-case, y la pasada de caché obligatoria con lo que es seguro cachear y lo que publica código viejo en silencio. Incluye las trampas que dejan un pipeline verde sin nada detrás, y cómo saltar los controles en un PR que solo cambia documentación sin bloquear los checks obligatorios. Usa esta skill al escribir, revisar, dividir, acelerar o depurar un workflow, un reusable o una composite action.
---

# Pipelines de CI/CD

## 1. CI y CD son workflows distintos

No jobs distintos en un archivo: archivos distintos, con triggers y preguntas distintas.

| | CI | CD |
|---|---|---|
| archivo | `<proyecto>-ci.yml` | `<proyecto>-cd.yml` |
| dispara con | `pull_request` | `push` a una rama de entrega, o un tag |
| pregunta | ¿es seguro mergear esto? | ¿quedó publicado o desplegado? |
| si falla | bloquea el merge | rompe el ambiente, y ya se mergeó |
| permisos | `contents: read` y poco más | escritura, `packages`, OIDC |

**La razón no es estética.** Un workflow que hace las dos cosas tiene que pedir permisos de
escritura para el caso de CD, y esos permisos quedan disponibles también sobre un PR. Además se
llena de `if:` para saltar la mitad de los pasos, y cada `if:` es una rama que nadie prueba. El
síntoma de la mezcla es un paso que se salta la mitad de las veces.

- **CI**: instalar, lint, tipos, tests, compilar, comprobaciones de forma (el paquete trae lo que
  debe, el binario pesa lo que debe).
- **CD**: versionar, publicar, desplegar, prueba de humo.

Compilar en los dos no es duplicación: en CI responde "¿compila?", en CD produce el artefacto.

## 2. Nombres

**Todo `name` e `id` va en inglés, en kebab-case, y son iguales entre sí.**

```yaml
- name: verify-tarball-contents
  id: verify-tarball-contents
```

El `name` aparece en la UI, en la API y en los checks requeridos de la protección de rama, que se
referencian **por nombre exacto**. Un nombre con tildes o espacios se escribe mal una vez y la
compuerta apunta a un check que no existe, que en GitHub se ve igual que uno que nunca corrió.

Los `inputs`, `outputs` y `secrets` de un `workflow_call` siguen la convención que ya usen las
recetas existentes: cambiarla rompe a los callers.

### Lo que el workflow imprime no es un nombre

| Qué | Idioma |
|---|---|
| `name`, `id`, inputs, outputs | inglés |
| comentarios `#` | español con tildes, una o dos líneas, explicando por qué |
| `echo`, `::error::`, `::warning::`, `$GITHUB_STEP_SUMMARY` | español con tildes |
| el cuerpo de un comentario automático en un PR | español con tildes |
| los `description:` de los inputs | español con tildes |

Si un comentario necesita un párrafo, no va en el YAML: va en la documentación o en el PR.

## 3. Caché: obligatorio pensarlo, no obligatorio ponerlo

**En todo pipeline que instala o compila, se evalúa el caché y se deja dicho el resultado.** Si se
decide no cachear, un comentario dice por qué.

| Qué | Seguro | Cómo |
|---|---|---|
| dependencias descargadas (store de pnpm, caché de npm, Maven, Gradle) | sí | la opción `cache` de la action `setup-*` |
| caché de compilación (`~/.cache/go-build` y equivalentes) | sí | `actions/cache` |
| **artefactos de salida ya construidos** | **no** | ver abajo |
| `node_modules` armado | no | cachear el store, no la carpeta |

**Cachear una entrada es seguro; cachear una salida no.** Las cachés de dependencias y de
compilación se indexan por el contenido y la herramienta valida lo que saca. Cachear la salida
delega esa validación a una clave escrita a mano, y una clave incompleta publica un artefacto que no
corresponde al código. Ese fallo no rompe el pipeline: lo deja verde y publica lo viejo.

**El alcance por rama.** Un run restaura cachés de su propia rama o de la rama por defecto, nada
más. Si el caché solo se escribe en una rama que no es la por defecto, los PR nunca lo ven. Regla:
el caché se escribe desde un workflow que corre en la rama por defecto.

**No hay caché compartido entre repositorios.** Para compartir algo entre repositorios se publica
un paquete.

**Cross-compilar** es donde suele esconderse el tiempo: lo que se recompila por cada objetivo es la
biblioteca estándar, que es justo lo que guarda la caché de compilación. No confundirla con la caché
de dependencias de la action `setup-*`, que es otra.

**Medir antes y después**, con la API:

```bash
gh api "repos/<owner>/<repo>/actions/runs/<run-id>/jobs" --jq '
  .jobs[] | .steps[] | select(.conclusion != "skipped") |
  [ (((.completed_at|fromdateiso8601) - (.started_at|fromdateiso8601))|tostring + "s"), .name ] | @tsv'
```

## 4. Dónde vive cada pieza: tres capas

```
repo/.github/workflows/<x>.yml     qué corre y con qué parámetros      (caller)
<repo-de-recetas>/                 cómo se arma la cadena del proyecto (receta)
<repo-de-la-organización>/         cómo se hace algo, sin saber quién  (reusable)
```

**Cada capa sabe algo que la de arriba no.**

- **Reusable de organización**: conoce un stack o un servicio, nada del proyecto. Si es de otro
  equipo, es de solo lectura para nosotros: un cambio se pide (ver `CLAUDE.md`).
- **Receta del proyecto**: encadena pasos para este proyecto. Vive en un repositorio del equipo, no
  en uno compartido por muchos proyectos que no gobernamos.
- **Caller**: un `uses:` y parámetros. Si tiene un `run:` de más de tres líneas, esa lógica
  pertenece a la receta.

### Cuándo dejar de llamar a un reusable ajeno

Si un reusable de otro equipo se comporta mal para nosotros (por ejemplo, termina en verde cuando no
desplegó nada porque un paso se saltó por su `if:`), eso no se arregla con parámetros: se escribe la
receta autocontenida.

**Pero al reemplazarlo se hereda su envolvente de permisos sin verla.** Si la receta nueva usa otra
herramienta para la misma operación (por ejemplo `docker buildx` en vez de `docker push`), puede
necesitar un permiso que el rol de CI no tiene. **Lo que el reusable hace es la prueba de lo que el
rol permite**: es la primera sospecha cuando la nube deniega algo.

### La versión va en la ref, no en el nombre del archivo

`deploy.yml`, `deploy2.yml`, `deploy-v3.yml` es el antipatrón: cada versión es un archivo nuevo que
nadie retira. **La versión de un reusable va en la ref de git**: `@v1`, `@v1.2.0` o un SHA. Si solo
existe `@main`, se deja dicho que es una dependencia sin pin, porque un cambio ahí llega a todos los
callers en la siguiente corrida sin que nadie apruebe nada.

### Pipeline autocontenido

Es legítimo que un repositorio lleve su propio CI y CD sin receta compartida cuando: tiene un único
consumidor, es dueño de su dominio (por ejemplo, es la herramienta de build misma), hay un problema
de arranque (no puede depender de algo que asume que él ya existe), y está decidido por escrito.
Autocontenido no significa sin estructura: CI y CD siguen separados.

## 5. Reusable workflow o composite action

La pregunta: **¿necesita su propio runner, o tiene que correr dentro del job que ya está andando?**

| | Reusable workflow | Composite action |
|---|---|---|
| unidad | jobs | steps |
| runner | el suyo | el del job que la llama |
| `permissions` propios | sí | no, hereda |
| contexto `secrets` | sí | **no**, se pasan como inputs |
| `matrix` | sí | no |

- **Reusable workflow** para una etapa completa con permisos propios: construir y subir una imagen,
  desplegar, analizar.
- **Composite action** para pasos que **comparten el disco del job**: preparar el toolchain,
  restaurar cachés, instalar dependencias. El caché es territorio de composite action.

Al escribir una composite action: `shell:` es obligatorio en cada `run:`; los inputs son cadenas
(se compara contra `'true'`); no hay contexto `secrets`. **No se crea una action para un solo uso**:
el umbral razonable son tres repeticiones reales y un lugar donde alojarla sin copiarla.

## 6. Trampas que dejan un pipeline verde sin nada detrás

- **Un rerun fija el SHA de la receta**: no toma un arreglo recién mergeado. Ver
  la sección *Lecciones* de `CLAUDE.md`.
- **Un PR abierto con el `GITHUB_TOKEN` por defecto no dispara workflows** (guarda de recursión).
  Para que corran las compuertas sobre un PR automático se usa el token de una GitHub App.
- **`secrets` no resuelve dentro de un workflow llamado; `vars` sí.** Solo llega lo que el caller
  pasa.
- **GitHub oculta las salidas de job que contienen secretos.** Un token acuñado en un job y pasado
  por `needs.*.outputs` llega vacío: se acuña en el job que lo usa.
- **`Repository not found` significa tres cosas**: no existe, no hay permiso, o está fuera del
  alcance del token.
- **Un resumen con `if: always()` miente si no mira `job.status`**: cuando el job muere antes, las
  salidas están vacías y el resumen cae en la última rama.
- **Una compuerta del tipo `deploy_enabled` salta el despliegue en silencio.** Verde no es
  desplegado.
- **Un environment que no existe se crea solo, sin revisores.** Primero se crea con sus revisores,
  después se usa.
- **Un job que espera aprobación ya ocupa su grupo de concurrencia.** Con `cancel-in-progress:
  false`, una versión nueva queda detrás de la vieja y, si alguien aprueba, sale la vieja.
- **pnpm 10 en adelante falla con `ERR_PNPM_IGNORED_BUILDS`** si una dependencia trae script de
  build no autorizado. Se autoriza explícitamente; probar en local con `--ignore-scripts` esconde
  justo esa falla.

## 7. Saltar controles según lo que cambió

Un PR que solo toca documentación no necesita lint, pruebas, build ni análisis. Saltarlos ahorra
minutos, pero hecho de la forma obvia **bloquea el PR o lo deja entrar sin CI**.

**Nunca `paths-ignore` (ni `paths`) en el trigger de un workflow con checks obligatorios.** Si el
workflow no corre, sus checks nunca reportan y la protección de rama los espera para siempre: el PR
queda en "Expected — Waiting for status to be reported" y solo sale con un bypass de administrador.

Lo que funciona: un job que clasifica el diff y los demás que se saltan por su `if`. **Un job
saltado por su `if` reporta su check como aprobado.**

```yaml
jobs:
  detect-changes:
    name: detect-changes
    runs-on: ubuntu-24.04
    outputs:
      code: ${{ steps.detect-code-changes.outputs.code }}
    steps:
      # Dos commits: el merge del PR y su primer padre, la punta de la rama base.
      - uses: actions/checkout@<sha> # vX
        with:
          persist-credentials: false
          fetch-depth: 2
      - name: detect-code-changes
        id: detect-code-changes
        run: bash scripts/ci/detect-code-changes.sh   # escribe code=true|false en GITHUB_OUTPUT

  lint-test-build:
    name: lint-test-build
    needs: detect-changes
    if: ${{ !cancelled() && needs.detect-changes.outputs.code != 'false' }}
```

Tres trampas, cada una deja un PR mergeable sin que nada lo haya revisado:

- **Si la detección falla, los jobs que dependen de ella se saltan, y saltados cuentan como
  aprobados.** Por eso la condición es `code != 'false'` con `!cancelled()`, no
  `code == 'true'`: con la salida vacía, corren. El script también responde `true` fuera de un
  `pull_request` (push, schedule, manual), con el diff vacío y si `git diff` falla.
- **Un job de matrix saltado entero reporta un check con el nombre sin expandir**
  (`analyze (${{ matrix.language }})`), que no coincide con los obligatorios
  (`analyze (javascript-typescript)`). En un job de matrix se saltan los **pasos**, no el job: el
  job corre, sus pasos llevan el `if` y el check sale aprobado con su nombre real.
- **La lista de lo que no es código se escribe como excepción, no como regla.** Se nombra lo que
  se salta (`docs/*`, `*.md`) y todo lo demás es código. Un archivo de datos que leen las pruebas,
  un script de CI o un workflow nunca son "documentación".

**El diff correcto**: el checkout de un `pull_request` es el commit de merge, y su primer padre es la
punta de la base. `git diff --name-only HEAD^1 HEAD` con `fetch-depth: 2` da exactamente lo que el
PR cambia, sin bajar el historial completo y sin depender de una action de terceros.

**Se prueba en las dos ramas.** El PR que introduce la detección toca `.github/`, así que corre todo
y no prueba los saltos. El camino de los saltos se comprueba con el primer PR solo de documentación
**abierto después del merge** (un PR corre los workflows de su commit de merge con la base):
`gh pr checks <n> --required` tiene que salir con 0 y el PR tiene que quedar mergeable.

## 8. Verde con advertencias no está terminado

Una anotación de advertencia no rompe la corrida, así que nadie la ve. Pero casi siempre dice algo
que hoy funciona prestado: por ejemplo, una action declarada sobre un runtime de Node obsoleto que
GitHub está forzando a correr sobre uno nuevo, y ese forzado se retira.

Se revisa el runtime de **cada** action fijada, en el SHA exacto que se usa:

```bash
grep -rhoE "uses: [A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+@[a-f0-9]{40}" .github/ | sed 's/uses: //' | sort -u
gh api "repos/<owner>/<action>/contents/action.yml?ref=<sha>" --jq .content | base64 -d | grep -E '^\s*using:'
```

Las anotaciones no aparecen en `gh run view`; se piden por el check run:

```bash
gh api "repos/<owner>/<repo>/check-runs/<job-id>/annotations" --jq '.[] | "\(.annotation_level): \(.message)"'
```

Un salto de versión mayor se justifica leyendo las notas de la versión y contrastando cada ruptura
con el uso real, no probando si sale verde.

## 9. Checklist antes del PR de un pipeline

- [ ] CI y CD en archivos separados, con triggers distintos
- [ ] `name` e `id` en inglés, kebab-case, iguales entre sí
- [ ] comentarios cortos, en español, explicando por qué
- [ ] lo que el workflow imprime, en español con tildes
- [ ] caché evaluado en cada paso que instala o compila, con el resultado dicho
- [ ] ninguna salida cacheada con una clave incompleta
- [ ] permisos mínimos; escritura solo en CD
- [ ] `actionlint` limpio
- [ ] corrida sin anotaciones de advertencia, no solo verde
- [ ] tiempos medidos antes y después, con la API
- [ ] cada pieza en su capa; ningún `uses:` sin pin sin decirlo
- [ ] sin `paths-ignore` en el trigger de un workflow con checks obligatorios; los saltos por `if`,
  con la detección fallando hacia correr todo
