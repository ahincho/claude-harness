---
name: devsecops
description: Seguir el flujo DevSecOps de la organización descrito en .claude/devsecops.md - qué controles de seguridad frenan un cambio (secretos, dependencias, SAST, infraestructura, contenedores), con qué comando se corren en local, qué umbral bloquea, qué corrige el asistente por su cuenta y qué pide, y la revisión de seguridad que se reporta antes de dar un cambio por terminado. Sin el archivo, aplica una línea base mínima. Usa esta skill antes de proponer un push o un PR, al agregar o subir una dependencia, al tocar secretos, variables de entorno, Dockerfiles, infraestructura como código, autenticación o permisos, cuando un check de seguridad está rojo y cuando la persona pida una revisión de seguridad.
---

# DevSecOps

El flujo es de la organización y vive en `.claude/devsecops.md` del proyecto. Esta skill dice cómo
usarlo para trabajar en automático dentro de lo que el flujo permite y revisar el cambio antes de
entregarlo.

## 1. Leer el flujo

- Abrir `.claude/devsecops.md`. Si no existe, o empieza con `Estado: plantilla`, decirlo **una vez**
  ("el proyecto no tiene su flujo DevSecOps descrito; aplico la línea base") y seguir con la
  sección 5.
- Lo que el archivo diga gana sobre esta skill. Los permisos de `settings.json` ganan sobre los dos:
  la sección de autonomía decide qué se hace sin preguntar **dentro** de ellos, nunca los amplía.

## 2. Ubicar la superficie del cambio

Con `git diff --stat origin/<base>...HEAD` y el diff, marcar qué toca el cambio:

| Superficie | Señales en el diff |
|---|---|
| Dependencias | `package.json`, lockfiles, `pom.xml`, `build.gradle*`, `requirements*.txt`, `go.mod` |
| Configuración y secretos | `.env.example`, `config/`, variables nuevas, llamadas al gestor de secretos |
| Infraestructura | `*.tf`, `cdk/`, `k8s/`, `helm/`, CloudFormation |
| Contenedores | `Dockerfile`, `compose*.yml` |
| Autenticación y permisos | guards, middlewares, políticas IAM, CORS, roles |
| Entrada de usuarios | controladores, DTOs, consultas a la base de datos, carga de archivos |

Solo se corren los controles de las superficies tocadas.

## 3. Correr los controles

- Uno a la vez, con `timeout`, y con el **exit code** como veredicto, no el texto.
- **Siempre con la opción que oculta valores** (`--redact` en gitleaks, por ejemplo): la salida de
  un escáner de secretos entra a la conversación.
- Una herramienta que no está instalada es un control **no corrido**, no uno que pasó. Se dice así,
  con el comando que faltó, y no se instala nada sin preguntar.
- "0 alertas de Dependabot" no prueba nada con lockfiles de pnpm de varios documentos ni con
  Gradle: se usa la auditoría del ecosistema.

## 4. Corregir dentro de la autonomía

- Lo que el flujo pone en "hace solo" se corrige sin preguntar, y el control se vuelve a correr.
- Lo que pone en "pide confirmación" se propone con el hallazgo, la corrección y su costo, y se
  espera el sí.
- Un hallazgo que ya existía antes del cambio no se arregla en el mismo PR: se reporta y se propone
  aparte.
- **Nunca** se desactiva, salta ni relaja un control para que pase: ni `--no-verify`, ni
  `continue-on-error`, ni un umbral más alto, ni una supresión sin registro. Si la única salida es
  una excepción, es deuda técnica: se avisa con la skill `technical-debt`.

## 5. Línea base sin flujo descrito

| Control | Cómo |
|---|---|
| Secretos | `gitleaks git --no-banner --redact --log-opts=origin/<base>..HEAD` si está instalado; si no, leer el diff buscando llaves, tokens y contraseñas |
| Dependencias | la auditoría del ecosistema: `pnpm audit --prod`, `npm audit --omit=dev`, `pip-audit`, `osv-scanner -r .`; bloquea alta y crítica |
| Revisión del diff | la lista de la sección 6 |

En la línea base, el asistente corre y reporta; corrige solo lo que el propio cambio introdujo.

## 6. Revisión del diff

- Secretos, tokens o contraseñas escritos en el código, en tests o en ejemplos.
- Entrada de usuarios sin validar, o consultas armadas concatenando texto.
- Datos sensibles (secretos, datos personales) en logs, mensajes de error o respuestas.
- Permisos amplios: `*` en una política IAM, CORS abierto, roles de más.
- Dependencias nuevas: que estén mantenidas, que su licencia sea compatible, que no exista ya una
  equivalente en el proyecto.
- Variables de entorno nuevas documentadas en `.env.example` con un valor ficticio.

## 7. Reporte

Al terminar, antes de proponer el push o el PR:

```
Revisión DevSecOps (flujo: .claude/devsecops.md | línea base)
Superficie: dependencias, contenedores

| Control      | Resultado            | Detalle                                   |
|--------------|----------------------|-------------------------------------------|
| Secretos     | pasó                 | gitleaks, 0 hallazgos                     |
| Dependencias | corregido            | lib-x 2.3.1 -> 2.3.4 (CVE-2026-0000, alta) |
| Contenedor   | no corrido           | trivy no está instalado                   |
| Revisión     | 1 hallazgo, propuesto | log con el correo del usuario en api/... |

Pendiente de tu decisión: <lo que pide confirmación>
```

Nunca un valor de secreto en el reporte: solo el archivo, la línea y el tipo de hallazgo.

## Archivos de secretos

El hook `protect-secrets.sh` deniega leer o modificar los `.env` reales, llaves, certificados y
archivos de credenciales, con las herramientas de archivos y desde la terminal. Si el trabajo
necesita un valor, se le pide a la persona nombrando la clave; para documentar una variable se usa
`.env.example`. No se busca otra vía para leerlo.
