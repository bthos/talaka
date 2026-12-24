#!/usr/bin/env bash
# Pull the latest talaka submodule revision, then re-run init with the
# same flags you use day-to-day. The pipeline doc, project config, and the
# kit-managed include blocks in CLAUDE.md and AGENTS.md are refreshed in place.
#
# Installed agents/skills are reconciled with a 3-way merge (local ⨝ base ⨝
# new-kit): your local edits — Veles autoresearch ratchets, apply-patches, hand
# tweaks — are carried forward and merged with the incoming kit changes. Only a
# genuine overlap surfaces as a conflict to resolve; nothing is silently lost.
#
# If .cursor/ or .github/ copies from a pre-Claude-only install are still
# around, it prints one warning pointing at the manual cleanup steps.
#
# Usage (from project root):
#   talaka/shared/lifecycle/tools/update.sh
#   talaka/shared/lifecycle/tools/update.sh --skip
#   talaka/shared/lifecycle/tools/update.sh --non-interactive
#
# Flags:
#   --no-pull   Skip `git submodule update --remote` (only run init.sh —
#               e.g. submodule already updated)
#   --resolve   Update nothing: settle the kit updates that met your local
#               edits, one by one (resolve.sh; --resolve --help)
#
# Any other arguments are passed through to init.sh unchanged. The --ide=*
# flag is no longer supported — see CHANGELOG.md.
#
# After this script, commit the new submodule pointer if you want the team on
# the same kit version:
#   git add talaka && git commit -m "chore: update talaka"

set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

show_update_help() {
  cat <<'EOF'
talaka / update.sh

  Pull the latest talaka submodule revision, then re-run init.sh with the
  same flags you use day-to-day. The pipeline doc, project config, and the
  managed include blocks in CLAUDE.md / AGENTS.md are refreshed in place.

  Installed agents/skills are reconciled with a 3-way merge (local ⨝ base ⨝
  new-kit): local edits (Veles ratchets, apply-patches, hand tweaks) are merged
  with the incoming kit changes. Only true overlaps surface as a conflict.

  If .cursor/ or .github/ copies from a pre-Claude-only install are still
  around, prints one warning pointing at the manual cleanup steps in docs/setup.md.

  USAGE
    talaka/shared/lifecycle/tools/update.sh [--no-pull] [INIT_FLAGS…]

  FLAGS
    --no-pull            Skip `git submodule update --remote` (re-run init only).
    --resolve            Update nothing: settle the kit updates that met your
                         local edits, one by one (see --resolve --help).
    --help, -h           Show this help and exit.

    Any other argument is forwarded to init.sh unchanged. Common ones:
      --non-interactive, -n, --yes, -y
      --strict             exit 4 while a next action is left (CI with no agent)
      --skip-all | --overwrite-all | --force
      --tune | --no-tune
      --with-autoresearch | --no-autoresearch
      --with-hook | --no-hook | --no-statusline | --no-output-style | --no-env | --no-cli | --no-path
      --sync=personal|project|off  --sync-remote=URL  --sync-branch=NAME
    The artefacts location chosen at install (--artefacts-dir) is remembered.

    The --ide=* flag was removed; talaka now installs a single
    Claude-shaped layout. See CHANGELOG.md.

  AFTER UPDATE
    git add talaka && git commit -m "chore: update talaka"
EOF
}

# --resolve is its own command: everything else on the line goes to resolve.sh.
for arg in "$@"; do
  [ "$arg" = "--resolve" ] || continue
  resolve_args=()
  for arg in "$@"; do [ "$arg" = "--resolve" ] || resolve_args+=("$arg"); done
  exec bash "$SCRIPT_DIR/shared/lifecycle/tools/resolve.sh" ${resolve_args[@]+"${resolve_args[@]}"}
done

PULL=true
forward_args=()
for arg in "$@"; do
  case "$arg" in
    --help|-h) show_update_help; exit 0 ;;
    --no-pull) PULL=false ;;
    *) forward_args+=("$arg") ;;
  esac
done

kit_run_migrations || true   # a failure is reported; the update carries on

kit_banner "$KIT_BRAND update"
info "project root: $PROJECT_ROOT"
info "submodule:    $SUBMODULE_DIR/"
info "artefacts:    $ARTEFACTS_NAME/  (PIPELINE.md will be refreshed; PROJECT.md kept)"

