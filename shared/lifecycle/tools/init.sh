#!/usr/bin/env bash
# Run from the target project root after adding the submodule.
# Usage: talaka/shared/lifecycle/tools/init.sh [--force | --overwrite-all | --skip | --skip-all | --non-interactive]
#                                             [--artefacts-dir=NAME] [--with-autoresearch] [--with-hook]
#                                             [--no-statusline] [--no-output-style] [--no-env] [--no-cli] [--no-path]
#                                             [--sync=personal|project|off] [--sync-remote=URL] [--sync-branch=NAME]
#
# What this script does (minimally invasive by design):
#
#   1.  Creates `.tlk/` and copies the canonical pipeline doc + project config:
#         .tlk/PIPELINE.md   (kit-managed; refreshed on update)
#         .tlk/PROJECT.md    (you edit; kept on update)
#
#   2.  Installs agents (.claude/agents/) and skills (.claude/skills/) from the
#       kit submodule. SHA-256 of every installed file is recorded in
#       .tlk/.talaka.files so teardown.sh refuses to delete paths you have
#       edited locally.
#
#   3.  Adds a managed include block to (or creates) the entry-point files:
#         CLAUDE.md   (read natively by Claude Code)
#         AGENTS.md   (the cross-IDE convention — read by any workspace-aware tool)
#       Block delimiters: <!-- talaka:start --> ... <!-- talaka:end -->
#       Existing user content above/below the markers is preserved verbatim.
#
#   4.  Writes a .gitignore into each directory it installs into — never the
#       project's root one. talaka is a per-developer tool: it commits nothing
#       of its own. .tlk/.gitignore ignores ALL of .tlk/ (memory, features,
#       PIPELINE.md, PROJECT.md, bookkeeping — every bit is personal working
#       state); .claude/.gitignore ignores the kit-installed agent, skill and
#       goal-loop copies. A file the kit creates ignores itself too, so nothing
#       shows up in `git status`. A second kit user just re-runs this script to
#       regenerate it all; a teammate who does not use the kit sees none of it.
#       (knowledge-curating's wiki/ lives at the project root, outside .tlk/,
#       so it CAN be committed.) A managed block left in the root .gitignore
#       by an older kit is stripped.
#
# Flags:
#   --force, --overwrite-all   Overwrite all existing kit-managed paths without prompting
#   --skip, --skip-all         Skip every existing path without prompting
#   --non-interactive, -n      Agent / CI mode: no prompts, skip existing files
#                              (aliases: --yes, -y)
#
# Whatever the mode, a run that leaves judgement work behind (fill PROJECT.md,
# apply a PROJECT.md template change, merge a kit update into a file you
# edited) ends with one [AGENT ACTION REQUIRED] prompt: the agent that ran the
# script acts on it; a user in a shell pastes it into their agent's chat. No
# agent CLI is spawned, so any agent will do.
#
# Interactive conflict prompt: [s]kip this  [o]verwrite this  overwrite [a]ll  skip [r]est

set -euo pipefail

_TOOLS_DIR="$(cd "$(dirname "$0")" && pwd)"

# --artefacts-dir=NAME must be known before lib.sh resolves every path from it.
_ARTEFACTS_ARG=""
for _a in "$@"; do
  case "$_a" in --artefacts-dir=*) _ARTEFACTS_ARG="${_a#--artefacts-dir=}" ;; esac
done
_SAVED_ENV_ARTEFACTS="${ARTEFACTS_DIR:-}"
if [ -n "$_ARTEFACTS_ARG" ]; then
  ARTEFACTS_DIR="${_ARTEFACTS_ARG%/}"; export ARTEFACTS_DIR
fi

# shellcheck source=lib.sh
source "$_TOOLS_DIR/lib.sh"

if [ -n "$_ARTEFACTS_ARG" ] && ! kit_artefacts_name_ok "$ARTEFACTS_NAME"; then
  err "--artefacts-dir=$_ARTEFACTS_ARG: use a relative path inside the project (e.g. .tlk, .ai/kit),"
  err "without '..', and not .git/, .claude/ or the kit's own $SUBMODULE_DIR/."
  exit 2
fi

# One install per project. Choosing a location while kit state already lives
# somewhere else would start a second, empty tree and orphan the first (memory,
# features, PROJECT.md). Moving it is the user's call — say how, change nothing.
_existing_art=""
for _cand in "$(kit_saved_artefacts_dir "$PROJECT_ROOT")" "$KIT_ARTEFACTS_DEFAULT"; do
  [ -n "$_cand" ] && [ "$_cand" != "$ARTEFACTS_NAME" ] || continue
  if [ -f "$PROJECT_ROOT/$_cand/.${KIT_SLUG}.cfg" ]; then _existing_art="$_cand"; break; fi
done
if [ -n "$_existing_art" ] && [ ! -f "$KIT_CFG" ]; then
  err "Kit state already lives in $_existing_art/ — not starting a second install in $ARTEFACTS_NAME/."
  err "To move it:  mv $_existing_art $ARTEFACTS_NAME   then re-run init.sh --artefacts-dir=$ARTEFACTS_NAME"
  err "To keep it:  re-run without --artefacts-dir (or with --artefacts-dir=$_existing_art)."
  exit 2
fi
unset _a _cand _existing_art _SAVED_ENV_ARTEFACTS

# A chosen location is only remembered through .claude/settings.local.json,
# which needs jq. Without it the next session would silently fall back to the
# default — refuse now rather than leave a half-working install behind.
_art_missing=""
if [ -n "$_ARTEFACTS_ARG" ] && [ "$ARTEFACTS_NAME" != "$KIT_ARTEFACTS_DEFAULT" ] \
   && [ "$(kit_saved_artefacts_dir "$PROJECT_ROOT")" != "$ARTEFACTS_NAME" ]; then
  _art_missing=$(kit_feature_missing artefacts-dir) || true
fi
if [ -n "$_art_missing" ]; then
  err "--artefacts-dir needs $_art_missing to save the location, and it is not installed."
  err "Install it:  $SUBMODULE_DIR/shared/lifecycle/tools/doctor.sh --install $_art_missing   then re-run this command."
  exit 2
fi

# shellcheck source=install-helpers.sh
source "$_TOOLS_DIR/install-helpers.sh"

# Artefact sync goes first, before anything reads or writes kit state: on a
# fresh device it brings the synced files down, so PROJECT.md, memory and
# features come from your other devices instead of from the templates. It runs
# only when asked — flags, TALAKA_SYNC* or git config talaka.sync.* — and asks
# itself only on a first install with a TTY. Never on a bare no-TTY call (that
# prints help below).
_sync_tool="$_TOOLS_DIR/../../sync/tools/sync.sh"
if [ -f "$_sync_tool" ] && { [ $# -gt 0 ] || [ -t 0 ] || [ -t 1 ]; }; then
  _sync_args=() _sync_ni=false
  for _a in "$@"; do
    case "$_a" in
      --sync=*|--sync-remote=*|--sync-branch=*) _sync_args+=("$_a") ;;
      --non-interactive|-n|--yes|-y)           _sync_ni=true ;;
      --help|-h)                               _sync_args=(--sync=off); break ;;
    esac
  done
  [ -f "$KIT_CFG" ] || _sync_args+=(--first-install)
  $_sync_ni || [ ! -t 0 ] || _sync_args+=(--interactive)
  ( ARTEFACTS_DIR="$ARTEFACTS_NAME" bash "$_sync_tool" auto ${_sync_args[@]+"${_sync_args[@]}"} ) \
    || warn "artefact sync step failed — carry on; retry with: $SUBMODULE_DIR/kit.sh sync"
  unset _a _sync_args _sync_ni
