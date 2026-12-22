#!/usr/bin/env bash
# trace.sh — requirement → test traceability, checked mechanically (#96).
#
# architecture-planning writes an AC-to-test map into the feature's
# tech-plan.md; Bagnik's test gate used to take it on trust. This reads three
# things and checks them against each other:
#   spec.md        the acceptance criteria: the top-level items of its
#                  *Acceptance…* section. An item that opens with an id
#                  ("AC3:", "**AC3** —", "AC-E11-04:") keeps it; one without an
#                  id is numbered by position, AC1, AC2, … (with a warning:
#                  positions shift when the spec changes).
#   tech-plan.md   the map: the table under an "AC-to-test" (or traceability)
#                  heading, else the first table with a "Test file" column.
#                  Columns are found by header: criterion · test file · test
#                  name · status. A row names its AC by id; a row without one
#                  is matched to a criterion by its text.
#   test files     each `written` row's file must exist (from the project
#                  root), and its test name must appear in it — every part of
#                  a "describe > it" name.
#
# A criterion is covered when at least one of its rows is `written` and checks
# out; manual when its rows say `manual (UAT)` (a check only a person can make —
# it goes to UAT, not to the suite); uncovered otherwise: missing from the map,
# only `pending`, or pointing at a test that is not there.
#
# Usage (from the project root):
#   talaka/shared/project/tools/trace.sh <feature> [--tsv]
#     <feature>  a feature folder, or its slug (or the end of it: "login")
#     --tsv      one line per criterion: id, verdict, detail
#
# Exit: 0 every criterion covered or manual · 1 one or more uncovered, or no
# map · 2 bad arguments, no such feature, or no criteria in spec.md.
# Reads only; writes nothing.

set -euo pipefail

ARTEFACTS="${ARTEFACTS_DIR:-.tlk}"
TSV=false FEATURE=""
for a in "$@"; do
  case "$a" in
    --tsv) TSV=true ;;
    -h|--help) sed -n '2,/^set -euo/{/^set -euo/d;s/^# \{0,1\}//;p;}' "$0"; exit 0 ;;
    -*) echo "trace: unknown option $a" >&2; exit 2 ;;
    *) [ -z "$FEATURE" ] || { echo "trace: one feature at a time" >&2; exit 2; }; FEATURE=$a ;;
  esac
done
[ -n "$FEATURE" ] || { echo "usage: trace.sh <feature> [--tsv]" >&2; exit 2; }

