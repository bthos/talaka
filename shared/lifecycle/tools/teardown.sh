#!/usr/bin/env bash
# Removes talaka installed copies from the target project.
#
# Order of operations:
#   1. Strip the kit-managed include block from CLAUDE.md and AGENTS.md
#      (existing user content is preserved verbatim; only the marked block is
#      removed). If we created the file from scratch as a stub and it still
#      matches what we created, the file is removed entirely.
#   2. Remove kit-installed agent / skill copies under .claude/ — but only
#      when their SHA-256 still matches the value recorded in
#      .tlk/.talaka.files. Files you edited locally are kept.
#   3. Remove the canonical pipeline copy at .tlk/PIPELINE.md when its hash
#      still matches; PROJECT.md is kept unless --full-clean.
#   4. Strip the managed block from .claude/.gitignore (and any legacy one an
#      older kit left in the root .gitignore). .tlk/.gitignore stays.
#   5. (--remove-submodule) Deinit the talaka submodule.
#   6. (--full-clean) Sweep .tlk/scratch/ and .tlk/dashboard/ (rebuildable),
#      offer to remove .tlk/PROJECT.md, and try to remove the .tlk/
#      folder itself if nothing user-owned remains.
#
# Usage: talaka/shared/lifecycle/tools/teardown.sh [--remove-submodule] [--full-clean] [--yes] [--dry-run]
#   --full-clean        Also remove .tlk/PROJECT.md and the
#                       .tlk/ directory if empty.
#   --remove-submodule  Also `git submodule deinit` and remove the kit submodule.
#   --yes, -y           Skip confirmation prompts (auto-confirm).
#   --dry-run           Show what would be removed without doing it.
# Run from the project root (parent of the submodule directory).

set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

# ---------------------------------------------------------------------------
# Flag parsing (must come before any removal logic)
# ---------------------------------------------------------------------------
show_teardown_help() {
  cat <<'EOF'
talaka / teardown.sh

  Remove talaka installed copies from the current project. Files are
  only deleted when their SHA-256 still matches the manifest — local edits
  are preserved.

  USAGE
    talaka/shared/lifecycle/tools/teardown.sh [--remove-submodule] [--full-clean]
                                  [--yes|-y|--non-interactive|-n] [--dry-run] [--help|-h]

  FLAGS
    --remove-submodule   Also `git submodule deinit` and remove the kit submodule.
    --full-clean         Sweep .tlk/scratch/ and .tlk/dashboard/, also remove .tlk/PROJECT.md
                         and the .tlk/ folder if empty.
    --yes, -y            Skip confirmation prompts. Aliases: --non-interactive, -n.
    --dry-run            Show what would be removed without doing it.
    --help, -h           Show this help and exit.
EOF
}

REMOVE_SUBMODULE=false
FULL_CLEAN=false
YES=false
DRY_RUN=false
for _arg in "$@"; do
  case "$_arg" in
    --help|-h)                       show_teardown_help; exit 0 ;;
    --remove-submodule)              REMOVE_SUBMODULE=true ;;
    --full-clean)                    FULL_CLEAN=true ;;
    --yes|-y|--non-interactive|-n)   YES=true ;;
    --dry-run)                       DRY_RUN=true ;;
  esac
done
# Non-interactive (no TTY) auto-enables --yes
[ ! -t 0 ] && YES=true

# Bring an old layout up to date first, so the cfg and manifest are found where
# this script looks. A dry run changes nothing, migrations included.
$DRY_RUN || kit_run_migrations || true

# ---------------------------------------------------------------------------
# Header
# ---------------------------------------------------------------------------
kit_banner "$KIT_BRAND teardown"
info "project root: $PROJECT_ROOT"
info "artefacts:    $ARTEFACTS_NAME/"
$DRY_RUN && warn "Dry run — no files will be removed."

# Strip the managed block from a .gitignore; remove the file when nothing else
# is left in it (the kit created it). Arg: path relative to the project root.
teardown_gitignore_block() {
  local rel="$1"
  local abs="$PROJECT_ROOT/$rel"

  if [ ! -f "$abs" ] || ! talaka_gitignore_present "$abs"; then
    return 0
  fi
  if $DRY_RUN; then
    info "would strip managed block from: $rel"
    return 0
  fi
  if talaka_gitignore_strip "$abs"; then
    if [ ! -s "$abs" ]; then
      kit_rm "$abs"
      removed "$rel (kit-created, removed)"
    else
      removed "$rel (managed block stripped, file kept)"
    fi
    return 0
  fi
  warn "$rel (failed to strip block — left as-is)"
  return 1
}