fi

kit_run_migrations || true   # a failure is reported; install carries on

# Canonical project-local locations (after migration from .artefacts/)
PIPELINE_REL="$ARTEFACTS_NAME/PIPELINE.md"
PROJECT_REL="$ARTEFACTS_NAME/PROJECT.md"
PIPELINE_TARGET="$PROJECT_ROOT/$PIPELINE_REL"
PROJECT_TARGET="$PROJECT_ROOT/$PROJECT_REL"
PIPELINE_TEMPLATE="$SCRIPT_DIR/templates/PIPELINE.md.template"
PROJECT_TEMPLATE="$SCRIPT_DIR/templates/PROJECT.md.template"
# The template PROJECT.md was last in step with, parked while a newer template's
# changes wait to be applied (see project_template_track).
PROJECT_TEMPLATE_PENDING="$KIT_CONFLICTS_DIR/$PROJECT_REL.oldtemplate"

# ---------------------------------------------------------------------------
# Help
# ---------------------------------------------------------------------------
show_help() {
  cat <<'EOF'

  talaka / init.sh

  Bootstrap talaka in the current project (run from project root).

  USAGE
    talaka/shared/lifecycle/tools/init.sh [--force | --overwrite-all | --skip | --skip-all]
                              [--non-interactive | -n | --yes | -y]
                              [--tune | --no-tune]
                              [--help | -h]

  WHAT IT DOES
    1. Writes .tlk/PIPELINE.md (canonical pipeline) and .tlk/PROJECT.md
       (project-specific config; you fill in placeholders).
    2. Copies agents to .claude/agents/ and skills to .claude/skills/.
    3. Adds a managed include block to CLAUDE.md and AGENTS.md, both pointing
       at .tlk/PIPELINE.md. Existing user content is preserved verbatim.
    4. Writes .tlk/.gitignore and .claude/.gitignore (never the root one). The
       kit is per-developer and commits nothing: they ignore all of .tlk/ plus
       the kit's .claude/ copies, and themselves.
       (knowledge-curating's wiki/ lives at the project root so it stays committable.)

  CROSS-IDE
    Claude Code reads CLAUDE.md natively. Any other workspace-aware IDE picks
    up AGENTS.md (the cross-IDE convention). One install covers all of them.
    The include just points at .tlk/PIPELINE.md — a no-op for teammates who do
    not run the kit, so leaving these entry-point files committed is harmless.

  OPTIONS
    --non-interactive, -n   Agent / CI mode: no prompts, accept all defaults,
                            skip existing files, and print [AGENT ACTION REQUIRED]
                            instead of spawning a nested AI process.
                            Aliases: --yes, -y.

    --skip, --skip-all      Skip every existing path without prompting.
                            (automatic when stdin is not a TTY)

    --force, --overwrite-all
                            Overwrite all existing kit-managed files without prompting.

    --with-autoresearch     Set up the autoresearch metrics system (eval-set,
                            program.md, record-metrics.sh). If autoresearch is
                            already initialised, always refreshes without prompting.
    --no-autoresearch       Skip autoresearch setup even if already initialised.

    --with-hook             Install the Claude Code Stop hook that runs memory
                            promote + rollover (opt-in). --no-hook: don't ask.

    --no-statusline         Don't install the pipeline-aware statusline.
    --no-output-style       Don't set outputStyle=Concise.
    --no-env                Don't add the TALAKA_* settings to settings.local.json env.
    --no-cli                Don't install the `tlk` command (a launcher in
                            ~/.local/bin, or ~/bin on Git Bash, so `tlk <action>`
                            runs talaka/kit.sh <action> from anywhere in a project).
                            On Windows also tlk.cmd for PowerShell / cmd, with the
                            bin dir added to your user PATH.
    --no-path               Windows: install tlk.cmd but leave the user PATH alone.
                            (These four are on by default; --no-* only skips
                            installing — remove an existing one via kit.sh components.)

    --sync=personal|project|off
                            Sync the artefacts dir between your devices (its own
                            git repo; see shared/sync/tools/sync.sh). personal: a
                            private repo of yours (--sync-remote=URL, or saved in
                            git config talaka.sync.remote); project: branch
                            tlk/<you> in this project's origin. Without the flag,
                            git config talaka.sync.mode decides; on a first
                            interactive install you are asked. Already synced:
                            refreshed, never undone (tlk sync disable does that).
    --sync-remote=URL       The repo for --sync=personal.
    --sync-branch=NAME      Override the branch name.

    --artefacts-dir=NAME    Keep all kit state in NAME/ instead of .tlk/ (a relative
                            path inside the project). Saved as ARTEFACTS_DIR in
                            .claude/settings.local.json → env, so every later tool
                            and agent call follows it. Refuses if kit state already
                            lives elsewhere — move it first.

    --tune                  After install, probe the project (stack, frameworks,
                            test/build commands, conventions) and write
                            .tlk/PROJECT_PROFILE.md so agents can self-tune.
                            Calls `talaka/shared/project/tools/probe-project.sh --force`.
    --no-tune               Skip the probe step (default).

    --help, -h              Show this help and exit.

  INTERACTIVE CONFLICT PROMPT
    When a managed path already exists:
      s  skip this file
      o  overwrite this file
      a  overwrite all remaining files
      r  skip rest (this file and every later conflict)
      d  show diff (current vs. incoming) — only when both are plain files

  NEXT ACTION
    When the run leaves work that needs judgement — fill in .tlk/PROJECT.md,
    bring a PROJECT.md template change into your copy, merge a kit update into a
    file you edited — the output ends with an [AGENT ACTION REQUIRED] prompt
    between two scissor lines. An agent that ran this script does it with its
    own tools; if you ran it yourself, paste that text into your coding agent's
    chat (any agent: Claude Code, Codex, Cursor, …).

  AGENT INVOCATION
    talaka/shared/lifecycle/tools/init.sh --non-interactive

  EXAMPLES
    talaka/shared/lifecycle/tools/init.sh                          # interactive
    talaka/shared/lifecycle/tools/init.sh --non-interactive        # CI / agent
    talaka/shared/lifecycle/tools/init.sh --skip-all               # keep all existing kit paths

EOF
}

