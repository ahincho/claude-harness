#!/usr/bin/env bash
# Purga las ramas de trabajo locales que ya están integradas y cuyo remoto ya no existe.
#
# Uso:
#   bash prune-merged-branches.sh                    # en seco: solo reporta
#   bash prune-merged-branches.sh --apply            # borra
#   bash prune-merged-branches.sh --apply --switch   # además sale de la rama activa si toca borrarla
#   bash prune-merged-branches.sh <repo> ...         # limita a esas carpetas
#
# Sin argumentos de repositorio: si el directorio actual es un clon, trabaja sobre él; si no, sobre
# cada subcarpeta que sea un clon (un workspace con varios repositorios dentro).
#
# Cuatro condiciones para borrar, y tienen que cumplirse las cuatro:
#   1. No es una rama base (HARNESS_BASE_BRANCHES).
#   2. Está contenida en alguna base remota: merge-base --is-ancestor, no "el nombre parece viejo".
#   3. No existe origin/<rama>: si el remoto sigue, el PR puede estar abierto.
#   4. No es la rama activa, salvo con --switch y el árbol limpio.
# Red de seguridad: el borrado usa 'git branch -d', nunca -D.

set -u

# Ramas base del equipo, separadas por espacio. Se puede sobrescribir por variable de entorno.
BASE_BRANCHES="${HARNESS_BASE_BRANCHES:-main master develop dev qa}"

APPLY=0
SWITCH=0
REPOS=()

for a in "$@"; do
  case "$a" in
    --apply)  APPLY=1 ;;
    --switch) SWITCH=1 ;;
    -*) echo "opción desconocida: $a" >&2; exit 2 ;;
    *) REPOS+=("$a") ;;
  esac
done

if [ "${#REPOS[@]}" -eq 0 ]; then
  if [ -e ".git" ]; then
    REPOS=(".")
  else
    for d in */; do [ -e "$d/.git" ] && REPOS+=("${d%/}"); done
  fi
fi

if [ "$APPLY" -eq 1 ]; then echo "== MODO APLICAR: se van a borrar ramas =="
else echo "== MODO SECO: no se borra nada, solo se reporta =="; fi
echo

es_base() { for b in $BASE_BRANCHES; do [ "$1" = "$b" ] && return 0; done; return 1; }

borradas=0; conservadas=0; sucias=0; pendientes=0

for n in "${REPOS[@]}"; do
  [ -e "$n/.git" ] || continue

  # Sin fetch, "no existe origin/<rama>" no significa nada: la condición 3 depende de esto.
  git -C "$n" fetch origin --prune --quiet 2>/dev/null || {
    echo "  $n: no se pudo sincronizar, se omite"; continue; }

  cur=$(git -C "$n" rev-parse --abbrev-ref HEAD 2>/dev/null)
  limpio=1
  [ -n "$(git -C "$n" status --porcelain 2>/dev/null)" ] && limpio=0

  buf=""
  while IFS= read -r b; do
    [ -n "$b" ] || continue
    es_base "$b" && continue

    if git -C "$n" rev-parse --verify --quiet "origin/$b" >/dev/null 2>&1; then
      pendientes=$((pendientes+1)); continue
    fi

    base=""
    for cand in $BASE_BRANCHES; do
      git -C "$n" rev-parse --verify --quiet "origin/$cand" >/dev/null 2>&1 || continue
      if git -C "$n" merge-base --is-ancestor "$b" "origin/$cand" 2>/dev/null; then base="$cand"; break; fi
    done
    if [ -z "$base" ]; then
      conservadas=$((conservadas+1))
      buf="$buf\n    CONSERVAR  $b  -- tiene commits fuera de las ramas base"
      continue
    fi

    if [ "$b" = "$cur" ]; then
      if [ "$SWITCH" -eq 0 ]; then
        buf="$buf\n    ACTIVA     $b  -- integrada en $base; usa --switch para salir de ella"
        conservadas=$((conservadas+1)); continue
      fi
      if [ "$limpio" -eq 0 ]; then
        buf="$buf\n    SUCIA      $b  -- es la rama activa y hay cambios sin commitear"
        sucias=$((sucias+1)); continue
      fi
      if [ "$APPLY" -eq 1 ]; then
        git -C "$n" checkout --quiet "$base" 2>/dev/null || {
          buf="$buf\n    ERROR      $b  -- no se pudo cambiar a $base"; conservadas=$((conservadas+1)); continue; }
        cur="$base"
      fi
    fi

    if [ "$APPLY" -eq 1 ]; then
      if out=$(git -C "$n" branch -d "$b" 2>&1); then
        buf="$buf\n    borrada    $b  (estaba en $base)"; borradas=$((borradas+1))
      else
        buf="$buf\n    ERROR      $b  -- git se negó: $(printf '%s' "$out" | head -1)"; conservadas=$((conservadas+1))
      fi
    else
      buf="$buf\n    borraría   $b  (está en $base)"; borradas=$((borradas+1))
    fi
  done <<< "$(git -C "$n" for-each-ref --format='%(refname:short)' refs/heads/)"

  [ -n "$buf" ] && { echo "  $n"; printf '%b\n' "$buf"; }
done

echo
if [ "$APPLY" -eq 1 ]; then
  echo "borradas: $borradas | conservadas: $conservadas | bloqueadas por árbol sucio: $sucias | con remoto vivo: $pendientes"
else
  echo "se borrarían: $borradas | se conservarían: $conservadas | árbol sucio: $sucias | con remoto vivo: $pendientes"
  echo "Repite con --apply para ejecutarlo, y agrega --switch para incluir las ramas activas."
fi