# Every removal below ends in `|| true`. The helpers return 1 when they KEEP a
# path (edited locally, not a regular file) — the outcome we promise — and under
# `set -e` a bare call would end the teardown there, leaving every later step
# undone.

# ---------------------------------------------------------------------------
# 1. Strip include blocks from entry-point files
# ---------------------------------------------------------------------------
header "Entry-point files (managed include blocks)"
kit_include_block_remove "CLAUDE.md" || true
kit_include_block_remove "AGENTS.md" || true

# ---------------------------------------------------------------------------
# 2. Remove Claude agents + skills
# ---------------------------------------------------------------------------
header "Agents (.claude/agents/)"

for agent in "$SCRIPT_DIR/agents/"*.md; do
  [ -e "$agent" ] || continue
  name=$(basename "$agent")
  kit_managed_file_remove ".claude/agents/$name" || true
done
if ! $DRY_RUN && [ -d "$PROJECT_ROOT/.claude/agents" ] && [ -z "$(ls -A "$PROJECT_ROOT/.claude/agents" 2>/dev/null)" ]; then
  rmdir "$PROJECT_ROOT/.claude/agents" 2>/dev/null && removed ".claude/agents/ (empty dir)" || true
fi

header "Skills (.claude/skills/)"

for skill_dir in "$SCRIPT_DIR/skills/"*/; do
  [ -d "$skill_dir" ] || continue
  name=$(basename "$skill_dir")
  kit_managed_tree_remove ".claude/skills/$name" "${skill_dir%/}" || true
done
kit_retire_renamed_copies
if ! $DRY_RUN && [ -d "$PROJECT_ROOT/.claude/skills" ] && [ -z "$(ls -A "$PROJECT_ROOT/.claude/skills" 2>/dev/null)" ]; then
  rmdir "$PROJECT_ROOT/.claude/skills" 2>/dev/null && removed ".claude/skills/ (empty dir)" || true
fi

# Goal loop — mirrors install_goal_loop in init.sh.
header "Goal loop (.claude/loop.md)"
kit_managed_file_remove ".claude/loop.md" || true

header ".claude/.gitignore (managed block)"
teardown_gitignore_block ".claude/.gitignore" || true
if ! $DRY_RUN && [ -d "$PROJECT_ROOT/.claude" ] && [ -z "$(ls -A "$PROJECT_ROOT/.claude" 2>/dev/null)" ]; then
  rmdir "$PROJECT_ROOT/.claude" 2>/dev/null && removed ".claude/ (empty dir)" || true
fi

# ---------------------------------------------------------------------------
# 3. Remove .tlk/PIPELINE.md (kit-managed copy)
# ---------------------------------------------------------------------------
header "$ARTEFACTS_NAME/ (canonical pipeline copy)"
kit_managed_file_remove "$ARTEFACTS_NAME/PIPELINE.md" || true

# ---------------------------------------------------------------------------
# 4. Legacy: a managed block an older kit left in the root .gitignore.
#    $ARTEFACTS_NAME/.gitignore stays: what remains in that dir (memory,
#    features, PROJECT.md) is still personal state. --full-clean removes it
#    together with the dir.
# ---------------------------------------------------------------------------
if talaka_gitignore_present "$PROJECT_ROOT/.gitignore"; then
  header ".gitignore (legacy managed block)"
  teardown_gitignore_block ".gitignore" || true
fi
_manifest_drop ".gitignore"

# ---------------------------------------------------------------------------
# 4b. Remove kit-added entries from .claude/settings.local.json (and from
#     .claude/settings.json, where older kits wrote them) — the opt-in memory
#     Stop hook, the kit statusLine, outputStyle and the TALAKA_* env keys. All are no-ops if never
#     installed, and each preserves everything else (user hooks, a custom
#     statusLine, an outputStyle the user chose themselves).
# ---------------------------------------------------------------------------
_hook_remove="$SCRIPT_DIR/memory/tools/memory-hook.sh"
_sl_remove="$SCRIPT_DIR/statusline/tools/install-statusline.sh"
_os_remove="$SCRIPT_DIR/shared/lifecycle/tools/install-output-style.sh"
_env_remove="$SCRIPT_DIR/shared/lifecycle/tools/install-env.sh"
if [ -x "$_hook_remove" ] || [ -x "$_sl_remove" ] || [ -x "$_os_remove" ] || [ -x "$_env_remove" ]; then
  header ".claude/settings (kit entries)"
  [ -x "$_hook_remove" ] && ( cd "$PROJECT_ROOT" && DRY_RUN="$DRY_RUN" "$_hook_remove" --remove ) || true
  [ -x "$_sl_remove" ]   && ( cd "$PROJECT_ROOT" && DRY_RUN="$DRY_RUN" "$_sl_remove" --remove ) || true
  [ -x "$_os_remove" ]   && ( cd "$PROJECT_ROOT" && DRY_RUN="$DRY_RUN" "$_os_remove" --remove ) || true
  [ -x "$_env_remove" ]  && ( cd "$PROJECT_ROOT" && DRY_RUN="$DRY_RUN" "$_env_remove" --remove ) || true