# ---------------------------------------------------------------------------
# Conflict resolution (init-only)
# ---------------------------------------------------------------------------
OVERWRITE_ALL=false
SKIP_ALL=false
ask_conflict() {
  local label="$1"
  local current="${2:-}"   # existing file path (for diff)
  local incoming="${3:-}"  # new/kit file path (for diff)
  if $OVERWRITE_ALL; then return 0; fi
  if $SKIP_ALL; then return 1; fi
  if [ ! -t 0 ]; then return 1; fi
  local _can_diff=false
  [ -n "$current" ] && [ -n "$incoming" ] && [ -f "$current" ] && [ -f "$incoming" ] && _can_diff=true
  while true; do
    printf "  ${YELLOW}exists${RESET} %s — " "$label"
    if $_can_diff; then
      printf "[${BOLD}s${RESET}]kip  [${BOLD}o${RESET}]verwrite  overwrite [${BOLD}a${RESET}]ll  skip [${BOLD}r${RESET}]est  [${BOLD}d${RESET}]iff  "
    else
      printf "[${BOLD}s${RESET}]kip  [${BOLD}o${RESET}]verwrite  overwrite [${BOLD}a${RESET}]ll  skip [${BOLD}r${RESET}]est  "
    fi
    read -r -n1 choice
    printf '\n'
    case "$choice" in
      o|O) return 0 ;;
      a|A) OVERWRITE_ALL=true; return 0 ;;
      r|R) SKIP_ALL=true; return 1 ;;
      s|S|"") return 1 ;;
      d|D) $_can_diff && kit_render_diff "$current" "$incoming" || true ;;
      *) ;;
    esac
  done
}

# Prompt shown when a 3-way merge (install-helpers) hits a real overlap. Sets the
# global MERGE_DECISION to: merged | ours | theirs | skip. Honours overwrite-all /
# skip-rest, and falls back to "skip" with no TTY.
MERGE_DECISION="skip"
ask_merge_conflict() {
  local label="$1" merged="$2"
  MERGE_DECISION="skip"
  if $OVERWRITE_ALL; then MERGE_DECISION="theirs"; return; fi
  if $SKIP_ALL;      then MERGE_DECISION="skip";   return; fi
  if [ ! -t 0 ];     then MERGE_DECISION="skip";   return; fi
  while true; do
    printf "  ${YELLOW}conflict${RESET} %s — kit update overlaps your local edits.\n" "$label"
    printf "  [${BOLD}k${RESET}]eep merged (markers)  take-[${BOLD}o${RESET}]urs  take-[${BOLD}t${RESET}]heirs  [${BOLD}d${RESET}]iff  [${BOLD}s${RESET}]kip  "
    read -r -n1 choice
    printf '\n'
    case "$choice" in
      k|K) MERGE_DECISION="merged"; return ;;
      o|O) MERGE_DECISION="ours";   return ;;
      t|T) MERGE_DECISION="theirs"; return ;;
      s|S|"") MERGE_DECISION="skip"; return ;;
      d|D) [ -f "$merged" ] && kit_render_conflict "$merged" || true ;;
      *) ;;
    esac
  done
}

MODE=""
NON_INTERACTIVE=false
TUNE=false
AUTORESEARCH=""  # "yes" | "no" | "" (auto-detect)
MEMORY_HOOK=""   # "yes" | "no" | "" (ask)
# Default-on add-ons; --no-* skips installing them (it does not remove an
# existing one — kit.sh components or the tool's --remove does that).
WITH_STATUSLINE=true
WITH_OUTPUT_STYLE=true
WITH_ENV=true
WITH_CLI=true
CLI_ARGS=()

for arg in "$@"; do
  case "$arg" in
    --help|-h)                       show_help; exit 0 ;;
    --force|--overwrite-all)         MODE="force" ;;
    --skip|--skip-all)               MODE="skip" ;;
    --non-interactive|-n|--yes|-y)   NON_INTERACTIVE=true ;;
    --ide=*)
      err "--ide=* was removed; talaka now installs a single Claude-shaped layout."
      err "Cursor, GitHub Copilot and other workspace-aware IDEs read AGENTS.md."
      err "See CHANGELOG.md. Re-run without --ide=."
      exit 2
      ;;
    --tune)                          TUNE=true ;;
    --no-tune)                       TUNE=false ;;
    --with-autoresearch)             AUTORESEARCH="yes" ;;
    --no-autoresearch)               AUTORESEARCH="no" ;;
    --with-hook)                     MEMORY_HOOK="yes" ;;
    --no-hook)                       MEMORY_HOOK="no" ;;
    --no-statusline)                 WITH_STATUSLINE=false ;;
    --no-output-style)               WITH_OUTPUT_STYLE=false ;;
    --no-env)                        WITH_ENV=false ;;
    --no-cli)                        WITH_CLI=false ;;
    --no-path)                       CLI_ARGS+=(--no-path) ;;
    --artefacts-dir=*)               ;;  # handled before lib.sh was sourced
    --sync=*|--sync-remote=*|--sync-branch=*) ;;  # handled before migrations (sync.sh auto)
  esac
done

# No args + no TTY → agent discovered the script; show help so it knows what to
# pass next. Nothing was installed, so this must not look like success.
if [ $# -eq 0 ] && [ ! -t 0 ] && [ ! -t 1 ]; then
  show_help
  printf 'init.sh: no TTY and no arguments — nothing installed. Re-run with --non-interactive.\n' >&2
  exit 2
fi

# Optional features whose tools are missing are never enabled — a half-set-up
# feature fails later, quietly (a statusline without jq is one line of error
# text). Say up front what the missing tools rule out; the summary repeats it.
_blocked_list="" _missing_tools=""
for _f in $KIT_FEATURES; do
  [ "$_f" = artefacts-dir ] && continue   # handled above, with its own refusal
  if ! _m=$(kit_feature_missing "$_f"); then
    _blocked_list+="${_blocked_list:+, }$_f"
    for _t in $_m; do
      case " $_missing_tools " in *" $_t "*) ;; *) _missing_tools+="${_missing_tools:+ }$_t" ;; esac
    done
  fi
done
if [ -n "$_missing_tools" ]; then
  warn "Missing: $_missing_tools — these features stay off: $_blocked_list."
  warn "Install with $SUBMODULE_DIR/shared/lifecycle/tools/doctor.sh --install $_missing_tools, then re-run init.sh."
fi
unset _f _m _t _blocked_list _missing_tools

# feature_ready KEY LABEL [requested] → 0 when every tool KEY needs is present.
# Otherwise return 1, and — when the user explicitly asked for it — say that the
# request was not honoured and why.
feature_ready() {
  local missing
  missing=$(kit_feature_missing "$1") && return 0
  [ "${3:-}" = requested ] && warn "$2 not enabled — needs $missing (install: $SUBMODULE_DIR/shared/lifecycle/tools/doctor.sh --install $missing)"
  return 1
}

# --non-interactive implies skip-existing (safe default: don't overwrite without being asked)
if $NON_INTERACTIVE && [ -z "$MODE" ]; then MODE="skip"; fi

if [ "$MODE" = "force" ]; then OVERWRITE_ALL=true; fi

should_overwrite() {
  local label="$1"
  local current="${2:-}"
  local incoming="${3:-}"
  if [ "$MODE" = "skip" ]; then
    skip "$label (use --force or --overwrite-all to overwrite)"
    return 1
  fi
  if $SKIP_ALL; then
    skip "$label (skip rest)"
    return 1
  fi
  ask_conflict "$label" "$current" "$incoming"
}

