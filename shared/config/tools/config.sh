#!/usr/bin/env bash
# config.sh — `tlk config`: every setting the kit reads, from one place (#120).
#
# The settings stay where they are read — the places differ for a reason:
#   .claude/settings.local.json → env   scripts and hooks (Claude Code hands this
#                                       block to every tool call; terminal runs of
#                                       the kit read it too)
#   .tlk/PROJECT.md                     agents, as prose with context round it
#   .tlk/autoresearch/program.md        λ
#   prices.json                         a table: tlk price
# This tool knows which is which from shared/config/parameters.tsv, the registry
# the dashboard's Settings view also shows, and writes each where it is read.
#
# Usage (from the project root):
#   config.sh [list] [--all] [--changed]
#       Every setting you can change, its value here and where that value comes
#       from: default, a file, or an export in this shell. --all adds command-line
#       defaults and the values fixed in the kit; --changed only what differs
#       from the default.
#   config.sh get <name>      the value in effect, alone on a line
#   config.sh show <name>     value, source, default, unit, where it is set, what
#                             reads it, what it does, and how to change it
#   config.sh set <name> <value>
#       Write it where it is read: one key of the "env" block, the one line of
#       PROJECT.md (nothing else in the file moves), the λ line of program.md.
#       The value is checked against the registry's unit first.
#   config.sh unset <name>    back to the default: the env key removed, the
#                             PROJECT.md line back to the template's
#
# <name> is the registry's name — TALAKA_WATCH_INTERVAL, "Judge samples", λ — or
# a looser spelling of it: any case, - or _ for spaces, without TALAKA_
# (watch-interval, judge-samples, lambda).
#
# Which value wins, for an environment setting: an export in the shell wins for
# what you run there; settings.local.json beats settings.json, the team's file.
# Agents' tool calls and hooks get the files' value.
#
# Exit: 0 · 2 bad arguments, unknown name or a value of the wrong type · 3 this
# setting cannot be written from here (the message says how to change it), or
# jq is missing for an env write · 4 the file it lives in does not exist yet.

set -euo pipefail

_TOOLS_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../../lifecycle/tools/lib.sh
source "$_TOOLS_DIR/../../lifecycle/tools/lib.sh"

REG="$SCRIPT_DIR/shared/config/parameters.tsv"
TEMPLATE="$SCRIPT_DIR/templates/PROJECT.md.template"
PROJECT_MD="$ARTEFACTS/PROJECT.md"
CLI="${TALAKA_CLI_NAME:-tlk}"
SECTION="## Project-Specific Configuration"
# The Settings view's order (dashboard/viewer.html SET_AREAS); others go last.
AREAS=("Pipeline" "Side-tasks" "Memory" "Metrics & cost" "AutoResearch" "Pace & statusline"
       "Notifications" "Kit issues" "Dashboard" "Wiki" "Design" "Sync" "Install")

die()  { printf '%s config: %s\n' "$CLI" "$*" >&2; exit "${2:-2}"; }
fail() { printf '%s config: %s\n' "$CLI" "$1" >&2; exit "$2"; }

