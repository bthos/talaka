#!/usr/bin/env bash
# Shared helpers for talaka shell scripts.
# Lives at shared/lifecycle/tools/lib.sh. Source from co-located siblings
# (init.sh / update.sh / teardown.sh):
#     source "$(cd "$(dirname "$0")" && pwd)/lib.sh"
# Source from another component's tools dir (e.g. memory/tools, statusline/tools):
#     source "$(cd "$(dirname "$0")/../../shared/lifecycle/tools" && pwd)/lib.sh"
# Source from another shared category (e.g. shared/learning/tools):
#     source "$(cd "$(dirname "$0")/../../lifecycle/tools" && pwd)/lib.sh"
# Source from autoresearch/tools/<script>.sh:
#     source "$(cd "$(dirname "$0")/../.." && pwd)/shared/lifecycle/tools/lib.sh"
# shellcheck shell=bash

# ---------------------------------------------------------------------------
# Colors & output
# ---------------------------------------------------------------------------
if [ -t 1 ]; then
  BOLD=$'\033[1m'
  DIM=$'\033[2m'
  CYAN=$'\033[36m'
  GREEN=$'\033[32m'
  YELLOW=$'\033[33m'
  RED=$'\033[31m'
  RESET=$'\033[0m'
else
  BOLD='' DIM='' CYAN='' GREEN='' YELLOW='' RED='' RESET=''
fi

info()    { printf "  ${DIM}○ %s${RESET}\n" "$*"; }
success() { printf "  ${GREEN}✓${RESET} %s\n" "$*"; }
skip()    { printf "  ${YELLOW}→${RESET} ${DIM}%s${RESET}\n" "$*"; }
warn()    { printf "  ${YELLOW}⚠${RESET} %s\n" "$*"; }
err()     { printf "  ${RED}✗${RESET} %s\n" "$*"; }
header()  { printf "\n${BOLD}${CYAN}  %s${RESET}\n" "$*"; }
removed() { printf "  ${RED}✗${RESET} %s\n" "$*"; }

# Centred banner box for top-level scripts. Width of the inside is 29 chars.
kit_banner() {
  local title="$1"
  local pad_total=$(( 29 - ${#title} ))
  [ $pad_total -lt 0 ] && pad_total=0
  local left=$(( pad_total / 2 ))
  local right=$(( pad_total - left ))
  local ls="" rs="" i
  for ((i=0; i<left;  i++)); do ls+=" "; done
  for ((i=0; i<right; i++)); do rs+=" "; done
  printf "\n${BOLD}${CYAN}  ╭─────────────────────────────╮${RESET}\n"
  printf   "${BOLD}${CYAN}  │%s%s%s│${RESET}\n" "$ls" "$title" "$rs"
  printf   "${BOLD}${CYAN}  ╰─────────────────────────────╯${RESET}\n"
}

# ---------------------------------------------------------------------------
# Brand identity — single source of truth. To rebrand the kit, change these two
# (KIT_BRAND = display name, KIT_SLUG = lowercase token for markers/filenames);
# every marker, config filename, and managed-block header below derives from them.
# ---------------------------------------------------------------------------
KIT_BRAND="${KIT_BRAND:-Talaka}"
KIT_SLUG="${KIT_SLUG:-talaka}"

# ---------------------------------------------------------------------------
# Kit paths & marker (kit directory = directory containing this file)
# ---------------------------------------------------------------------------
TALAKA_MARKER="<!-- ${KIT_SLUG} managed -->"

TALAKA_BLOCK_BEGIN="<!-- ${KIT_SLUG}:start -->"
TALAKA_BLOCK_END="<!-- ${KIT_SLUG}:end -->"
TALAKA_GITIGNORE_BEGIN="# >>> ${KIT_SLUG} (managed) >>>"
TALAKA_GITIGNORE_END="# <<< ${KIT_SLUG} (managed) <<<"
PROJECT_PATCH_BEGIN='<!-- project-patch:start -->'
PROJECT_PATCH_END='<!-- project-patch:end -->'

# Every kit tool sources this file, so its own startup cost is paid on every
# call: on Git Bash a fork can cost up to a second (issue #8). Resolve paths with
# builtins — `cd` in this shell and back, parameter expansion — not `$(cd … &&
# pwd)`, `dirname` or `basename`, which fork.
#
# _kit_abs_dir DIR → sets $_KIT_ABS to what `cd DIR && pwd` would print (empty,
# and returns 1, if DIR is not reachable). The caller's cwd and OLDPWD are kept.
_kit_abs_dir() {
  local here="$PWD" oldpwd="${OLDPWD:-}"
  _KIT_ABS=""
  CDPATH='' builtin cd -- "$1" 2>/dev/null || return 1
  _KIT_ABS="$PWD"
  builtin cd -- "$here" 2>/dev/null || true
  OLDPWD="$oldpwd"
}

case "${BASH_SOURCE[0]}" in
  */*) _kit_abs_dir "${BASH_SOURCE[0]%/*}" ;;
  *)   _kit_abs_dir . ;;
esac
_LIB_SELFDIR="$_KIT_ABS"
# lib.sh lives at <kit>/shared/lifecycle/tools/lib.sh — kit root is three levels up.
_kit_abs_dir "$_LIB_SELFDIR/../../.."; SCRIPT_DIR="$_KIT_ABS"
_kit_abs_dir "$SCRIPT_DIR/..";         PROJECT_ROOT="$_KIT_ABS"
SUBMODULE_DIR="${SCRIPT_DIR##*/}"
# Some Windows builds of bash report $PWD as D:\Repo\app\talaka: no "/" to cut at,
# and the whole absolute path would pass for the kit's folder name (issue #137).
SUBMODULE_DIR="${SUBMODULE_DIR##*\\}"

# ---------------------------------------------------------------------------
# Artefacts directory — where all per-developer kit state lives (default .tlk).
#
# Resolution order and persistence: see artefacts-dir.sh.
# ---------------------------------------------------------------------------
KIT_ARTEFACTS_DEFAULT=".tlk"

# shellcheck source=artefacts-dir.sh
source "$_LIB_SELFDIR/artefacts-dir.sh"
# shellcheck source=features.sh
source "$_LIB_SELFDIR/features.sh"

# kit_artefacts_name_ok NAME → 0 when NAME is usable: a relative path inside the
# project, not the kit, not .claude/, no "..", plain characters only.
kit_artefacts_name_ok() {
  local n="$1"
  [ -n "$n" ] || return 1
  [[ "$n" =~ ^[A-Za-z0-9._][A-Za-z0-9._/-]*$ ]] || return 1
  case "/$n/" in
    */../*|*/./*|//*) return 1 ;;
  esac
  case "$n" in
    .|.git|.git/*|.claude|.claude/*|"$SUBMODULE_DIR"|"$SUBMODULE_DIR"/*) return 1 ;;
  esac
  return 0
}

kit_resolve_artefacts_dir "$PROJECT_ROOT"
ARTEFACTS_NAME="${ARTEFACTS_DIR:-$KIT_ARTEFACTS_DEFAULT}"
ARTEFACTS_NAME="${ARTEFACTS_NAME%/}"

kit_join_artefacts "$PROJECT_ROOT" "$ARTEFACTS_NAME"; ARTEFACTS=$REPLY
KIT_CFG="$ARTEFACTS/.${KIT_SLUG}.cfg"
KIT_FILES_MANIFEST="$ARTEFACTS/.${KIT_SLUG}.files"
# Merge-base snapshots (the last kit version each managed file was installed from —
# the common ancestor for the 3-way merge on update) and a drop-zone for the
# incoming kit copy when a merge conflict is left unresolved. Both live under the
# gitignored artefacts dir; the base store is the ONLY reliable ancestor because
# the installed .claude/agents|skills copies are themselves gitignored (no git
# history to recover). Written exclusively by the installer, only from kit source.
KIT_BASE_DIR="$ARTEFACTS/.base"
KIT_CONFLICTS_DIR="$ARTEFACTS/.conflicts"

# Claude Code settings the kit writes (statusLine, outputStyle, the TALAKA_* env,
# the opt-in memory hook) are personal, so they go in settings.local.json —
# Claude Code's per-developer file, which takes precedence over the team's
# settings.json. settings.json is only read: a value the team set there is
# respected, and entries an older kit wrote there are moved out on install.
KIT_SETTINGS_REL=".claude/settings.local.json"
KIT_SETTINGS_FILE="$PROJECT_ROOT/$KIT_SETTINGS_REL"
KIT_SETTINGS_SHARED_REL=".claude/settings.json"
KIT_SETTINGS_SHARED="$PROJECT_ROOT/$KIT_SETTINGS_SHARED_REL"

# ---------------------------------------------------------------------------
# Migrations: one-time changes to a project's $ARTEFACTS_NAME/ layout that ship
# with a kit version. init.sh, update.sh and teardown.sh (except --dry-run) each
# run them first thing, before reading any kit state, in name order:
#
#   shared/lifecycle/migrations/NNN-<slug>.sh
#
# Each file runs in its own bash process with `set -e`, this library sourced
# first (ARTEFACTS, ARTEFACTS_NAME, PROJECT_ROOT, info, warn, …). A separate
# process, not a subshell: bash ignores `set -e` inside anything whose status
# is being tested, so `if ( set -e; . file )` would run past a failing command.
# A migration must be safe on any tree — a fresh install, a half-migrated one,
# one already in the new shape — because it also runs on projects that never
# had the old layout.
# Applied ids are appended to $ARTEFACTS_NAME/.migrations ("id<TAB>date") and
# never run again. A migration that fails is not recorded and stops the run,
# so a later one never sees a half-migrated tree; the next run retries it.
# ---------------------------------------------------------------------------
KIT_MIGRATIONS_DIR="${KIT_MIGRATIONS_DIR:-$SCRIPT_DIR/shared/lifecycle/migrations}"
KIT_MIGRATIONS_LEDGER="$ARTEFACTS/.migrations"

kit_run_migrations() {
  local f id line applied=" " today
  [ -d "$KIT_MIGRATIONS_DIR" ] || return 0
  mkdir -p "$ARTEFACTS"
  if [ -f "$KIT_MIGRATIONS_LEDGER" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
      line="${line%$'\r'}"
      [ -n "$line" ] && applied+="${line%%$'\t'*} "
    done < "$KIT_MIGRATIONS_LEDGER"
  fi
  printf -v today '%(%Y-%m-%d)T' -1
  for f in "$KIT_MIGRATIONS_DIR"/[0-9][0-9][0-9]-*.sh; do
    [ -f "$f" ] || continue
    id="${f##*/}"; id="${id%.sh}"
    case "$applied" in *" $id "*) continue ;; esac
    # shellcheck disable=SC2016  # $1/$2 belong to the child shell
    if "$BASH" -c 'set -e; . "$1"; . "$2"' migration "$_LIB_SELFDIR/lib.sh" "$f"; then
      printf '%s\t%s\n' "$id" "$today" >> "$KIT_MIGRATIONS_LEDGER"
    else
      warn "migration $id failed — later migrations not run; the next init.sh or update.sh retries it"
      return 1
    fi
  done
  return 0
}