# install_kit_copy_file and install_kit_copy_tree live in install-helpers.sh.

# refresh_managed_block LABEL FILE EXTRACT_FN REPLACE_FN RENDER_FN [RENDER_ARGS…]
# Everything between a managed block's markers belongs to the kit, so it is
# never asked about (whatever --skip / --force say): an identical block is left
# alone, a different one is replaced where it stands. Line endings are ignored
# in the comparison so a CRLF checkout is not rewritten on every run.
refresh_managed_block() {
  local label="$1" file="$2" extract_fn="$3" replace_fn="$4"; shift 4
  local want have tmp rc=0
  want=$("$@")
  have=$("$extract_fn" "$file")
  if [ "${have//$'\r'/}" = "$want" ]; then
    info "$label (managed block up to date)"
    return 0
  fi
  tmp=$(kit_mktemp "tlk-block") || return 1
  printf '%s\n' "$want" > "$tmp"
  "$replace_fn" "$file" "$tmp" || rc=$?
  rm -f "$tmp"
  if [ "$rc" -eq 0 ]; then
    success "$label (managed block refreshed)"
  else
    warn "$label: managed block has a start marker but no end marker — left as is."
    info "Fix the markers by hand, or remove the block with teardown.sh and re-run init."
  fi
}

# ---------------------------------------------------------------------------
# Managed include block — entry-point files (CLAUDE.md and AGENTS.md)
#
# Behaviour matrix:
#   file missing                → write a small stub with the include block
#   file present, block missing → append the block (existing content kept)
#   file present, block present → refresh the block in place when it differs
#                                 (no prompt — the block is kit-owned)
# ---------------------------------------------------------------------------
install_pipeline_include() {
  local label="$1" dest_rel="$2"
  local dest="$PROJECT_ROOT/$dest_rel"
  local block_sha

  if [ -f "$dest" ]; then
    if talaka_block_present "$dest"; then
      refresh_managed_block "$label" "$dest" talaka_block_extract talaka_block_replace \
        talaka_block_render "$PIPELINE_REL"
      block_sha=$(kit_sha256_string "$(talaka_block_render "$PIPELINE_REL")")
      manifest_set_hash "$dest_rel" "block:$block_sha"
    else
      talaka_block_append "$dest" "$PIPELINE_REL"
      block_sha=$(kit_sha256_string "$(talaka_block_render "$PIPELINE_REL")")
      manifest_set_hash "$dest_rel" "block:$block_sha"
      success "$label (block appended; existing content preserved)"
    fi
    return 0
  fi

  talaka_block_write_stub "$dest" "$PIPELINE_REL"
  block_sha=$(kit_sha256_string "$(talaka_block_render "$PIPELINE_REL")")
  manifest_set_hash "$dest_rel" "stub:$(kit_sha256_file "$dest")"
  success "$label (created with include block)"
}

# ---------------------------------------------------------------------------
# Claude-shaped skill install (.claude/skills/<name>/)
# ---------------------------------------------------------------------------
link_claude_skills() {
  header "Skills (.claude/skills/)"

  local skill_dir name skill_file src_dir rel
  for skill_dir in "$SCRIPT_DIR/skills/"*/; do
    [ -d "$skill_dir" ] || continue
    name=$(basename "$skill_dir")
    skill_file="${skill_dir}SKILL.md"
    [ -f "$skill_file" ] || continue
    src_dir="${skill_dir%/}"
    rel=".claude/skills/$name"
    install_kit_copy_tree ".claude/skills/$name" "$rel" "$src_dir" || true
  done
  kit_retire_renamed_copies
}

# ---------------------------------------------------------------------------
# Goal loop (.claude/loop.md)
#
# The feature pipeline covers "build this thing". The goal loop covers
# everything else the kit can do and rarely gets asked to — mapping, drift
# audits, research, the Veles ratchet. The entry point is Claude Code's
# bundled /loop: with no prompt it runs .claude/loop.md each iteration. The
# kit ships the protocol only, never a /loop or /goal command that would shadow
# the built-ins.
# ---------------------------------------------------------------------------
install_goal_loop() {
  header "Goal loop (.claude/loop.md)"

  local loop_src="$SCRIPT_DIR/templates/loop.md.template"
  if [ -f "$loop_src" ]; then
    install_kit_copy_file ".claude/loop.md" ".claude/loop.md" "$loop_src" || true
  else
    warn "templates/loop.md.template missing — skipping goal loop."
  fi
}

# ---------------------------------------------------------------------------
# Main setup: agents + skills + entry-point files
# ---------------------------------------------------------------------------
setup_kit() {
  header "Agents (.claude/agents/)"

  local agent name rel
  for agent in "$SCRIPT_DIR/agents/"*.md; do
    [ -e "$agent" ] || continue
    name=$(basename "$agent")
    rel=".claude/agents/$name"
    install_kit_copy_file ".claude/agents/$name" "$rel" "$agent" || true
  done

  link_claude_skills
  install_goal_loop

  header "Entry-point files (managed include blocks)"
  install_pipeline_include "CLAUDE.md" "CLAUDE.md"
  install_pipeline_include "AGENTS.md" "AGENTS.md"
}

# ---------------------------------------------------------------------------
# .tlk/ (canonical home for PIPELINE.md and PROJECT.md)
# ---------------------------------------------------------------------------
setup_artefacts_dir() {
  header "$ARTEFACTS_NAME/ (pipeline + project config)"
  mkdir -p "$ARTEFACTS"

  # PIPELINE.md — kit-managed copy of the template, refreshed on update.
  install_kit_copy_file "$PIPELINE_REL" "$PIPELINE_REL" "$PIPELINE_TEMPLATE" || true

  # PROJECT.md — copied once from the template; thereafter it is YOURS. It is
  # *expected* to diverge from the template (holding your project's config is its
  # whole purpose), so we never prompt to overwrite it on update — that question
  # has only one sensible answer. It is kept on every run and reset only by an
  # explicit --force / --overwrite-all (OVERWRITE_ALL).
  if [ -f "$PROJECT_TARGET" ] && ! $OVERWRITE_ALL; then
    info "$PROJECT_REL (kept — your edits preserved)"
    project_template_track
  else
    local _how=""
    [ -f "$PROJECT_TARGET" ] && _how=" (reset from template — --force)"
    cp "$PROJECT_TEMPLATE" "$PROJECT_TARGET"
    project_md_point_at_artefacts
    manifest_set_hash "$PROJECT_REL" "$(kit_sha256_file "$PROJECT_TARGET")"
    # The new copy IS the template: in step, nothing pending.
    kit_base_write "$PROJECT_REL" "$PROJECT_TEMPLATE"
    rm -f "$PROJECT_TEMPLATE_PENDING"
    success "$PROJECT_REL$_how"
    FRESH_PROJECT_MD=true
  fi
}

