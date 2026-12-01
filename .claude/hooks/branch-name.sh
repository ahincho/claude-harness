#!/usr/bin/env bash
# Deniega la creación o el renombrado de una rama cuyo nombre no cumple la convención.
#
# Siempre: el nombre va en minúscula. Opcional: un patrón completo (ERE) en
# HARNESS_BRANCH_PATTERN, por ejemplo
#   ^(feat|fix|chore|docs|refactor|test|build|ci|perf)/[a-z0-9]+-[0-9]+-[a-z0-9-]+$
#
# Cubre `git checkout -b|-B`, `git switch -c|-C` y `git branch -m|-M` (con uno o dos nombres).
# Falla abierto: sin jq, o si no logra extraer el nombre, deja pasar.

set -u

# --- configuración --------------------------------------------------------------------------
PATTERN="${HARNESS_BRANCH_PATTERN:-}"
# Las ramas base no siguen el patrón de las ramas de trabajo: crearlas o renombrar hacia ellas pasa.
BASE_BRANCHES="${HARNESS_BASE_BRANCHES:-main master develop}"
EXAMPLE="${HARNESS_BRANCH_EXAMPLE:-chore/proj-123-align-base-template}"
PREFIX="${HARNESS_HOOK_PREFIX:-Convención del equipo}"
# ----------------------------------------------------------------------------------------------

JQ=$(command -v jq 2>/dev/null) || JQ=""
if [ -z "$JQ" ]; then
  for c in "$HOME/.local/bin/jq.exe" "$HOME/.local/bin/jq" "/usr/bin/jq" "/usr/local/bin/jq" "/opt/homebrew/bin/jq"; do
    if [ -x "$c" ]; then JQ="$c"; break; fi
  done
fi
[ -n "$JQ" ] || exit 0

cmd=$("$JQ" -r '.tool_input.command // ""' 2>/dev/null) || exit 0
[ -n "$cmd" ] || exit 0

NAME='[A-Za-z0-9._/-]+'
# Solo cuenta git al inicio de un comando: al principio de una línea o después de ; & | (. Así un
# echo, un grep o un JSON que solo mencionan el texto no disparan el hook.
LEAD='(^|[;&|(])[[:space:]]*'
branch=""

# checkout -b / switch -c: el primer nombre es la rama nueva (el segundo sería el punto de partida).
seg=$(printf '%s' "$cmd" | grep -oE "${LEAD}git +(-C +[^ ]+ +)?(checkout +-[bB]|switch +-[cC]) +$NAME" | head -1)
if [ -n "$seg" ]; then
  branch=$(printf '%s' "$seg" | awk '{print $NF}')
else
  # branch -m [vieja] nueva: el último nombre es el nuevo.
  seg=$(printf '%s' "$cmd" | grep -oE "${LEAD}git +(-C +[^ ]+ +)?branch +-[mM]( +$NAME){1,2}" | head -1)
  [ -n "$seg" ] && branch=$(printf '%s' "$seg" | awk '{print $NF}')
fi
[ -n "$branch" ] || exit 0
for b in $BASE_BRANCHES; do [ "$branch" = "$b" ] && exit 0; done

problem=""
if printf '%s' "$branch" | grep -q '[A-Z]'; then
  problem="tiene mayúsculas"
elif [ -n "$PATTERN" ] && ! printf '%s' "$branch" | grep -qE "$PATTERN"; then
  problem="no cumple el patrón $PATTERN"
fi
[ -n "$problem" ] || exit 0

reason="$PREFIX: los nombres de rama van en minúscula y en inglés, con la forma <tipo>/<ticket>-<descripcion-corta>. La rama $branch $problem. Ejemplo: $EXAMPLE."
"$JQ" -nc --arg r "$reason" \
  '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
exit 0
