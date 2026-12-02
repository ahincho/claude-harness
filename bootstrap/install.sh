#!/usr/bin/env bash
# Instala claude-harness en un proyecto, en macOS y Linux. Es el equivalente de install.ps1.
#
# Copia al proyecto lo que es del harness y genera lo que es de la máquina:
#
#   .claude/settings.json          permisos base, atribución apagada y hooks      (del harness)
#   .claude/hooks/                 verificaciones de git y de secretos            (del harness)
#   .claude/skills/<skill>/        una carpeta por skill; las del proyecto no se tocan
#   .claude/harness/RULES.md       reglas generales que importa el CLAUDE.md      (del harness)
#   .claude/harness/VERSION        commit del harness instalado                   (generado)
#   .claude/settings.local.json    cuenta de gh y variables de los hooks; las demás claves se
#                                  conservan                                      (generado)
#   CLAUDE.md                      solo si no existe, desde la plantilla; si existe, solo se le
#                                  agrega la línea que importa las reglas
#   .claude/devsecops.md           flujo DevSecOps; solo si no existe, desde la plantilla, o el
#                                  de --devsecops
#
# A diferencia de Windows, no se toca el PATH: bash, jq y git ya están en el del sistema, y los
# hooks buscan jq también en /opt/homebrew/bin y /usr/local/bin.
#
# Lo que se reemplaza con contenido distinto se respalda en .claude/harness-backups/<fecha>/. Por
# defecto, CLAUDE.md y .claude/ se excluyen de git en .git/info/exclude (local, no se versiona).
#
# Compatible con el bash 3.2 de macOS: sin arrays asociativos ni mapfile.
#
# Uso: bash <ruta-al-harness>/bootstrap/install.sh [opciones]
#   --target <ruta>           raíz del proyecto (por defecto, la carpeta actual)
#   --gh-profile <cuenta>     HARNESS_GH_PROFILE; por defecto, el dueño de origin si gh tiene sesión
#   --base-branches "<a b>"   HARNESS_BASE_BRANCHES
#   --branch-pattern "<ERE>"  HARNESS_BRANCH_PATTERN
#   --branch-example <rama>   HARNESS_BRANCH_EXAMPLE
#   --hook-prefix "<texto>"   HARNESS_HOOK_PREFIX
#   --devsecops <ruta o URL>  flujo DevSecOps de la organización para .claude/devsecops.md
#   --no-exclude              no excluir CLAUDE.md ni .claude/ de git
#   --dry-run                 mostrar lo que haría sin escribir nada
#   --version <commit>        commit del harness; lo pasa get.sh, porque un tarball no trae .git

set -euo pipefail

die() { echo "claude-harness: $*" >&2; exit 1; }
step() { echo "  $*"; }
title() { printf '\n%s\n' "$*"; }

harness=$(cd "$(dirname "$0")/.." && pwd -P)

target="" gh_profile="" base_branches="" branch_pattern="" branch_example="" hook_prefix=""
devsecops="" no_exclude=0 dry_run=0 version_arg=""
while [ $# -gt 0 ]; do
  case "$1" in
    --target) target="${2:?falta la ruta de --target}"; shift 2 ;;
    --gh-profile) gh_profile="${2:?falta la cuenta de --gh-profile}"; shift 2 ;;
    --base-branches) base_branches="${2:?falta el valor de --base-branches}"; shift 2 ;;
    --branch-pattern) branch_pattern="${2:?falta el valor de --branch-pattern}"; shift 2 ;;
    --branch-example) branch_example="${2:?falta el valor de --branch-example}"; shift 2 ;;
    --hook-prefix) hook_prefix="${2:?falta el valor de --hook-prefix}"; shift 2 ;;
    --devsecops) devsecops="${2:?falta la ruta o URL de --devsecops}"; shift 2 ;;
    --no-exclude) no_exclude=1; shift ;;
    --dry-run) dry_run=1; shift ;;
    --version) version_arg="${2:?falta el commit de --version}"; shift 2 ;;
    -h | --help) sed -n '2,/^set -euo/p' "$0" | sed '$d'; exit 0 ;;
    *) die "opción desconocida: $1 (usa --help)" ;;
  esac
done

[ -n "$target" ] || target=$(pwd)
[ -d "$target" ] || die "el destino no existe: $target"
target=$(cd "$target" && pwd -P)
[ "$target" != "$harness" ] || die "el destino es el propio claude-harness. Corre el install desde la raíz de un proyecto o pasa --target."

command -v jq >/dev/null 2>&1 || die "falta jq: los hooks lo necesitan y el install lo usa para settings.local.json (brew install jq, o apt install jq)."

stamp=$(date +%Y%m%d-%H%M%S)
backup_root="$target/.claude/harness-backups/$stamp"
changed=0
backups=0

echo
echo "claude-harness"
echo "  origen:  $harness"
echo "  destino: $target"
[ "$dry_run" -eq 0 ] || echo "  MODO SIMULACIÓN: no se escribe nada"

