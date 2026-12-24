#!/usr/bin/env bash
# lessons.sh — carry what one project taught you into your other projects (#98).
#
# Your lessons live in ~/.config/talaka/lessons.md, beside your prices, in the
# same shape as curated memory (templates/memory/SCHEMA.md); `tlk sync` takes
# them to your other devices. Nothing gets there by itself: you name each entry.
# Only pattern, anti-pattern, tool and library facts can go: a decision, a file
# or a person belongs to its project.
#
# A lesson you take arrives in this project's curated memory with `confidence:
# low`: agents find it when they search, never as a rule. What the project
# already knows stays untouched. When the project then learns the same thing
# itself, promote.sh raises the entry to the confidence that evidence earns.
#
# Usage (from the project root):
#   tlk lessons                      # yours, and which of them this project has
#   tlk lessons candidates           # this project's facts you could share
#   tlk lessons share <mem_id>…      # copy these into your lessons
#   tlk lessons take <mem_id>…       # bring these into this project
#   tlk lessons take --stack         # …every one about something this project uses
#   tlk lessons take --all
#   tlk lessons drop <mem_id>…       # remove from your lessons; projects keep theirs
#
# A lesson "fits" when one of its entities is named in this project's
# PROJECT_PROFILE.md or in PROJECT.md → Tech stack. Sharing an entry that supersedes one of your
# lessons replaces that lesson.
#
# Exit codes: 0 ok · 1 an id was not found or could not be shared or taken ·
# 2 bad arguments. TALAKA_USER_DIR moves the folder.

set -euo pipefail
set -f   # entities are split on commas unquoted; one may read like a glob

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KIT_DIR="$(cd "$SELF_DIR/../../.." && pwd)"
# shellcheck source=../../project/tools/project-md.sh
source "$KIT_DIR/shared/project/tools/project-md.sh"
PROMOTE="$KIT_DIR/memory/tools/promote.sh"
ARTEFACTS="${ARTEFACTS_DIR:-.tlk}"
MEM_DIR="$ARTEFACTS/memory"
USER_DIR="${TALAKA_USER_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/talaka}"
LESSONS="$USER_DIR/lessons.md"

die() { echo "lessons: $*" >&2; exit 2; }

TMP=$(mktemp -d "${TMPDIR:-/tmp}/tlk-lessons.XXXXXX")
trap 'rm -rf "${TMP:?}"' EXIT

