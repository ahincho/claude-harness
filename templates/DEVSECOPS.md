# Flujo DevSecOps

> Estado: plantilla sin completar. Borra esta línea cuando el flujo esté descrito.

Cómo llega un cambio a producción en `<organización>` y qué controles de seguridad lo frenan en el
camino. El asistente lo lee con la skill `devsecops` antes de abrir un PR, al tocar dependencias,
secretos, infraestructura o contenedores, y cuando un control de seguridad falla. Con esto puede
correr los controles, corregir lo que le corresponde y revisar el cambio por su cuenta, sin
preguntar lo que aquí ya está decidido.

Este archivo es del proyecto o de la organización: el install de `claude-harness` lo crea una vez
desde la plantilla y nunca lo pisa. Para usar el de la organización en todos sus proyectos, se
instala con `-DevSecOps <ruta o URL>`. Lo que esté entre `<...>` son ejemplos: se reemplazan o se
borran. Nada de aquí lleva valores de secretos, solo nombres.

## 1. Recorrido de un cambio

```
rama -> commits -> PR -> CI (controles) -> revisión -> merge -> CD -> staging -> producción
```

| Etapa | Dónde corre | Quién aprueba |
|---|---|---|
| PR | `<GitHub Actions, workflow ci.yml>` | `<1 revisión de CODEOWNERS>` |
| Merge a `main` | rama protegida, checks obligatorios | `<quien revisa>` |
| Despliegue a staging | `<workflow cd.yml, automático tras el merge>` | automático |
| Despliegue a producción | `<tag vX.Y.Z / aprobación del environment production>` | `<rol: líder técnico>` |

## 2. Controles por etapa

Una fila por control. Sin comando local, el control solo corre en CI y el asistente no puede
reproducirlo: lo revisa leyendo el resultado del check.

| Control | Herramienta | Comando local | Etapa | Bloquea |
|---|---|---|---|---|
| Secretos en el código | `<gitleaks>` | `<gitleaks git --no-banner --redact --log-opts=origin/main..HEAD>` | PR | sí |
| Dependencias (SCA) | `<pnpm audit / osv-scanner>` | `<pnpm audit --prod --audit-level high>` | PR | alta y crítica |
| Análisis estático (SAST) | `<Semgrep / CodeQL>` | `<semgrep scan --config p/default --error>` | PR | alta y crítica |
| Infraestructura como código | `<checkov / tfsec>` | `<checkov -d infra --quiet>` | PR | `<sí>` |
| Imagen de contenedor | `<trivy>` | `<trivy image --severity HIGH,CRITICAL --exit-code 1 acme/api:dev>` | PR | `<sí>` |
| Licencias | `<license-checker>` | `<...>` | PR | `<copyleft fuerte>` |
| SBOM y firma | `<syft / cosign>` | — | CD | — |
| Análisis dinámico (DAST) | `<ZAP baseline>` | — | staging | no |

## 3. Umbrales y plazos

| Severidad | En un PR | Plazo para lo que ya está en `main` |
|---|---|---|
| Crítica | bloquea | `<7 días>` |
| Alta | bloquea | `<30 días>` |
| Media | aviso | `<90 días>` |
| Baja | aviso | sin plazo |

## 4. Excepciones

- Un falso positivo o un riesgo aceptado se registra en `<docs/seguridad/excepciones.md>`, con el
  hallazgo, la razón, quién lo aprobó y una **fecha de vencimiento**.
- Aprueba: `<rol: responsable de seguridad del equipo>`.
- Los archivos de supresión (`<.gitleaksignore, .semgrepignore, .trivyignore>`) solo cambian junto
  con su registro.

## 5. Secretos

- Viven en `<gestor de secretos: AWS Secrets Manager, Vault, secrets de GitHub Actions>`, uno por
  ambiente. Nunca en el repositorio ni en un `.env` versionado.
- Cada variable se documenta en `.env.example` con un valor ficticio.
- Un secreto nuevo o una rotación se pide por `<canal: ticket a plataforma>`, nombrando la clave.
- Si un secreto se filtra: `<1. rotarlo primero, 2. avisar a seguridad, 3. limpiar el historial si
  hace falta>`.

## 6. Autonomía del asistente

Los permisos de `settings.json` siguen mandando: esta sección no los amplía, decide qué hace el
asistente dentro de ellos sin preguntar.

**Hace solo:**
- Correr los controles con comando local de la sección 2 y leer sus resultados.
- Corregir los hallazgos que el cambio en curso introduce, `<de cualquier severidad>`.
- Subir una dependencia a una versión `<parche o menor>` que corrige una vulnerabilidad.
- Volver a correr el control después de corregir, y repetir la revisión de la sección 7.

**Pide confirmación:**
- Subir una versión mayor de una dependencia.
- Agregar una excepción o tocar un archivo de supresión.
- Cambiar la configuración de un control o de un pipeline.
- Hallazgos que ya existían antes del cambio: se reportan y se proponen aparte, no se mezclan en el
  mismo PR.

**Nunca:**
- Desactivar o saltar un control: `--no-verify`, `continue-on-error`, bajar un umbral, comentar un
  paso.
- Leer o escribir el valor real de un secreto.
- Desplegar a `<producción>`.

## 7. Revisión antes de dar un cambio por terminado

El asistente la hace siempre antes de proponer un push o un PR, y la reporta con el formato de la
skill `devsecops`.

1. Superficie del cambio: dependencias, configuración y secretos, infraestructura, contenedores,
   autenticación y permisos, entrada de usuarios, logs.
2. Correr los controles de la sección 2 que tocan esa superficie.
3. Leer el diff buscando: secretos o credenciales escritos en el código, entrada sin validar,
   consultas armadas con texto, datos sensibles en logs o errores, permisos amplios (`*` en IAM o
   CORS), dependencias nuevas sin mantenimiento o con licencia incompatible.
4. `<Lo que la organización agregue: revisión de modelo de amenazas, checklist OWASP ASVS...>`