# Respaldo de lo que se va a reemplazar, con la misma ruta relativa.
backup_piece() {
  local rel="$1"
  [ -e "$target/$rel" ] || return 0
  if [ "$dry_run" -eq 0 ]; then
    mkdir -p "$(dirname "$backup_root/$rel")"
    cp -R "$target/$rel" "$backup_root/$rel"
  fi
  backups=$((backups + 1))
}

# Iguales en contenido (archivo o carpeta completa).
same_piece() {
  [ -e "$1" ] && [ -e "$2" ] || return 1
  if [ -d "$1" ]; then diff -rq "$1" "$2" >/dev/null 2>&1; else cmp -s "$1" "$2"; fi
}

# Copia una pieza del harness al proyecto, solo si cambió.
copy_piece() {
  local rel="$1"
  if same_piece "$harness/$rel" "$target/$rel"; then step "igual    $rel"; return 0; fi
  backup_piece "$rel"
  if [ "$dry_run" -eq 0 ]; then
    mkdir -p "$(dirname "$target/$rel")"
    rm -rf "${target:?}/$rel"
    cp -R "$harness/$rel" "$target/$rel"
  fi
  changed=$((changed + 1))
  step "copiado  $rel"
}

write_file() { # ruta contenido
  [ "$dry_run" -eq 0 ] || return 0
  mkdir -p "$(dirname "$1")"
  printf '%s' "$2" > "$1"
}

# --- piezas del harness -------------------------------------------------------------------------
copy_piece .claude/settings.json
copy_piece .claude/hooks
copy_piece .claude/harness/RULES.md
for skill in "$harness"/.claude/skills/*/; do
  copy_piece ".claude/skills/$(basename "$skill")"
done
# Los hooks se llaman con bash, pero el bit de ejecución evita sorpresas al correrlos a mano.
[ "$dry_run" -eq 1 ] || chmod +x "$target"/.claude/hooks/*.sh "$target"/.claude/skills/*/*.sh 2>/dev/null || true

version="$version_arg"
if [ -z "$version" ] && [ -d "$harness/.git" ]; then
  version=$(git -C "$harness" rev-parse --short HEAD 2>/dev/null || true)
  if [ -n "$version" ] && [ -n "$(git -C "$harness" status --porcelain 2>/dev/null)" ]; then
    version="$version+cambios-sin-commitear"
  fi
fi
[ -n "$version" ] || version="desconocida"
write_file "$target/.claude/harness/VERSION" "$version
"
step "version  $version"

# --- CLAUDE.md del proyecto ---------------------------------------------------------------------
title "CLAUDE.md del proyecto"
import='@.claude/harness/RULES.md'
claude="$target/CLAUDE.md"
if [ ! -e "$claude" ]; then
  name=$(basename "$target")
  # awk y no sed: el nombre del proyecto puede traer caracteres que sed interpreta.
  text=$(awk -v n="$name" '{ i = index($0, "<Nombre del proyecto>"); if (i) $0 = substr($0, 1, i - 1) n substr($0, i + 21); print }' "$harness/templates/CLAUDE.md")
  write_file "$claude" "$text
"
  changed=$((changed + 1))
  step "creado   CLAUDE.md desde la plantilla: completa las secciones del proyecto"
elif grep -qxF "$import" "$claude"; then
  step "ya importa las reglas del harness"
else
  backup_piece CLAUDE.md
  # La línea va después del título si el archivo empieza con "# ", y al principio si no.
  text=$(awk -v imp="$import" '
    NR == 1 && /^# / { print; print ""; print imp; next }
    NR == 1 { print ""; print imp }
    { print }' "$claude")
  write_file "$claude" "$text
"
  changed=$((changed + 1))
  step "agregada la línea que importa las reglas (el resto del archivo no cambia)"
fi

# --- flujo DevSecOps de la organización ---------------------------------------------------------
title "Flujo DevSecOps"
devsec_rel=.claude/devsecops.md
devsec_path="$target/$devsec_rel"
if [ -n "$devsecops" ]; then
  case "$devsecops" in
    http://* | https://*)
      command -v curl >/dev/null 2>&1 || die "falta curl para bajar $devsecops"
      text=$(curl -fsSL -H 'User-Agent: claude-harness' "$devsecops") || die "no se pudo bajar $devsecops" ;;
    *)
      [ -f "$devsecops" ] || die "no existe $devsecops"
      text=$(cat "$devsecops") ;;
  esac
  # Sin BOM y con LF, igual que en Windows. El BOM se arma con printf: el sed de macOS no entiende \x.
  bom=$(printf '\357\273\277')
  text=$(printf '%s' "${text#"$bom"}" | tr -d '\r')
  text="$text
"
  if [ -f "$devsec_path" ] && [ "$(cat "$devsec_path"; printf x)" = "${text}x" ]; then
    step "igual    $devsec_rel (el de la organización)"
  else
    backup_piece "$devsec_rel"
    write_file "$devsec_path" "$text"
    changed=$((changed + 1))
    step "copiado  $devsec_rel desde $devsecops"
  fi