# A kept PROJECT.md is yours, so a template change is never applied by
# overwriting it — and a text merge cannot tell a field's placeholder from your
# value. Applying it is judgement work, handed to the agent as a next action.
#
# .base/<PROJECT_REL> holds the template the copy was last brought in step with.
# When the template moves on, that old template is parked at
# .conflicts/<PROJECT_REL>.oldtemplate (unless an earlier, still unapplied one
# is parked there already — it stays, so one diff covers every unapplied
# change) and the base advances. The next action stays pending until the agent
# applies the diff and deletes the parked file.
project_template_track() {
  local base; base=$(kit_base_path "$PROJECT_REL")
  if [ -f "$base" ] && cmp -s "$base" "$PROJECT_TEMPLATE"; then return 0; fi
  if [ ! -e "$PROJECT_TEMPLATE_PENDING" ]; then
    if [ -f "$base" ]; then
      mkdir -p "${PROJECT_TEMPLATE_PENDING%/*}"
      cp "$base" "$PROJECT_TEMPLATE_PENDING"
    else
      # Installed by a kit that kept no snapshot — only the template's hash.
      # Same hash: in step. Otherwise the old template is unknown, so all of
      # the current one counts as new (an empty old side).
      local _saved _cur
      _saved=$(kit_cfg_get PROJECT_SHA 2>/dev/null || true)
      _cur=$(kit_sha256_file "$PROJECT_TEMPLATE" 2>/dev/null || true)
      if [ -z "$_saved" ] || [ "$_saved" != "$_cur" ]; then
        mkdir -p "${PROJECT_TEMPLATE_PENDING%/*}"
        : > "$PROJECT_TEMPLATE_PENDING"
      fi
    fi
  fi
  kit_base_write "$PROJECT_REL" "$PROJECT_TEMPLATE"
}

# A fresh PROJECT.md comes from the template, which names the default location.
# For a relocated install, point its "Artifacts directory" field (read by
# agents) at the real one. Bash expansion, not sed: the path holds '/'.
project_md_point_at_artefacts() {
  [ "$ARTEFACTS_NAME" != "$KIT_ARTEFACTS_DEFAULT" ] || return 0
  local line out=""
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      "- **Artifacts directory:**"*) line="- **Artifacts directory:** \`$ARTEFACTS_NAME/\`" ;;
      "> Lives at \`$KIT_ARTEFACTS_DEFAULT/PROJECT.md\`"*) line="${line/\`$KIT_ARTEFACTS_DEFAULT\/PROJECT.md\`/\`$ARTEFACTS_NAME/PROJECT.md\`}" ;;
    esac
    out+="$line"$'\n'
  done < "$PROJECT_TARGET"
  printf '%s' "$out" > "$PROJECT_TARGET"
}

# ---------------------------------------------------------------------------
# .gitignore — one per directory the kit writes into (see lib.sh). The
# project's root .gitignore is never touched.
#
# Behaviour matrix (per file):
#   file missing                → create it; the block also ignores the file
#   file present, block missing → append the block (the file is the team's)
#   file present, block present → refresh the block in place when it differs
# ---------------------------------------------------------------------------
install_nested_gitignore() {
  local label="$1" file="$2" scope="$3" self=false

  if [ -f "$file" ] && talaka_gitignore_present "$file"; then
    talaka_gitignore_owns_file "$file" && self=true
    refresh_managed_block "$label" "$file" talaka_gitignore_extract talaka_gitignore_replace \
      talaka_gitignore_render "$scope" "$self"
    return 0
  fi

  mkdir -p "$(dirname "$file")"
  if [ -f "$file" ]; then
    if [ -s "$file" ]; then
      local last_byte
      last_byte=$(tail -c1 "$file" 2>/dev/null || true)
      [ "$last_byte" != $'\n' ] && printf '\n' >> "$file"
      printf '\n' >> "$file"
    fi
    talaka_gitignore_render "$scope" false >> "$file"
    success "$label (managed block appended; existing entries kept)"
  else
    talaka_gitignore_render "$scope" true > "$file"
    success "$label (created)"
  fi
}

# Older kits kept one managed block in the project's root .gitignore. Strip it:
# the nested files above replace it.
migrate_root_gitignore() {
  local file="$PROJECT_ROOT/.gitignore"
  manifest_remove_entry ".gitignore"
  [ -f "$file" ] && talaka_gitignore_present "$file" || return 0
  if talaka_gitignore_strip "$file"; then
    if [ ! -s "$file" ]; then
      rm -f "$file"
      success ".gitignore (legacy managed block removed; the file held nothing else, so it is gone)"
    else
      success ".gitignore (legacy managed block removed; your entries kept)"
    fi
    info "The root .gitignore changed — commit that, or discard it if the block was never committed."
  else
    warn ".gitignore: could not strip the legacy managed block — remove it by hand."
  fi
}

setup_gitignore() {
  header ".gitignore (per-directory, managed)"
  install_nested_gitignore "$ARTEFACTS_NAME/.gitignore" "$ARTEFACTS/.gitignore" artefacts
  install_nested_gitignore ".claude/.gitignore" "$PROJECT_ROOT/.claude/.gitignore" claude
  migrate_root_gitignore
}

# ---------------------------------------------------------------------------
# Header
# ---------------------------------------------------------------------------
kit_banner "$KIT_BRAND"
info "project root: $PROJECT_ROOT"
info "kit location: $SUBMODULE_DIR/"
info "artefacts:    $ARTEFACTS_NAME/  (pipeline doc, project config, memory, features)"

# ---------------------------------------------------------------------------
# Run setups — wrapped in a manifest transaction so all SHA updates land in one
# atomic write at the end (instead of rewriting .talaka.files per entry).
# ---------------------------------------------------------------------------
FRESH_PROJECT_MD=false

manifest_begin
trap 'manifest_abort; _kit_cleanup_temps' ERR

# Always set up the artefacts dir first — it is referenced by the entry-point files.
setup_artefacts_dir

setup_kit

setup_gitignore

manifest_commit
trap _kit_cleanup_temps EXIT

