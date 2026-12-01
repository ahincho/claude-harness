---
name: pr-quality-gate
description: El quality gate de un pull request y cómo correrlo en local con la misma rigurosidad que CI - identificar los pasos reales del workflow, distinguir los scripts que leen de los que reescriben el código fuente, correr cada paso con su exit code, comprobar que el build dejó su punto de entrada y que el gate no escribió nada en el árbol. Cubre cómo diagnosticar un check rojo por el paso que murió, cómo leer un PR de Dependabot que agrupa saltos mayores y cómo atacar una migración mayor que destapa cientos de errores. Usa esta skill cuando un check de CI está rojo, antes de pushear, al revisar o mergear un PR de Dependabot y al tocar la configuración del compilador o del gestor de paquetes.
---

# Quality gate de un PR

## Qué corre el gate

**El gate es lo que corre el workflow de CI, no lo que uno cree que corre.** Se lee el archivo
(`.github/workflows/ci.yml` o el que dispare con `pull_request`) y se lista cada paso con su comando.
Un gate típico de un servicio Node:

| # | Paso | Comando |
|---|---|---|
| 1 | install | `pnpm install --frozen-lockfile` |
| 2 | build | `pnpm build` |
| 3 | unit tests | `pnpm test` |
| 4 | e2e | `pnpm test:e2e` |
| 5 | reglas de arquitectura | `pnpm lint:arch` |
| 6 | lint | `pnpm lint:ci` |
| 7 | tipos | `pnpm typecheck` |
| 8 | auditoría | `pnpm audit:ci` |

**El primer paso que falla corta los demás**, así que un rojo en `install` esconde todo lo de
después.

**Leer en qué paso murió, no solo el color:**

```bash
gh run view <run-id> --repo <owner>/<repo> --json jobs \
  --jq '.jobs[].steps[] | "\(.conclusion)\t\(.name)"'
```

El `<run-id>` no es el id del `detailsUrl` del PR: ver la skill `gh-cli`.

## Scripts que reescriben el código fuente

Lo primero que se mira en el `package.json` (o el equivalente del stack):

| Script | Qué hace | |
|---|---|---|
| `lint` con `--fix` | corrige y escribe | **muta** |
| `format` con `--write` | reformatea y escribe | **muta** |
| `lint:ci`, `lint` sin `--fix` | reporta | lee |
| `typecheck` (`tsc --noEmit`) | reporta | lee |

**Nunca se corre un script que muta durante una revisión o un diagnóstico.** La diferencia puede ser
de cuatro caracteres y el daño es silencioso: un `lint --fix` sobre un árbol con cambios reescribe
carpetas enteras y el diff deja de ser el cambio que se revisaba. Conviene denegarlos en los
permisos del proyecto (ver `.claude/settings.json`).

Tampoco es inocuo el install: sin `--frozen-lockfile` reescribe el lockfile, y algunos gestores
escriben su configuración cuando encuentran algo sin resolver. Después de instalar, `git status`.

## Correr el gate en local

```bash
git fetch origin --prune
pnpm install --frozen-lockfile; echo "install      exit=$?"
for s in build test test:e2e lint:arch lint:ci typecheck audit:ci; do
  timeout 600 pnpm "$s" > step.log 2>&1; rc=$?
  printf "%-12s exit=%s\n" "$s" "$rc"
  [ "$rc" -eq 0 ] || tail -20 step.log
done
test -f dist/main.js; echo "entrypoint   exit=$?"
git status --porcelain     # el gate no tiene que haber escrito nada
```

La última línea no es adorno: es lo que detecta que se coló un script que muta. El `timeout` evita
que un paso colgado se quede con la máquina (ver la sección *Lecciones* de `CLAUDE.md`).

## Qué cuenta como verde

| Qué | Cómo se mide | Éxito |
|---|---|---|
| los pasos | la receta de arriba | todos con `exit=0`, install incluido |
| el build dejó su salida | `test -f <punto de entrada>` | `exit=0` |
| el gate no escribió nada | `git status --porcelain` | vacío |

**Un build en 0 puede no haber emitido nada.** Ver
la sección *Lecciones* de `CLAUDE.md`.

Al reportar:

- **Un paso con exit distinto de 0 es rojo**, aunque parezca del entorno. Se reporta con sus últimas
  líneas y la causa se investiga aparte.
- **Un paso que no se pudo correr se reporta como no corrido.**
- **Un test en 0 dice poco si corrieron pocas pruebas**: se reporta cuántas.
- **Un rojo sin causa clara no se relanza esperando otro color.**
- **Verde en el gate no es desplegado.** Esa es otra pregunta, con otra evidencia.

En CI, el veredicto de un PR es el exit code de `gh pr checks <n> --required`: 0 verde, 8 pendiente,
otro rojo.

## PRs de Dependabot

**Dependabot agrupa por alcance, no por riesgo.** Un PR que dice "bump the development group with 4
updates" puede traer tres saltos mayores en un solo commit. Antes de opinar sobre el alcance, se lee
el diff del manifiesto:

```bash
gh pr diff <n> --repo <owner>/<repo> | grep -E '^[-+] *"[@a-z]'
```

Un rojo en el grupo de desarrollo afecta al gate; uno en el de producción afecta a lo que corre. No
se comparan igual.

## Migraciones mayores que destapan cientos de errores

Un salto mayor del compilador o del linter puede pasar de 0 a cientos de errores. Antes de
concluir algo:

1. **Aislar una variable**: mismo árbol, mismas dependencias, cambiando solo la herramienta.
2. **Un error de configuración puede tapar a todos los demás.** Si el compilador aborta antes de
   mirar los archivos (una opción deprecada, por ejemplo), quitar esa opción hace aparecer de golpe
   todo lo demás. El cambio no los causó: los destapó.
3. **Agrupar por código de error**, no por archivo: suelen ser tres o cuatro roturas distintas, cada
   una con su arreglo.
4. **Arreglar la plantilla de la que salieron los repositorios**, no solo las instancias, o el
   próximo repositorio nace con el defecto.
5. **Si el arreglo es compatible con las dos versiones, aterrizarlo primero en la rama base**, solo.
   Después el bot rebasa y sus PRs se ponen verdes sin tocarlos.
6. **No silenciar deprecaciones** con opciones del tipo `ignoreDeprecations`: solo posterga el
   problema a la versión siguiente.