# ---------------------------------------------------------------------------
# Temp-file tracking with auto-cleanup
# ---------------------------------------------------------------------------
_KIT_TEMP_FILES=()

_kit_cleanup_temps() {
  local f
  for f in "${_KIT_TEMP_FILES[@]:-}"; do
    [ -n "$f" ] && [ -e "$f" ] && rm -rf -- "$f" 2>/dev/null || true
  done
  _KIT_TEMP_FILES=()
}

# Make a tracked temp file/dir. Auto-removed on script EXIT.
# Usage: tmp=$(kit_mktemp [label])  or  tmp=$(kit_mktemp -d [label])
kit_mktemp() {
  local as_dir=false
  if [ "${1:-}" = "-d" ]; then as_dir=true; shift; fi
  local label="${1:-tlk}"
  local base="${TMPDIR:-/tmp}"
  [ -d "$base" ] || base="."
  local t
  if $as_dir; then
    t=$(mktemp -d "$base/${label}.XXXXXX") || return 1
  else
    t=$(mktemp "$base/${label}.XXXXXX") || return 1
  fi
  _KIT_TEMP_FILES+=( "$t" )
  printf '%s' "$t"
}

# Only install our trap if the caller hasn't already set one.
if [ -z "$(trap -p EXIT 2>/dev/null)" ]; then
  trap _kit_cleanup_temps EXIT
fi

# ---------------------------------------------------------------------------
# SHA-256 helpers
# ---------------------------------------------------------------------------
_KIT_SHA_CMD=""
_kit_resolve_sha_cmd() {
  [ -n "$_KIT_SHA_CMD" ] && return 0
  if command -v sha256sum &>/dev/null; then
    _KIT_SHA_CMD="sha256sum"
  elif command -v shasum &>/dev/null; then
    _KIT_SHA_CMD="shasum -a 256"
  else
    err "Neither sha256sum nor shasum found — install coreutils."
    return 1
  fi
}

# Resolve once, here, in the sourcing shell. Callers run these helpers inside
# $(…), so a lazy resolve would be thrown away with each subshell and re-run on
# every call. Failure is left for the first hash call to report.
_kit_resolve_sha_cmd 2>/dev/null || true

# Process spawns are the cost that matters: on Git Bash a fork is tens to
# hundreds of ms, and an install hashes hundreds of files. So each helper runs
# the hash command once and trims its output with parameter expansion, not awk.
kit_sha256_file() {
  local f="$1" out
  if [ ! -f "$f" ] || [ -L "$f" ]; then
    printf ''
    return 1
  fi
  _kit_resolve_sha_cmd || return 1
  out=$($_KIT_SHA_CMD "$f") || return 1
  printf '%s\n' "${out%% *}"
}