fi
# Artefact sync: only its hooks go. $ARTEFACTS_NAME/.git — your synced history —
# stays with the files, and so does the .git/info/exclude line that keeps the
# project repo out of it. `tlk sync disable --purge` removes those.
_sync_tool="$SCRIPT_DIR/shared/sync/tools/sync.sh"
if [ -f "$_sync_tool" ] && grep -qs "shared/sync/tools/sync.sh hook" "$KIT_SETTINGS_FILE"; then
  if $DRY_RUN; then info "would remove the sync hooks from $KIT_SETTINGS_REL"
  else ( cd "$PROJECT_ROOT" && bash "$_sync_tool" hooks --remove ) || true; fi
fi
[ -d "$ARTEFACTS/.git" ] && info "$ARTEFACTS_NAME/ is synced (its own git repo) — kept. Stop syncing: $SUBMODULE_DIR/shared/sync/tools/sync.sh disable --purge"
# Settings files left empty are removed by the tools above; drop .claude/ if
# that emptied it.
if ! $DRY_RUN && [ -d "$PROJECT_ROOT/.claude" ] && [ -z "$(ls -A "$PROJECT_ROOT/.claude" 2>/dev/null)" ]; then
  rmdir "$PROJECT_ROOT/.claude" 2>/dev/null && removed ".claude/ (empty dir)" || true
fi

# ---------------------------------------------------------------------------
# 5. Optionally remove the submodule
# ---------------------------------------------------------------------------
if $REMOVE_SUBMODULE && ! $DRY_RUN; then
  header "Submodule"
  cd "$PROJECT_ROOT"
  git submodule deinit -f "$SUBMODULE_DIR" 2>/dev/null || true
  git rm -f "$SUBMODULE_DIR" 2>/dev/null || true
  kit_rm_rf ".git/modules/$SUBMODULE_DIR"
  removed "submodule $SUBMODULE_DIR"
elif $REMOVE_SUBMODULE && $DRY_RUN; then
  header "Submodule"
  info "would deinit and remove submodule $SUBMODULE_DIR"
fi