# Entries as rows, one parser for every tool: promote.sh's. Empty fields are "-".
#   file start end text type id confidence entities source decided supersedes
rows_of() { if [ $# -gt 0 ]; then bash "$PROMOTE" --entries "$@"; fi; }

L3=()
for _f in preferences system projects decisions; do
  [ ! -f "$MEM_DIR/$_f.md" ] || L3+=("$MEM_DIR/$_f.md")
done
rows_of ${L3[@]+"${L3[@]}"} > "$TMP/here"
if [ -f "$LESSONS" ]; then rows_of "$LESSONS" > "$TMP/yours"; else : > "$TMP/yours"; fi

declare -A HERE YOURS
while IFS=$'\t' read -r _ _ _ _ _ id _; do HERE["$id"]=1; done < "$TMP/here"
while IFS=$'\t' read -r _ _ _ _ _ id _; do YOURS["$id"]=1; done < "$TMP/yours"

# fits ENTITIES → 0 when this project's profile names one; REPLY is that one.
STACK=""
load_stack() {
  if [ -f "$ARTEFACTS/PROJECT_PROFILE.md" ]; then STACK=$(< "$ARTEFACTS/PROJECT_PROFILE.md"); fi
  if pm_value "Tech stack" "$ARTEFACTS/PROJECT.md"; then   # not the template's <e.g. …>
    pm_line "Tech stack" "$ARTEFACTS/PROJECT.md"; STACK+=$'\n'"$REPLY"
  fi
  STACK=" ${STACK,,} "; STACK="${STACK//[!a-z0-9@._+#\/-]/ }"
}
fits() {
  local e list="$1"; REPLY=""
  [ "$list" != "-" ] || return 1
  local IFS=','
  for e in $list; do
    e="${e#"${e%%[![:space:]]*}"}"; e="${e%"${e##*[![:space:]]}"}"
    # Two letters turn up in any text; "go" is what that rule costs.
    [ ${#e} -ge 3 ] || continue
    case "$STACK" in *[!a-z0-9]"${e,,}"[!a-z0-9]*) REPLY="$e"; return 0 ;; esac
  done
  return 1
}

show() {   # show ID TYPE TEXT NOTE
  printf '%s  %s%s\n' "$1" "$2" "${4:+ · $4}"
  printf '%s\n' "$3" | fold -s -w 84 | sed 's/^/    /; s/ *$//'
}

shareable() { case "$1" in pattern|anti-pattern|tool|library) return 0 ;; *) return 1 ;; esac; }

# render ROWS-FILE — the rows as memory entries.
render() {
  local text type id conf ents src dec sup line
  while IFS=$'\t' read -r _ _ _ text type id conf ents src dec sup; do
    printf -- '\n- id: %s\n  decided: %s\n  entity_type: %s\n' "$id" "$dec" "$type"
    [ "$ents" != "-" ] || ents=""
    printf '  entities: [%s]\n  confidence: %s\n' "$ents" "$conf"
    [ "$sup" = "-" ] || printf '  supersedes: %s\n' "$sup"
    printf '  source: %s\n  text: |\n' "$src"
    while IFS= read -r line; do printf '    %s\n' "${line%"${line##*[![:space:]]}"}"; done < <(printf '%s\n' "$text" | fold -s -w 100)
  done < "$1"
}

# save ROWS-FILE — your lessons are now these rows. Sorted by id, a hash: two
# devices that each add one touch different places, so the sync merges cleanly.
save() {
  mkdir -p "$USER_DIR"
  LC_ALL=C sort -t $'\t' -k6,6 "$1" > "$TMP/sorted"
  {
    printf '# Your lessons for every project\n\n'
    printf '_Written by `tlk lessons share` and `drop`. The entry shape is the one of curated memory._\n'
    render "$TMP/sorted"
  } > "$LESSONS.tmp.$$"
  mv "$LESSONS.tmp.$$" "$LESSONS"
}

check_ids() {
  local id
  [ $# -gt 0 ] || die "$CMD takes one or more ids (mem_…)"
  for id in "$@"; do [[ $id =~ ^mem_[0-9a-f]+$ ]] || die "not an id: $id (mem_<hex>)"; done
}

cmd_list() {
  if [ ! -s "$TMP/yours" ]; then
    echo "You have no lessons yet. See what this project could give: tlk lessons candidates"
    return 0
  fi
  load_stack
  local text type id ents src note new=0 n=0
  while IFS=$'\t' read -r _ _ _ text type id _ ents src _ _; do
    n=$((n + 1)); note="from $src"
    if [ -n "${HERE[$id]:-}" ]; then note+=" · already here"
    else new=$((new + 1)); if fits "$ents"; then note+=" · fits: $REPLY"; fi; fi
    show "$id" "$type" "$text" "$note"
  done < "$TMP/yours"
  printf '\n%s lesson(s) in %s, %s not in this project. Bring some in: tlk lessons take <id>… | --stack | --all\n' "$n" "$LESSONS" "$new"
}

cmd_candidates() {
  local text type id conf ents note e n=0
  while IFS=$'\t' read -r _ _ _ text type id conf ents _ _ _; do
    shareable "$type" && [ "$conf" != low ] && [ -z "${YOURS[$id]:-}" ] || continue
    [[ $id == mem_* && $text != *"[superseded by"* ]] || continue
    n=$((n + 1)); note="$conf"
    while IFS= read -r e; do
      e="${e# }"
      if [ "$e" != "-" ] && [ -n "$e" ] && [ -e "$e" ]; then note+=" · names $e of this project"; break; fi
    done <<< "${ents//,/$'\n'}"
    show "$id" "$type" "$text" "$note"
  done < "$TMP/here"
  if [ "$n" -eq 0 ]; then echo "Nothing to share: no curated pattern, anti-pattern, tool or library that is not in your lessons."; return 0; fi
  printf '\nShare the ones that hold in any project: tlk lessons share <id>…\n'
}

cmd_share() {
  check_ids "$@"
  local want row text type id conf ents dec sup rc=0 n=0 from="${PWD##*/}"
  cp "$TMP/yours" "$TMP/next"
  for want in "$@"; do
    row=$(awk -F'\t' -v id="$want" '$6 == id { print; exit }' "$TMP/here")
    if [ -z "$row" ]; then echo "✗ $want: not in this project's curated memory" >&2; rc=1; continue; fi
    IFS=$'\t' read -r _ _ _ text type id conf ents _ dec sup <<< "$row"
    if ! shareable "$type"; then echo "✗ $want: a $type belongs to its project; only pattern, anti-pattern, tool and library travel" >&2; rc=1; continue; fi
    case "$text" in *"[superseded by"*) echo "✗ $want: superseded here; share the one that replaced it" >&2; rc=1; continue ;; esac
    if [ -n "${YOURS[$id]:-}" ]; then echo "→ $want: already among your lessons"; continue; fi
    if [ "$sup" != "-" ] && [ -n "${YOURS[$sup]:-}" ]; then
      awk -F'\t' -v id="$sup" '$6 != id' "$TMP/next" > "$TMP/n2"; mv "$TMP/n2" "$TMP/next"
      echo "→ replaces $sup"
    fi
    printf -- '-\t0\t0\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$text" "$type" "$id" "$conf" "$ents" "$from" "$dec" "$sup" >> "$TMP/next"
    YOURS["$id"]=1; n=$((n + 1))
    echo "✓ $id: ${text:0:90}"
  done
  if [ "$n" -gt 0 ]; then save "$TMP/next"; echo "$n shared → $LESSONS"; fi
  return "$rc"
}

cmd_take() {
  local mode="" want rc=0 ents id src row
  case "${1:-}" in --all) mode=all ;; --stack) mode=stack; load_stack ;; *) check_ids "$@" ;; esac
  [ -z "$mode" ] || [ $# -eq 1 ] || die "$1 takes no ids"
  [ -d "$MEM_DIR" ] || { echo "lessons: no memory here ($MEM_DIR). Run: talaka/memory/tools/init.sh" >&2; return 1; }
  : > "$TMP/take"
  if [ -n "$mode" ]; then
    while IFS= read -r row; do
      IFS=$'\t' read -r _ _ _ _ _ id _ ents _ _ _ <<< "$row"
      [ -z "${HERE[$id]:-}" ] || continue
      [ "$mode" = all ] || fits "$ents" || continue
      printf '%s\n' "$row" >> "$TMP/take"
    done < "$TMP/yours"
  else
    for want in "$@"; do
      if [ -z "${YOURS[$want]:-}" ]; then echo "✗ $want: not among your lessons" >&2; rc=1; continue; fi
      if [ -n "${HERE[$want]:-}" ]; then echo "→ $want: this project knows it already"; continue; fi
      awk -F'\t' -v id="$want" '$6 == id { print; exit }' "$TMP/yours" >> "$TMP/take"
    done
  fi
  if [ ! -s "$TMP/take" ]; then [ "$rc" -ne 0 ] || echo "Nothing new to take."; return "$rc"; fi
  render "$TMP/take" > "$TMP/lessons.md"
  ARTEFACTS_DIR="$ARTEFACTS" bash "$PROMOTE" --adopt "$TMP/lessons.md" > "$TMP/out" \
    || { cat "$TMP/out" >&2; return 1; }
  sed -n 's/^adopt: //p' "$TMP/out"
  return "$rc"
}

cmd_drop() {
  check_ids "$@"
  local id rc=0 n=0
  for id in "$@"; do
    if [ -z "${YOURS[$id]:-}" ]; then echo "✗ $id: not among your lessons" >&2; rc=1; continue; fi
    awk -F'\t' -v id="$id" '$6 != id' "$TMP/yours" > "$TMP/n2"; mv "$TMP/n2" "$TMP/yours"
    n=$((n + 1)); echo "✓ $id dropped"
  done
  if [ "$n" -gt 0 ]; then save "$TMP/yours"; fi
  return "$rc"
}

CMD="${1:-list}"
[ $# -eq 0 ] || shift
case "$CMD" in
  list)       cmd_list ;;
  candidates) cmd_candidates ;;
  share)      cmd_share "$@" ;;
  take)       cmd_take "$@" ;;
  drop)       cmd_drop "$@" ;;
  -h|--help)  sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//' ;;
  *)          die "unknown command: $CMD (list, candidates, share, take, drop)" ;;
esac
