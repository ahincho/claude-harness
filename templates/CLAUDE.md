# <Nombre del proyecto>

<Una o dos frases: qué es este proyecto y dónde vive su repositorio.>

@.claude/harness/RULES.md

<!--
La línea de arriba importa las reglas generales que instala claude-harness. Este archivo es del
proyecto: el install lo crea una vez desde esta plantilla y nunca lo vuelve a pisar. Lo que aquí
contradiga a las reglas generales, gana. Guárdalo en UTF-8 sin BOM y borra lo que no aplique.
-->

## Qué hay dentro

| Carpeta | Qué es |
|---|---|
| `src/` | <...> |

## Comandos

```bash
<instalar, levantar, probar, build>
```

| Comando | Cuidado |
|---|---|
| `<comando que reescribe código>` | denegado en los permisos; nunca durante una revisión |

## Convenciones del proyecto

- Rama base: `main`. Patrón de rama: `<tipo>/<descripcion-corta>`.
- Scopes de commit: `<...>`.
- El asunto del commit <lleva / no lleva> tildes.
- Deuda técnica: se registra en `<docs/deuda-tecnica.md>`.

## Trampas conocidas

- **<Síntoma>.** <Causa y cómo se reconoce.>