# ---------------------------------------------------------------------------
# 6. Optionally remove PROJECT.md and the artefacts dir (--full-clean)
# ---------------------------------------------------------------------------
if $FULL_CLEAN; then
  header "Full clean — $ARTEFACTS_NAME/PROJECT.md and friends"
  # "features/ goals/ memory/ " — the folders still there, by name.
  _left_in_artefacts() {
    local d
    for d in "$ARTEFACTS"/*/; do [ -d "$d" ] && { d="${d%/}"; printf '%s/ ' "${d##*/}"; }; done
  }
  _confirm_remove() {
    local rel="$1"
    local abs="$PROJECT_ROOT/$rel"
    if [ ! -f "$abs" ]; then
      info "$rel not present"
      return
    fi
    if $DRY_RUN; then
      info "would remove: $rel"
      return
    fi
    if $YES; then
      rm "$abs"
      removed "$rel"
      return
    fi
    local _yn
    if [ -t 0 ]; then
      printf "  ${YELLOW}⚠${RESET} Remove ${BOLD}%s${RESET}? [y/N] " "$rel"
      read -r -n1 _yn; printf '\n'
    elif { : >/dev/tty; } 2>/dev/null; then
      printf "  ${YELLOW}⚠${RESET} Remove ${BOLD}%s${RESET}? [y/N] " "$rel" >/dev/tty
      read -r _yn </dev/tty
    else
      info "$rel kept (no TTY — use --yes to remove, or delete manually)"
      return
    fi
    if [[ "${_yn:-N}" =~ ^[Yy]$ ]]; then
      rm "$abs"
      removed "$rel"
    else
      skip "$rel (kept)"
    fi
  }

  if [ -d "$ARTEFACTS/.git" ]; then
    # Synced: deleting it here would delete it on every device at the next sync.
    info "$ARTEFACTS_NAME/PROJECT.md kept — $ARTEFACTS_NAME/ is synced, and removing it would remove it on your other devices too"
  else
    _confirm_remove "$ARTEFACTS_NAME/PROJECT.md"
  fi
  _manifest_drop "$ARTEFACTS_NAME/PROJECT.md"

  # scratch/ holds only ephemeral kit runtime files (commit messages, PR
  # bodies, request payloads written to dodge the Windows command-line cap).
  # Unlike memory/, archive/ and the work folders it carries no user state, so --full-clean
  # always sweeps it away.
  if [ -d "$ARTEFACTS/scratch" ]; then
    kit_rm_rf "$ARTEFACTS/scratch"
    $DRY_RUN || removed "$ARTEFACTS_NAME/scratch/"
  fi

  # dashboard/ is a snapshot of the rest of the tree (dashboard/tools/snapshot.sh)
  # and is rebuilt from it in one command, so it goes with scratch/.
  if [ -d "$ARTEFACTS/dashboard" ]; then
    kit_rm_rf "$ARTEFACTS/dashboard"
    $DRY_RUN || removed "$ARTEFACTS_NAME/dashboard/"
  fi

  # Try to remove the artefacts directory if empty (it usually still has
  # memory/, archive/ and the work folders — user state, not kit-managed).
  # Its .gitignore alone does not keep the dir: it only exists to hide the rest.
  if [ -d "$ARTEFACTS" ] && ! $DRY_RUN; then
    [ "$(ls -A "$ARTEFACTS" 2>/dev/null)" = ".gitignore" ] && rm -f "$ARTEFACTS/.gitignore"
    rmdir "$ARTEFACTS" 2>/dev/null \
      && removed "$ARTEFACTS_NAME/ (empty dir)" \
      || info "$ARTEFACTS_NAME/ kept (your work is still in it: $(_left_in_artefacts)— delete manually if desired)"
  elif $DRY_RUN; then
    info "would attempt rmdir $ARTEFACTS_NAME/ (kept if non-empty)"
  fi

  if [ -f "$KIT_CFG" ] && ! $DRY_RUN; then
    rm "$KIT_CFG" && removed "$ARTEFACTS_NAME/.talaka.cfg"
  elif [ -f "$KIT_CFG" ] && $DRY_RUN; then
    info "would remove: $ARTEFACTS_NAME/.talaka.cfg"
  fi
  # The migration ledger is kit bookkeeping like the cfg: a re-init starts it over.
  if [ -f "$KIT_MIGRATIONS_LEDGER" ] && ! $DRY_RUN; then
    rm "$KIT_MIGRATIONS_LEDGER" && removed "$ARTEFACTS_NAME/.migrations"
  elif [ -f "$KIT_MIGRATIONS_LEDGER" ] && $DRY_RUN; then
    info "would remove: $ARTEFACTS_NAME/.migrations"
  fi
fi

# ---------------------------------------------------------------------------
# Stale config files
# ---------------------------------------------------------------------------
if ! $DRY_RUN; then
  if [ -f "$KIT_FILES_MANIFEST" ] && [ ! -s "$KIT_FILES_MANIFEST" ]; then
    rm "$KIT_FILES_MANIFEST" && removed "$ARTEFACTS_NAME/.talaka.files (empty)"
  fi
fi

# A saved artefacts location (env.ARTEFACTS_DIR) points at the user's state.
# Forget it only once that directory is gone — while memory/features/PROJECT.md
# remain, a later re-init must find them again.
if ! $DRY_RUN && [ ! -d "$ARTEFACTS" ] && [ -n "$(kit_saved_artefacts_dir "$PROJECT_ROOT")" ]; then
  kit_artefacts_dir_forget && removed "env.ARTEFACTS_DIR ($KIT_SETTINGS_REL)"
  if [ -d "$PROJECT_ROOT/.claude" ] && [ -z "$(ls -A "$PROJECT_ROOT/.claude" 2>/dev/null)" ]; then
    rmdir "$PROJECT_ROOT/.claude" 2>/dev/null && removed ".claude/ (empty dir)" || true
  fi
fi

# ---------------------------------------------------------------------------
# Done
# ---------------------------------------------------------------------------
printf "\n${BOLD}${GREEN}  ✓ Done.${RESET}\n"
if ! $FULL_CLEAN; then
  info "$ARTEFACTS_NAME/PROJECT.md kept — use --full-clean to remove it."
fi
if ! $REMOVE_SUBMODULE; then
  info "Submodule kept — use --remove-submodule to deinit."
fi
$DRY_RUN && warn "Dry run complete — rerun without --dry-run to apply."
printf '\n'