# ---------------------------------------------------------------------------
# Next actions: what this run could not finish itself — filling PROJECT.md,
# applying a template change to it, merging a kit update into a file you
# edited. They need judgement, so they go to an agent: whichever one ran this
# script, or the one the user pastes them into. Printed last (print_next_actions).
# ---------------------------------------------------------------------------
if [ "$FRESH_PROJECT_MD" = true ]; then
  _act="Fill in $PROJECT_REL — the install is not finished until this passes:
     $SUBMODULE_DIR/shared/project/tools/validate-config.sh
   Required fields (Project-Specific Configuration). The kit EXECUTES these values,
   so a placeholder or prose fails; infer them from package.json, pyproject.toml,
   Cargo.toml, go.mod, Makefile, CI workflows, etc.:
     Test command    full suite, e.g. npm test, pytest, cargo test, go test ./...
                     no tests? a real check, e.g. node --check app.js, or: true
     Build command   e.g. npm run build, make, cargo build; no build step: true
     Version files   comma-separated files holding the version, or: none"
  # Hints only: probe-project.sh guesses from file names and scripts, and a
  # wrong guess written straight into PROJECT.md would pass validate-config.sh
  # while running the wrong thing. The agent checks each one before using it.
  _hints=""
  _probe="$SCRIPT_DIR/shared/project/tools/probe-project.sh"
  if [ -f "$_probe" ]; then
    _hints=$(cd "$PROJECT_ROOT" && bash "$_probe" --commands 2>/dev/null) || _hints=""
  fi
  if [ -n "$_hints" ]; then
    _act+="
   Detected in this project — hints, not answers: confirm each one (open the file,
   check the tool is a dependency, run it) before you write it:"
    while IFS=$'\t' read -r _kind _val _why; do
      case "$_kind" in
        test)    _label="Test command " ;;
        build)   _label="Build command" ;;
        version) _label="Version files" ;;
        *)       continue ;;
      esac
      _act+=$'\n'"     $_label   $_val   ($_why)"
    done <<< "$_hints"
    _act+=$'\n'"   A field with no hint here has nothing detected: infer it yourself."
  fi
  _act+="
   Fill the About section (What it is, Tech stack, Key conventions) too — optional,
   but agents get less context without it. Other optional fields may stay as they are.
   Then confirm: $SUBMODULE_DIR/kit.sh status runs (it needs stage 'ready')."
  next_action_add "$_act"
fi

if [ -e "$PROJECT_TEMPLATE_PENDING" ]; then
  _pend_rel="$ARTEFACTS_NAME/.conflicts/$PROJECT_REL.oldtemplate"
  if [ -s "$PROJECT_TEMPLATE_PENDING" ]; then
    _act="The kit's PROJECT.md template changed since $PROJECT_REL was last brought in step. See what changed:
     diff -u $_pend_rel $SUBMODULE_DIR/templates/PROJECT.md.template"
  else
    _act="The kit's PROJECT.md template may have changed (this install predates tracking it). Compare
   $PROJECT_REL with $SUBMODULE_DIR/templates/PROJECT.md.template."
  fi
  _act+="
   Bring those changes into $PROJECT_REL — new or renamed fields and sections, reworded
   guidance — keeping every value already set there; fill a new required field from the
   project like any other. Then delete $_pend_rel and run:
     $SUBMODULE_DIR/shared/project/tools/validate-config.sh"
  next_action_add "$_act"
fi

# Kit updates that met a local edit on the same lines: your copy was kept, the
# kit's version waits in .conflicts/ (install-helpers.sh). This run's and any
# earlier run's still unresolved.
if [ -d "$KIT_CONFLICTS_DIR" ]; then
  while IFS= read -r _c; do
    _crel="${_c#"$KIT_CONFLICTS_DIR"/}"
    _tgt="${_crel%.newkit}"
    _cdisp="$ARTEFACTS_NAME/.conflicts/$_crel"
    if [ -d "$_c" ]; then
      next_action_add "A kit update and your local edits changed the same lines in $_tgt/; your copy was kept.
   The kit's new version is in $_cdisp/. Merge it into $_tgt/ file by file: take the kit's
   changes and keep your edits. Then delete $_cdisp/."
    else
      next_action_add "A kit update and your local edits changed the same lines of $_tgt; your copy was kept.
   The kit's new version is $_cdisp. Merge it into $_tgt: take the kit's changes and keep
   your edits. Then delete $_cdisp."
    fi
  done < <(find "$KIT_CONFLICTS_DIR" -name '*.newkit' -prune 2>/dev/null | LC_ALL=C sort)
fi

# ---------------------------------------------------------------------------
# Write .tlk/.talaka.cfg (persist template sha + kit version + resolved
# paths so other tools/agents can read them without re-running discovery).
# ---------------------------------------------------------------------------
_pipeline_sha=$(kit_sha256_file "$PIPELINE_TEMPLATE" 2>/dev/null || true)
_project_sha=$(kit_sha256_file "$PROJECT_TEMPLATE" 2>/dev/null || true)
_kit_version=$(cd "$SCRIPT_DIR" && git rev-parse --short HEAD 2>/dev/null || true)

kit_cfg_set_many \
  INIT_DATE       "$(date +%Y-%m-%d)" \
  KIT_VERSION     "$_kit_version" \
  PIPELINE_SHA    "$_pipeline_sha" \
  PROJECT_SHA     "$_project_sha" \
  ARTEFACTS_DIR   "$ARTEFACTS_NAME" \
  KIT_ROOT        "$SCRIPT_DIR" \
  PROJECT_ROOT    "$PROJECT_ROOT" \
  SUBMODULE_DIR   "$SUBMODULE_DIR"

# Remember a non-default location so every later tool call finds it (and a
# return to the default drops the saved value).
kit_artefacts_dir_persist || true

# ---------------------------------------------------------------------------
# Project probe (--tune): write .tlk/PROJECT_PROFILE.md so agents self-tune
# ---------------------------------------------------------------------------
if $TUNE; then
  _probe="$SCRIPT_DIR/shared/project/tools/probe-project.sh"
  if [ -x "$_probe" ]; then
    info "Probing project to write $ARTEFACTS_NAME/PROJECT_PROFILE.md (--tune)…"
    _probe_args=( "--force" )
    if $NON_INTERACTIVE; then _probe_args+=( "--quick" ); fi
    if ! ( cd "$PROJECT_ROOT" && ARTEFACTS_DIR="$ARTEFACTS_NAME" "$_probe" "${_probe_args[@]}" ); then
      warn "probe-project.sh exited non-zero — PROJECT_PROFILE.md may be incomplete or missing."
    fi
  else
    info "probe-project.sh not found at $_probe — skipping --tune."
  fi
fi

# ---------------------------------------------------------------------------
# Memory tree: always initialise (idempotent, never overwrites entries)
# ---------------------------------------------------------------------------
_mem_init="$SCRIPT_DIR/memory/tools/init.sh"
if [ -x "$_mem_init" ]; then
  info "Initialising layered memory tree at $ARTEFACTS_NAME/memory/…"
  if ! ( cd "$PROJECT_ROOT" && ARTEFACTS_DIR="$ARTEFACTS_NAME" "$_mem_init" ); then
    warn "memory/tools/init.sh exited non-zero — memory tree may be missing files. Re-run: $SUBMODULE_DIR/memory/tools/init.sh"
  fi
fi

# ---------------------------------------------------------------------------
# Autoresearch: metrics system (eval-set, program.md, record-metrics.sh)
# ---------------------------------------------------------------------------
_ar_run="$SCRIPT_DIR/autoresearch/run.sh"
_ar_program="$ARTEFACTS/autoresearch/program.md"
_ar_setup=false

if [ "$AUTORESEARCH" = "no" ]; then
  _ar_setup=false
elif [ -f "$_ar_program" ]; then
  # Already initialised — refreshing its templates is harmless whatever is
  # installed; the feature is on already.
  _ar_setup=true
elif [ "$AUTORESEARCH" = "yes" ]; then
  feature_ready autoresearch "AutoResearch" requested && _ar_setup=true
elif ! feature_ready autoresearch "AutoResearch"; then
  _ar_setup=false   # not asked for, and could not be — don't offer it