# A feature path or slug → its folder (active first, then archived).
feature_dir() {
  local f="${1%/}" d
  for d in "$f" "$ARTEFACTS/features/$f" "$ARTEFACTS/archive/features/$f" "$ARTEFACTS/side-tasks/$f"; do
    [ -f "$d/spec.md" ] && { printf '%s' "$d"; return 0; }
  done
  for d in "$ARTEFACTS"/features/*-"$f" "$ARTEFACTS"/archive/features/*-"$f"; do
    [ -f "$d/spec.md" ] && { printf '%s' "$d"; return 0; }
  done
  return 1
}
DIR=$(feature_dir "$FEATURE") || { echo "trace: no spec.md for '$FEATURE'" >&2; exit 2; }
SPEC="$DIR/spec.md" PLAN="$DIR/tech-plan.md"

ID_RE='AC[0-9]+|AC-[A-Za-z0-9]+(-[A-Za-z0-9]+)*'
# An id opening a criterion: "AC3: …", "**AC3** — …", "AC-E11-04. …".
LEAD_RE="^(\\*\\*)?($ID_RE)(\\*\\*)?[[:space:]]*([:.)—–-][[:space:]]*)?(.*)\$"
trim() { local s="$1"; s="${s#"${s%%[![:space:]]*}"}"; printf '%s' "${s%"${s##*[![:space:]]}"}"; }
# norm TEXT — for matching a row to a criterion by its words.
norm() { local s="${1,,}"; s=${s//[^a-z0-9 ]/ }; s=$(printf '%s' "$s" | tr -s ' '); trim "$s"; }

# ---------------------------------------------------------------------------
# 1. The criteria. Same reading as judge.sh: the Acceptance section, up to the
#    next heading of its level or higher; each top-level list item.
AC_ID=() AC_TEXT=()
numbered=false
{
  in_sec=false level=0 top=-1 cur="" started=false
  lines=()
  while IFS= read -r l || [ -n "$l" ]; do lines+=("${l%$'\r'}"); done < "$SPEC"
  sec=()
  for l in "${lines[@]}"; do
    if [[ $l =~ ^(#{1,6})[[:space:]] ]]; then
      h=${#BASH_REMATCH[1]}
      if $in_sec && [ "$h" -le "$level" ]; then break; fi
      if ! $in_sec && [[ $l =~ [Aa]cceptance ]]; then in_sec=true; level=$h; continue; fi
    fi
    $in_sec && sec+=("$l")
  done
  item_re='^([[:space:]]*)([-*+]|[0-9]+[.)])[[:space:]]+(.*)$'
  for l in ${sec[@]+"${sec[@]}"}; do
    [[ $l =~ $item_re ]] || continue
    [ "$top" -ge 0 ] || top=${#BASH_REMATCH[1]}
  done
  add() {
    local c t id=""
    c=$(trim "$1")
    [[ $c =~ ^\[[[:space:]xX]\][[:space:]]*(.*)$ ]] && c=${BASH_REMATCH[1]}
    [[ $c =~ ^AC[0-9]+$ ]] && return 0                 # the template's placeholder
    [ -n "$c" ] || return 0
    t=$c
    if [[ $c =~ $LEAD_RE ]]; then
      id=${BASH_REMATCH[2]}; t=${BASH_REMATCH[6]}
      # "AC1" alone, then the criterion — fine; "ACME supports" is not an id.
      [ -n "$t" ] || t=$c
    fi
    if [ -z "$id" ]; then id="AC$(( ${#AC_ID[@]} + 1 ))"; numbered=true; fi
    AC_ID+=("$id"); AC_TEXT+=("$t")
  }
  if [ "$top" -ge 0 ]; then
    for l in "${sec[@]}"; do
      if [[ $l =~ $item_re ]] && [ "${#BASH_REMATCH[1]}" -le "$top" ]; then
        body=${BASH_REMATCH[3]}
        $started && add "$cur"
        started=true; cur=$body
      fi
    done
    $started && add "$cur"
  fi
}
[ ${#AC_ID[@]} -gt 0 ] || { echo "trace: no acceptance criteria in $SPEC (a list under an \"Acceptance Criteria\" heading)" >&2; exit 2; }

# ---------------------------------------------------------------------------
# 2. The map.
R_AC=() R_FILE=() R_NAME=() R_STATUS=() R_RAW=()
MAP_FOUND=false
if [ -f "$PLAN" ]; then
  plines=()
  while IFS= read -r l || [ -n "$l" ]; do plines+=("${l%$'\r'}"); done < "$PLAN"
  # Where the table starts: after a map heading, else the first with "Test file".
  start=-1 i=0 after_heading=false
  for l in "${plines[@]}"; do
    if [[ $l =~ ^#{1,6}[[:space:]] ]]; then
      shopt -s nocasematch
      if [[ $l =~ AC.?to.?test|traceab ]]; then after_heading=true; else after_heading=false; fi
      shopt -u nocasematch
    elif $after_heading && [[ $l =~ ^[[:space:]]*\| ]]; then start=$i; break
    fi
    i=$((i + 1))
  done
  if [ "$start" -lt 0 ]; then
    i=0
    for l in "${plines[@]}"; do
      shopt -s nocasematch
      if [[ $l =~ ^[[:space:]]*\|.*test[[:space:]]*file ]]; then start=$i; shopt -u nocasematch; break; fi
      shopt -u nocasematch
      i=$((i + 1))
    done
  fi
  if [ "$start" -ge 0 ]; then
    MAP_FOUND=true
    cells() {  # cells LINE → CELLS
      local s="$1"; s=$(trim "$s"); s=${s#|}; s=${s%|}
      CELLS=()
      local IFS='|' c
      read -r -a parts <<< "$s"
      for c in "${parts[@]}"; do CELLS+=("$(trim "$c")"); done
    }
    cells "${plines[$start]}"
    c_ac=0 c_file=-1 c_name=-1 c_status=-1
    for j in "${!CELLS[@]}"; do
      h="${CELLS[$j],,}"
      case "$h" in
        *status*) c_status=$j ;;
        *file*|*path*) c_file=$j ;;
        *criteri*|ac|ac\ *|*requirement*) c_ac=$j ;;
        *name*|*describe*|*test*|*block*) [ "$c_name" -ge 0 ] || c_name=$j ;;
      esac
    done
    for ((k = start + 1; k < ${#plines[@]}; k++)); do
      l=${plines[$k]}
      [[ $l =~ ^[[:space:]]*\| ]] || break
      [[ $l =~ ^[[:space:]|:-]+$ ]] && continue          # |---|---|
      cells "$l"
      get() { [ "$1" -ge 0 ] && [ "$1" -lt ${#CELLS[@]} ] && printf '%s' "${CELLS[$1]}" || true; }
      R_RAW+=("$(get "$c_ac")") R_FILE+=("$(get "$c_file")") R_NAME+=("$(get "$c_name")") R_STATUS+=("$(get "$c_status")")
    done
  fi
fi

# Which criterion each row belongs to: an id in its first column, else its text.
for r in "${!R_RAW[@]}"; do
  raw=${R_RAW[$r]} id=""
  if [[ $raw =~ (^|[^A-Za-z0-9])($ID_RE)([^A-Za-z0-9-]|$) ]]; then id=${BASH_REMATCH[2]}
  else
    n=$(norm "$raw")
    for a in "${!AC_ID[@]}"; do
      t=$(norm "${AC_TEXT[$a]}")
      [ -n "$n" ] && { [ "$n" = "$t" ] || [[ $t == "$n"* ]] || [[ $n == "$t"* ]]; } && { id=${AC_ID[$a]}; break; }
    done
  fi
  R_AC+=("$id")
done

# ---------------------------------------------------------------------------
# 3. Each row's verdict, then each criterion's.
unq() { local s="$1"; s=${s//\`/}; s=${s//\"/}; s=${s//\'/}; trim "$s"; }
# check_row R → ROW_OK (written and found), ROW_DETAIL.
check_row() {
  local r=$1 st="${R_STATUS[$1],,}" files name f part ok_file=true found=false missing="" parts
  st=$(unq "$st")
  case "$st" in
    manual*|uat*) ROW_KIND=manual; ROW_DETAIL="at UAT: ${R_NAME[$r]:-a person checks it}"; return ;;
    pending*|todo*|""|-|—) ROW_KIND=pending; ROW_DETAIL="pending in the map"; return ;;
    written*|done*|pass*|✅*|green*|red*) ;;
    *) ROW_KIND=bad; ROW_DETAIL="status '${R_STATUS[$r]}' — use written, pending or manual (UAT)"; return ;;
  esac
  files=$(unq "${R_FILE[$r]}"); files=${files//<br>/,}; files=${files//<br\/>/,}
  name=$(unq "${R_NAME[$r]}")
  [ -n "$files" ] || { ROW_KIND=bad; ROW_DETAIL="written, but no test file"; return; }
  local -a fl=()
  IFS=',' read -r -a fl <<< "$files"
  for f in "${fl[@]}"; do
    f=$(trim "$f"); f=${f%%::*}; f=${f%%#*}; [ -n "$f" ] || continue
    if [ ! -f "$f" ]; then ok_file=false; missing+="${missing:+, }$f"; fi
  done
  $ok_file || { ROW_KIND=bad; ROW_DETAIL="no such test file: $missing"; return; }
  if [ -n "$name" ]; then
    # "describe > it", "a › b", "a / b", "a::b": every part in one of the files.
    local n2=$name
    n2=${n2//›/>}; n2=${n2//::/>}; n2=${n2// \/ />}
    IFS='>' read -r -a parts <<< "$n2"
    for f in "${fl[@]}"; do
      f=$(trim "$f"); f=${f%%::*}; f=${f%%#*}; [ -f "$f" ] || continue
      found=true
      for part in "${parts[@]}"; do
        part=$(trim "$part"); part=${part%()}
        [ -n "$part" ] || continue
        grep -qF -- "$part" "$f" || { found=false; break; }
      done
      $found && break
    done
    $found || { ROW_KIND=bad; ROW_DETAIL="no test named \"$name\" in $(trim "${files}")"; return; }
  fi
  ROW_KIND=written; ROW_DETAIL="$(trim "${fl[0]%%::*}")${name:+ › $name}"
}

covered=0 manual=0 uncovered=0
OUT=()
for a in "${!AC_ID[@]}"; do
  id=${AC_ID[$a]} v="" detail="" any=false mdet="" bad="" pend=false wdet=""
  for r in "${!R_AC[@]}"; do
    [ "${R_AC[$r]}" = "$id" ] || continue
    any=true
    check_row "$r"
    case "$ROW_KIND" in
      written) wdet=${wdet:-$ROW_DETAIL} ;;
      manual)  mdet=${mdet:-$ROW_DETAIL} ;;
      pending) pend=true ;;
      bad)     bad+="${bad:+; }$ROW_DETAIL" ;;
    esac
  done
  if [ -n "$wdet" ]; then v=covered detail=$wdet; covered=$((covered + 1))
  elif [ -n "$mdet" ] && [ -z "$bad" ] && ! $pend; then v=manual detail=$mdet; manual=$((manual + 1))
  else
    v=UNCOVERED; uncovered=$((uncovered + 1))
    if ! $MAP_FOUND; then detail="no AC-to-test map in tech-plan.md"
    elif ! $any; then detail="not in the map"
    elif [ -n "$bad" ]; then detail=$bad
    else detail="pending in the map"; fi
  fi
  OUT+=("$id"$'\t'"$v"$'\t'"$detail")
done

# Rows that name no criterion of the spec.
stale=()
for r in "${!R_AC[@]}"; do
  id=${R_AC[$r]} known=false
  for a in "${AC_ID[@]}"; do [ "$a" = "$id" ] && known=true; done
  $known || stale+=("${id:-"${R_RAW[$r]:0:40}"}")
done

if $TSV; then
  printf '%s\n' "${OUT[@]}"
else
  printf 'trace: %s — %d acceptance criteria' "${DIR#"$ARTEFACTS"/}" "${#AC_ID[@]}"
  if $MAP_FOUND; then printf ', %d map rows in tech-plan.md\n' "${#R_RAW[@]}"; else printf ', no map\n'; fi
  for o in "${OUT[@]}"; do
    IFS=$'\t' read -r id v detail <<< "$o"
    printf '  %-10s %-10s %s\n' "$id" "$v" "$detail"
  done
  $numbered && echo "  ⚠ some criteria in spec.md have no id; numbered by position. Start each with its id (- [ ] AC3: …) so the map stays right when the list changes."
  [ ${#stale[@]} -eq 0 ] || echo "  ⚠ map rows that name no criterion of spec.md: ${stale[*]}"
  printf '%d of %d covered' "$covered" "${#AC_ID[@]}"
  [ "$manual" -eq 0 ] || printf ' · %d manual (UAT)' "$manual"
  if [ "$uncovered" -gt 0 ]; then
    printf ' · %d uncovered — the test gate fails until each has a written test, or is marked manual (UAT) when only a person can check it.\n' "$uncovered"
  else
    printf ' — the map is complete.\n'
  fi
fi
[ "$uncovered" -eq 0 ]
