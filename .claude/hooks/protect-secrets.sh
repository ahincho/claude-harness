#!/usr/bin/env bash
# Deniega leer o modificar archivos de secretos: los .env reales, llaves, certificados y archivos
# de credenciales. Las plantillas (.env.example, .env.sample, .env.template...) sí pasan: ahí se
# documentan las variables, con valores ficticios.
#
# Herramientas de archivos (Read, Grep, Edit, Write, MultiEdit, NotebookEdit): mira la ruta.
# Bash y PowerShell: mira los archivos que nombra el comando. Un texto entre comillas cuenta como
# un solo token, así que la prosa de un mensaje de commit ("no versionar los .env") no dispara el
# hook; tampoco el cuerpo de un heredoc o de un here-string de PowerShell.
#
# Configuración (en settings.local.json, env):
#   HARNESS_PROTECTED_FILES   ERE sobre el nombre del archivo (sin carpeta) que se protege
#   HARNESS_PROTECTED_ALLOW   ERE de las excepciones (por defecto, las plantillas)
#
# Falla abierto: sin jq, o si no logra leer la entrada, deja pasar. La primera línea de defensa
# para escribir un .env son las reglas deny de settings.json, que no dependen de este hook.

set -u

# --- configuración --------------------------------------------------------------------------
PROTECTED="${HARNESS_PROTECTED_FILES:-^(\.env(\..+)?|.+\.(pem|key|p12|pfx|jks|keystore)|id_(rsa|dsa|ecdsa|ed25519)|.+\.tfvars|credentials(\.json)?|\.npmrc|\.pypirc|\.netrc)$}"
ALLOWED="${HARNESS_PROTECTED_ALLOW:-\.(example|sample|template|dist|defaults)$}"
PREFIX="${HARNESS_HOOK_PREFIX:-Convención del equipo}"
# ----------------------------------------------------------------------------------------------

JQ=$(command -v jq 2>/dev/null) || JQ=""
if [ -z "$JQ" ]; then
  for c in "$HOME/.local/bin/jq.exe" "$HOME/.local/bin/jq" "/usr/bin/jq" "/usr/local/bin/jq" "/opt/homebrew/bin/jq"; do
    if [ -x "$c" ]; then JQ="$c"; break; fi
  done
fi
[ -n "$JQ" ] || exit 0

input=$(cat) || exit 0
tool=$(printf '%s' "$input" | "$JQ" -r '.tool_name // ""' 2>/dev/null) || exit 0

# Nombre del archivo sin carpeta, con / o \ como separador.
base_of() { printf '%s' "$1" | sed -E 's#.*[/\\]##'; }

is_protected() {
  local b
  b=$(base_of "$1")
  [ -n "$b" ] || return 1
  printf '%s' "$b" | grep -qE "$PROTECTED" || return 1
  printf '%s' "$b" | grep -qE "$ALLOWED" && return 1
  return 0
}

deny() {
  local what="$1" file="$2" reason
  reason="$PREFIX: no se $what archivos de secretos ($file). Los valores sensibles no pasan por el asistente: para documentar una variable se usa la plantilla (.env.example) con un valor ficticio; para crear, cambiar o rotar el valor real, pídeselo a la persona, nombrando la clave y nunca su valor."
  "$JQ" -nc --arg r "$reason" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}

case "$tool" in
  Edit|Write|MultiEdit|NotebookEdit)
    path=$(printf '%s' "$input" | "$JQ" -r '.tool_input.file_path // .tool_input.notebook_path // ""' 2>/dev/null) || exit 0
    is_protected "$path" && deny "modifican" "$(base_of "$path")"
    exit 0
    ;;
  Read|Grep)
    path=$(printf '%s' "$input" | "$JQ" -r '.tool_input.file_path // .tool_input.path // ""' 2>/dev/null) || exit 0
    is_protected "$path" && deny "leen" "$(base_of "$path")"
    # Grep sobre una carpeta con un glob que apunta a los .env (glob: ".env*").
    glob=$(printf '%s' "$input" | "$JQ" -r '.tool_input.glob // ""' 2>/dev/null) || exit 0
    # Se prueba sin comodines (.env* -> .env) y con un carácter en su lugar (*.pem -> x.pem).
    g=$(base_of "$glob")
    if [ -n "$g" ]; then
      is_protected "$(printf '%s' "$g" | tr -d '*?[]{}')" && deny "leen" "$glob"
      is_protected "$(printf '%s' "$g" | tr '*?' 'xx')" && deny "leen" "$glob"
    fi
    exit 0
    ;;
  Bash|PowerShell) ;;
  *) exit 0 ;;
esac

cmd=$(printf '%s' "$input" | "$JQ" -r '.tool_input.command // ""' 2>/dev/null) || exit 0
[ -n "$cmd" ] || exit 0

# 1. Fuera los cuerpos de heredocs (<<EOF ... EOF) y de here-strings de PowerShell (@' ... '@):
#    son texto, no comandos. La línea que abre el heredoc se conserva (cat > .env <<EOF cuenta).
body=$(printf '%s\n' "$cmd" | awk '
  skip == 1 { if ($0 ~ "^[[:space:]]*" delim "[[:space:]]*$") skip = 0; next }
  skip == 2 { if ($0 ~ /^["\047]@/) skip = 0; next }
  {
    print
    if (match($0, /(^|[^<])<<-?[[:space:]]*["\047]?[A-Za-z_][A-Za-z0-9_]*/)) {
      d = substr($0, RSTART, RLENGTH); sub(/^[^<]?<<-?[[:space:]]*["\047]?/, "", d); delim = d; skip = 1
    } else if ($0 ~ /@["\047][[:space:]]*$/) { skip = 2 }
  }')

# 2. Fuera lo que solo nombra el archivo sin leerlo ni cambiarlo: --env-file de docker compose,
#    ls, test, stat, git check-ignore, git ls-files y git status.
body=$(printf '%s' "$body" | sed -E \
  -e 's/--env-file[= ]+[^ ;&|]+//g' \
  -e 's/(^|[;&|(])[[:space:]]*(ls|test|stat|\[|git +(check-ignore|ls-files|status))([[:space:]][^;&|]*)?/\1/g')

# 3. Tokens: un texto entre comillas es un solo token; el resto se corta en espacios y operadores.
while IFS= read -r tok; do
  case "$tok" in
    \'*\') tok=${tok#\'}; tok=${tok%\'} ;;
    \"*\") tok=${tok#\"}; tok=${tok%\"} ;;
  esac
  if is_protected "$tok"; then
    deny "leen ni se modifican desde la terminal" "$(base_of "$tok")"
  fi
done < <(printf '%s' "$body" | grep -oE "'[^']*'|\"[^\"]*\"|[^[:space:];&|<>()'\"=]+")

exit 0
