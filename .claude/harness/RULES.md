# Reglas de trabajo (claude-harness)

Este archivo lo instala `claude-harness` y se reemplaza en cada instalación: **no se edita en el
proyecto**. Lo propio del proyecto va en su `CLAUDE.md`, que importa este archivo. Si el
`CLAUDE.md` del proyecto contradice algo de aquí, gana el proyecto.

## Cómo se trabaja

- **Verificar antes de afirmar.** Lo que se dice del estado del código, del pipeline o de un
  ambiente se respalda con una lectura hecha ahora, no con el recuerdo de otra sesión, una memoria o
  la descripción de un PR.
- **Un clon local es un recuerdo.** `git fetch origin --prune` antes de concluir sobre el remoto o de
  cortar una rama: `git show origin/<rama>:<archivo>` sobre una referencia vieja devuelve el
  contenido de ayer sin dar ningún error. Un hook bloquea la creación de una rama si el último fetch
  es más viejo que el umbral.
- **Reportar lo que salió**, con su salida. Lo que no se pudo correr se dice como no corrido; un rojo
  sin causa clara no se relanza esperando otro color.
- **Lo que sale de la máquina pide confirmación**: push, PR, merge, issues, correos. Lo destructivo
  se muestra primero en seco.
- **Nada se borra cuando se puede renombrar**: un ticket o una rama mal planteados se corrigen en su
  lugar.
- **Hilo principal por defecto.** Subagentes solo si la persona los pide.
- **Las decisiones las toma la persona.** Se proponen opciones con una recomendación.
- **Lanzar Claude Code desde la raíz del proyecto.** Ahí se cargan el `CLAUDE.md`, los hooks, las
  skills y la memoria; desde una subcarpeta, las skills y la memoria no.

## Git

```
rama:    <tipo>/<descripcion-corta>        minúscula, en inglés
commit:  <tipo>(<scope>): <descripción>    en español, conventional commits
```

- El tipo de conventional commit va en inglés; la descripción, en infinitivo (`agregar`, no
  `agrega` ni `agregá`). La rama base, el patrón de rama, los scopes y si el asunto lleva tildes los
  fija el `CLAUDE.md` del proyecto.
- El cuerpo de un PR o de un commit largo se escribe a un archivo y se pasa con `--body-file` o
  `git commit -F`: inline por el shell se rompen tildes y backticks. Sin backticks en títulos.
- **Sin atribución de IA** en commits, PR ni archivos: ni `Co-Authored-By` ni firmas. Lo apaga
  `attribution` en `settings.json` y lo bloquea un hook.
- **Nunca force-push, rebase ni squash** de lo que ya está en el remoto de otra persona.
- **`gh` con la cuenta del proyecto, nunca `gh auth switch`**: el token se inyecta por comando con
  `GH_TOKEN=$(gh auth token --user "$HARNESS_GH_PROFILE") gh ...`. El install genera la variable en
  `settings.local.json`. Detalle en la skill `gh-cli`.

## Idioma

- Lo que se ejecuta va en inglés: ramas, identificadores, nombres de tests, `name` e `id` de
  pipelines, nombres de archivo.
- Lo que lee una persona va en **español neutro latinoamericano, con tildes**: commits, PR,
  comentarios de código, documentación, textos de UI y lo que un programa imprime para una persona.
- Sin voseo (`revisa`, no `revisá`) ni coloquialismos regionales. Sin emojis en textos del proyecto.
- Lo que ya existe en otro idioma no se traduce en masa: se convierte lo que se toca.

## Deuda técnica

Primero se intenta evitarla: en código nuevo no se deja un parche "temporal", se diseña fuera o se
impone con una regla que haga imposible el estado malo. Si queda deuda, se avisa al terminar la tarea
(qué, dónde, cómo se paga y una señal de salida verificable) y **se registra solo con un sí
explícito**, donde diga el `CLAUDE.md` del proyecto. Detalle en la skill `technical-debt`.

## Secretos y DevSecOps

- **Los archivos de secretos no se leen ni se modifican**: los `.env` reales, llaves, certificados y
  archivos de credenciales. Lo bloquean reglas `deny` de `settings.json` y el hook
  `protect-secrets.sh`, también desde la terminal. Las variables se documentan en `.env.example` con
  valores ficticios; el valor real lo crea, cambia o rota la persona, y se le pide nombrando la clave.
  Un bloqueo de este hook no se rodea por otra vía.
- **El flujo DevSecOps de la organización está en `.claude/devsecops.md`**: qué controles frenan un
  cambio, con qué comando se corren, qué umbral bloquea y qué hace el asistente por su cuenta. Antes
  de proponer un push o un PR, y al tocar dependencias, secretos, infraestructura o contenedores, se
  sigue con la skill `devsecops` y se reporta la revisión.
- **Un control de seguridad nunca se desactiva ni se salta** para que un cambio pase.

## Infraestructura ajena

Lo que gobierna otro equipo se lee, y se pide por su canal; no se cambia con un PR propio aunque haya
permisos. En un pedido escrito, la configuración va con su valor; las credenciales y todo lo que vive
dentro de un secreto, solo con el nombre de la clave.

## Trampas

- **`git commit -- <ruta>` commitea el archivo del disco, no lo que está en staging**: si hay cambios
  sin commitear en ese archivo, se cuelan. Para commitear solo una parte, se deja en el índice y se
  corre `git commit` sin rutas.
- **Nunca `git add -f` sobre un archivo ignorado**, y nunca un `.env` real: un secreto publicado
  obliga a reescribir el historial y rotar credenciales.
- **Un `SKILL.md` con BOM, o con `: ` en su `description:` sin comillas, queda mudo**: la skill nunca
  se activa. Los archivos que se parsean (`CLAUDE.md`, `SKILL.md`, JSON, YAML) van en UTF-8 sin BOM.
- **En Windows con `autocrlf`, un `.gitattributes` con `eol=lf`** evita errores de formato que solo
  existen en local y archivos de datos convertidos a CRLF.

## Lecciones

- **Comandos pesados acotados**: `timeout` más corto que el de la herramienta, uno a la vez, nunca en
  segundo plano; si se corta, revisar con `tasklist` o `ps` que no quedó nada vivo y matar el árbol
  (`taskkill //T //F //PID <pid>` desde Git Bash). Detener una tarea en segundo plano puede dejar
  vivos sus hijos.
- **Nunca usar `TMP`, `TEMP` ni `TMPDIR` como variable propia de un script**: en Windows apuntan a la
  carpeta temporal del sistema, y un `rm -rf` sobre ellas la vacía.
- **Un build de TypeScript en 0 puede no haber emitido nada** si el `*.tsbuildinfo` vive fuera de la
  salida: `tsBuildInfoFile` dentro de `dist`, y comprobar el punto de entrada después del build.
- **Variables de entorno sin valores por defecto** en la configuración de una aplicación: toda
  variable es obligatoria y se valida al arrancar.
- **Un rerun de GitHub Actions repite el SHA de la receta reutilizable**: para tomar un arreglo,
  disparar un run nuevo.
- **"0 alertas de Dependabot" no prueba nada** con lockfiles de pnpm de varios documentos o con
  Gradle: usar la auditoría del ecosistema.
- **Lo visual se mira**: un cambio de front o un diagrama se abre en el navegador antes de darlo por
  terminado; un validador en verde no es una revisión visual.
- **El arreglo viaja con el PR que lo necesita**: si el PR de otra persona está bloqueado por algo
  ajeno, el arreglo va en su rama, no en un PR aparte.