else
  # Not initialised and no explicit flag — ask the user
  if $NON_INTERACTIVE; then
    info "Autoresearch not initialised (pass --with-autoresearch to enable)"
  elif [ -t 0 ]; then
    printf '\n'
    printf "  Set up ${BOLD}autoresearch${RESET} metrics system (eval-set + Veles ratchet)? [y/${BOLD}N${RESET}] "
    read -r yn; yn="${yn:-N}"
    [[ "$yn" =~ ^[Yy]$ ]] && _ar_setup=true
  fi
fi

if $_ar_setup && [ -x "$_ar_run" ]; then
  header "Autoresearch (metrics system)"
  if ( cd "$PROJECT_ROOT" && ARTEFACTS_DIR="$ARTEFACTS_NAME" "$_ar_run" --init ); then
    success "Autoresearch initialised at $ARTEFACTS_NAME/autoresearch/"
  else
    warn "autoresearch/run.sh --init exited non-zero."
    info "Re-run: $SUBMODULE_DIR/autoresearch/run.sh --init"
  fi
elif $_ar_setup && [ ! -x "$_ar_run" ]; then
  warn "autoresearch/run.sh not found at $_ar_run — skipping."
fi

# ---------------------------------------------------------------------------
# Memory maintenance hook (opt-in): a Claude Code Stop hook that runs
# memory/tools/tick.sh (promote + rollover) so the memory tree stays fresh
# without a cron job. We never add the hook silently — it's a choice.
# ---------------------------------------------------------------------------
_hook_install="$SCRIPT_DIR/memory/tools/memory-hook.sh"
_do_hook=false
if [ "$MEMORY_HOOK" = "no" ]; then
  _do_hook=false
elif grep -qs "memory/tools/tick.sh" "$KIT_SETTINGS_FILE" "$KIT_SETTINGS_SHARED"; then
  # Already on. memory-hook.sh refreshes it idempotently — which needs jq; without
  # it there is nothing to do (the hook itself runs without jq).
  kit_feature_missing memhook >/dev/null && _do_hook=true
elif [ "$MEMORY_HOOK" = "yes" ]; then
  feature_ready memhook "Memory Stop hook" requested && _do_hook=true
elif ! feature_ready memhook "Memory Stop hook"; then
  _do_hook=false    # not asked for, and could not be — don't offer it
else
  if $NON_INTERACTIVE; then
    info "Memory maintenance hook not installed (pass --with-hook to enable, or see docs/self-improvement.md → Scheduling)"
  elif [ -t 0 ]; then
    printf '\n'
    printf "  Install a Claude Code ${BOLD}Stop hook${RESET} to auto-run memory promote + rollover? [y/${BOLD}N${RESET}] "
    read -r yn; yn="${yn:-N}"
    [[ "$yn" =~ ^[Yy]$ ]] && _do_hook=true
  elif { : >/dev/tty; } 2>/dev/null; then
    # stdin is redirected but a controlling terminal exists — some IDE terminals
    # look like this, and a human there can still answer. An agent session looks
    # identical and never will, so the read is bounded: an unanswered prompt
    # must not wedge the install. Without the timeout `init.sh </dev/null` hangs
    # forever wherever /dev/tty opens but nobody is typing.
    printf "  Install a Claude Code Stop hook to auto-run memory promote + rollover? [y/N] " > /dev/tty
    if read -t "${TALAKA_PROMPT_TIMEOUT:-15}" -r yn < /dev/tty; then
      yn="${yn:-N}"
      [[ "$yn" =~ ^[Yy]$ ]] && _do_hook=true
    else
      printf '\n' > /dev/tty
      info "No answer — skipping the memory hook (install later: $SUBMODULE_DIR/memory/tools/memory-hook.sh)"
    fi
  fi
fi

if $_do_hook && [ -x "$_hook_install" ]; then
  header "Memory maintenance hook"
  ( cd "$PROJECT_ROOT" && "$_hook_install" ) || warn "memory-hook.sh exited non-zero."
elif $_do_hook && [ ! -x "$_hook_install" ]; then
  warn "memory-hook.sh not found at $_hook_install — skipping."
fi

# ---------------------------------------------------------------------------
# Output style: the kit is chatty by construction (a coordinator plus six
# agents and twenty skills, all narrating). "Concise" is the harness-level
# lever; the Голас block in every worker prompt is the prompt-level one.
# Only ever set when unset — a style the user picked is kept.
# ---------------------------------------------------------------------------
_os_install="$SCRIPT_DIR/shared/lifecycle/tools/install-output-style.sh"
if $WITH_OUTPUT_STYLE && [ -x "$_os_install" ] && feature_ready concise "Concise output style"; then
  ( cd "$PROJECT_ROOT" && "$_os_install" ) || warn "install-output-style.sh exited non-zero."
fi

# ---------------------------------------------------------------------------
# Kit settings: the TALAKA_* variables go into settings.local.json "env", the one
# place a setting reaches every agent tool call (shell state does not survive
# between calls). Only missing keys are added — a value you changed is kept.
# ---------------------------------------------------------------------------
_env_install="$SCRIPT_DIR/shared/lifecycle/tools/install-env.sh"
if $WITH_ENV && [ -x "$_env_install" ] && feature_ready kitenv "Kit settings (env)"; then
  ( cd "$PROJECT_ROOT" && "$_env_install" ) || warn "install-env.sh exited non-zero."
fi

# ---------------------------------------------------------------------------
# Statusline: pipeline-aware status bar for Claude Code
# ---------------------------------------------------------------------------
_sl_install="$SCRIPT_DIR/statusline/tools/install-statusline.sh"
if $WITH_STATUSLINE && [ -x "$_sl_install" ] && feature_ready statusline "Statusline"; then
  info "Configuring pipeline-aware statusline…"
  if ! ( cd "$PROJECT_ROOT" && "$_sl_install" ); then
    warn "install-statusline.sh exited non-zero — statusline not configured."
  fi
fi

# ---------------------------------------------------------------------------
# The `tlk` command: one launcher in a user bin dir for every project on this
# machine. On by default, in agent / CI mode too — it is a single file outside
# the project, never overwrites a foreign `tlk`, and needs no extra tools.
# ---------------------------------------------------------------------------
_cli_install="$SCRIPT_DIR/shared/lifecycle/tools/install-cli.sh"
if $WITH_CLI && [ -f "$_cli_install" ]; then
  header "The tlk command"
  bash "$_cli_install" ${CLI_ARGS[@]+"${CLI_ARGS[@]}"} || warn "install-cli.sh exited non-zero — run it again: $SUBMODULE_DIR/shared/lifecycle/tools/install-cli.sh"
fi

# Synced: send what this run created (PROJECT.md, the memory tree, …) to your
# other devices now rather than at the next sync.
if [ -d "$ARTEFACTS/.git" ] && [ -f "$_sync_tool" ] \
   && git -C "$ARTEFACTS" config --get remote.origin.url >/dev/null 2>&1; then
  header "Artefact sync"
  ( ARTEFACTS_DIR="$ARTEFACTS_NAME" bash "$_sync_tool" run ) \
    || warn "not synced yet — run: tlk sync   (status: tlk sync status)"