kit_sha256_stream_aggregate() {
  _kit_resolve_sha_cmd || return 1
  local out
  out=$($_KIT_SHA_CMD) || return 1
  printf '%s\n' "${out%% *}"
}

# Hash of the sorted list of per-file hashes. One hash command covers every file
# in the tree (its output order follows its argument order, which is the sorted
# path list); an empty tree hashes the empty list.
kit_sha256_tree() {
  local dir="$1"
  if [ ! -d "$dir" ] || [ -L "$dir" ]; then
    printf ''
    return 1
  fi
  _kit_resolve_sha_cmd || return 1
  (
    cd "$dir" || exit 1
    local -a files=()
    mapfile -t files < <(find . -type f | LC_ALL=C sort)
    [ "${#files[@]}" -gt 0 ] || exit 0
    local out line
    out=$($_KIT_SHA_CMD "${files[@]}") || exit 1
    # An escaped name (a backslash in it) puts a "\" before its hash; keep it,
    # as every recorded hash was made that way.
    while IFS= read -r line; do printf '%s\n' "${line%% *}"; done <<< "$out"
  ) | kit_sha256_stream_aggregate
}

kit_sha256_string() {
  _kit_resolve_sha_cmd || return 1
  local out
  out=$(printf '%s' "$1" | $_KIT_SHA_CMD) || return 1
  printf '%s\n' "${out%% *}"
}

# ---------------------------------------------------------------------------
# Git-tracked predicate (used to skip rehashing untouched, tracked files)
# ---------------------------------------------------------------------------
# True if $rel (project-relative) is tracked AND has no working-tree/index diff.
kit_is_git_clean() {
  local rel="$1"
  command -v git &>/dev/null || return 1
  ( cd "$PROJECT_ROOT" 2>/dev/null \
    && git rev-parse --is-inside-work-tree >/dev/null 2>&1 \
    && git ls-files --error-unmatch -- "$rel" >/dev/null 2>&1 \
    && git diff --quiet -- "$rel" 2>/dev/null \
    && git diff --cached --quiet -- "$rel" 2>/dev/null )
}

# ---------------------------------------------------------------------------
# Merge-base snapshot store (.tlk/.base) + 3-way merge on update
#
# The installed agent/skill copies are gitignored, so git holds no ancestor for
# them. We snapshot the kit source we install as the merge base; on the next
# update we 3-way merge  local ⨝ base ⨝ newkit  to carry local edits (Veles
# ratchets, apply-patches, hand edits) forward across kit refreshes.
#
# All comparisons strip CR first: kit source may check out CRLF under
# autocrlf=true while LLM-written proposals are LF, and a CRLF-vs-LF pair would
# otherwise register as an all-lines diff / spurious conflict.
# ---------------------------------------------------------------------------
kit_base_path()  { printf '%s/%s' "$KIT_BASE_DIR" "$1"; }
kit_base_has()   { [ -e "$KIT_BASE_DIR/$1" ]; }

# Snapshot a kit SOURCE file/dir as the merge base for <rel>. Installer-only.
kit_base_write() {
  local rel="$1" src="$2" dest
  [ "${DRY_RUN:-false}" = "true" ] && return 0
  dest="$KIT_BASE_DIR/$rel"
  # Builtin tests before each spawn: a fresh install has no parent and no
  # previous snapshot, so it pays for the copy alone.
  [ -d "${dest%/*}" ] || mkdir -p "${dest%/*}" 2>/dev/null || true
  if [ -e "$dest" ] || [ -L "$dest" ]; then rm -rf "$dest" 2>/dev/null || true; fi
  if [ -d "$src" ]; then cp -R "$src" "$dest"; else cp "$src" "$dest"; fi || return 1
  # The copy now stands on this version, so a kit version parked by an earlier
  # conflict is settled, or older than the base. Last: it may be $src.
  if [ -e "$KIT_CONFLICTS_DIR/$rel.newkit" ]; then
    rm -rf "${KIT_CONFLICTS_DIR:?}/${rel:?}.newkit"
  fi
}

# kit_copy_current SRC TARGET REL → 0 when both the installed copy and its merge
# base already equal the kit source byte for byte, so there is nothing to write.
# Two processes where hashing the copy and rewriting its base took about ten:
# most of an update is this case, and on Git Bash each fork is slow and may fail
# outright (#141).
kit_copy_current() {
  diff -rq "$1" "$2" >/dev/null 2>&1 && diff -rq "$1" "$KIT_BASE_DIR/$3" >/dev/null 2>&1
}

# kit_replace_tree SRC TARGET — put a copy of the SRC directory at TARGET. The
# copy is finished beside the merge bases first and then renamed into place: an
# update killed halfway through a plain rm + cp leaves a skill with files
# missing, which the next merge reads as files the user deleted.
kit_replace_tree() {
  local src="$1" target="$2" stage="$KIT_BASE_DIR/.staging"
  rm -rf "$stage"; mkdir -p "$KIT_BASE_DIR"
  cp -R "$src" "$stage" || return 1
  if [ -e "$target" ] || [ -L "$target" ]; then rm -rf "$target"; fi
  # Windows refuses to rename a folder something holds open: copy then.
  mv "$stage" "$target" 2>/dev/null || { cp -R "$src" "$target" && rm -rf "$stage"; }
}

# Copy a file with all CR bytes stripped into a tracked temp; echo the temp path.
kit_strip_cr() {
  local src="$1" t
  t=$(kit_mktemp "tlk-nocr") || return 1
  if [ -f "$src" ]; then tr -d '\r' < "$src" > "$t" 2>/dev/null || cp "$src" "$t"; fi
  printf '%s' "$t"
}

# 3-way merge one file.  Args: local base newkit outfile
# Returns 0 = clean (outfile is the merge), 1 = conflicts (outfile has <<< markers),
# 2 = unavailable/error (outfile untouched — caller should fall back).
kit_three_way_merge() {
  local lcl="$1" base="$2" new="$3" out="$4"
  command -v git &>/dev/null || return 2
  local l b n rc
  l=$(kit_strip_cr "$lcl") || return 2
  b=$(kit_strip_cr "$base") || return 2
  n=$(kit_strip_cr "$new") || return 2
  # merge-file rewrites its first arg; -p prints to stdout instead. current=local,
  # ancestor=base, other=newkit → "local edits kept, kit changes applied".
  git merge-file -p --diff3 -L "your copy" -L "kit, before" -L "kit, now" "$l" "$b" "$n" > "$out" 2>/dev/null
  rc=$?
  [ "$rc" -eq 0 ] && return 0
  [ "$rc" -ge 1 ] && [ "$rc" -lt 128 ] && return 1   # conflict count
  return 2                                            # 255/-1 → error
}

