---
name: technical-debt
description: Reconocer, proponer, registrar y pagar deuda técnica - el atajo tomado a conciencia que alguien tiene que pagar después, como fijar una dependencia transitiva en vez de subir la que la trae, apagar un control que bloquea, dejar un bypass temporal o salir con una rama que diverge. Cubre las señales que la delatan, qué no cuenta como deuda, el aviso al terminar la tarea, la regla de que nada se registra sin visto bueno, la plantilla del registro con su señal de salida y cómo se paga. Usa esta skill cuando un cambio fija una versión, agrega un override, desactiva o salta un control, deja un workaround o un TODO, cuando alguien pregunte qué deuda tiene el proyecto y al pagar una deuda registrada.
---

# Deuda técnica

## Qué es, y qué no

**Un atajo tomado a conciencia que deja el sistema en un estado provisorio y tiene una salida
conocida.** Si se puede escribir "esto se retira cuando...", es deuda.

| Es deuda | No es deuda, va a otro lado |
|---|---|
| fijar `left-pad` 2.0.8 con un override porque el framework todavía trae la 2.0.7 | un bug: va al gestor de tickets como bug |
| un quality gate en modo no bloqueante mientras no hay cobertura | una funcionalidad pendiente: va al backlog |
| un bypass temporal en la protección de una rama | una preferencia de estilo sin costo |
| producción como espejo de una rama que no trae lo último | algo que ya tiene ticket y fecha: se enlaza, no se duplica |

**Antes de proponerla, intentar evitarla.** En trabajo nuevo, un parche transitorio se diseña fuera
en el mismo tramo, idealmente con una regla que haga imposible el estado malo. Ver
la sección *Lecciones* de `CLAUDE.md`.

## Las señales

| Señal | Por qué es deuda |
|---|---|
| `overrides`, `resolutions` o un pin en vez de subir la dependencia madre | el pin sobrevive a la causa y tapa la subida |
| `continue-on-error`, un check no requerido, un umbral en 0 | lo que el control detectaba pasa sin aviso |
| un bypass o excepción "temporal" | lo temporal se vuelve permanente |
| divergencia aceptada entre ramas, ambientes o versiones | el próximo pase la arrastra |
| un workaround de plataforma que funciona por coincidencia | se rompe cuando la coincidencia deja de darse |
| un mock o un valor fijo que espera a otro equipo | se olvida en el ambiente equivocado |
| `it.skip`, cobertura en 0 | el verde deja de medir |
| un `TODO` o `FIXME` **que el cambio agrega** | sin registro no tiene dueño |

**No se avisa por cada TODO viejo**, solo por lo que el cambio en curso introduce o decide.

## El flujo

```
detectar  ->  avisar al terminar  ->  visto bueno  ->  registrar  ->  enlazar
```

1. **Detectar** y seguir. No se interrumpe la tarea.
2. **Avisar al terminar**, en un bloque aparte al final de la respuesta:

   > **Esto deja deuda técnica.** Fijamos `left-pad` 2.0.8 con un override en 4 repositorios en vez
   > de subir el framework. Se paga con la subida a la versión 12.3, y la señal de salida es que
   > `npm ls left-pad` resuelva 2.0.8 o superior sin el override. ¿La registro?

   Qué, dónde, cómo se paga, señal de salida. Si no se sabe cómo se paga, se dice.
3. **Esperar un sí explícito.** Callar o cambiar de tema es un no. Una deuda rechazada no se vuelve
   a proponer en la sesión.
4. **Registrar**, buscando antes si ya existe. Si existe, se actualiza: dos registros de la misma
   deuda se desincronizan y ninguno queda creíble.
5. **Enlazar** desde el comentario del código, el cuerpo del PR y el ticket.

**Un ticket para pagarla es otra autorización**, con su propio sí.

## Dónde vive el registro

Lo decide cada proyecto en su `CLAUDE.md`: una sección de la wiki, un archivo `docs/debt/` en el
repositorio, una etiqueta en el gestor de tickets. Lo que no cambia es la forma:

**Un índice**, con una fila por deuda, la más reciente arriba:

| Deuda | Dónde | Desde | Se paga con | Señal de salida | Estado |
|---|---|---|---|---|---|

**Un registro por deuda**, con estas secciones:

| Sección | Qué lleva |
|---|---|
| Resumen | dos líneas: qué atajo y por qué |
| Decisión | fecha, quién la tomó o aprobó, y el contexto (ticket, PR, reunión) |
| Dónde vive | repositorios, archivos y PR enlazados; una tabla si son muchos |
| Riesgo mientras siga | qué no se detecta, qué se arrastra |
| Cómo se paga | el cambio que la elimina, con ticket si hay |
| Señal de salida | **un comando o condición verificable**, no una intención |
| Estado | Abierta, En pago o Pagada, con la fecha de cada cambio |

Una deuda que cruza varios repositorios por la misma decisión es **un solo registro** con la tabla
de repositorios.

## Pagar una deuda

1. Comprobar la señal de salida con su comando y anotar el resultado.
2. Pasar el estado a **Pagada**, con la fecha y el PR.
3. Actualizar el índice.
4. Quitar del código el comentario "se retira cuando...".

**El registro no se borra.** Queda como historia de qué se decidió y cuándo se resolvió.

## Cláusulas de honestidad

- Sin visto bueno no hay registro: se reporta como *propuesta*.
- Una señal de salida que no se puede medir se dice así, no se inventa.
- Lo que no se pudo enlazar se reporta. "Registro creado, PR sin actualizar" no es "listo".
- Nunca se registran valores sensibles: se nombra el secreto o la variable, no su valor.
- La fecha es la de la decisión; si se registra tarde, se dice.