fi

# ---------------------------------------------------------------------------
# Done
# ---------------------------------------------------------------------------
printf "\n${BOLD}${GREEN}  ✓ Done.${RESET}\n\n"
printf "  ${BOLD}Layout${RESET}\n"
printf "  ${DIM}%-38s${RESET} %s\n" "Pipeline doc:"      "${CYAN}$PIPELINE_REL${RESET}"
printf "  ${DIM}%-38s${RESET} %s\n" "Project config:"    "${CYAN}$PROJECT_REL${RESET}"
printf "  ${DIM}%-38s${RESET} %s\n" "Entry points:"      "${CYAN}CLAUDE.md, AGENTS.md${RESET} (managed include blocks)"
printf "  ${DIM}%-38s${RESET} %s\n" "Agents installed:"  "${CYAN}.claude/agents/${RESET}"
printf "  ${DIM}%-38s${RESET} %s\n" "Skills installed:"  "${CYAN}.claude/skills/${RESET}"
printf "  ${DIM}%-38s${RESET} %s\n" "Goal loop:"         "${CYAN}.claude/loop.md${RESET} (default prompt of a bare ${CYAN}/loop${RESET})"
if [ "$ARTEFACTS_NAME" != "$KIT_ARTEFACTS_DEFAULT" ]; then
  printf "  ${DIM}%-38s${RESET} %s\n" "Artefacts location:" "${CYAN}$ARTEFACTS_NAME/${RESET} (saved: .claude/settings.local.json → env.ARTEFACTS_DIR)"
fi

# Optional components: what this run left in place, so the caller can report it.
_on()  { printf "${GREEN}on${RESET}   %s" "$1"; }
_off() { printf "${DIM}off${RESET}  %s" "$1"; }
printf "\n  ${BOLD}Optional components${RESET}  ${DIM}(change any time: ${SUBMODULE_DIR}/kit.sh components)${RESET}\n"
_comp() { printf "  ${DIM}%-38s${RESET} %s\n" "$1" "$2"; }
# _off_why KEY HINT [opted-out] → why a component is off: the user's own flag
# first, then missing tools, else how to enable it.
_off_why() {
  local missing
  if [ "${3:-}" != opted-out ] && ! missing=$(kit_feature_missing "$1"); then
    printf "${YELLOW}needs %s${RESET} — install: %s/shared/lifecycle/tools/doctor.sh --install %s" \
      "$missing" "$SUBMODULE_DIR" "$missing"
  else
    printf '(%s)' "$2"
  fi
}
_optout() { $1 && echo "" || echo opted-out; }
if grep -qs 'tools/statusline\.' "$KIT_SETTINGS_FILE"; then _comp "Statusline:" "$(_on '.claude/settings.local.json (statusLine)')"
else _comp "Statusline:" "$(_off "$(_off_why statusline '--no-statusline, or a statusLine of your own' "$(_optout $WITH_STATUSLINE)")")"; fi
if grep -qs '"outputStyle"[[:space:]]*:[[:space:]]*"Concise"' "$KIT_SETTINGS_FILE" "$KIT_SETTINGS_SHARED"; then _comp "Concise output style:" "$(_on 'outputStyle: Concise')"
else _comp "Concise output style:" "$(_off "$(_off_why concise '--no-output-style, or a style of your own' "$(_optout $WITH_OUTPUT_STYLE)")")"; fi
if grep -qs '"TALAKA_[A-Z_]*"[[:space:]]*:' "$KIT_SETTINGS_FILE"; then _comp "Kit settings (env):" "$(_on 'TALAKA_* in env')"
else _comp "Kit settings (env):" "$(_off "$(_off_why kitenv '--no-env' "$(_optout $WITH_ENV)")")"; fi
if grep -qs 'memory/tools/tick.sh' "$KIT_SETTINGS_FILE" "$KIT_SETTINGS_SHARED"; then _comp "Memory Stop hook:" "$(_on 'promote + rollover after each session')"
else _comp "Memory Stop hook:" "$(_off "$(_off_why memhook 'enable: --with-hook' "$([ "$MEMORY_HOOK" = no ] && echo opted-out)")")"; fi
if [ -f "$ARTEFACTS/autoresearch/program.md" ]; then _comp "AutoResearch:" "$(_on "$ARTEFACTS_NAME/autoresearch/")"
else _comp "AutoResearch:" "$(_off "$(_off_why autoresearch 'enable: --with-autoresearch' "$([ "$AUTORESEARCH" = no ] && echo opted-out)")")"; fi
if [ -d "$ARTEFACTS/.git" ] && _sync_url=$(git -C "$ARTEFACTS" config --get remote.origin.url 2>/dev/null); then
  _comp "Artefact sync:" "$(_on "$_sync_url ($(git -C "$ARTEFACTS" symbolic-ref --short -q HEAD 2>/dev/null))")"
else _comp "Artefact sync:" "$(_off '(between your devices: tlk sync)')"; fi
if _cli_at=$(bash "$_cli_install" --status 2>/dev/null); then _comp "tlk command:" "$(_on "$_cli_at")"
else _comp "tlk command:" "$(_off "$(_off_why cli '--no-cli' "$(_optout $WITH_CLI)")")"; fi
if [ -f "$ARTEFACTS/PROJECT_PROFILE.md" ]; then _comp "Project profile:" "$(_on "$ARTEFACTS_NAME/PROJECT_PROFILE.md")"
else _comp "Project profile:" "$(_off '(enable: --tune)')"; fi

printf "\n  ${BOLD}Next steps${RESET}\n"
printf "  ${DIM}%-38s${RESET} %s\n" "Start a feature:"       "${CYAN}/requirements-eliciting${RESET}"
printf "  ${DIM}%-38s${RESET} %s\n" "Start a goal loop:"     "${CYAN}/loop${RESET} (no prompt — runs .claude/loop.md)"
printf "  ${DIM}%-38s${RESET} %s\n" "Check feature status:"  "${CYAN}${SUBMODULE_DIR}/shared/project/tools/feature-status.sh${RESET}"
printf "  ${DIM}%-38s${RESET} %s\n" "Validate config:"       "${CYAN}${SUBMODULE_DIR}/shared/project/tools/validate-config.sh${RESET}"
printf "  ${DIM}%-38s${RESET} %s\n" "After submodule update:" "${CYAN}${SUBMODULE_DIR}/shared/lifecycle/tools/update.sh${RESET}"

printf "\n  ${BOLD}Removal${RESET}\n"
printf "  ${DIM}%-38s${RESET} %s\n" "Strip kit:" "${CYAN}${SUBMODULE_DIR}/shared/lifecycle/tools/teardown.sh${RESET}"
printf "  ${DIM}%-38s${RESET} %s\n" "Strip kit + remove submodule:" "${CYAN}${SUBMODULE_DIR}/shared/lifecycle/tools/teardown.sh --remove-submodule${RESET}"
printf '\n'

print_next_actions