# 3-way merge a directory tree, file by file, across the union of paths in the
# three trees. Args: local_dir base_dir new_dir out_dir
# Returns 0 clean / 1 any conflict / 2 error. out_dir is (re)built from scratch.
kit_three_way_merge_tree() {
  local ldir="$1" bdir="$2" ndir="$3" out="$4"
  command -v git &>/dev/null || return 2
  rm -rf "$out"; mkdir -p "$out"
  local union; union=$(kit_mktemp "tlk-union") || return 2
  # A listing that failed must not pass for an empty folder: its files would be
  # merged as deleted (#141).
  local d
  for d in "$ldir" "$bdir" "$ndir"; do
    [ -d "$d" ] || continue
    ( cd "$d" && find . -type f ) >> "$union" || return 2
  done
  LC_ALL=C sort -u "$union" -o "$union" || return 2

  local conflicts=0 f lf bf nf has_l has_b has_n rc of
  while IFS= read -r f; do
    f="${f#./}"
    [ -z "$f" ] && continue
    lf="$ldir/$f"; bf="$bdir/$f"; nf="$ndir/$f"
    has_l=0; has_b=0; has_n=0
    [ -f "$lf" ] && has_l=1; [ -f "$bf" ] && has_b=1; [ -f "$nf" ] && has_n=1
    of="$out/$f"
    [ -d "${of%/*}" ] || mkdir -p "${of%/*}" || return 2
    if [ $has_l -eq 1 ] && [ $has_b -eq 1 ] && [ $has_n -eq 1 ]; then
      # Only one side changed (most files): a copy, not a merge of ten processes.
      if cmp -s "$bf" "$nf"; then cp "$lf" "$of" || return 2
      elif cmp -s "$lf" "$bf"; then cp "$nf" "$of" || return 2
      else
        kit_three_way_merge "$lf" "$bf" "$nf" "$of"; rc=$?
        [ $rc -eq 0 ] || conflicts=$((conflicts+1))
        # Could not merge (binary, or git failed): local stays and it counts as a
        # conflict, so the kit's change is parked instead of lost.
        if [ $rc -ge 2 ]; then cp "$lf" "$of" || return 2; fi
      fi
    elif [ $has_n -eq 1 ] && [ $has_l -eq 1 ] && [ $has_b -eq 0 ]; then
      if cmp -s "$lf" "$nf"; then cp "$nf" "$of" || return 2
      else
        kit_three_way_merge "$lf" /dev/null "$nf" "$of"; rc=$?
        [ $rc -eq 0 ] || conflicts=$((conflicts+1))
        if [ $rc -ge 2 ]; then cp "$lf" "$of" || return 2; fi
      fi
    elif [ $has_n -eq 1 ] && [ $has_l -eq 0 ]; then
      # kit has it, local doesn't: local deleted an unchanged file → keep deleted;
      # otherwise (kit added, or kit changed a file local removed) → take kit.
      if [ $has_b -eq 1 ] && cmp -s "$bf" "$nf"; then :; else cp "$nf" "$of" || return 2; fi
    elif [ $has_n -eq 0 ] && [ $has_l -eq 1 ]; then
      # kit lacks it: kit deleted an unchanged file → drop; else keep local.
      if [ $has_b -eq 1 ] && cmp -s "$bf" "$lf"; then :; else cp "$lf" "$of" || return 2; fi
    fi
  done < "$union"

  [ "$conflicts" -gt 0 ] && return 1 || return 0
}

# ---------------------------------------------------------------------------
# Readable diff / conflict rendering
# ---------------------------------------------------------------------------
# Colored, word-level, CR-normalized diff between two files (falls back to plain
# `diff -u` when git is absent). Prints a "+adds / -dels" summary header so a
# one-line change reads as one line rather than a whole-file churn.
kit_render_diff() {
  local a="$1" b="$2" na nb
  na=$(kit_strip_cr "$a" 2>/dev/null) || na="$a"
  nb=$(kit_strip_cr "$b" 2>/dev/null) || nb="$b"
  if command -v git &>/dev/null; then
    local stat adds dels coloropt="--color=never"
    [ -t 1 ] && coloropt="--color=always"
    stat=$(git diff --no-index --numstat -- "$na" "$nb" 2>/dev/null | head -n1)
    adds=$(printf '%s' "$stat" | awk '{print $1}'); dels=$(printf '%s' "$stat" | awk '{print $2}')
    printf "  ${DIM}~ %s  +%s / -%s${RESET}\n" "$(basename "$a")" "${adds:-0}" "${dels:-0}"
    git diff --no-index "$coloropt" --word-diff=color -- "$na" "$nb" 2>/dev/null
    local rc=$?
    [ "$rc" -le 1 ] && return 0   # 0 identical, 1 differ — both fine
  fi
  diff -u "$na" "$nb" 2>/dev/null || true
}

# Print just the conflicted regions of a merged-with-markers file.
kit_render_conflict() {
  local merged="$1"
  awk '
    /^<<<<<<< / { inc=1 }
    inc         { print }
    /^>>>>>>> / { inc=0; print "  ·····" }
  ' "$merged"
}

# ---------------------------------------------------------------------------
# .tlk/.talaka.cfg — flat KEY=VALUE store
# ---------------------------------------------------------------------------
kit_cfg_get() {
  local key="$1"
  [ -f "$KIT_CFG" ] || return 1
  awk -F= -v k="$key" 'BEGIN{found=0} $1 == k { sub(/^[^=]+=/, ""); print; found=1; exit } END{ exit !found }' "$KIT_CFG"
}