elif [ ! -e "$devsec_path" ]; then
  if [ "$dry_run" -eq 0 ]; then
    mkdir -p "$(dirname "$devsec_path")"
    cp "$harness/templates/DEVSECOPS.md" "$devsec_path"
  fi
  changed=$((changed + 1))
  step "creado   $devsec_rel desde la plantilla: describe el flujo de la organización, o reinstala con --devsecops <ruta o URL>"
else
  step "ya existe $devsec_rel (es del proyecto; no se toca)"
fi

# --- settings.local.json para ESTA máquina ------------------------------------------------------
title ".claude/settings.local.json"
if [ -z "$gh_profile" ] && command -v gh >/dev/null 2>&1; then
  remote=$(git -C "$target" remote get-url origin 2>/dev/null || true)
  owner=$(printf '%s' "$remote" | sed -nE 's#.*[:/]([^/:]+)/[^/]+$#\1#p')
  if [ -n "$owner" ] && gh auth token --user "$owner" >/dev/null 2>&1; then gh_profile="$owner"; fi
fi

local_path="$target/.claude/settings.local.json"
previous='{}'
if [ -f "$local_path" ]; then
  previous=$(cat "$local_path")
  printf '%s' "$previous" | jq -e . >/dev/null 2>&1 || die "settings.local.json existe pero no es JSON válido: $local_path"
fi
json=$(printf '%s' "$previous" | jq \
  --arg gh "$gh_profile" --arg bb "$base_branches" --arg bp "$branch_pattern" \
  --arg be "$branch_example" --arg hp "$hook_prefix" '
  def setenv($k; $v): if $v == "" then . else .env[$k] = $v end;
  (if has("$schema") then . else {"$schema": "https://json.schemastore.org/claude-code-settings.json"} + . end)
  | .env = (.env // {})
  | setenv("HARNESS_GH_PROFILE"; $gh)
  | setenv("HARNESS_BASE_BRANCHES"; $bb)
  | setenv("HARNESS_BRANCH_PATTERN"; $bp)
  | setenv("HARNESS_BRANCH_EXAMPLE"; $be)
  | setenv("HARNESS_HOOK_PREFIX"; $hp)')
if [ -f "$local_path" ] && [ "$(jq -S . "$local_path")" = "$(printf '%s' "$json" | jq -S .)" ]; then
  step "igual    (solo se actualizan la cuenta de gh y las variables de los hooks; el resto se conserva)"
else
  backup_piece .claude/settings.local.json
  write_file "$local_path" "$json
"
  changed=$((changed + 1))
  step "generado (cuenta de gh y variables de los hooks; el resto de las claves se conserva)"
fi
if [ -n "$gh_profile" ]; then step "HARNESS_GH_PROFILE: $gh_profile"
else step "HARNESS_GH_PROFILE: sin definir (solo lo usan las skills de gh; se fija con --gh-profile <cuenta>)"; fi

# --- exclusión local de git ---------------------------------------------------------------------
title "git"
if ! git_dir=$(git -C "$target" rev-parse --absolute-git-dir 2>/dev/null) || [ -z "$git_dir" ]; then
  step "el proyecto no es un repositorio git"
else
  # Lo de la máquina y los respaldos nunca se versionan; CLAUDE.md y .claude/, salvo --no-exclude.
  wanted="/.claude/settings.local.json
/.claude/harness-backups/"
  # Si el harness vive dentro del proyecto (<proyecto>/claude-harness), es otro repositorio: se ignora.
  case "$harness" in
    "$target"/*) wanted="$wanted
/${harness#"$target"/}/" ;;
  esac
  if [ "$no_exclude" -eq 1 ]; then step "sin exclusión de CLAUDE.md ni .claude/ (--no-exclude)"
  else wanted="$wanted
/CLAUDE.md
/.claude/"; fi
  exclude_file="$git_dir/info/exclude"
  to_add=""
  while IFS= read -r w; do
    if [ ! -f "$exclude_file" ] || ! grep -qxF "$w" "$exclude_file"; then
      to_add="$to_add$w
"
    fi
  done <<EOF
$wanted
EOF
  if [ -n "$to_add" ]; then
    if [ "$dry_run" -eq 0 ]; then
      mkdir -p "$(dirname "$exclude_file")"
      printf '\n# claude-harness (bootstrap/install.sh)\n%s' "$to_add" >> "$exclude_file"
    fi
    printf '%s' "$to_add" | while IFS= read -r w; do step "excluido $w (en .git/info/exclude, local)"; done
  else
    step "todo lo que corresponde ya estaba excluido"
  fi
fi

# --- resumen ------------------------------------------------------------------------------------
title "Resumen: $changed cambios"
[ "$backups" -eq 0 ] || step "respaldos: $backups en .claude/harness-backups/$stamp"
[ "$changed" -eq 0 ] || step "Reinicia Claude Code en el proyecto: settings y hooks se leen al arrancar."
echo
