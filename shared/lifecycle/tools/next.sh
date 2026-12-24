#!/usr/bin/env bash
# next.sh — what is left to finish setting up the kit in this project, as ONE
# prompt for a coding agent. Usage (from anywhere in the project):
#
#   talaka/shared/lifecycle/tools/next.sh            print the prompt (nothing when done)
#   talaka/shared/lifecycle/tools/next.sh --count    print only how many actions are left
#   talaka/shared/lifecycle/tools/next.sh --strict   as the default, but exit 4 when any are left
#
# Every action is worked out from the files on disk — there is no list to keep
# in step — so one disappears exactly when its work is done:
#
#   PROJECT.md fails validate-config.sh        → fill in its required fields
#   .conflicts/<PROJECT.md>.oldtemplate exists → bring the template change into it
#   .conflicts/**/*.newkit exists              → merge a kit update into your copy
#   an installed kit file holds <<<<<<< lines  → resolve the conflict markers
#
# The work needs judgement, so it goes to an agent: the one that ran init.sh /
# update.sh / this script does it; a user in a shell pastes the text between
# the scissor lines into their agent's chat. No agent CLI is ever spawned.
# init.sh ends with this; `kit.sh next`, `kit.sh status`, the statusline and
# the managed CLAUDE.md / AGENTS.md block point at it.

set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "$0")" && pwd)/lib.sh"

MODE=print
STRICT=false
for arg in "$@"; do
  case "$arg" in
    --count)   MODE=count ;;
    --strict)  STRICT=true ;;
    --help|-h) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "next.sh: unknown argument: $arg" >&2; exit 2 ;;
  esac
done

PROJECT_REL="$ARTEFACTS_NAME/PROJECT.md"
PROJECT_MD="$PROJECT_ROOT/$PROJECT_REL"
PENDING_TEMPLATE="$KIT_CONFLICTS_DIR/$PROJECT_REL.oldtemplate"
VALIDATE="$SCRIPT_DIR/shared/project/tools/validate-config.sh"

ACTIONS=()
# add TEXT — first line is the action; continuation lines are indented three
# spaces to sit under its number.
add() { ACTIONS+=("$1"); }

# Not installed here: nothing to finish, and nothing to say.
[ -f "$KIT_CFG" ] || { [ "$MODE" = count ] && echo 0; exit 0; }

# --- 1. PROJECT.md required fields ------------------------------------------
_validate_out=""
if [ ! -f "$PROJECT_MD" ]; then
  add "$PROJECT_REL is missing. Re-create it from the template:
     $SUBMODULE_DIR/shared/lifecycle/tools/init.sh --non-interactive
   then fill it in (run $SUBMODULE_DIR/shared/lifecycle/tools/next.sh again for how)."
elif ! _validate_out=$(cd "$PROJECT_ROOT" && PROJECT_MD="$PROJECT_MD" bash "$VALIDATE" 2>&1); then
  if [ "$MODE" = count ]; then
    add "fill"
  else
    _act="Fill in $PROJECT_REL — the setup is not finished until this passes:
     $SUBMODULE_DIR/shared/project/tools/validate-config.sh"
    _missing=$(printf '%s\n' "$_validate_out" | grep '^  MISSING' || true)
    if [ -n "$_missing" ]; then
      _act+=$'\n'"   Still placeholders:"
      while IFS= read -r _l; do _act+=$'\n'"   $_l"; done <<< "$_missing"
    fi
    _act+="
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
    add "$_act"
  fi
fi

# --- 2. PROJECT.md template change (parked by init.sh) ----------------------
if [ -e "$PENDING_TEMPLATE" ]; then
  _pend_rel="$ARTEFACTS_NAME/.conflicts/$PROJECT_REL.oldtemplate"
  if [ -s "$PENDING_TEMPLATE" ]; then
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
  add "$_act"
fi