# Write multiple key=value pairs in one rewrite. Args: key1 val1 key2 val2 ...
kit_cfg_set_many() {
  mkdir -p "$(dirname "$KIT_CFG")"
  touch "$KIT_CFG"
  local -a keys=() vals=()
  while [ $# -ge 2 ]; do
    keys+=( "$1" ); vals+=( "$2" ); shift 2
  done
  local pat="" k
  for k in "${keys[@]}"; do pat+="|^${k}="; done
  pat="${pat#|}"
  local tmp
  tmp=$(kit_mktemp "tlk-cfg") || return 1
  if [ -n "$pat" ]; then
    awk -v pat="$pat" '$0 !~ pat' "$KIT_CFG" > "$tmp" || true
  else
    cat "$KIT_CFG" > "$tmp"
  fi
  local i
  for i in "${!keys[@]}"; do
    printf '%s=%s\n' "${keys[$i]}" "${vals[$i]}" >> "$tmp"
  done
  mv "$tmp" "$KIT_CFG"
}

# ---------------------------------------------------------------------------
# Install manifest (.tlk/.talaka.files: relpath<TAB>hash)
#
# Two modes:
#   * Direct (default): each set/remove rewrites the file. Fine for one-shot ops.
#   * Transactional: wrap a batch in manifest_begin / manifest_commit. Edits go
#     to an in-memory map; one atomic write happens at commit. Init.sh uses this.
# ---------------------------------------------------------------------------
declare -A _KIT_MANIFEST_BUF=()
_KIT_MANIFEST_DIRTY=false
_KIT_MANIFEST_LOADED=false

manifest_ensure_file() {
  mkdir -p "$(dirname "$KIT_FILES_MANIFEST")" 2>/dev/null || true
  touch "$KIT_FILES_MANIFEST"
}

manifest_begin() {
  _KIT_MANIFEST_BUF=()
  _KIT_MANIFEST_DIRTY=false
  _KIT_MANIFEST_LOADED=true
  manifest_ensure_file
  local path hash
  while IFS=$'\t' read -r path hash; do
    [ -z "$path" ] && continue
    _KIT_MANIFEST_BUF["$path"]="$hash"
  done < "$KIT_FILES_MANIFEST"
}

manifest_commit() {
  $_KIT_MANIFEST_LOADED || return 0
  if $_KIT_MANIFEST_DIRTY; then
    manifest_ensure_file
    local tmp k
    tmp=$(kit_mktemp "tlk-manifest") || return 1
    for k in "${!_KIT_MANIFEST_BUF[@]}"; do
      printf '%s\t%s\n' "$k" "${_KIT_MANIFEST_BUF[$k]}" >> "$tmp"
    done
    LC_ALL=C sort "$tmp" -o "$tmp"
    mv "$tmp" "$KIT_FILES_MANIFEST"
  fi
  _KIT_MANIFEST_BUF=()
  _KIT_MANIFEST_DIRTY=false
  _KIT_MANIFEST_LOADED=false
}

# Abort a transaction without writing. Useful in error paths.
manifest_abort() {
  _KIT_MANIFEST_BUF=()
  _KIT_MANIFEST_DIRTY=false
  _KIT_MANIFEST_LOADED=false
}

manifest_remove_entry() {
  local rel="$1"
  if $_KIT_MANIFEST_LOADED; then
    if [ -n "${_KIT_MANIFEST_BUF[$rel]+x}" ]; then
      unset "_KIT_MANIFEST_BUF[$rel]"
      _KIT_MANIFEST_DIRTY=true
    fi
    return 0
  fi
  manifest_ensure_file
  local tmp
  tmp=$(kit_mktemp "tlk-manifest") || return 1
  awk -F'\t' -v p="$rel" 'BEGIN{FS=OFS="\t"} $1 != p || NF < 2 {print}' "$KIT_FILES_MANIFEST" >"$tmp"
  mv "$tmp" "$KIT_FILES_MANIFEST"
}

manifest_set_hash() {
  local rel="$1" hash="$2"
  if $_KIT_MANIFEST_LOADED; then
    _KIT_MANIFEST_BUF["$rel"]="$hash"
    _KIT_MANIFEST_DIRTY=true
    return 0
  fi
  manifest_remove_entry "$rel"
  manifest_ensure_file
  printf '%s\t%s\n' "$rel" "$hash" >>"$KIT_FILES_MANIFEST"
}

manifest_get_hash() {
  local rel="$1"
  if $_KIT_MANIFEST_LOADED; then
    printf '%s' "${_KIT_MANIFEST_BUF[$rel]:-}"
    return 0
  fi
  [ -f "$KIT_FILES_MANIFEST" ] || return 1
  awk -F'\t' -v p="$rel" '$1 == p {print $2}' "$KIT_FILES_MANIFEST" | tail -n1
}

# Legacy kit symlink: relative link targets ../../$SUBMODULE_DIR/...
kit_symlink_points_into_kit() {
  local link="$1"
  [ -L "$link" ] || return 1
  local rl
  rl=$(readlink "$link")
  case "$rl" in
    ../../"$SUBMODULE_DIR"/*|../"$SUBMODULE_DIR"/*|*"${SUBMODULE_DIR}/"agents/*|*"${SUBMODULE_DIR}/"skills/*) return 0 ;;
    *) return 1 ;;
  esac
}

# ---------------------------------------------------------------------------
# Managed blocks (CLAUDE.md / AGENTS.md / .gitignore)
#
# Single strip implementation parameterised by begin/end markers; thin wrappers
# preserve the prior API (talaka_block_*, talaka_gitignore_*).
# ---------------------------------------------------------------------------

_kit_block_present() {
  local file="$1" begin="$2"
  [ -f "$file" ] || return 1
  grep -qF "$begin" "$file" 2>/dev/null
}

# _kit_put_trimmed TMP FILE — FILE becomes TMP without its trailing blank lines.
_kit_put_trimmed() {
  local trimmed
  trimmed=$(kit_mktemp "tlk-trim") || return 2
  awk '
    { lines[NR]=$0 }
    END {
      n=NR
      while (n > 0 && lines[n] ~ /^[[:space:]]*$/) n--
      for (i=1; i<=n; i++) print lines[i]
    }
  ' "$1" > "$trimmed" || return 2
  mv "$trimmed" "$2" || return 2
}

# Strip a managed block bounded by begin/end markers (idempotent).
# Returns 0 if a block was removed, 1 if no block was present, 2 on error.
_kit_strip_block() {
  local file="$1" begin="$2" end="$3"
  [ -f "$file" ] || return 1
  _kit_block_present "$file" "$begin" || return 1

  local tmp
  tmp=$(kit_mktemp "tlk-strip") || return 2

  awk -v b="$begin" -v e="$end" '
    BEGIN { skip=0 }
    {
      if (skip == 0 && index($0, b) > 0) { skip=1; next }
      if (skip == 1) {
        if (index($0, e) > 0) { skip=2; next }
        next
      }
      if (skip == 2) { skip=3; if ($0 == "") next }
      print
    }
  ' "$file" > "$tmp" || return 2

  _kit_put_trimmed "$tmp" "$file"
}

# Print the first managed block bounded by begin/end markers, markers included.
# Returns 1 if the file has no block.
_kit_block_extract() {
  local file="$1" begin="$2" end="$3"
  _kit_block_present "$file" "$begin" || return 1
  awk -v b="$begin" -v e="$end" '
    !inb && !done && index($0, b) > 0 { inb=1 }
    inb { print; if (index($0, e) > 0) { inb=0; done=1 } }
  ' "$file"
}

# Replace the managed block with the contents of new_file where it stands, so
# user content above and below keeps its place; later duplicate blocks are
# dropped. Returns 1 if no block is present, 2 if the markers are unbalanced
# (file left untouched).
_kit_block_replace() {
  local file="$1" begin="$2" end="$3" new="$4" tmp
  _kit_block_present "$file" "$begin" || return 1
  tmp=$(kit_mktemp "tlk-replace") || return 2
  # The new-block path goes through ENVIRON: awk -v would eat backslashes.
  TLK_NEW_BLOCK="$new" awk -v b="$begin" -v e="$end" '
    !skip && index($0, b) > 0 {
      if (!done) { nf = ENVIRON["TLK_NEW_BLOCK"]; while ((getline l < nf) > 0) print l; close(nf); done=1 }
      skip=1
    }
    skip { if (index($0, e) > 0) skip=0; next }
    { print }
    END { if (skip) exit 2 }
  ' "$file" > "$tmp" || { rm -f "$tmp"; return 2; }
  mv "$tmp" "$file"
}

# Render the include block. Arg: pipeline_rel (relative path).
talaka_block_render() {
  local pipeline_rel="$1" relocated=""
  # Agent, skill and pipeline prompts are written against the default location.
  # A relocated install says so here, in the one file every session reads.
  if [ "$ARTEFACTS_NAME" != "$KIT_ARTEFACTS_DEFAULT" ]; then
    relocated="> **Artefacts directory: \`$ARTEFACTS_NAME/\`.** Agent, skill and pipeline docs say \`$KIT_ARTEFACTS_DEFAULT/\` —
> in this project every \`$KIT_ARTEFACTS_DEFAULT/…\` path means \`$ARTEFACTS_NAME/…\`. Kit scripts already follow
> \`ARTEFACTS_DIR\` (set in \`.claude/settings.local.json\` → \`env\`); never create a \`$KIT_ARTEFACTS_DEFAULT/\` tree.
"
  fi
  cat <<EOF
$TALAKA_BLOCK_BEGIN
<!--
  This block is managed by talaka.
  Do not edit between the start/end markers — re-run \`talaka/shared/lifecycle/tools/init.sh\` to refresh it,
  or \`talaka/shared/lifecycle/tools/teardown.sh\` to remove it. Everything outside the markers is yours.
-->

> **$KIT_BRAND pipeline** — read [\`$pipeline_rel\`]($pipeline_rel) before any task.
> It defines the agent roles, the coordinator protocol, and the quality gates used in this project.
> **You are the coordinator.** Agents and skills never invoke each other: each does its task,
> appends a return entry to the feature's \`handoff-log.md\`, and returns to you. You read that
> log and decide who runs next. Their \`Recommend:\` line is an input, not a jump.
> Project-specific config: [\`$ARTEFACTS_NAME/PROJECT.md\`]($ARTEFACTS_NAME/PROJECT.md).
> **Kit setup left unfinished?** When the statusline shows \`setup:\`, or a kit command says the setup is not
> finished, run \`$SUBMODULE_DIR/kit.sh next\` and do what its \`[AGENT ACTION REQUIRED]\` prompt lists before other work.
> Kit commands: \`$SUBMODULE_DIR/kit.sh <action>\` (\`--help\` lists them). To sync \`$ARTEFACTS_NAME/\` between the
> user's devices: \`$SUBMODULE_DIR/kit.sh sync status\`, then \`… sync enable --mode=personal|project …\` (see \`sync --help\`).
${relocated}
@$pipeline_rel
$TALAKA_BLOCK_END
EOF
}

talaka_block_present() { _kit_block_present "$1" "$TALAKA_BLOCK_BEGIN"; }
talaka_block_strip()   { _kit_strip_block  "$1" "$TALAKA_BLOCK_BEGIN" "$TALAKA_BLOCK_END"; }
talaka_block_extract() { _kit_block_extract "$1" "$TALAKA_BLOCK_BEGIN" "$TALAKA_BLOCK_END"; }
talaka_block_replace() { _kit_block_replace "$1" "$TALAKA_BLOCK_BEGIN" "$TALAKA_BLOCK_END" "$2"; }

talaka_block_write_stub() {
  local file="$1" pipeline_rel="$2"
  mkdir -p "$(dirname "$file")"
  {
    printf '# %s\n\n' "$(basename "$file" .md)"
    printf 'This file is read by your IDE on every prompt. Add project-specific guidance below the managed block.\n\n'
    talaka_block_render "$pipeline_rel"
    printf '\n'
  } > "$file"
}

talaka_block_append() {
  local file="$1" pipeline_rel="$2"
  if [ -s "$file" ]; then
    local last_byte
    last_byte=$(tail -c1 "$file" 2>/dev/null || true)
    if [ "$last_byte" != $'\n' ]; then
      printf '\n' >> "$file"
    fi
    printf '\n' >> "$file"
  fi
  talaka_block_render "$pipeline_rel" >> "$file"
}

# ---------------------------------------------------------------------------
# Managed .gitignore blocks — one per directory the kit writes into
#
# talaka is a per-developer tool, not a team-sync mechanism: it installs into
# the working tree but commits nothing of its own. So instead of editing the
# project's root .gitignore (a tracked, team-owned file), each directory the
# kit writes into gets its own .gitignore:
#
#   <artefacts>/.gitignore  `*` — the whole dir is personal state (and the
#                           pattern covers the .gitignore itself)
#   .claude/.gitignore      the kit-installed agent, skill and goal-loop
#                           copies, enumerated by name so a team's own .claude/
#                           content stays tracked, and settings.local.json
#
# Git honours a .gitignore whether or not it is tracked, so a file the kit
# creates also ignores itself (`/.gitignore`) and never shows up in `git
# status`. When the team already has a .claude/.gitignore, the block is added
# to it without that line — the file is theirs.
# ---------------------------------------------------------------------------
TALAKA_GITIGNORE_SELF="/.gitignore"

# kit_sync_local_only — the .gitignore lines of a synced artefacts dir: what is
# about THIS checkout and must not travel to another device. The install
# bookkeeping describes this machine's .claude/ copies and kit version (another
# device's would corrupt its 3-way merges and migration ledger); PIPELINE.md is
# a copy of this kit version's template, rewritten by init; the rest is cache.
kit_sync_local_only() {
  cat <<'EOF'
# Synced between your devices (tlk sync). These stay on this one:
/.talaka.cfg
/.talaka.files
/.migrations
/.base/
/.conflicts/
/.sync/
/PIPELINE.md
/dashboard/
/scratch/
/usage.env
/kit-issues-remote.tsv
*.tmp
EOF
}

# talaka_gitignore_render SCOPE [SELF]
#   SCOPE  artefacts | claude
#   SELF   true → the kit owns the whole file: also ignore the .gitignore itself
talaka_gitignore_render() {
  local scope="$1" self="${2:-false}" lines="" f name
  case "$scope" in
    artefacts)
      if [ -d "$ARTEFACTS/.git" ]; then
        # Synced (shared/sync/tools/sync.sh): the project repo skips this dir
        # through .git/info/exclude, and this file is tracked by the dir's own
        # repo — it lists what stays on this device only.
        lines="$(kit_sync_local_only)"$'\n'
      else
        lines='# All of it: memory, features, PIPELINE.md, PROJECT.md, bookkeeping.'$'\n''*'$'\n'
      fi
      ;;
    claude)
      [ "$self" = true ] && lines+="$TALAKA_GITIGNORE_SELF"$'\n'
      for f in "$SCRIPT_DIR"/agents/*.md; do
        [ -e "$f" ] || continue
        name=${f##*/}
        lines+="/agents/$name"$'\n'
      done
      for f in "$SCRIPT_DIR"/skills/*/; do
        [ -d "$f" ] || continue
        name=${f%/}; name=${name##*/}
        lines+="/skills/$name/"$'\n'
      done
      [ -f "$SCRIPT_DIR/templates/loop.md.template" ] && lines+="/loop.md"$'\n'
      # Where the kit writes its Claude Code settings — personal by definition.
      lines+="/${KIT_SETTINGS_REL#.claude/}"$'\n'
      ;;
    *) return 2 ;;
  esac
  cat <<EOF
