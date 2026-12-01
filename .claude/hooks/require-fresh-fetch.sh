#!/usr/bin/env bash
# No se corta una rama de trabajo sobre una base sin sincronizar.
#
# Un clon local es un recuerdo del repositorio, no el repositorio. Cortar una rama sobre una
# referencia vieja produce un PR con base equivocada; leer una referencia vieja produce algo peor,
# una conclusión falsa que no da ningún error.
#
# El hook mira la antigüedad de .git/FETCH_HEAD y bloquea la creación de una rama cuando pasa del
# umbral. Falla abierto: ante cualquier duda deja pasar, porque un hook que bloquea trabajo legítimo
# se termina desactivando.

set -u

# --- configuración --------------------------------------------------------------------------
# Antigüedad máxima del último fetch, en segundos.
MAX_AGE="${HARNESS_FETCH_MAX_AGE:-3600}"
# Ramas base del equipo, solo para el mensaje.
BASE_BRANCHES="${HARNESS_BASE_BRANCHES:-main master develop}"
# Prefijo del mensaje de rechazo.
PREFIX="${HARNESS_HOOK_PREFIX:-Convención del equipo}"
# ----------------------------------------------------------------------------------------------

JQ=$(command -v jq 2>/dev/null) || JQ=""
if [ -z "$JQ" ]; then
  for c in "$HOME/.local/bin/jq.exe" "$HOME/.local/bin/jq" "/usr/bin/jq" "/usr/local/bin/jq" "/opt/homebrew/bin/jq"; do
    if [ -x "$c" ]; then JQ="$c"; break; fi
  done
fi
[ -n "$JQ" ] || exit 0

input=$(cat)
cmd=$(printf '%s' "$input" | "$JQ" -r '.tool_input.command // ""' 2>/dev/null) || exit 0
[ -n "$cmd" ] || exit 0

# Solo creación de rama. Cambiar a una rama existente no necesita fetch: la trampa está en cortar
# una rama nueva sobre una base vieja.
# Solo cuenta git al inicio de un comando: al principio de una línea o después de ; & | (. Así un
# echo, un grep o un JSON que solo mencionan el texto no disparan el hook.
LEAD='(^|[;&|(])[[:space:]]*'
printf '%s' "$cmd" | grep -qE "${LEAD}git +(-C +[^ ]+ +)?(checkout +-[bB]|switch +-[cC])\b" || exit 0

# El repositorio: gana un `git -C <dir>`, después un `cd` explícito dentro del comando, después el
# cwd que informa el hook, y por último el directorio actual.
strip() { sed -E 's/^"//; s/"$//; s/^'\''//; s/'\''$//'; }
dir=$(printf '%s' "$cmd" | grep -oE "${LEAD}"'git +-C +("[^"]+"|'\''[^'\'']+'\''|[^ ]+)' | head -1 \
      | sed -E 's/^.*git +-C +//' | strip)
if [ -z "$dir" ]; then
  dir=$(printf '%s' "$cmd" \
    | grep -oE '(^|&&|;)[[:space:]]*cd[[:space:]]+("[^"]+"|'\''[^'\'']+'\''|[^ &;|]+)' \
    | tail -1 | sed -E 's/^.*cd[[:space:]]+//' | strip)
fi
[ -n "$dir" ] || dir=$(printf '%s' "$input" | "$JQ" -r '.cwd // ""' 2>/dev/null)
[ -n "$dir" ] || dir="$PWD"
[ -d "$dir" ] || exit 0

top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || exit 0
gitdir=$(git -C "$dir" rev-parse --absolute-git-dir 2>/dev/null) || exit 0

fetch_head="$gitdir/FETCH_HEAD"
mtime=0
if [ -f "$fetch_head" ]; then
  mtime=$(stat -c %Y "$fetch_head" 2>/dev/null || stat -f %m "$fetch_head" 2>/dev/null || echo 0)
fi
[ "$mtime" -gt 0 ] 2>/dev/null || mtime=0

age=$(( $(date +%s) - mtime ))
[ "$age" -le "$MAX_AGE" ] && exit 0

if [ "$mtime" -eq 0 ]; then
  detail="este clon no registra ningún fetch"
else
  detail="el último fetch fue hace $(( age / 60 )) minutos"
fi

reason="$PREFIX: sincroniza antes de cortar la rama. En $(basename "$top"), $detail. Corre 'git fetch origin --prune', alinea la rama base con su remoto (una de: $BASE_BRANCHES, según el destino del PR) y corta desde ahí. Sin esto el PR nace con una base vieja, y 'git show origin/<rama>:<archivo>' devuelve contenido desactualizado sin dar ningún error."

printf '%s' "$reason" | "$JQ" -R -s -c '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:.}}'
exit 0