cd "$PROJECT_ROOT"

# Seed merge-base snapshots BEFORE pulling. The current (pre-pull) kit source is
# the ancestor of whatever is installed now, so it is the correct base for the
# 3-way merge init.sh will run after the refresh. Only seed what is missing —
# never overwrite an existing base (that would corrupt the ancestor). This makes
# the very first update after adopting merge-on-update reconcile cleanly instead
# of falling back to a whole-file prompt.
header "Merge base (3-way merge on refresh)"
_seeded=0
for _f in "$SCRIPT_DIR"/agents/*.md; do
  [ -e "$_f" ] || continue
  _rel=".claude/agents/${_f##*/}"
  if [ -e "$PROJECT_ROOT/$_rel" ] && ! kit_base_has "$_rel"; then
    kit_base_write "$_rel" "$_f"; _seeded=$((_seeded + 1))
  fi
done
for _d in "$SCRIPT_DIR"/skills/*/; do
  [ -d "$_d" ] || continue
  _d="${_d%/}"; _rel=".claude/skills/${_d##*/}"
  if [ -e "$PROJECT_ROOT/$_rel" ] && ! kit_base_has "$_rel"; then
    kit_base_write "$_rel" "${_d%/}"; _seeded=$((_seeded + 1))
  fi
done
# The goal loop is edited by users just as often as prompts are, so it gets the
# same 3-way merge treatment rather than an overwrite.
if [ -f "$SCRIPT_DIR/templates/loop.md.template" ] \
   && [ -e "$PROJECT_ROOT/.claude/loop.md" ] && ! kit_base_has ".claude/loop.md"; then
  kit_base_write ".claude/loop.md" "$SCRIPT_DIR/templates/loop.md.template"; _seeded=$((_seeded + 1))
fi

if [ "$_seeded" -gt 0 ]; then
  info "Seeded $_seeded merge-base snapshot(s) under $ARTEFACTS_NAME/.base/ (first update)."
else
  info "Merge base already present — local edits will be merged with the refresh."
fi

if $PULL; then
  header "git submodule update --remote"
  if ! git submodule update --remote "$SUBMODULE_DIR"; then
    err "git submodule update --remote failed (exit $?)."
    info "If the submodule is not initialised: git submodule update --init $SUBMODULE_DIR"
    info "If you do not use a tracking branch, update the pointer manually then run:"
    info "  $SUBMODULE_DIR/shared/lifecycle/tools/init.sh  (same flags as usual: --skip, --force, etc.)"
    exit 1
  fi
  success "$SUBMODULE_DIR"
else
  header "Submodule pull"
  info "Skipped (--no-pull)"
fi

# Pre-Claude-only installs left .cursor/ and .github/ copies behind. The kit no
# longer scans for or deletes them (issue #16) — it only says so, once.
for _legacy in .cursor/agents .cursor/skills .cursor/rules .github/agents .github/instructions; do
  if [ -d "$PROJECT_ROOT/$_legacy" ]; then
    warn "Found $_legacy from a pre-Claude-only kit install — the kit no longer removes it. See docs/setup.md → Leftovers from old installs."
    break
  fi
done

# Without a TTY nobody can answer init's prompts, and init.sh run bare there
# only prints its help — the refresh would silently not happen. Agent / CI mode,
# unless the flags already say how to behave (-n, or a --skip/--force choice).
if [ ! -t 0 ]; then
  # An agent's shell may leave stdin open on a pipe nobody writes to: a child
  # that reads it would wait forever (#143).
  exec </dev/null
  _ni=false
  for _a in ${forward_args[@]+"${forward_args[@]}"}; do
    case "$_a" in --non-interactive|-n|--yes|-y|--skip|--skip-all|--force|--overwrite-all) _ni=true ;; esac
  done
  $_ni || forward_args+=(--non-interactive)
fi

# Run the refresh last: init.sh ends with the next action for the agent (a
# PROJECT.md template change to apply, a kit update to merge into a file you
# edited), and that must be the last thing on screen.
exec "$SCRIPT_DIR/shared/lifecycle/tools/init.sh" "${forward_args[@]}"