$TALAKA_GITIGNORE_BEGIN
# Managed by talaka — a per-developer tool that commits nothing of its own.
# Re-run \`talaka/shared/lifecycle/tools/init.sh\` to refresh, or
# \`talaka/shared/lifecycle/tools/teardown.sh\` to remove. Edits inside this
# block are overwritten on init.
${lines}$TALAKA_GITIGNORE_END
EOF
}

# True when the block in FILE was rendered as the owner of the whole file.
talaka_gitignore_owns_file() {
  local line
  while IFS= read -r line; do
    [ "${line%$'\r'}" = "$TALAKA_GITIGNORE_SELF" ] && return 0
  done < <(talaka_gitignore_extract "$1" 2>/dev/null)
  return 1
}

talaka_gitignore_present() { _kit_block_present "$1" "$TALAKA_GITIGNORE_BEGIN"; }
talaka_gitignore_strip()   { _kit_strip_block  "$1" "$TALAKA_GITIGNORE_BEGIN" "$TALAKA_GITIGNORE_END"; }
talaka_gitignore_extract() { _kit_block_extract "$1" "$TALAKA_GITIGNORE_BEGIN" "$TALAKA_GITIGNORE_END"; }
talaka_gitignore_replace() { _kit_block_replace "$1" "$TALAKA_GITIGNORE_BEGIN" "$TALAKA_GITIGNORE_END" "$2"; }

