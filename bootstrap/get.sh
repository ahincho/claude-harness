#!/usr/bin/env bash
# Instala claude-harness en el proyecto actual con una línea, en macOS y Linux:
#
#   curl -fsSL https://raw.githubusercontent.com/ahincho/claude-harness/main/bootstrap/get.sh | bash
#
# Baja el tarball de la referencia pedida a una carpeta temporal, corre bootstrap/install.sh y borra
# la carpeta. Volver a correrlo actualiza el harness. No deja nada fuera del proyecto.
#
# Opciones por variable de entorno, porque una línea con | bash no recibe parámetros:
#   CLAUDE_HARNESS_ARGS   parámetros de install.sh, por ejemplo "--dry-run" o "--hook-prefix 'Mi equipo'"
#   CLAUDE_HARNESS_REF    rama, tag o commit (por defecto main)
#
# Todo vive dentro de main(): si la descarga de este script se corta a la mitad, bash no llega a
# ejecutar un fragmento suelto.

main() {
  set -euo pipefail

  local repo="ahincho/claude-harness"
  local ref="${CLAUDE_HARNESS_REF:-main}"
  local target work dir version
  target=$(pwd)

  for t in curl tar; do
    command -v "$t" >/dev/null 2>&1 || { echo "claude-harness: falta $t" >&2; return 1; }
  done

  # Nunca se llama TMP: es una variable del sistema, y un rm -rf sobre ella vacía la carpeta temporal.
  work=$(mktemp -d "${TMPDIR:-/tmp}/claude-harness.XXXXXX")
  # shellcheck disable=SC2064 # se expande ahora a propósito: work no cambia
  trap "rm -rf '$work'" EXIT

  echo "claude-harness: bajando $repo@$ref"
  if ! curl -fsSL -H 'User-Agent: claude-harness-get' \
      "https://api.github.com/repos/$repo/tarball/$ref" -o "$work/harness.tar.gz"; then
    echo "claude-harness: no se pudo bajar $repo@$ref" >&2
    return 1
  fi
  tar -xzf "$work/harness.tar.gz" -C "$work"

  # La carpeta del tarball se llama <dueño>-<repo>-<commit corto>.
  dir=$(find "$work" -mindepth 1 -maxdepth 1 -type d | head -n 1)
  [ -n "$dir" ] || { echo "claude-harness: el tarball no trae ninguna carpeta" >&2; return 1; }
  version="${dir##*-}"
  if [ ! -f "$dir/bootstrap/install.sh" ]; then
    echo "claude-harness: $repo@$ref no trae bootstrap/install.sh (es anterior al soporte de macOS y Linux)" >&2
    return 1
  fi

  # Los parámetros extra se interpretan como en una línea de shell, para respetar las comillas.
  local extra=()
  if [ -n "${CLAUDE_HARNESS_ARGS:-}" ]; then
    eval "extra=(${CLAUDE_HARNESS_ARGS})"
  fi

  bash "$dir/bootstrap/install.sh" --target "$target" --version "$version" ${extra[@]+"${extra[@]}"}
}

main "$@"
