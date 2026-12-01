#!/usr/bin/env bash
# Deniega un comando que agregue atribución de una herramienta de IA al historial: trailers en un
# commit, o líneas de firma en el cuerpo de un pull request.
#
# El filtro del matcher dispara sobre cualquier comando de la herramienta, así que el prefijo
# (git commit / gh pr) se verifica aquí, contra el comando real: un `echo` que solo menciona las
# cadenas no se bloquea.
#
# Uso:  deny-attribution.sh commit|pr      (recibe el JSON del hook por stdin)
# Falla abierto: sin jq, o ante una entrada que no entiende, deja pasar.

set -uo pipefail

# --- configuración --------------------------------------------------------------------------
# Prefijo del mensaje de rechazo. Se puede cambiar por variable de entorno.
PREFIX="${HARNESS_HOOK_PREFIX:-Convención del equipo}"
# Patrón de atribución (ERE, sin distinguir mayúsculas). Se arma por concatenación para que este
# archivo no se denuncie a sí mismo cuando un comando inspeccionado lo lee.
DEFAULT_PATTERN="co-auth""ored-by|cla""ude-session|generated with .{0,3}cla""ude|cla""ude\.ai/code"
PATTERN="${HARNESS_ATTRIBUTION_PATTERN:-$DEFAULT_PATTERN}"
# ----------------------------------------------------------------------------------------------

MODE="${1:-commit}"

JQ=$(command -v jq 2>/dev/null) || JQ=""
if [ -z "$JQ" ]; then
  for c in "$HOME/.local/bin/jq.exe" "$HOME/.local/bin/jq" "/usr/bin/jq" "/usr/local/bin/jq" "/opt/homebrew/bin/jq"; do
    if [ -x "$c" ]; then JQ="$c"; break; fi
  done
fi
[ -n "$JQ" ] || exit 0

case "$MODE" in
  commit)
    # git commit al inicio, o después de ; & | && || o (
    GUARD='(^|[;&|(]|&&|\|\|)[[:space:]]*git[[:space:]]+(-C[[:space:]]+[^[:space:]]+[[:space:]]+)?commit([[:space:]]|$)'
    REASON="$PREFIX: los commits no llevan atribución de una herramienta de IA. Quita del mensaje el trailer o la línea de firma y vuelve a intentar."
    ;;
  pr)
    GUARD='(^|[;&|(]|&&|\|\|)[[:space:]]*gh[[:space:]]+pr([[:space:]]|$)'
    REASON="$PREFIX: el cuerpo del pull request no lleva atribución de una herramienta de IA. Quita esas líneas y vuelve a intentar. Con --body-file el hook no ve el contenido del archivo: revísalo antes de pasarlo."
    ;;
  *)
    exit 0
    ;;
esac

CMD=$("$JQ" -r '.tool_input.command // ""' 2>/dev/null) || exit 0

# Si el comando no invoca git commit / gh pr, no es asunto de este hook.
printf '%s' "$CMD" | grep -qE "$GUARD" || exit 0
printf '%s' "$CMD" | grep -qiE "$PATTERN" || exit 0

"$JQ" -nc --arg r "$REASON" \
  '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
exit 0
