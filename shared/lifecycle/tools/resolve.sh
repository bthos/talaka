#!/usr/bin/env bash
# resolve.sh — settle the kit updates that met your local edits (#106).
#
# When an update and your edit change the same lines, your copy is kept and the
# kit's version waits in .tlk/.conflicts/<path>.newkit. For each one this shows
# what you changed and what the kit changed since the version you started from
# (.tlk/.base/), and asks what to do:
#   ours    keep your copy as it is now, a merge made by hand included
#   theirs  take the kit's version; your edits to it are lost
#   edit    open the merge in $EDITOR; it is installed once no marker is left
#   leave   decide later
# All but `leave` also move the merge base to the kit's version, so the next
# update brings only what is new since then and does not ask about this again.
#
# Usage (from the project root):
#   tlk update --resolve                  # one by one; needs a terminal
#   tlk update --resolve --list           # what waits (also: without a terminal)
#   tlk update --resolve --diff PATH      # both diffs, no question
#   tlk update --resolve --ours PATH      # e.g. .claude/agents/cmok.md
#   tlk update --resolve --theirs PATH
#   tlk update --resolve --ask            # ask even when stdin is not a terminal
#
# To have your agent do the merge, give it the prompt `tlk next` prints.
#
# Exit codes: 0 nothing is left waiting (or --list / --diff) · 1 something still
# waits · 2 bad arguments, or nothing waits for PATH.

set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

MODE="" ONLY=""
while [ $# -gt 0 ]; do
  case "$1" in
    --list) MODE=list; shift ;;
    --ask)  MODE=ask; shift ;;
    --diff|--ours|--theirs)
      MODE="${1#--}"; ONLY="${2:-}"
      [ -n "$ONLY" ] || { err "$1 takes a path, as --list prints it"; exit 2; }
      shift 2 ;;
    --non-interactive|-n) [ -n "$MODE" ] || MODE=list; shift ;;   # kit.sh adds it off a terminal
    -h|--help) sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) err "unknown option: $1 (try --resolve --help)"; exit 2 ;;
  esac
done
if [ -z "$MODE" ]; then if [ -t 0 ]; then MODE=ask; else MODE=list; fi; fi

cd "$PROJECT_ROOT"

WAITING=()   # project-relative paths of the installed copies
if [ -d "$KIT_CONFLICTS_DIR" ]; then
  while IFS= read -r _c; do
    [ -n "$_c" ] || continue
    _c="${_c#"$KIT_CONFLICTS_DIR"/}"; WAITING+=("${_c%.newkit}")
  done < <(find "$KIT_CONFLICTS_DIR" -name '*.newkit' -prune 2>/dev/null | LC_ALL=C sort)
fi

newkit_of() { REPLY="$KIT_CONFLICTS_DIR/$1.newkit"; }

# has_markers FILE|DIR — a conflict marker is left in it.
has_markers() { grep -rqE '^(<{7}|>{7})( |$)' "$1" 2>/dev/null; }

# diff_pair FROM TO — a unified diff without CR noise; FROM / TO are files or
# trees, a missing one counts as empty.
diff_pair() {
  local a="$1" b="$2" f
  if [ -d "$a" ] || [ -d "$b" ]; then
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      cmp -s "$a/$f" "$b/$f" && continue
      printf '  %s%s%s\n' "$BOLD" "$f" "$RESET"
      diff_pair "$a/$f" "$b/$f"
    done < <({ [ ! -d "$a" ] || (cd "$a" && find . -type f); [ ! -d "$b" ] || (cd "$b" && find . -type f); } \
             | sed 's|^\./||' | LC_ALL=C sort -u)
    return 0
  fi
  a=$(kit_strip_cr "$a"); b=$(kit_strip_cr "$b")
  # The first two lines name temp files; the heading above says what they are.
  { diff -u "$a" "$b" || true; } | tail -n +3 | while IFS= read -r f || [ -n "$f" ]; do
    case "$f" in
      +*) printf '    %s%s%s\n' "$GREEN" "$f" "$RESET" ;;
      -*) printf '    %s%s%s\n' "$RED" "$f" "$RESET" ;;
      @*) printf '    %s%s%s\n' "$DIM" "$f" "$RESET" ;;
      *)  printf '    %s\n' "$f" ;;
    esac
  done
}

show_diffs() {
  local rel="$1" base new
  base=$(kit_base_path "$rel"); newkit_of "$rel"; new="$REPLY"
  if [ -e "$base" ]; then
    header "$rel — what you changed"
    diff_pair "$base" "$PROJECT_ROOT/$rel"
    header "$rel — what the kit changed"
    diff_pair "$base" "$new"
  else
    header "$rel — from your copy to the kit's (no merge base to compare with)"
    diff_pair "$PROJECT_ROOT/$rel" "$new"
  fi
}

# settled REL — your copy now stands on the kit's version: write the manifest
# and the base. kit_base_write also drops the parked copy, so it comes last.
settled() {
  local rel="$1" hash
  if [ -d "$PROJECT_ROOT/$rel" ]; then hash=$(kit_sha256_tree "$PROJECT_ROOT/$rel")
  else hash=$(kit_sha256_file "$PROJECT_ROOT/$rel"); fi
  manifest_set_hash "$rel" "$hash"
  newkit_of "$rel"; kit_base_write "$rel" "$REPLY"
}

# put SRC REL — make SRC the installed copy.
put() {
  if [ -d "$1" ]; then kit_replace_tree "$1" "$PROJECT_ROOT/$2"
  else mkdir -p "$(dirname "$PROJECT_ROOT/$2")"; cp "$1" "$PROJECT_ROOT/$2"; fi
}