# ---------------------------------------------------------------------------
# Project-patch blocks (user-owned sections appended by apply-patches.sh).
# These survive kit updates: install-helpers extracts them before overwrite and
# re-appends them after copying the fresh kit source.
# ---------------------------------------------------------------------------
project_patch_present() { _kit_block_present "$1" "$PROJECT_PATCH_BEGIN"; }

# Extract all project-patch blocks from a file. Prints the raw content
# (including markers) to stdout. Returns 1 if no patches found.
project_patch_extract() {
  local file="$1"
  [ -f "$file" ] || return 1
  project_patch_present "$file" || return 1
  awk -v b="$PROJECT_PATCH_BEGIN" -v e="$PROJECT_PATCH_END" '
    index($0, b) > 0 { capture=1 }
    capture { print }
    capture && index($0, e) > 0 { capture=0; print "" }
  ' "$file"
}

# Strip all project-patch blocks from a file (in-place). Used only when needed
# to get the "clean kit" portion for hash comparison.
project_patch_strip() {
  local file="$1"
  [ -f "$file" ] || return 1
  project_patch_present "$file" || return 1
  local tmp
  tmp=$(kit_mktemp "tlk-ppstrip") || return 2
  awk -v b="$PROJECT_PATCH_BEGIN" -v e="$PROJECT_PATCH_END" '
    index($0, b) > 0 { skip=1 }
    !skip { print }
    skip && index($0, e) > 0 { skip=0 }
  ' "$file" > "$tmp" || return 2
  _kit_put_trimmed "$tmp" "$file"
}

# ---------------------------------------------------------------------------
# Managed-file teardown helpers (shared by teardown.sh and update.sh).
# Callers may set DRY_RUN=true to preview without touching the filesystem.
# ---------------------------------------------------------------------------

kit_rm() {
  if [ "${DRY_RUN:-false}" = "true" ]; then
    info "would remove: $1"
  else
    rm "$1"
  fi
}

kit_rm_rf() {
  if [ "${DRY_RUN:-false}" = "true" ]; then
    info "would remove: $1"
  else
    rm -rf "$1"
  fi
}

# ---------------------------------------------------------------------------
# Claude Code settings files (jq required — callers check for it)
# ---------------------------------------------------------------------------
# kit_settings_jq FILE [jq args…] FILTER — rewrite FILE through jq. A file left
# as {} carried only kit entries and is removed.
#
# jq reads settings on stdin, never by path: a native Windows jq cannot open
# /d/proj/… when the shell does not translate the argument (issue #144).
kit_settings_jq() {
  local file="$1"; shift
  jq "$@" < "$file" > "$file.tmp" && mv "$file.tmp" "$file" || { rm -f "$file.tmp"; return 1; }
  [ "$(jq -c . < "$file" 2>/dev/null)" = "{}" ] && rm -f "$file"
  return 0
}

# kit_settings_update [jq args…] FILTER — apply FILTER to the kit's settings
# file, creating it first if absent.
kit_settings_update() {
  mkdir -p "${KIT_SETTINGS_FILE%/*}"
  [ -f "$KIT_SETTINGS_FILE" ] || printf '{}\n' > "$KIT_SETTINGS_FILE"
  kit_settings_jq "$KIT_SETTINGS_FILE" "$@"
}