# ---------------------------------------------------------------------------
# The registry, one array per column.
R_NAME=() R_KIND=() R_DEF=() R_UNIT=() R_AREA=() R_SETIN=() R_READBY=() R_EFFECT=() R_MATCH=()
[ -f "$REG" ] || fail "no registry at $REG — is the kit complete?" 4
{
  read -r _
  while IFS= read -r line || [ -n "$line" ]; do
    line=${line%$'\r'}
    [ -n "$line" ] || continue
    # Split on tabs by hand: tab is IFS whitespace, so `read` would collapse an
    # empty field and shift the ones after it.
    f=() rest=$line
    while :; do f+=("${rest%%$'\t'*}"); [[ $rest == *$'\t'* ]] || break; rest=${rest#*$'\t'}; done
    while [ ${#f[@]} -lt 9 ]; do f+=(""); done
    R_NAME+=("${f[0]}") R_KIND+=("${f[1]}") R_DEF+=("${f[2]}") R_UNIT+=("${f[3]}") R_AREA+=("${f[4]}")
    R_SETIN+=("${f[5]}") R_READBY+=("${f[6]}") R_EFFECT+=("${f[7]}") R_MATCH+=("${f[8]}")
  done
} < "$REG"

# norm NAME — the loose spelling: lower case, - and _ as spaces, no "talaka ".
norm() {
  local s="${1,,}"
  s=${s//[-_]/ }
  s=${s#talaka }
  [ "$s" = lambda ] && s="λ (cost weight)"
  [ "$s" = "λ" ] && s="λ (cost weight)"
  printf '%s' "$s"
}

# find_row NAME → IDX, or exit 2 with the candidates.
find_row() {
  local want="$1" i n hits=()
  for i in "${!R_NAME[@]}"; do [ "${R_NAME[$i]}" = "$want" ] && { IDX=$i; return 0; }; done
  n=$(norm "$want")
  for i in "${!R_NAME[@]}"; do [ "$(norm "${R_NAME[$i]}")" = "$n" ] && hits+=("$i"); done
  if [ ${#hits[@]} -eq 0 ]; then   # a unique prefix: "judge sam", "watch"
    for i in "${!R_NAME[@]}"; do [[ $(norm "${R_NAME[$i]}") == "$n"* ]] && hits+=("$i"); done
  fi
  if [ ${#hits[@]} -eq 1 ]; then IDX=${hits[0]}; return 0; fi
  if [ ${#hits[@]} -gt 1 ]; then
    { printf '%s config: "%s" could be:\n' "$CLI" "$want"
      for i in "${hits[@]}"; do printf '  %s\n' "${R_NAME[$i]}"; done; } >&2
    exit 2
  fi
  die "no setting called \"$want\" — $CLI config lists them"
}

# ---------------------------------------------------------------------------
# Reading a value.

# A label as a bash ERE, literally.
ere() { local s="$1" out="" c i; for ((i = 0; i < ${#s}; i++)); do c=${s:i:1}; case "$c" in [][.*+?^\$\{\}\(\)\|\\]) out+="\\$c" ;; *) out+="$c" ;; esac; done; printf '%s' "$out"; }

# pm_line LABEL → REPLY = the PROJECT.md line for LABEL (status 1 when absent).
pm_line() {
  local re l
  re="^[[:space:]]*-[[:space:]]+\*\*$(ere "$1"):\*\*"
  [ -f "$PROJECT_MD" ] || return 1
  while IFS= read -r l || [ -n "$l" ]; do
    [[ ${l%$'\r'} =~ $re ]] && { REPLY=${l%$'\r'}; return 0; }
  done < "$PROJECT_MD"
  return 1
}

# file_of IDX → the file a "file" row lives in, under this project's artefacts.
file_of() { local s="${R_SETIN[$1]}"; s=${s#.tlk/}; printf '%s/%s' "$ARTEFACTS" "$s"; }
# The registry's match column is written for JavaScript; \s is the only escape it uses.
match_re() { local m="${R_MATCH[$1]}"; printf '%s' "${m//\\s/[[:space:]]}"; }

rel() { local p="$1"; p=${p#"$PROJECT_ROOT"/}; printf '%s' "$p"; }

# value_of IDX → V (the value in effect), SRC (where it comes from), NOTE.
value_of() {
  local i=$1 name="${R_NAME[$1]}" fv="" from="" f re l
  V="${R_DEF[$i]}" SRC="default" NOTE=""
  case "${R_KIND[$i]}" in
    env)
      for f in .claude/settings.local.json .claude/settings.json; do
        [ -f "$PROJECT_ROOT/$f" ] || continue
        if fv=$(kit_saved_env_in "$PROJECT_ROOT/$f" "$name"); then from=$f; break; fi
      done
      if [ -n "$from" ]; then
        V=$fv SRC=$from
        if [ -n "${!name+x}" ] && [ "${!name}" != "$fv" ]; then
          V=${!name} SRC="export in this shell"
          NOTE="overrides $from ($fv) for what runs in this shell; agents and hooks get $fv"
        fi
      elif [ -n "${!name+x}" ]; then
        V=${!name} SRC="export in this shell"
      fi ;;
    project)
      if [ ! -f "$PROJECT_MD" ]; then SRC="default (no PROJECT.md)"
      elif ! pm_line "$name"; then SRC="default (no line in PROJECT.md)"
      else
        l=$REPLY
        if [[ $l =~ \`([^\`]*)\` ]]; then fv=${BASH_REMATCH[1]}; else fv=${l#*:\*\*}; fv=${fv# }; fi
        if [ -z "$fv" ] || [ "${fv:0:1}" = "<" ]; then SRC="default (placeholder in PROJECT.md)"
        else V=$fv SRC="$(rel "$PROJECT_MD")"; fi
      fi ;;
    file)
      f=$(file_of "$i"); re=$(match_re "$i")
      if [ -n "$re" ] && [ -f "$f" ]; then
        while IFS= read -r l || [ -n "$l" ]; do
          [[ ${l%$'\r'} =~ $re ]] && { V=${BASH_REMATCH[1]}; SRC=$(rel "$f"); break; }
        done < "$f"
      fi ;;
    flag)     SRC="command line" ;;
    constant) SRC="fixed in the kit" ;;
  esac
}

# is_default IDX — V is the registry's default (or nothing overrides it).
is_default() { case "$SRC" in default*|"command line"|"fixed in the kit") return 0 ;; esac; [ "$V" = "${R_DEF[$1]}" ]; }

# ---------------------------------------------------------------------------
# Writing a value.

# writable IDX → 0 when `set` writes it; else WHY says how to change it.
writable() {
  local i=$1 s="${R_SETIN[$1]}"
  WHY=""
  case "${R_KIND[$i]}" in
    env)
      case "$s" in
        .claude/settings.local.json*) return 0 ;;
        terminal*) WHY="it is read before any project file is: export ${R_NAME[$i]}=<value> in your shell (or your shell profile)" ;;
        "set by "*) WHY="the kit sets it itself (${s#set by }); there is nothing to choose" ;;
        "the agent's shell environment") WHY="the coding agent's shell sets it for the kit to read" ;;
        *) WHY="change it there: $s" ;;
      esac ;;
    project) return 0 ;;
    file) [ -n "${R_MATCH[$i]}" ] && return 0; WHY="edit $s" ;;
    flag) WHY="pass it on the command line: ${R_NAME[$i]} <value>" ;;
    constant) WHY="it is built into the kit ($s)" ;;
  esac
  return 1
}

# check IDX VALUE — exit 2 when VALUE does not fit the registry's unit.
check() {
  local i=$1 v="$2" u="${R_UNIT[$1]}" d="${R_DEF[$1]}" name="${R_NAME[$1]}"
  [[ $v == *$'\n'* ]] && die "$name takes one line"
  [ -n "$v" ] || die "$name: give a value — $CLI config unset $name goes back to the default"
  if [ "${R_KIND[$i]}" = project ]; then
    [[ $v == *'`'* ]] && die "$name: PROJECT.md values sit in backticks, so the value cannot hold one"
  fi
  case "$u" in
    *"|"*)
      case "|$u|" in *"|$v|"*) return 0 ;; esac
      die "$name is one of ${u//|/, } (got '$v')" ;;
    s|h|days|samples|features|runs|rounds|cycles)
      # Only where the default is a plain count: "no limit; …" is not one.
      if [[ $d =~ ^[0-9]+$ ]] && ! [[ $v =~ ^[0-9]+$ ]]; then
        die "$name is a whole number of $u (got '$v')"
      fi ;;
    '$/token'|'$/min'|'—')
      [[ $v =~ ^[0-9]+(\.[0-9]+)?$|^\.[0-9]+$ ]] || die "$name is a number${u:+ ($u)} (got '$v')" ;;
    owner/repo)
      [[ $v =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || die "$name is owner/repo (got '$v')" ;;
  esac
  if [ "$name" = "Judge samples" ] && { [ "$v" -lt 1 ] || [ "$v" -gt 15 ]; }; then
    die "Judge samples is 1..15 (got $v)"
  fi
  return 0
}

need_jq() {
  command -v jq >/dev/null 2>&1 && return 0
  printf '%s config: jq is needed to edit %s. Without it, put this in its "env" block by hand:\n' "$CLI" "$KIT_SETTINGS_REL" >&2
  [ -n "${1:-}" ] && printf '  "%s": "%s"\n' "$2" "$1" >&2
  exit 3
}

# replace_line FILE MATCH_RE NEW — rewrite the first line matching MATCH_RE as
# NEW, keeping its line ending; nothing else in the file changes. NEW_AFTER_RE
# (optional, in $AFTER) inserts NEW after the last line matching it instead,
# when no line matches.
replace_line() {
  local file="$1" re="$2" new="$3" tmp l cr done=false n=0 last=0 in=false
  tmp="$file.tmp.$$"
  if [ -n "${AFTER:-}" ] && ! grep -qE "$re" "$file" 2>/dev/null; then
    # Where to insert: after the section's last "- **Label:**" line.
    while IFS= read -r l || [ -n "$l" ]; do
      n=$((n + 1)); l=${l%$'\r'}
      if [ "$l" = "$SECTION" ]; then in=true; continue; fi
      if $in && [[ $l == "## "* ]]; then break; fi
      $in && [[ $l =~ $AFTER ]] && last=$n
    done < "$file"
    [ "$last" -gt 0 ] || fail "no \"$SECTION\" list in $(rel "$file") to add the line to" 4
    n=0
    while IFS= read -r l || [ -n "$l" ]; do
      n=$((n + 1)); cr=""; [ "${l%$'\r'}" != "$l" ] && cr=$'\r'
      printf '%s\n' "$l"
      [ "$n" -eq "$last" ] && printf '%s%s\n' "$new" "$cr"
    done < "$file" > "$tmp"
  else
    while IFS= read -r l || [ -n "$l" ]; do
      cr=""; [ "${l%$'\r'}" != "$l" ] && cr=$'\r'
      if ! $done && [[ ${l%$'\r'} =~ $re ]]; then printf '%s%s\n' "$new" "$cr"; done=true
      else printf '%s\n' "$l"; fi
    done < "$file" > "$tmp"
  fi
  # A file that ended without a newline keeps doing so.
  if [ -s "$file" ] && [ -n "$(tail -c 1 "$file")" ]; then
    printf '%s' "$(cat "$tmp")" > "$tmp.2" && mv "$tmp.2" "$tmp"
  fi
  cat "$tmp" > "$file"; rm -f "$tmp"
}

# pm_write LABEL VALUE|"" — the PROJECT.md line for LABEL; "" restores the
# template's line.
pm_write() {
  local label="$1" v="$2" re new old rest
  [ -f "$PROJECT_MD" ] || fail "no $(rel "$PROJECT_MD") yet — $CLI init writes it" 4
  re="^[[:space:]]*-[[:space:]]+\*\*$(ere "$label"):\*\*"
  if [ -z "$v" ]; then
    new=$(grep -m1 -E "$re" "$TEMPLATE" 2>/dev/null) || new=""
    if [ -z "$new" ]; then   # not a template line: drop it
      grep -qE "$re" "$PROJECT_MD" || return 0
      grep -vE "$re" "$PROJECT_MD" > "$PROJECT_MD.tmp.$$" || true
      cat "$PROJECT_MD.tmp.$$" > "$PROJECT_MD"; rm -f "$PROJECT_MD.tmp.$$"
      return 0
    fi
  else
    new="- **$label:** \`$v\`"
    # Keep what follows the value on the line (a note in the user's words).
    if pm_line "$label"; then
      old=$REPLY
      new="${old%%"- **"*}$new"     # its indent
      if [[ $old =~ \`[^\`]*\`(.*)$ ]]; then rest=${BASH_REMATCH[1]}; new+="$rest"; fi
    fi
  fi
  AFTER='^[[:space:]]*-[[:space:]]+\*\*[^*]+:\*\*' replace_line "$PROJECT_MD" "$re" "$new"
}

# file_write IDX VALUE — the line the row's match finds, with VALUE in place
# of what it captures (the capture ends the match: `^λ\s*=\s*([0-9.]+)`).
file_write() {
  local i=$1 v="$2" f re l m cap
  f=$(file_of "$i"); re=$(match_re "$i")
  [ -f "$f" ] || fail "no $(rel "$f") — ${R_AREA[$i]} is not installed here" 4
  while IFS= read -r l || [ -n "$l" ]; do
    l=${l%$'\r'}
    if [[ $l =~ $re ]]; then
      m=${BASH_REMATCH[0]} cap=${BASH_REMATCH[1]}
      replace_line "$f" "$re" "${m%"$cap"}$v${l#"$m"}"
      return 0
    fi
  done < "$f"
  fail "no line in $(rel "$f") matches ${R_MATCH[$i]} — add one: ${R_NAME[$i]%% *} = $v" 4
}

env_write() {  # env_write NAME VALUE|""
  local name="$1" v="$2"
  if [ -n "$v" ]; then
    need_jq "$v" "$name"
    kit_settings_update --arg k "$name" --arg v "$v" '.env = ((.env // {}) + {($k): $v})'
  else
    [ -f "$KIT_SETTINGS_FILE" ] || return 0
    need_jq
    kit_settings_jq "$KIT_SETTINGS_FILE" --arg k "$name" \
      'if .env then .env |= del(.[$k]) else . end | if .env == {} then del(.env) else . end'
  fi
}

# ---------------------------------------------------------------------------
# Commands.

shows() {  # shows IDX MODE — whether `list` prints the row
  case "${R_KIND[$1]}" in flag|constant) [ "$2" = all ] ;; *) return 0 ;; esac
}

cmd_list() {
  local mode=some changed=false a i any val
  while [ $# -gt 0 ]; do
    case "$1" in
      --all) mode=all ;;
      --changed) changed=true ;;
      *) die "list: unknown option $1" ;;
    esac; shift
  done
  printf '%sSettings for %s%s — the value in effect here and where it comes from.\n' "$BOLD" "$PROJECT_ROOT" "$RESET"
  local seen=" " order=() extra
  for a in "${AREAS[@]}"; do order+=("$a"); seen+="$a|"; done
  for i in "${!R_AREA[@]}"; do
    extra="${R_AREA[$i]}"
    [[ $seen == *"$extra|"* ]] || { order+=("$extra"); seen+="$extra|"; }
  done
  for a in "${order[@]}"; do
    any=false
    for i in "${!R_NAME[@]}"; do
      [ "${R_AREA[$i]}" = "$a" ] || continue
      shows "$i" "$mode" || continue
      value_of "$i"
      if $changed && is_default "$i"; then continue; fi
      $any || { printf '\n%s%s%s\n' "$BOLD$CYAN" "$a" "$RESET"; any=true; }
      val=${V:-—}
      [ -n "${R_UNIT[$i]}" ] && [ "${R_UNIT[$i]}" != "—" ] && [[ ${R_UNIT[$i]} != *"|"* ]] && [ -n "$V" ] \
        && [[ $V =~ ^[0-9.]+$ ]] && val+=" ${R_UNIT[$i]}"
      if is_default "$i"; then
        printf '  %-32s %-30s %s%s%s\n' "${R_NAME[$i]}" "$val" "$DIM" "$SRC" "$RESET"
      else
        printf '  %-32s %s%-30s%s %s\n' "${R_NAME[$i]}" "$BOLD" "$val" "$RESET" "$SRC"
      fi
      [ -z "$NOTE" ] || printf '  %-32s %s↳ %s%s\n' "" "$YELLOW" "$NOTE" "$RESET"
    done
  done
  printf '\n%s%s config show <name>%s in full · %s config set <name> <value> · %s config unset <name>\n' \
    "$DIM" "$CLI" "$RESET$DIM" "$CLI" "$CLI"
  [ "$mode" = all ] || printf '%s config --all adds command-line defaults and what is fixed in the kit.\n' "$CLI"
  printf 'Token prices are a table of their own: %s price show · %s price set <model> …%s\n' "$CLI" "$CLI" "$RESET"
}

cmd_get() {
  [ $# -eq 1 ] || die "usage: $CLI config get <name>"
  find_row "$1"; value_of "$IDX"
  printf '%s\n' "$V"
}

cmd_show() {
  [ $# -eq 1 ] || die "usage: $CLI config show <name>"
  find_row "$1"; local i=$IDX; value_of "$i"
  printf '%s%s%s\n' "$BOLD" "${R_NAME[$i]}" "$RESET"
  printf '  %-10s %s\n' "value" "${V:-—}" "from" "$SRC"
  [ -z "$NOTE" ] || printf '  %-10s %s\n' "" "$NOTE"
  printf '  %-10s %s\n' "default" "${R_DEF[$i]:-—}" "unit" "${R_UNIT[$i]:-—}" "area" "${R_AREA[$i]}" \
    "set in" "${R_SETIN[$i]}" "read by" "${R_READBY[$i]}"
  printf '\n  %s\n\n' "${R_EFFECT[$i]}"
  if writable "$i"; then
    printf '  Change it:  %s config set %s <value>\n' "$CLI" "$(q "${R_NAME[$i]}")"
    is_default "$i" || printf '  Default:    %s config unset %s\n' "$CLI" "$(q "${R_NAME[$i]}")"
  else
    printf '  Not from here: %s.\n' "$WHY"
  fi
}

q() { case "$1" in *[!A-Za-z0-9_.-]*) printf '"%s"' "$1" ;; *) printf '%s' "$1" ;; esac; }

cmd_set() {
  [ $# -eq 2 ] || die "usage: $CLI config set <name> <value>"
  find_row "$1"; local i=$IDX v="$2" name="${R_NAME[$IDX]}" where
  writable "$i" || fail "$name is not set from here: $WHY." 3
  check "$i" "$v"
  case "${R_KIND[$i]}" in
    env)     env_write "$name" "$v"; where=$KIT_SETTINGS_REL ;;
    project) pm_write "$name" "$v"; where=$(rel "$PROJECT_MD") ;;
    file)    file_write "$i" "$v"; where=$(rel "$(file_of "$i")") ;;
  esac
  success "$name = $v  ($where)"
  if [ "${R_KIND[$i]}" = env ] && [ -n "${!name+x}" ] && [ "${!name}" != "$v" ]; then
    warn "this shell exports $name=${!name}, which still wins for what you run here; agents and hooks get $v"
  fi
  [ "${R_KIND[$i]}" != env ] || info "a Claude Code session started before this reads its env at start: restart it to pick this up"
}

cmd_unset() {
  [ $# -eq 1 ] || die "usage: $CLI config unset <name>"
  find_row "$1"; local i=$IDX name="${R_NAME[$IDX]}"
  writable "$i" || fail "$name is not set from here: $WHY." 3
  case "${R_KIND[$i]}" in
    env)
      env_write "$name" ""
      if [ -f "$KIT_SETTINGS_SHARED" ] && kit_saved_env_in "$KIT_SETTINGS_SHARED" "$name" >/dev/null; then
        warn "$KIT_SETTINGS_SHARED_REL (the team's) still sets $name; that value applies now"
      fi ;;
    project) pm_write "$name" "" ;;
    file)    file_write "$i" "${R_DEF[$i]}" ;;
  esac
  value_of "$i"
  if [ "${R_DEF[$i]}" = required ]; then
    warn "$name is back to the template's placeholder, and it is required: $CLI config set $(q "$name") <value>"
  else
    success "$name → ${V:-—}, the default"
  fi
}

usage() { sed -n '2,/^set -euo/{/^set -euo/d;s/^# \{0,1\}//;p;}' "$0"; }

case "${1:-list}" in
  list)          [ $# -eq 0 ] || shift; cmd_list "$@" ;;
  --all|--changed) cmd_list "$@" ;;
  get)           shift; cmd_get "$@" ;;
  show)          shift; cmd_show "$@" ;;
  set)           shift; cmd_set "$@" ;;
  unset)         shift; cmd_unset "$@" ;;
  -h|--help|help) usage ;;
  *)             die "unknown command '$1' — list, get, show, set or unset ($CLI config --help)" ;;
esac