# --- 3. Kit updates that met a local edit (install-helpers.sh) --------------
if [ -d "$KIT_CONFLICTS_DIR" ]; then
  while IFS= read -r _c; do
    [ -n "$_c" ] || continue
    _crel="${_c#"$KIT_CONFLICTS_DIR"/}"
    _tgt="${_crel%.newkit}"
    _cdisp="$ARTEFACTS_NAME/.conflicts/$_crel"
    if [ -d "$_c" ]; then
      add "A kit update and your local edits changed the same lines in $_tgt/; your copy was kept.
   The kit's new version is in $_cdisp/. See both sides:
     $SUBMODULE_DIR/shared/lifecycle/tools/update.sh --resolve --diff $_tgt
   Merge it into $_tgt/ file by file: take the kit's changes and keep the intent of
   your edits; where the two contradict, ask the user. Then record it as settled:
     $SUBMODULE_DIR/shared/lifecycle/tools/update.sh --resolve --ours $_tgt"
    else
      add "A kit update and your local edits changed the same lines of $_tgt; your copy was kept.
   The kit's new version is $_cdisp. See both sides:
     $SUBMODULE_DIR/shared/lifecycle/tools/update.sh --resolve --diff $_tgt
   Merge it into $_tgt: take the kit's changes and keep the intent of
   your edits; where the two contradict, ask the user. Then record it as settled:
     $SUBMODULE_DIR/shared/lifecycle/tools/update.sh --resolve --ours $_tgt"
    fi
  done < <(find "$KIT_CONFLICTS_DIR" -name '*.newkit' -prune 2>/dev/null | LC_ALL=C sort)
fi

# --- 4. Conflict markers left in installed kit files (keep-merged) ----------
if [ -f "$KIT_FILES_MANIFEST" ]; then
  _marked=() _installed=()
  while IFS=$'\t' read -r _p _h; do
    [ -n "$_p" ] && [ -e "$PROJECT_ROOT/$_p" ] || continue
    [ "$_p" = "$PROJECT_REL" ] && continue   # yours; validate-config covers it
    _installed+=("$_p")
  done < "$KIT_FILES_MANIFEST"
  # One grep over everything first: with no marker anywhere, the usual case,
  # that is one process instead of one per installed file.
  if [ ${#_installed[@]} -gt 0 ] \
     && (cd "$PROJECT_ROOT" && grep -rqE '^<{7}( |$)' -- "${_installed[@]}" 2>/dev/null); then
    for _p in "${_installed[@]}"; do
      if grep -rqE '^<{7}( |$)' "$PROJECT_ROOT/$_p" 2>/dev/null; then _marked+=("$_p"); fi
    done
  fi
  for _p in ${_marked[@]+"${_marked[@]}"}; do
    add "Resolve the merge conflict markers (<<<<<<< … >>>>>>>) in $_p:
   a kit update and your local edits changed the same lines. Keep both intents."
  done
fi

# --- Output -----------------------------------------------------------------
if [ "$MODE" = count ]; then
  echo "${#ACTIONS[@]}"
elif [ ${#ACTIONS[@]} -gt 0 ]; then
  printf "${BOLD}  [AGENT ACTION REQUIRED]${RESET} Next step — the setup is not finished until this is done.\n"
  printf "  An agent ran this? Do it now. Ran it yourself? Paste the text between the\n"
  printf "  scissor lines into your coding agent's chat (Claude Code, Codex, Cursor, …).\n\n"
  printf -- '-------- 8< --------\n'
  printf 'Finish setting up the %s kit in this project (root: %s):\n\n' "$KIT_BRAND" "$PROJECT_ROOT"
  i=0
  for a in "${ACTIONS[@]}"; do
    i=$((i + 1))
    printf '%d. %s\n\n' "$i" "$a"
  done
  printf -- '-------- 8< --------\n\n'
fi

if $STRICT && [ ${#ACTIONS[@]} -gt 0 ]; then exit 4; fi
exit 0