take_ours() {
  local rel="$1"
  if [ ! -e "$PROJECT_ROOT/$rel" ]; then err "$rel is gone; take the kit's version with --theirs"; return 1; fi
  if has_markers "$PROJECT_ROOT/$rel"; then err "$rel still has conflict markers (<<<<<<< … >>>>>>>); settle them first"; return 1; fi
  settled "$rel"; success "$rel — your copy stays"
}
take_theirs() {
  newkit_of "$1"; put "$REPLY" "$1"
  settled "$1"; success "$1 — the kit's version is in"
}

# merge_draft REL — the 3-way merge, markers and all, as a temp file or tree in
# $REPLY. Status 1: there is nothing to merge from.
merge_draft() {
  local rel="$1" base new out rc=0
  base=$(kit_base_path "$rel"); newkit_of "$rel"; new="$REPLY"
  [ -e "$base" ] && [ -e "$PROJECT_ROOT/$rel" ] || return 1
  if [ -d "$new" ]; then
    out=$(kit_mktemp -d tlk-resolve) || return 1
    kit_three_way_merge_tree "$PROJECT_ROOT/$rel" "$base" "$new" "$out" || rc=$?
  else
    out=$(kit_mktemp tlk-resolve) || return 1
    kit_three_way_merge "$PROJECT_ROOT/$rel" "$base" "$new" "$out" || rc=$?
  fi
  REPLY="$out"
  [ "$rc" -lt 2 ]
}

# edit_draft DRAFT — open the file, or the files of a tree that have markers.
edit_draft() {
  local files=() f
  if [ -d "$1" ]; then
    while IFS= read -r f; do
      [ -n "$f" ] && files+=("$f")
    done < <(grep -rlE '^(<{7}|>{7})( |$)' "$1" 2>/dev/null | LC_ALL=C sort)
    [ ${#files[@]} -gt 0 ] || return 0
  else files=("$1"); fi
  # Unquoted on purpose: EDITOR may carry arguments ("code --wait").
  # shellcheck disable=SC2086
  ${EDITOR:-vi} "${files[@]}"
}

# ask_one REL N → 0 decided or left, 2 quit.
ask_one() {
  local rel="$1" n="$2" ans draft=""
  show_diffs "$rel"
  while :; do
    printf '\n  %s(%s of %s) %s%s\n' "$BOLD" "$n" "${#WAITING[@]}" "$rel" "$RESET"
    printf '  [o]urs  [t]heirs  [e]dit the merge  [d]iffs again  [l]eave  [q]uit: '
    IFS= read -r ans || { printf '\n'; return 2; }
    case "$ans" in
      o|O) if take_ours "$rel"; then return 0; fi ;;
      t|T) take_theirs "$rel"; return 0 ;;
      d|D) show_diffs "$rel" ;;
      l|L|"") skip "$rel left as it is"; return 0 ;;
      q|Q) return 2 ;;
      e|E)
        if [ -z "$draft" ]; then
          merge_draft "$rel" || { err "no merge base for $rel: choose ours or theirs"; continue; }
          draft="$REPLY"
        fi
        edit_draft "$draft" || { err "the editor failed; nothing changed"; continue; }
        if has_markers "$draft"; then
          warn "Markers are left, so nothing is installed yet. [e] opens your draft again; leaving drops it."
        else
          put "$draft" "$rel"; settled "$rel"; success "$rel — your merge is in"; return 0
        fi ;;
      *) warn "o, t, e, d, l or q" ;;
    esac
  done
}

# Markers a "keep merged" answer left, a template change: next.sh knows those.
left_to_do() {
  local n; n=$(bash "$SCRIPT_DIR/shared/lifecycle/tools/next.sh" --count 2>/dev/null) || n=0
  if [ "${n:-0}" -gt 0 ] 2>/dev/null; then info "Still left to set up: $n — see: $SUBMODULE_DIR/kit.sh next"; fi
}

if [ -n "$ONLY" ]; then
  ONLY="${ONLY#./}"; ONLY="${ONLY%/}"; ONLY="${ONLY%.newkit}"
  ONLY="${ONLY#"$ARTEFACTS_NAME/.conflicts/"}"
  _known=false
  for _rel in ${WAITING[@]+"${WAITING[@]}"}; do [ "$_rel" != "$ONLY" ] || _known=true; done
  $_known || { err "nothing waits for $ONLY (see --list)"; exit 2; }
  case "$MODE" in
    diff)   show_diffs "$ONLY" ;;
    ours)   take_ours "$ONLY" || exit 1 ;;
    theirs) take_theirs "$ONLY" ;;
  esac
  exit 0
fi

if [ ${#WAITING[@]} -eq 0 ]; then
  success "No update conflicts wait."
  left_to_do
  exit 0
fi

if [ "$MODE" = list ]; then
  header "Kit updates waiting for a decision: ${#WAITING[@]}"
  for _rel in "${WAITING[@]}"; do printf '  %s\n' "$_rel"; done
  _me="$SUBMODULE_DIR/shared/lifecycle/tools/update.sh --resolve"
  printf '\n  See both sides:   %s --diff PATH\n' "$_me"
  printf '  Keep your copy:   %s --ours PATH\n' "$_me"
  printf "  Take the kit's:   %s --theirs PATH\n" "$_me"
  exit 0
fi

_n=0
for _rel in "${WAITING[@]}"; do
  _n=$((_n + 1)); _rc=0
  ask_one "$_rel" "$_n" || _rc=$?
  [ "$_rc" -ne 2 ] || break
done
_left=0
for _rel in "${WAITING[@]}"; do newkit_of "$_rel"; [ ! -e "$REPLY" ] || _left=$((_left + 1)); done
if [ "$_left" -gt 0 ]; then info "$_left still waiting."; exit 1; fi
success "All settled."
left_to_do
