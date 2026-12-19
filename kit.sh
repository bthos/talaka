#!/usr/bin/env bash
# kit.sh — single entry point for all manual kit workflows.
#
# Run from the project root (the directory that contains talaka/).
# Detects the current install stage and only offers actions that make sense:
#
#   stage 0  not installed       → init + doctor
#   stage 1  installed, unconfigured (validate-config.sh fails: a required
#            PROJECT.md field is still a <placeholder>)
#                                → init + probe + edit + validate
#   stage 2  configured, idle    → start a feature, status, memory, update,
#                                  distill lessons, version bump, teardown, …
#
# This script is a launcher only — it never edits project files itself, it
# shells out to the kit's own scripts (shared/lifecycle/tools/init.sh / update.sh / teardown.sh and
# helpers under shared/<category>/tools/ + the component tools/ dirs).

set -euo pipefail

# Brand identity (kept in sync with shared/lifecycle/tools/lib.sh — change in both).
KIT_BRAND="${KIT_BRAND:-Talaka}"
KIT_SLUG="${KIT_SLUG:-talaka}"

KIT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$KIT/.." && pwd)"
# ARTEFACTS_DIR, else the location saved at install, else .tlk — exported so
# every tool launched from here lands in the same place.
# shellcheck source=shared/lifecycle/tools/artefacts-dir.sh
source "$KIT/shared/lifecycle/tools/artefacts-dir.sh"
# Which tools each optional component needs — a component whose tools are
# missing is shown as "needs …" and is never installed from here.
# shellcheck source=shared/lifecycle/tools/features.sh
source "$KIT/shared/lifecycle/tools/features.sh"
kit_resolve_artefacts_dir "$PROJECT_ROOT"
ARTEFACTS_NAME="${ARTEFACTS_DIR:-.tlk}"
ARTEFACTS_NAME="${ARTEFACTS_NAME%/}"
# Resolve ARTEFACTS_DIR: join a relative name onto the project root, but use an
# already-absolute value (POSIX /… or Windows drive X:/…) as-is. Joining an
# absolute path would double it and, on Windows, mangle the mid-path drive colon
# into a stray "D/proj/.tlk" tree. (Mirrors shared/lifecycle/tools/lib.sh.)
case "$ARTEFACTS_NAME" in
  /*) ARTEFACTS="$ARTEFACTS_NAME" ;;
  *)  if [ "${ARTEFACTS_NAME:1:1}" = ":" ]; then ARTEFACTS="$ARTEFACTS_NAME"; else ARTEFACTS="$PROJECT_ROOT/$ARTEFACTS_NAME"; fi ;;
esac
CFG="$ARTEFACTS/.${KIT_SLUG}.cfg"
PROJECT_MD="$ARTEFACTS/PROJECT.md"

cd "$PROJECT_ROOT"

# ---------------------------------------------------------------------------
# CLI arg parsing — single positional action lets CI / agents bypass the menu
# ---------------------------------------------------------------------------
# Everything after the action name is handed to that action's tool unchanged
# (`kit.sh sync --enable`, `kit.sh memory "query"`, `kit.sh init --tune`), so the
# `tlk` launcher is a full stand-in for every tool behind the menu. -n stays a
# kit.sh flag wherever it appears, as it always was.
ACTION_ARG=""
ACTION_ARGS=()
LIST_JSON=false
SHOW_HELP=false
NON_INTERACTIVE=false
for arg in "$@"; do
  if [ -n "$ACTION_ARG" ]; then
    case "$arg" in
      -n|--non-interactive) NON_INTERACTIVE=true ;;
      *) ACTION_ARGS+=("$arg") ;;
    esac
    continue
  fi
  case "$arg" in
    -h|--help|help)    SHOW_HELP=true ;;
    -n|--non-interactive) NON_INTERACTIVE=true ;;  # forwarded to init; implied when stdin is not a TTY
    --list-json)       LIST_JSON=true ;;
    -*)                printf "unknown flag: %s\n" "$arg" >&2; exit 2 ;;
    *)                 ACTION_ARG="$arg" ;;
  esac
done

# ---------------------------------------------------------------------------
# Look & feel
# ---------------------------------------------------------------------------
if [ -t 1 ]; then
  BOLD=$'\033[1m';   DIM=$'\033[2m';    RESET=$'\033[0m'
  CYAN=$'\033[36m';  GREEN=$'\033[32m'; YELLOW=$'\033[33m'
  RED=$'\033[31m';   MAGENTA=$'\033[35m'; BLUE=$'\033[34m'
  GREY=$'\033[90m'
  BG_GREEN=$'\033[42;30m'; BG_YELLOW=$'\033[43;30m'; BG_RED=$'\033[41;37m'
else
  BOLD=''; DIM=''; RESET=''
  CYAN=''; GREEN=''; YELLOW=''; RED=''; MAGENTA=''; BLUE=''; GREY=''
  BG_GREEN=''; BG_YELLOW=''; BG_RED=''
fi

banner() {
  local title="⚙  $KIT_BRAND" inner=41 pad left right ls="" rs="" i
  pad=$(( inner - ${#title} )); [ "$pad" -lt 0 ] && pad=0
  left=$(( pad / 2 )); right=$(( pad - left ))
  for ((i=0; i<left;  i++)); do ls+=" "; done
  for ((i=0; i<right; i++)); do rs+=" "; done
  printf '\n'
  printf "  %s╭─────────────────────────────────────────╮%s\n" "$BOLD$CYAN" "$RESET"
  printf "  %s│%s%s%s│%s\n" "$BOLD$CYAN" "$ls" "$title" "$rs" "$RESET"
  printf "  %s│      one menu, every workflow           │%s\n" "$BOLD$CYAN" "$RESET"
  printf "  %s╰─────────────────────────────────────────╯%s\n" "$BOLD$CYAN" "$RESET"
}

rule() { printf "  %s────────────────────────────────────────────────────────%s\n" "$DIM" "$RESET"; }

# Pause so command output stays on screen before the menu redraws over it.
pause_for_user() {
  [ -t 0 ] || return 0
  printf "\n  %spress Enter to return to the menu…%s " "$DIM" "$RESET"
  read -r _ || true
}

# ---------------------------------------------------------------------------
# Stage detection
#
# "Configured" means exactly what validate-config.sh accepts — one check, so the
# menu never says "needs config" after validate has passed. Optional fields
# (Judge command, Pace thresholds, …) left as placeholders do not hold the stage.
# ---------------------------------------------------------------------------
detect_stage() {
  if [ ! -d "$ARTEFACTS" ] || [ ! -f "$CFG" ]; then
    echo 0; return
  fi
  if [ ! -f "$PROJECT_MD" ] \
     || ! PROJECT_MD="$PROJECT_MD" bash "$KIT/shared/project/tools/validate-config.sh" --quiet >/dev/null 2>&1; then
    echo 1; return
  fi
  echo 2
}

stage_badge() {
  case "$1" in
    0) printf "%s  not installed  %s" "$BG_RED"    "$RESET" ;;
    1) printf "%s  needs config   %s" "$BG_YELLOW" "$RESET" ;;
    2) printf "%s  ready          %s" "$BG_GREEN"  "$RESET" ;;
  esac
}

stage_hint() {
  case "$1" in
    0) printf "Run %s1) init%s to install the kit into this project." "$BOLD" "$RESET" ;;
    1) printf "Run %snext%s: what is left, as a prompt for your coding agent." "$BOLD" "$RESET" ;;
    2) printf "All systems go. Pick any action below." ;;
  esac
}

print_header() {
  local stage="$1" ide=""
  banner
  printf "  %sproject%s   %s\n" "$DIM" "$RESET" "$PROJECT_ROOT"
  printf "  %skit%s       %s\n" "$DIM" "$RESET" "$KIT"
  if [ -f "$CFG" ]; then
    ide=$(grep '^IDE=' "$CFG" 2>/dev/null | cut -d= -f2- || true)
  fi
  printf "  %sIDE%s       %s\n" "$DIM" "$RESET" "${ide:-${GREY}—${RESET}}"
  printf "  %sstage%s     %b   %s\n" "$DIM" "$RESET" "$(stage_badge "$stage")" "$(stage_hint "$stage")"
  # Ready, yet something is left (a template change, a kit update to merge).
  local left=0
  if [ "$stage" -eq 2 ]; then
    left=$(bash "$KIT/shared/lifecycle/tools/next.sh" --count 2>/dev/null) || left=0
  fi
  if [ "${left:-0}" -gt 0 ] 2>/dev/null; then
    printf "  %snext%s      %s%s left to set up%s — run %snext%s for the prompt to give your agent\n" \
      "$DIM" "$RESET" "$YELLOW" "$left" "$RESET" "$BOLD" "$RESET"
  fi
  rule
}

# ---------------------------------------------------------------------------
# Action registry (declared once, filtered per stage)
#
# Row format:
#   key|min_stage|category|label|description|cmd[::arg::arg…]
#
# Multi-token commands are stored with a "::" sentinel so we can rebuild the
# argv at run time without eval. A leading "::" marks a built-in handler.
#
# This registry is the single source of truth for action metadata. docs/reference.md
# "Lifecycle scripts" table should match it — when adding/removing/renaming an
# action, also update docs/reference.md and CHANGELOG. `kit.sh --list-json` emits
# the registry as JSON so doc generators can stay in sync.
# ---------------------------------------------------------------------------
register_actions() {
  ACTIONS=()
  add() { ACTIONS+=("$1|$2|$3|$4|$5|$6"); }

  # Label: what it is, in a few plain words. Description: one sentence on what
  # you get, then the arguments it takes, if any. No internals (layers, hashes,
  # script names) unless you need them to use it.

  # ---- setup ----
  add init     0 setup "Install or refresh"               "Install the kit into this project, or refresh it. Safe to re-run: your edits are kept." \
       "::init"
  add next     1 setup "What is left to set up"           "The next action for your coding agent: fill PROJECT.md, bring in a template change, merge a kit update into a file you edited. Prints nothing when all is done; --strict exits 4 while something is left." \
       "$KIT/shared/lifecycle/tools/next.sh"
  add doctor   0 setup "Check required tools"             "Check bash 4+, git and jq, plus the optional tools. tlk doctor --install adds what is missing." \
       "$KIT/shared/lifecycle/tools/doctor.sh"
  add probe    1 setup "Detect project stack"             "Read package.json, pyproject.toml, Cargo.toml… and write $ARTEFACTS_NAME/PROJECT_PROFILE.md for the agents." \
       "$KIT/shared/project/tools/probe-project.sh::--force"
  add edit-pm  1 setup "Edit PROJECT.md"                  "Open $ARTEFACTS_NAME/PROJECT.md in \$EDITOR: stack, test and build commands, version files." \
       "::edit-project-md"
  add validate 1 setup "Check PROJECT.md"                 "Fails while PROJECT.md still has <placeholder> values." \
       "$KIT/shared/project/tools/validate-config.sh"
  add update   2 setup "Update the kit"                   "Pull the latest kit and re-run the install with your saved IDE." \
       "::update"
  add teardown 1 setup "Uninstall"                        "Remove what the kit installed. Files you changed are kept." \
       "::teardown-prompt"
  add sync     1 setup "Sync between devices"             "Keep $ARTEFACTS_NAME/ in your own git repo and sync it between machines. First run: a short wizard. Also: status, enable, disable, resolve." \
       "$KIT/shared/sync/tools/sync.sh"
  add config   1 setup "Settings"                         "Every setting, its value here and where it comes from. tlk config set <name> <value> writes it where it is read; show <name>, get, unset; --all, --changed." \
       "$KIT/shared/config/tools/config.sh"
  add components 1 setup "Optional components ▸"          "Turn add-ons on or off: statusline, AutoResearch, memory hook, the tlk command, sync, concise output." \
       "::components-menu"

  # ---- daily ----
  add status   2 daily "Feature status"                   "Where each active feature stands: spec, UX, plan, the latest handoff." \
       "$KIT/shared/project/tools/feature-status.sh"
  add watch    2 daily "Live view"                        "For a second terminal: what is running, who runs it and for how long, what waits for you. q quits." \
       "$KIT/shared/project/tools/feature-status.sh::--watch"
  add sidetask 2 daily "Side-tasks"                       "Small tracked work outside features: open, done but not committed, known gaps." \
       "$KIT/shared/side-tasks/tools/side-task.sh::status"
  add dashboard 2 daily "Open dashboard"                  "One page in the browser: what waits for you, cost, memory, history." \
       "$KIT/dashboard/tools/snapshot.sh::--open"
  add memory   2 daily "Search memory"                    "What the agents have learned. tlk memory \"<query>\"; asks for one when run from the menu." \
       "::memory-prompt"
  add why      2 daily "Why is it like this?"             "How a decision came to be and what it replaced. tlk why <word, file or mem_id>; no argument: the latest changes." \
       "$KIT/memory/tools/why.sh"

  # ---- reports ----
  add replay   2 reports "Routing check"                  "Did the coordinator follow its routing table? One line per archived feature; tlk replay <slug> for one in detail." \
       "$KIT/shared/project/tools/replay.sh::--all"
  add trace    2 reports "Requirement → test check"       "Does every acceptance criterion of a feature have a test that exists? tlk trace <feature>; the same check Bagnik's test gate runs." \
       "$KIT/shared/project/tools/trace.sh"
  add diet     2 reports "Unused parts"                   "Skills, agents and memory entries unused in the last 10 features (--features N). Removes nothing." \
       "$KIT/shared/project/tools/diet.sh"
  add price    2 reports "Unpriced models"                "Models with no price yet, each with the command that sets one for all your projects. Every model and its price: tlk price --all." \
       "$KIT/templates/autoresearch/tools/price.sh::missing"
  add issues   2 reports "Kit problems"                   "Problems agents hit in the kit itself ($ARTEFACTS_NAME/kit-issues.md), to report upstream." \
       "$KIT/shared/feedback/tools/kit-issue.sh::list::--all"

  # ---- maintenance ----
  add bump     2 maint "Bump patch version"               "X.Y.Z → X.Y.Z+1 in every file under 'Version files:' in PROJECT.md." \
       "$KIT/shared/project/tools/bump-version.sh::patch"
  add bump-min 2 maint "Bump minor version"               "X.Y.Z → X.Y+1.0, for a shipped feature." \
       "$KIT/shared/project/tools/bump-version.sh::minor"
  add distill  2 maint "Lessons into memory"              "Copy the lessons of archived features into today's memory log." \
       "$KIT/shared/learning/tools/distill-lessons.sh"
  add mem-prom 2 maint "Curate memory"                    "Move facts seen on two days into curated memory and rebuild MEMORY.md. Usually runs by itself." \
       "$KIT/memory/tools/promote.sh"
  add mem-roll 2 maint "Tidy memory"                      "Clear stale in-flight notes; fold daily logs older than 7 days into weekly ones. Usually runs by itself." \
       "$KIT/memory/tools/rollover.sh"
  add ratchet  2 maint "Prompt ratchet (agent-driven)"   "Improve agent and skill prompts by measurement, run by your coding agent through subagents — no model CLI needed. tlk ratchet start --rounds=N, then step (or a /loop), status, stop. Needs AutoResearch." \
       "$KIT/autoresearch/step.sh"
  add patches  2 maint "Review prompt patches"            "Proposed changes to agent prompts, learned from memory: accept or skip each." \
       "$KIT/shared/learning/tools/apply-patches.sh"
  add claude-check 2 maint "Audit Claude setup"           "A quick look at your local Claude Code skills, plugins and settings." \
       "$KIT/shared/audit/tools/lean-claude.sh"
}

cat_label() {
  case "$1" in
    setup)  printf "%sSetup & lifecycle%s"       "$BOLD$MAGENTA" "$RESET" ;;
    extras) printf "%sOptional components%s"     "$BOLD$GREEN"   "$RESET" ;;
    daily)  printf "%sDaily work%s"              "$BOLD$BLUE"    "$RESET" ;;
    reports) printf "%sReports%s"                "$BOLD$YELLOW"  "$RESET" ;;
    maint)  printf "%sMaintenance%s"             "$BOLD$CYAN"    "$RESET" ;;
  esac
}

CATEGORY_ORDER="setup extras daily reports maint"

# ---------------------------------------------------------------------------
# Render menu
# ---------------------------------------------------------------------------
print_menu() {
  local stage="$1"
  local i=0 row key min cat label desc current=""
  MENU_KEYS=()
  printf '\n'
  for cat in $CATEGORY_ORDER; do
    local printed_header=false
    for row in "${ACTIONS[@]}"; do
      IFS='|' read -r key min rcat label _desc _cmd <<<"$row"
      [ "$rcat" = "$cat" ] || continue
      [ "$min" -le "$stage" ] || continue
      if ! $printed_header; then
        printf "  %b\n" "$(cat_label "$cat")"
        printed_header=true
      fi
      i=$((i + 1))
      MENU_KEYS+=("$key")
      printf "    %s%2d%s  %s%-30s%s  %s%s%s\n" \
        "$BOLD$GREEN" "$i" "$RESET" "$BOLD" "$label" "$RESET" "$DIM" "$key" "$RESET"
    done
    $printed_header && printf '\n'
  done
  rule
  printf "    %sh%s  help — describe each action     %sq%s  quit\n\n" \
    "$BOLD" "$RESET" "$BOLD" "$RESET"
}

print_help() {
  local stage="$1"
  local row key min cat label desc current=""
  printf '\n  %sActions available at this stage%s\n' "$BOLD" "$RESET"
  rule
  for cat in $CATEGORY_ORDER; do
    local printed_header=false
    for row in "${ACTIONS[@]}"; do
      IFS='|' read -r key min rcat label desc _cmd <<<"$row"
      [ "$rcat" = "$cat" ] || continue
      [ "$min" -le "$stage" ] || continue
      if ! $printed_header; then
        printf "\n  %b\n\n" "$(cat_label "$cat")"
        printed_header=true
      fi
      printf "    %s%-12s%s %s\n" "$BOLD" "$key" "$RESET" "$label"
      printf "    %s%s%s\n\n" "$DIM" "$desc" "$RESET"
    done
  done
}

# ---------------------------------------------------------------------------
# Optional-components registry (multi-level submenu)
#
# Row format: key|label|install_cmd|remove_cmd|description
#   *_cmd use the same "::" argv sentinel as the action registry.
#   remove_cmd "::none" means the component has no automated removal.
# Add a component = add one row here; the submenu and status pick it up.
# ---------------------------------------------------------------------------
register_components() {
  COMPONENTS=()
  cadd() { COMPONENTS+=("$1|$2|$3|$4|$5"); }

  cadd statusline   "Statusline"           "$KIT/statusline/tools/install-statusline.sh"  "$KIT/statusline/tools/install-statusline.sh::--remove" \
       "Pipeline-aware status bar in .claude/settings.local.json (statusLine)."
  cadd metrics      "Metrics & estimates"  "$KIT/autoresearch/install-tools.sh"  "$KIT/autoresearch/install-tools.sh::--remove" \
       "Measured cost per worker, estimates from past features, receipts (.tlk/autoresearch/tools/). On by default."
  cadd autoresearch "AutoResearch (Veles)" "$KIT/autoresearch/run.sh::--init"  "::none" \
       "Eval-set + program.md + ratchet self-tuning (builds eval-set from archived features)."
  cadd memhook      "Memory Stop hook"     "$KIT/memory/tools/memory-hook.sh"         "$KIT/memory/tools/memory-hook.sh::--remove" \
       "Claude Code Stop hook: runs memory promote + rollover when a session/subagent ends."
  cadd concise      "Concise output style" "$KIT/shared/lifecycle/tools/install-output-style.sh::--force" "$KIT/shared/lifecycle/tools/install-output-style.sh::--remove" \
       "Sets outputStyle=Concise in .claude/settings.local.json — trims the coordinator's own narration."
  cadd kitenv       "Kit settings (env)"   "$KIT/shared/lifecycle/tools/install-env.sh" "$KIT/shared/lifecycle/tools/install-env.sh::--remove" \
       "Adds the TALAKA_* settings to \"env\" in .claude/settings.local.json, where agent tool calls see them."
  cadd cli          "tlk command"          "$KIT/shared/lifecycle/tools/install-cli.sh" "$KIT/shared/lifecycle/tools/install-cli.sh::--remove" \
       "A launcher in ~/.local/bin (~/bin on Git Bash): \`tlk <action>\` = talaka/kit.sh <action>, from any folder of any project with the kit."
  cadd sync         "Artefact sync"        "$KIT/shared/sync/tools/sync.sh::enable" "$KIT/shared/sync/tools/sync.sh::disable" \
       "Keep $ARTEFACTS_NAME/ in a git repo of your own (private repo, or a tlk/<you> branch) and sync it between your devices."
}

# component_installed KEY → return 0 if the component is currently active.
component_installed() {
  # The kit writes settings.local.json; older kits wrote settings.json.
  local sf=("$PROJECT_ROOT/.claude/settings.local.json" "$PROJECT_ROOT/.claude/settings.json")
  case "$1" in
    statusline)   grep -qs 'tools/statusline\.' "${sf[@]}" ;;
    metrics)      [ -f "$ARTEFACTS/autoresearch/tools/estimate.sh" ] ;;
    autoresearch) [ -f "$ARTEFACTS/autoresearch/program.md" ] ;;
    memhook)      grep -qs 'memory/tools/tick.sh' "${sf[@]}" ;;
    concise)      grep -qs '"outputStyle"[[:space:]]*:[[:space:]]*"Concise"' "${sf[@]}" ;;
    kitenv)       grep -qs '"TALAKA_[A-Z_]*"[[:space:]]*:' "${sf[@]}" ;;
    cli)          bash "$KIT/shared/lifecycle/tools/install-cli.sh" --status >/dev/null 2>&1 ;;
    sync)         [ -d "$ARTEFACTS/.git" ] ;;
    *) return 1 ;;
  esac
}

# exec_cmd_field "a::b::c" → run argv (a b c) with no eval. Shared by run_action.
# Extra args after the field are appended to the argv.
exec_cmd_field() {
  local rest="$1" head argv=(); shift
  while [ -n "$rest" ]; do
    head="${rest%%::*}"; argv+=("$head")
    [ "$head" = "$rest" ] && break
    rest="${rest#*::}"
  done
  "${argv[@]}" "$@"
}

# Run a component command from the project root with ARTEFACTS_DIR exported.
_run_component_cmd() {
  ( cd "$PROJECT_ROOT" && export ARTEFACTS_DIR="$ARTEFACTS_NAME" && exec_cmd_field "$1" )
}

components_menu() {
  if [ ! -t 0 ]; then
    printf "  %s✗%s components manager needs a TTY (run 'kit.sh components' in a terminal).\n" "$RED" "$RESET"
    return 1
  fi
  register_components
  while true; do
    local i=0 row key label inst rm desc badge
    CKEYS=()
    printf "\n  %b\n\n" "$(cat_label extras)"
    for row in "${COMPONENTS[@]}"; do
      IFS='|' read -r key label inst rm desc <<<"$row"
      i=$((i + 1)); CKEYS+=("$key")
      local needs=""
      if component_installed "$key"; then badge="${GREEN}[installed]${RESET}"
      elif ! needs=$(kit_feature_missing "$key"); then badge="${YELLOW}[needs $needs]${RESET}"
      else badge="${DIM}[off]${RESET}"; fi
      printf "    %s%2d%s  %-22s %b\n" "$BOLD$GREEN" "$i" "$RESET" "$label" "$badge"
    done
    rule
    printf "    %sb%s back    %sq%s quit    %sh%s help\n\n" "$BOLD" "$RESET" "$BOLD" "$RESET" "$BOLD" "$RESET"
    printf "  %schoice%s: " "$BOLD" "$RESET"
    local choice; read -r choice || return 0
    case "$choice" in
      ""|b|B) return 0 ;;
      q|Q)    printf "\n  %sbye.%s\n\n" "$DIM" "$RESET"; exit 0 ;;
      h|H)
        printf '\n'
        for row in "${COMPONENTS[@]}"; do
          IFS='|' read -r key label inst rm desc <<<"$row"
          printf "    %s%-14s%s %s\n    %s%s%s\n\n" "$BOLD" "$key" "$RESET" "$label" "$DIM" "$desc" "$RESET"
        done
        continue ;;
    esac

    local ckey
    if [[ "$choice" =~ ^[0-9]+$ ]]; then
      local idx=$((choice - 1))
      if [ "$idx" -lt 0 ] || [ "$idx" -ge "${#CKEYS[@]}" ]; then
        printf "  %s✗%s out of range: %s\n" "$RED" "$RESET" "$choice"; continue
      fi
      ckey="${CKEYS[$idx]}"
    else
      ckey="$choice"
    fi

    local found=""
    for row in "${COMPONENTS[@]}"; do
      IFS='|' read -r key label inst rm desc <<<"$row"
      [ "$key" = "$ckey" ] && { found=1; break; }
    done
    [ -n "$found" ] || { printf "  %s✗%s unknown component: %s\n" "$RED" "$RESET" "$ckey"; continue; }

    local act
    if component_installed "$ckey"; then
      if [ "$rm" != "::none" ]; then
        printf "  %s%s%s is %s[installed]%s — [%sr%s]emove  [%si%s] reinstall  [%sc%s]ancel: " \
          "$BOLD" "$label" "$RESET" "$GREEN" "$RESET" "$BOLD" "$RESET" "$BOLD" "$RESET" "$BOLD" "$RESET"
      else
        printf "  %s%s%s is %s[installed]%s — [%si%s] reinstall  [%sc%s]ancel: " \
          "$BOLD" "$label" "$RESET" "$GREEN" "$RESET" "$BOLD" "$RESET" "$BOLD" "$RESET"
      fi
    else
      printf "  %s%s%s is %s[off]%s — [%si%s]nstall  [%sc%s]ancel: " \
        "$BOLD" "$label" "$RESET" "$DIM" "$RESET" "$BOLD" "$RESET" "$BOLD" "$RESET"
    fi
    read -r act; printf '\n'; rule
    case "$act" in
      i|I)
        local missing=""
        if ! missing=$(kit_feature_missing "$ckey"); then
          printf "  %s✗%s %s needs %s — install it first: %s/shared/lifecycle/tools/doctor.sh --install %s\n" \
            "$RED" "$RESET" "$label" "$missing" "$KIT" "$missing"
        elif _run_component_cmd "$inst"; then printf "  %s✓%s %s installed\n" "$GREEN" "$RESET" "$label"
        else printf "  %s✗%s %s install failed\n" "$RED" "$RESET" "$label"; fi ;;
      r|R)
        if [ "$rm" = "::none" ]; then
          printf "  %s→%s %s has no automated removal (remove it manually).\n" "$YELLOW" "$RESET" "$label"
        elif _run_component_cmd "$rm"; then printf "  %s✓%s %s removed\n" "$GREEN" "$RESET" "$label"
        else printf "  %s✗%s %s remove failed\n" "$RED" "$RESET" "$label"; fi ;;
      *) printf "  %s→%s cancelled\n" "$YELLOW" "$RESET" ;;
    esac
    pause_for_user
  done
}

# ---------------------------------------------------------------------------
# Action runners
# ---------------------------------------------------------------------------
run_action() {
  local key="$1" row found="" cmd_field
  for row in "${ACTIONS[@]}"; do
    if [[ "$row" == "$key|"* ]]; then found="$row"; break; fi
  done
  [ -n "$found" ] || { printf "  %s✗%s unknown action: %s\n" "$RED" "$RESET" "$key"; return 1; }
  cmd_field="${found##*|}"

  printf "\n  %s▶ running: %s%s\n" "$CYAN" "$key" "$RESET"
  rule

  case "$cmd_field" in
    ::init|::update)
      # No TTY means nobody can answer init's prompts — and init.sh run bare
      # without one only prints its help. Agent / CI mode is the only sane choice.
      local tool="$KIT/shared/lifecycle/tools/${cmd_field#::}.sh"
      if $NON_INTERACTIVE || [ ! -t 0 ]; then
        "$tool" --non-interactive ${ACTION_ARGS[@]+"${ACTION_ARGS[@]}"}
      else
        "$tool" ${ACTION_ARGS[@]+"${ACTION_ARGS[@]}"}
      fi
      ;;
    ::edit-project-md)
      if [ ! -f "$PROJECT_MD" ]; then
        printf "  %s✗%s %s does not exist yet — run %sinit%s first.\n" \
          "$RED" "$RESET" "$PROJECT_MD" "$BOLD" "$RESET"
        return 1
      fi
      "${EDITOR:-vi}" "$PROJECT_MD"
      ;;
    ::memory-prompt)
      if [ ${#ACTION_ARGS[@]} -gt 0 ]; then
        "$KIT/memory/tools/search.sh" ${ACTION_ARGS[@]+"${ACTION_ARGS[@]}"}
        return
      fi
      if [ ! -t 0 ]; then
        printf "  %s✗%s memory action requires a TTY (or pass query as: kit.sh memory \"<query>\")\n" \
          "$RED" "$RESET"
        return 1
      fi
      local q
      read -r -p "  search query: " q
      if [ -z "$q" ]; then
        printf "  %s→%s empty query — nothing to do\n" "$YELLOW" "$RESET"
        return 0
      fi
      "$KIT/memory/tools/search.sh" "$q"
      ;;
    ::components-menu)
      components_menu
      ;;
    ::teardown-prompt)
      if [ ${#ACTION_ARGS[@]} -gt 0 ]; then
        "$KIT/shared/lifecycle/tools/teardown.sh" ${ACTION_ARGS[@]+"${ACTION_ARGS[@]}"}
        return
      fi
      if [ ! -t 0 ]; then
        # No TTY → safe default: dry-run so nothing destructive happens by accident.
        printf "  %s→%s no TTY — running teardown.sh --dry-run\n" "$YELLOW" "$RESET"
        "$KIT/shared/lifecycle/tools/teardown.sh" --dry-run
        return 0
      fi
      printf "  %sExamples:%s --dry-run | --full-clean | --remove-submodule | --yes\n" "$DIM" "$RESET"
      local extra=""
      read -r -p "  extra args (blank for none): " extra
      # Word-split the user input safely into an argv array (no eval, no $extra splicing).
      local -a teardown_args=()
      if [ -n "$extra" ]; then
        # shellcheck disable=SC2206  # we want word-splitting, not glob expansion
        IFS=' ' read -r -a teardown_args <<<"$extra"
      fi
      "$KIT/shared/lifecycle/tools/teardown.sh" "${teardown_args[@]}"
      ;;
    *)
      # split on "::" sentinel without eval
      exec_cmd_field "$cmd_field" ${ACTION_ARGS[@]+"${ACTION_ARGS[@]}"}
      ;;
  esac
}

# ---------------------------------------------------------------------------
# Top-level help + JSON dump (machine-readable for docs / generators)
# ---------------------------------------------------------------------------
print_top_help() {
  cat <<EOF
kit.sh — single entry point for all manual kit workflows.

USAGE
  talaka/kit.sh                     # interactive menu
  talaka/kit.sh <action> [args…]    # run a single action and exit; args go to its tool
  tlk <action> [args…]              # the same, from anywhere in the project (see below)
  talaka/kit.sh init -n             # install in agent / CI mode (no prompts)
  talaka/kit.sh --list-json         # dump action registry as JSON
  talaka/kit.sh --help              # this help (also: tlk help)

ACTIONS — tlk <action> [args…]  (the menu offers only what fits the install stage)
EOF
  local row key min rcat label desc cat line first
  for cat in $CATEGORY_ORDER; do
    first=true
    for row in "${ACTIONS[@]}"; do
      IFS='|' read -r key min rcat label desc _cmd <<<"$row"
      [ "$rcat" = "$cat" ] || continue
      if $first; then
        printf '\n  %s\n' "$(cat_label "$cat" | sed $'s/\033\\[[0-9;]*m//g')"
        first=false
      fi
      # Wrap the description under its own column: key left, text from col 18.
      first_line=true
      while IFS= read -r line; do
        if $first_line; then printf "    %-13s %s\n" "$key" "$line"; first_line=false
        else printf "    %-13s %s\n" "" "$line"; fi
      done < <(printf '%s\n' "$desc" | fold -s -w 62 | sed 's/ *$//')
    done
  done
  cat <<'EOF'

STAGES
  0  not installed   → 'init' and 'doctor' are offered
  1  needs config    → init, next, doctor, probe, edit-pm, validate, teardown, sync, config, components
  2  ready           → all actions

  'components' opens a sub-menu of optional add-ons (statusline, AutoResearch,
  memory Stop hook) with live [installed]/[off] status — install or remove each.

THE tlk COMMAND
  init installs a small launcher, `tlk`, into ~/.local/bin (~/bin on Git Bash)
  — skip it with --no-cli. It finds the kit from the current folder upwards,
  so `tlk status`, `tlk sync` or `tlk memory "query"` work from any subfolder
  of any project with the kit. Manage it under 'components' (cli). On Windows
  it works in PowerShell and cmd too (tlk.cmd + your user PATH; --no-path skips
  the PATH change).

NOTES
  Single-action mode auto-detects no-TTY and refuses interactive prompts
  (memory search, teardown extra-args) instead of hanging. 'init' and
  'update' without a TTY, or with -n / --non-interactive, run init.sh in
  --non-interactive mode.

  Stage 2 means validate-config.sh passes: only Test command, Build command
  and Version files are required.
EOF
}

print_list_json() {
  printf '['
  local first=true row key min cat label desc
  for row in "${ACTIONS[@]}"; do
    IFS='|' read -r key min cat label desc _cmd <<<"$row"
    if $first; then first=false; else printf ','; fi
    # JSON-escape backslashes and quotes in label/desc
    local esc_label esc_desc
    esc_label=${label//\\/\\\\}; esc_label=${esc_label//\"/\\\"}
    esc_desc=${desc//\\/\\\\};   esc_desc=${esc_desc//\"/\\\"}
    printf '\n  {"key":"%s","min_stage":%s,"category":"%s","label":"%s","description":"%s"}' \
      "$key" "$min" "$cat" "$esc_label" "$esc_desc"
  done
  printf '\n]\n'
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
register_actions

if $SHOW_HELP; then print_top_help; exit 0; fi
if $LIST_JSON;  then print_list_json; exit 0; fi

# Single-action mode: skip the menu entirely.
if [ -n "$ACTION_ARG" ]; then
  STAGE=$(detect_stage)
  # Validate the action exists at all and is allowed at the current stage.
  found_row=""
  for row in "${ACTIONS[@]}"; do
    IFS='|' read -r key min _cat _label _desc _cmd <<<"$row"
    if [ "$key" = "$ACTION_ARG" ]; then found_row="$row"; found_min="$min"; break; fi
  done
  if [ -z "$found_row" ]; then
    printf "kit.sh: unknown action '%s' (try --help)\n" "$ACTION_ARG" >&2
    exit 2
  fi
  if [ "$found_min" -gt "$STAGE" ]; then
    printf "kit.sh: action '%s' requires stage >= %s (current: %s)\n" \
      "$ACTION_ARG" "$found_min" "$STAGE" >&2
    # Installed but not finished: say what is left, not just "no".
    if [ "$STAGE" -ge 1 ]; then
      bash "$KIT/shared/lifecycle/tools/next.sh" >&2 || true
    fi
    exit 3
  fi
  run_action "$ACTION_ARG"
  exit $?
fi

# No action arg → interactive menu requires a TTY.
if [ ! -t 0 ] || [ ! -t 1 ]; then
  printf "kit.sh: no TTY — pass an action name (e.g. 'kit.sh status') or --help\n" >&2
  exit 2
fi

while true; do
  STAGE=$(detect_stage)
  print_header "$STAGE"
  print_menu "$STAGE"

  printf "  %schoice%s [number / key / h / q]: " "$BOLD" "$RESET"
  read -r choice || exit 0

  case "$choice" in
    ""|q|Q) printf "\n  %sbye.%s\n\n" "$DIM" "$RESET"; exit 0 ;;
    h|H)    print_help "$STAGE"; pause_for_user; continue ;;
  esac

  if [[ "$choice" =~ ^[0-9]+$ ]]; then
    idx=$((choice - 1))
    if [ "$idx" -lt 0 ] || [ "$idx" -ge "${#MENU_KEYS[@]}" ]; then
      printf "  %s✗%s out of range: %s\n" "$RED" "$RESET" "$choice"
      continue
    fi
    chosen_key="${MENU_KEYS[$idx]}"
  else
    chosen_key="$choice"
  fi

  if run_action "$chosen_key"; then
    rule
    printf "  %s✓ done%s — re-detecting stage…\n" "$GREEN" "$RESET"
  else
    rule
    printf "  %s✗ action failed: %s%s\n" "$RED" "$chosen_key" "$RESET"
  fi
  pause_for_user
done