# kit_artefacts_dir_persist — save $ARTEFACTS_NAME as env.ARTEFACTS_DIR in the
# kit's settings file when it is not the default; drop the key when it is. Only
# a relative name is saved (an absolute one is a run-time override, not a
# location to remember). Returns 1 when it could not save a needed value.
kit_artefacts_dir_persist() {
  local want=""
  case "$ARTEFACTS_NAME" in
    "$KIT_ARTEFACTS_DEFAULT"|/*|?:*) want="" ;;
    *) want="$ARTEFACTS_NAME" ;;
  esac
  [ "$(kit_saved_artefacts_dir "$PROJECT_ROOT")" = "$want" ] && return 0
  if ! command -v jq >/dev/null 2>&1; then
    if [ -n "$want" ]; then
      warn "jq not found — could not save the artefacts location. Add to $KIT_SETTINGS_REL:"
      warn "  \"env\": { \"ARTEFACTS_DIR\": \"$want\" }"
      return 1
    fi
    warn "jq not found — remove \"ARTEFACTS_DIR\" from \"env\" in $KIT_SETTINGS_REL by hand."
    return 1
  fi
  if [ -n "$want" ]; then
    kit_settings_update --arg v "$want" '.env = ((.env // {}) + {ARTEFACTS_DIR: $v})'
    success "artefacts location saved → env.ARTEFACTS_DIR = $want ($KIT_SETTINGS_REL)"
  else
    kit_artefacts_dir_forget
  fi
}

# kit_artefacts_dir_forget — remove env.ARTEFACTS_DIR from the kit's settings.
kit_artefacts_dir_forget() {
  [ -f "$KIT_SETTINGS_FILE" ] && command -v jq >/dev/null 2>&1 || return 0
  [ -n "$(kit_saved_artefacts_dir "$PROJECT_ROOT")" ] || return 0
  kit_settings_jq "$KIT_SETTINGS_FILE" \
    'del(.env.ARTEFACTS_DIR) | if .env == {} then del(.env) else . end'
}

# kit_settings_get FILE FILTER — print jq -r FILTER over FILE (empty when the
# file is missing or unreadable).
kit_settings_get() {
  [ -f "$1" ] || return 0
  jq -r "$2" < "$1" 2>/dev/null || true
}

_manifest_drop() {
  if [ "${DRY_RUN:-false}" != "true" ]; then manifest_remove_entry "$1"; fi
}

# Remove a regular file if the manifest hash matches (or legacy kit marker, no manifest).
kit_managed_file_remove() {
  local rel="$1"
  local abs="$PROJECT_ROOT/$rel"
  local recorded have

  if [ ! -e "$abs" ] && [ ! -L "$abs" ]; then
    _manifest_drop "$rel"
    return 0
  fi

  if [ -L "$abs" ] && kit_symlink_points_into_kit "$abs"; then
    kit_rm "$abs"
    _manifest_drop "$rel"
    removed "$rel (legacy symlink)"
    return 0
  fi

  if [ ! -f "$abs" ] || [ -L "$abs" ]; then
    skip "$rel (not a regular file — delete manually)"
    return 1
  fi

  have=$(kit_sha256_file "$abs") || true
  recorded=$(manifest_get_hash "$rel" || true)

  if [ -n "$recorded" ] && [ -n "$have" ] && [ "$have" = "$recorded" ]; then
    kit_rm "$abs"
    _manifest_drop "$rel"
    removed "$rel"
    return 0
  fi

  if [ -z "$recorded" ] && grep -qF "$TALAKA_MARKER" "$abs" 2>/dev/null; then
    kit_rm "$abs"
    _manifest_drop "$rel"
    removed "$rel (legacy kit marker, no manifest)"
    return 0
  fi

  skip "$rel (modified or unknown — hash mismatch or not kit-managed)"
  return 1
}

# Remove a copied tree if the manifest hash matches (or matches live kit source).
kit_managed_tree_remove() {
  local rel="$1"
  local kit_src="$2"
  local abs="$PROJECT_ROOT/$rel"
  local recorded have want

  if [ ! -e "$abs" ] && [ ! -L "$abs" ]; then
    _manifest_drop "$rel"
    return 0
  fi

  if [ -L "$abs" ] && kit_symlink_points_into_kit "$abs"; then
    kit_rm_rf "$abs"
    _manifest_drop "$rel"
    removed "$rel (legacy symlink)"
    return 0
  fi

  if [ ! -d "$abs" ] || [ -L "$abs" ]; then
    skip "$rel (not a directory — delete manually)"
    return 1
  fi

  have=$(kit_sha256_tree "$abs") || true
  recorded=$(manifest_get_hash "$rel" || true)

  if [ -n "$recorded" ] && [ -n "$have" ] && [ "$have" = "$recorded" ]; then
    kit_rm_rf "$abs"
    _manifest_drop "$rel"
    removed "$rel"
    return 0
  fi

  if [ -z "$recorded" ] && [ -d "$kit_src" ]; then
    want=$(kit_sha256_tree "$kit_src") || true
    if [ -n "$want" ] && [ -n "$have" ] && [ "$have" = "$want" ]; then
      kit_rm_rf "$abs"
      _manifest_drop "$rel"
      removed "$rel (matches kit source, no manifest)"
      return 0
    fi
  fi

  skip "$rel (modified locally — hash mismatch)"
  return 1
}

# ---------------------------------------------------------------------------
# Kit copies the kit has renamed: "old:new", project-relative. Without this an
# update installs the new copy and leaves the old one beside it — the same skill
# twice, the old one no longer refreshed or git-ignored.
# ---------------------------------------------------------------------------
KIT_RENAMED_COPIES=(
  ".claude/skills/tasks-researching:.claude/skills/research-briefing"
)

# Remove each old copy that is still exactly what the kit installed (manifest
# SHA). One with local edits is kept, with a warning naming where it went.
kit_retire_renamed_copies() {
  local pair old new
  for pair in "${KIT_RENAMED_COPIES[@]}"; do
    old=${pair%%:*}; new=${pair#*:}
    # Only once the kit itself no longer ships the old name.
    [ -e "$SCRIPT_DIR/${old#.claude/}" ] && continue
    if [ ! -e "$PROJECT_ROOT/$old" ] && [ ! -L "$PROJECT_ROOT/$old" ]; then
      _manifest_drop "$old"
      continue
    fi
    if [ -d "$PROJECT_ROOT/$old" ] && [ ! -L "$PROJECT_ROOT/$old" ]; then
      kit_managed_tree_remove "$old" "" && continue
    else
      kit_managed_file_remove "$old" && continue
    fi
    warn "$old is now $new, but your copy has local edits — kept. Carry the edits over to $new, then delete $old (it is no longer git-ignored)."
  done
  return 0
}

# Strip the kit-managed include block from $rel (a project-relative path).
# Behaviour:
#   * if the manifest entry says "stub:<sha>" and the file still matches that
#     stub byte-for-byte (we created it), remove the whole file
#   * else strip just the marked block and keep the rest of the file
#   * always drop the manifest entry
kit_include_block_remove() {
  local rel="$1"
  local abs="$PROJECT_ROOT/$rel"
  local recorded prefix value have

  if [ ! -f "$abs" ]; then
    _manifest_drop "$rel"
    return 0
  fi

  recorded=$(manifest_get_hash "$rel" || true)
  prefix="${recorded%%:*}"
  value="${recorded#*:}"

  if [ "$prefix" = "stub" ] && [ -n "$value" ]; then
    have=$(kit_sha256_file "$abs" || true)
    if [ -n "$have" ] && [ "$have" = "$value" ]; then
      kit_rm "$abs"
      _manifest_drop "$rel"
      removed "$rel (kit-created stub)"
      return 0
    fi
  fi

  if talaka_block_present "$abs"; then
    if [ "${DRY_RUN:-false}" = "true" ]; then
      info "would strip managed include block from: $rel"
      return 0
    fi
    if talaka_block_strip "$abs"; then
      _manifest_drop "$rel"
      removed "$rel (managed block stripped, file kept)"
      return 0
    fi
    warn "$rel (failed to strip block — left as-is)"
    return 1
  fi

  if [ -n "$recorded" ]; then
    skip "$rel (no managed block found — manifest entry dropped)"
    _manifest_drop "$rel"
    return 0
  fi

  skip "$rel (no managed block — leaving file alone)"
}
