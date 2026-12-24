#!/usr/bin/env bash
# Runs the memory promotion state machine across .tlk/memory/.
#
#     observed -> logged (L2 daily) -> curated (L3) -> hardened (L0 patch) -> stable
#
# Steps performed:
#   1) Hash every L2/L3 entry that has `id: pending` (content-addressed → mem_<sha8>).
#   2) Apply the **2-strike rule**: if the same `text:` payload appears in 2+ daily L2
#      files, copy it to the right L3 file (`pattern`/`anti-pattern` → preferences,
#      `tool`/`library` → system, `project` → projects, `decision` → decisions).
#   3) Resolve `supersedes:` chains: when an L3 entry is referenced by `supersedes:`
#      from a newer entry, append `[superseded by mem_xxxxxxxx]` to the older `text:`.
#      Also drops entries an older kit version appended twice.
#   4) Rebuild `.tlk/MEMORY.md` (L4 root summary) deterministically.
#   5) (--propose-hardening) For high-confidence L3 entries referenced ≥3 times in
#      archived features, write proposed agent patches to
#      `.tlk/proposed-patches/<agent>.md` so `apply-patches.sh`
#      can land them.
#
# Override the artefacts directory with $ARTEFACTS_DIR (e.g. for legacy .artefacts/
# checkouts that have not migrated yet).
#
# Usage:
#   talaka/memory/tools/promote.sh                    # run steps 1..4
#   talaka/memory/tools/promote.sh --propose-hardening
#   talaka/memory/tools/promote.sh --dry-run          # show what would happen
#   talaka/memory/tools/promote.sh --single-shot FILE # step 2a for one daily file
#   talaka/memory/tools/promote.sh --adopt FILE       # curate FILE's entries, then 1..4
#   talaka/memory/tools/promote.sh --entries FILE…    # print entries as rows (list_entries)
#
# --single-shot FILE curates the high-confidence entries of one daily L2 file to
# L3 (step 2a) and does nothing else: no pending-id hashing, no 2-strike pass, no
# supersedes, no L4 index and no run stamp. log.sh calls it after a
# --confidence high write, so the single-shot contract (L3 right now) costs a
# handful of processes instead of a full run, through the same code that writes
# every other L3 entry. The next full run picks up the rest.
#
# --adopt FILE brings lessons from your other projects into L3 (lessons.sh, #98)
# with `confidence: low`, skipping what L3 already holds. A low entry is one this
# project has not seen for itself: when it does (steps 2a, 2b), the entry is
# raised to the confidence that evidence earns.
#
# Run from project root.
#
# ---------------------------------------------------------------------------
# PERFORMANCE CONTRACT — read before editing.
#
# log.sh calls this (or its --single-shot step) after memory writes and tick.sh
# calls it from the Stop hook, so its cost is paid constantly. The cost is
# dominated by *process count*, not data: on Windows/Git-Bash an MSYS fork costs
# ~1s (fork emulation plus per-exec antivirus scanning), and only ~12% of that
# is real work. A tree
# with 44 daily files used to cost 150–250 spawns — minutes per run — because
# every step walked the tree with one subprocess per file, and per-entry helpers
# were called through `$(...)`, which forks a subshell each time.
#
# The rules that keep it fast:
#   - Walk the daily files ONCE (`list_entries` takes many files); reuse the
#     buffer. Never add a step that re-walks them.
#   - Per-entry helpers (`norm_key`, `l3_target_for_type`) return through a
#     global, never through command substitution.
#   - Probes are batched: one `grep -l` for all files, one `python3` for all
#     id rewrites, one `awk` per L3 file.
# Cost is now flat in the number of daily files, and per-promotion spawns are
# paid only when something is actually promoted.
# ---------------------------------------------------------------------------

set -euo pipefail

ARTEFACTS="${ARTEFACTS_DIR:-.tlk}"
MEM_DIR="$ARTEFACTS/memory"
ROOT="$ARTEFACTS/MEMORY.md"
PATCHES_DIR="$ARTEFACTS/proposed-patches"

DRY_RUN=false
PROPOSE_HARDENING=false
SINGLE_SHOT_FILE=""
ADOPT_FILE=""
ENTRIES_ONLY=false; ENTRY_FILES=()
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run)            DRY_RUN=true ;;
    --propose-hardening)  PROPOSE_HARDENING=true ;;
    --single-shot=*)      SINGLE_SHOT_FILE="${1#--single-shot=}" ;;
    --single-shot)        SINGLE_SHOT_FILE="${2:-}"; shift ;;
    --adopt)              ADOPT_FILE="${2:-}"; shift
                          [ -f "$ADOPT_FILE" ] || { echo "promote.sh: --adopt: no such file: $ADOPT_FILE" >&2; exit 2; } ;;
    --entries)            ENTRIES_ONLY=true; shift; ENTRY_FILES=( "$@" ); break ;;
    -h|--help) sed -n '2,43p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
  esac
  shift
done

if ! $ENTRIES_ONLY && [ ! -d "$MEM_DIR" ]; then
  echo "Memory tree not initialised. Run: bash talaka/memory/tools/init.sh"
  exit 0
fi

printf -v TODAY '%(%Y-%m-%d)T' -1   # builtin — no date fork

# One run at a time. log.sh starts full runs in the background (#76), so one
# can still be going when the Stop hook, tick.sh or a --single-shot write
# starts another, and two runs rewriting the same L3 files lose entries. The
# lock is a directory (mkdir is atomic everywhere, Git Bash included). Wait up
# to a minute for it; a lock older than ten minutes is a run that died. Then a
# full run gives up (the run holding it does the same work), a --single-shot
# one goes ahead: its entry must reach L3 now.
LOCK="$MEM_DIR/.promote.lock"
_locked=false
if ! $DRY_RUN && ! $ENTRIES_ONLY; then
  for (( _try = 0; _try < 300; _try++ )); do
    if mkdir "$LOCK" 2>/dev/null; then _locked=true; break; fi
    if [ -n "$(find "$LOCK" -maxdepth 0 -mmin +10 2>/dev/null)" ]; then
      rmdir "$LOCK" 2>/dev/null || true; continue
    fi
    sleep 0.2
  done
  if $_locked; then
    trap 'rmdir "$LOCK" 2>/dev/null || true' EXIT
  elif [ -n "$ADOPT_FILE" ]; then
    echo "promote.sh: another run still holds $LOCK — nothing adopted; try again." >&2
    exit 1
  elif [ -z "$SINGLE_SHOT_FILE" ]; then
    echo "promote.sh: another run still holds $LOCK — skipped; it does the same work."
    exit 0
  fi
fi

if command -v sha1sum >/dev/null 2>&1; then SHA1_CMD=sha1sum; else SHA1_CMD=shasum; fi

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
sha8() {
  local out
  out=$(printf '%s' "$1" | "$SHA1_CMD")
  printf '%s' "${out:0:8}"
}

# list_entries FILE... — yields tab-separated rows:
#   file<TAB>start<TAB>end<TAB>text_payload<TAB>entity_type<TAB>id<TAB>confidence<TAB>entities<TAB>source<TAB>decided
# `text_payload` is the joined indented lines under `text: |`; `entities` is the
# list without brackets ("a, b"). An empty field is written as "-": tab is IFS
# whitespace, so `read` would collapse an empty field and shift every later one.
#
# Takes MANY files in one awk process; line numbers are per-file (FNR) and an
# entry left open at the end of a file is flushed when the next one starts.
list_entries() {
  [ "$#" -gt 0 ] || return 0
  awk '
    BEGIN { in_entry = 0 }

    # CRLF files parse like LF ones: a kept CR would make "high" not "high" (#135).
    { sub(/\r$/, "") }

    # New file — flush an entry still open from the previous one.
    FNR == 1 && in_entry == 1 { emit(last_fnr); in_entry = 0 }

    # Remember where the current file ends, for the flush above and for END.
    { last_fnr = FNR }

    /^- id:[[:space:]]*/ {
      if (in_entry) emit(FNR - 1)
      in_entry = 1; entry_file = FILENAME; start = FNR
      id = $0; sub(/^- id:[[:space:]]*/, "", id)
      etype = ""; payload = ""; in_text = 0; conf = ""; ents = ""; src = ""; dec = ""; sup = ""
      next
    }
    in_entry == 1 && /^[[:space:]]+entities:/ {
      ents = $0; sub(/^[[:space:]]+entities:[[:space:]]*/, "", ents)
      sub(/^\[[[:space:]]*/, "", ents); sub(/[[:space:]]*\][[:space:]]*$/, "", ents)
      next
    }
    in_entry == 1 && /^[[:space:]]+source:/ {
      src = $0; sub(/^[[:space:]]+source:[[:space:]]*/, "", src)
      next
    }
    in_entry == 1 && /^[[:space:]]+decided:/ {
      dec = $0; sub(/^[[:space:]]+decided:[[:space:]]*/, "", dec)
      next
    }
    in_entry == 1 && !in_text && /^[[:space:]]+supersedes:[[:space:]]*mem_[0-9a-f]+/ {
      sup = $0; sub(/^[[:space:]]+supersedes:[[:space:]]*/, "", sup); sub(/[[:space:]].*$/, "", sup)
      next
    }
    in_entry == 1 && /^[[:space:]]+entity_type:/ {
      etype = $0; sub(/^[[:space:]]+entity_type:[[:space:]]*/, "", etype)
      next
    }
    in_entry == 1 && /^[[:space:]]+confidence:/ {
      conf = $0; sub(/^[[:space:]]+confidence:[[:space:]]*/, "", conf)
      next
    }
    in_entry == 1 && /^[[:space:]]+text:[[:space:]]*\|[[:space:]]*$/ {
      in_text = 1; next
    }
    in_entry == 1 && in_text == 1 && /^[[:space:]]+/ {
      line = $0; sub(/^[[:space:]]+/, "", line)
      payload = (payload == "" ? line : payload " " line)
      next
    }
    in_entry == 1 && /^[^- ]/ {
      emit(FNR - 1); in_entry = 0
    }

    END { if (in_entry) emit(last_fnr) }

    function d(v) { return v == "" ? "-" : v }
    function emit(end_line) {
      printf "%s\t%d\t%d\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n", \
        entry_file, start, end_line, d(payload), d(etype), d(id), d(conf), d(ents), d(src), d(dec), d(sup)
    }
  ' "$@"
}

if $ENTRIES_ONLY; then list_entries ${ENTRY_FILES[@]+"${ENTRY_FILES[@]}"}; exit 0; fi

# l3_target_for_type ETYPE → sets $L3_TARGET.
# Returns through a global on purpose: called once per L2 entry, and `$(...)`
# would fork a subshell each time. See the performance contract above.
L3_TARGET=""
l3_target_for_type() {
  case "$1" in
    pattern|anti-pattern|file)  L3_TARGET="$MEM_DIR/preferences.md" ;;
    tool|library)               L3_TARGET="$MEM_DIR/system.md" ;;
    project)                    L3_TARGET="$MEM_DIR/projects.md" ;;
    decision)                   L3_TARGET="$MEM_DIR/decisions.md" ;;
    *)                          L3_TARGET="$MEM_DIR/preferences.md" ;;
  esac
}

# norm_key TEXT → sets $NKEY to the lowercased, whitespace-collapsed 2-strike
# key. Pure parameter expansion (equivalent to `tr -s '[:space:]' ' '` for the
# single-line payloads list_entries produces) so it forks nothing — same reason
# as l3_target_for_type.
NKEY=""
norm_key() {
  local s="${1,,}"
  s="${s//$'\t'/ }"
  s="${s//$'\r'/ }"
  s="${s//$'\n'/ }"
  while [[ $s == *"  "* ]]; do s="${s//  / }"; done
  NKEY="$s"
}

# l3_has_key/load_l3_keys cache each target's normalised keys once instead of
# re-parsing the whole target file on every single candidate check. Re-scanning
# per candidate makes promotion O(daily entries × L3 entries) in subprocess
# spawns. Loading each target once amortises this to O(L3 entries) total,
# regardless of how many candidates are checked.
declare -A L3_KEYS_LOADED   # target path -> 1 once its existing keys are cached
declare -A L3_KEYS          # "target|normalised-key" and "target|id" -> 1 / its confidence
declare -A L3_LOW           # "target|normalised-key" -> id of a low-confidence entry

load_l3_keys() {
  local target="$1" f s e payload etype id conf ents src dec sup
  [ -n "${L3_KEYS_LOADED[$target]:-}" ] && return
  L3_KEYS_LOADED[$target]=1
  [ -f "$target" ] || return
  while IFS=$'\t' read -r f s e payload etype id conf ents src dec sup; do
    [ "$payload" = "-" ] && continue
    # The resolver appends its tag to the text; the fact is still the same (#134).
    while [[ $payload =~ [[:space:]]*\[superseded\ by\ [^]]*\] ]]; do
      payload="${payload/"${BASH_REMATCH[0]}"/}"
    done
    norm_key "$payload"
    L3_KEYS["$target|$NKEY"]=1
    L3_KEYS["$target|$id"]="$conf"
    [ "$conf" != low ] || L3_LOW["$target|$NKEY"]="$id"
  done < <(list_entries "$target")
}

# l3_has_key TARGET KEY → 0 if an L3 entry in TARGET already carries this key,
# or the id made from it (its text was edited in L3 since). Leaves that id in
# $KEY_ID for append_l3; hashing costs forks, so only when the key is not there.
KEY_ID=""
l3_has_key() {
  local target="$1" key="$2"
  load_l3_keys "$target"
  [ -n "${L3_KEYS["$target|$key"]:-}" ] && return 0
  KEY_ID="mem_$(sha8 "$key")"
  [ -n "${L3_KEYS["$target|$KEY_ID"]:-}" ]
}

# saw_low TARGET KEY CONFIDENCE — this project saw for itself what an L3 entry
# only holds as low: remember to raise it. raise_low writes the raises, one awk
# per file, and only when there are any.
declare -A RAISE            # target -> " id=confidence…"
RAISED=0
saw_low() {
  local id="${L3_LOW["$1|$2"]:-}"
  [ -n "$id" ] || return 0
  L3_LOW["$1|$2"]=""        # once per run; step 2a (high) comes before 2b
  RAISE[$1]="${RAISE[$1]:-} $id=$3"
}
raise_low() {
  local target tmp pair
  for target in "${!RAISE[@]}"; do
    for pair in ${RAISE[$target]}; do
      RAISED=$((RAISED + 1))
      if $DRY_RUN; then echo "  raise ${pair%=*} to ${pair#*=}  in $target"; fi
    done
    $DRY_RUN && continue
    tmp="$target.tmp.$$"
    if awk -v BINMODE=3 -v pairs="${RAISE[$target]}" '
         BEGIN { n = split(pairs, p, " "); for (i = 1; i <= n; i++) { split(p[i], kv, "="); to[kv[1]] = kv[2] } }
         /^- id:/ { id = $3; sub(/\r$/, "", id); in_text = 0 }
         /^[[:space:]]+text:/ { in_text = 1 }
         !in_text && (id in to) && /^[[:space:]]+confidence:[[:space:]]*low/ { sub(/low/, to[id]) }
         { print }' "$target" > "$tmp"; then mv "$tmp" "$target"
    else rm -f "$tmp"; fi
  done
}

# append_l3 TARGET ETYPE TEXT IDKEY CONFIDENCE CURATED_FROM ENTITIES SOURCE DECIDED SUPERSEDES
# — append a curated L3 entry. TEXT is stored verbatim; IDKEY (the normalised key)
# is what l3_has_key was just asked about: the stable id is its $KEY_ID, also left
# in $L3_LAST_ID. ENTITIES, SOURCE, DECIDED and SUPERSEDES
# come from the L2 entry ("-" or empty when it had none): the curated fact keeps
# what the agent logged. `source:` falls back to CURATED_FROM — the daily file
# and lines it was curated from — which is also kept as `curated_from:`.
L3_LAST_ID=""
append_l3() {
  local target="$1" etype="$2" text="$3" idkey="$4" conf="$5" from="$6"
  local ents="${7:-}" source="${8:-}" decided="${9:-}" sup="${10:-}"
  local shared_id folded line
  [ "$ents" = "-" ] && ents=""
  case "$source" in -|log.sh|"") source="$from" ;; esac
  [[ $decided =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || decided="$TODAY"
  shared_id="$KEY_ID"
  folded=$(fold -s -w 100 <<< "$text")   # indented below by a loop, not `| sed`
  {
    echo ""
    echo "- id: $shared_id"
    echo "  decided: $decided"
    echo "  entity_type: $etype"
    echo "  entities: [$ents]"
    echo "  confidence: $conf"
    case "$sup" in mem_*) echo "  supersedes: $sup" ;; esac
    echo "  source: $source"
    echo "  curated_from: $from"
    echo "  text: |"
    while IFS= read -r line; do printf '    %s\n' "$line"; done <<< "$folded"
  } >> "$target"
  L3_KEYS_LOADED[$target]=1
  L3_KEYS["$target|$idkey"]=1
  L3_KEYS["$target|$shared_id"]="$conf"
  L3_LAST_ID="$shared_id"
}

# ---------------------------------------------------------------------------
# Step 1: hash pending ids
#
# One `grep -l` finds every file that needs work and one `python3` rewrites them
# all. This used to be a grep probe plus a python3 process per file.
# ---------------------------------------------------------------------------
# --single-shot: one daily file, step 2a only (see the header).
if [ -n "$SINGLE_SHOT_FILE" ]; then
  [ -f "$SINGLE_SHOT_FILE" ] || { echo "promote.sh: --single-shot: no such file: $SINGLE_SHOT_FILE" >&2; exit 2; }
fi

ALL_MEM_FILES=()
if [ -z "$SINGLE_SHOT_FILE" ]; then   # --single-shot leaves ids for the next full run
  shopt -s nullglob
  for f in "$MEM_DIR"/preferences.md "$MEM_DIR"/system.md "$MEM_DIR"/projects.md \
           "$MEM_DIR"/decisions.md "$MEM_DIR"/[0-9]*.md; do
    [ -f "$f" ] && ALL_MEM_FILES+=( "$f" )
  done
  shopt -u nullglob
fi

PENDING_FILES=()
if [ "${#ALL_MEM_FILES[@]}" -gt 0 ]; then
  while IFS= read -r pending_file; do
    [ -n "$pending_file" ] && PENDING_FILES+=( "$pending_file" )
  done < <(grep -l '^- id: pending' "${ALL_MEM_FILES[@]}" 2>/dev/null || true)
fi

if [ "${#PENDING_FILES[@]}" -gt 0 ]; then
  if $DRY_RUN; then
    for pending_file in "${PENDING_FILES[@]}"; do
      echo "  (dry-run) would hash pending ids in $pending_file"
    done
  elif python3 -c '' >/dev/null 2>&1; then
    python3 - "${PENDING_FILES[@]}" <<'PY' 2>/dev/null || true
import re, sys, hashlib

def rewrite(match):
    body = match.group(0)
    text_match = re.search(r"text:\s*\|\s*\n((?:[ \t]+.*\n?)+)", body)
    if not text_match:
        return body
    text = text_match.group(1).replace("\r\n", "\n").strip()
    sha = hashlib.sha1(text.encode("utf-8")).hexdigest()[:8]
    return body.replace("- id: pending", f"- id: mem_{sha}", 1)

for arg in sys.argv[1:]:
    # newline="": keep each file's line endings. Text mode on Windows rewrites
    # the whole file to CRLF (#135).
    try:
        with open(arg, encoding="utf-8", newline="") as fh:
            src = fh.read()
    except OSError:
        continue
    new = re.sub(r"- id: pending[\s\S]+?(?=^- id: |\Z)", rewrite, src, flags=re.MULTILINE)
    if new != src:
        with open(arg, "w", encoding="utf-8", newline="") as fh:
            fh.write(new)
PY
  fi
  # No python3 → ids stay pending; memory-search still works. Nothing to do.
fi

PROMOTED=0
SINGLE=0

# ---------------------------------------------------------------------------
# One pass over every daily file, shared by steps 2a and 2b. They used to walk
# the tree independently — one awk spawn per file each, for identical data.
# ---------------------------------------------------------------------------
DAILY_FILES=()
if [ -n "$SINGLE_SHOT_FILE" ]; then
  DAILY_FILES=( "$SINGLE_SHOT_FILE" )
else
  shopt -s nullglob
  for daily in "$MEM_DIR"/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].md; do
    DAILY_FILES+=( "$daily" )
  done
  shopt -u nullglob
fi

DAILY_TSV=""
if [ "${#DAILY_FILES[@]}" -gt 0 ]; then
  DAILY_TSV=$(list_entries "${DAILY_FILES[@]}")
fi

# ---------------------------------------------------------------------------
# Step 2a: single-shot curation — high-confidence L2 entries go straight to L3
# (no 2-strike wait). The schema treats `confidence: high` as a rule, so an
# agent that knows a fact matters can land it immediately via log.sh.
# ---------------------------------------------------------------------------
if [ -n "$DAILY_TSV" ]; then
  while IFS=$'\t' read -r f s e payload etype id conf ents src dec sup; do
    [ "$payload" = "-" ] && continue
    [ "$etype" = "-" ] && etype=""
    [ "$conf" = "high" ] || continue
    norm_key "$payload"; key="$NKEY"
    etype="${etype:-pattern}"
    l3_target_for_type "$etype"; target="$L3_TARGET"
    if l3_has_key "$target" "$key"; then saw_low "$target" "$key" high; continue; fi
    if $DRY_RUN; then
      echo "  promote (high) → $target  : ${payload:0:80}…"
      continue
    fi
    # Store the original payload verbatim; dedupe/id on the normalised key.
    append_l3 "$target" "$etype" "$payload" "$key" "high" "$f:$s-$e (single-shot, high-confidence)" \
      "$ents" "$src" "$dec" "$sup"
    SINGLE=$((SINGLE+1))
    if [ -n "$SINGLE_SHOT_FILE" ]; then echo "Curated to L3 ($L3_LAST_ID) → $target"; fi
  done <<< "$DAILY_TSV"
fi

# --single-shot stops here: no 2-strike, supersedes, L4 index or run stamp.
if [ -n "$SINGLE_SHOT_FILE" ]; then
  raise_low
  if [ "$RAISED" -gt 0 ] && ! $DRY_RUN; then echo "Raised to high in L3: $RAISED"; exit 0; fi
  [ "$SINGLE" -gt 0 ] || $DRY_RUN || echo "Nothing new to curate (already in L3) — $SINGLE_SHOT_FILE"
  exit 0
fi

# ---------------------------------------------------------------------------
# Step 2b: 2-strike rule — same medium/low fact in 2+ daily files → L3 (medium)
# ---------------------------------------------------------------------------
declare -A TEXT_COUNT
declare -A TEXT_SAMPLE_FILE
declare -A TEXT_SAMPLE_TYPE
declare -A TEXT_SAMPLE_ID
declare -A TEXT_SAMPLE_PAYLOAD   # first sighting, verbatim — the key is lowercased
declare -A TEXT_ENTS             # union over sightings, ", "-joined
declare -A TEXT_SRC              # first sighting that names a real source
declare -A TEXT_DEC              # earliest decided:
declare -A TEXT_SUP              # last sighting that supersedes something

# merge_entities "a, b" "b, c" → REPLY="a, b, c" (order kept, no forks)
merge_entities() {
  local out="$1" e
  [ "$out" = "-" ] && out=""
  local IFS=','
  for e in $2; do
    e="${e#"${e%%[![:space:]]*}"}"; e="${e%"${e##*[![:space:]]}"}"
    [ -n "$e" ] && [ "$e" != "-" ] || continue
    case ", $out, " in *", $e, "*) ;; *) out="${out:+$out, }$e" ;; esac
  done
  REPLY="$out"
}

if [ -n "$DAILY_TSV" ]; then
  while IFS=$'\t' read -r f s e payload etype id conf ents src dec sup; do
    [ "$payload" = "-" ] && continue
    [ "$etype" = "-" ] && etype=""
    norm_key "$payload"; key="$NKEY"
    TEXT_COUNT["$key"]=$(( ${TEXT_COUNT["$key"]:-0} + 1 ))
    TEXT_SAMPLE_FILE["$key"]="$f:$s-$e"
    TEXT_SAMPLE_TYPE["$key"]="${etype:-pattern}"
    TEXT_SAMPLE_ID["$key"]="$id"
    [ -n "${TEXT_SAMPLE_PAYLOAD["$key"]:-}" ] || TEXT_SAMPLE_PAYLOAD["$key"]="$payload"
    merge_entities "${TEXT_ENTS["$key"]:-}" "$ents"; TEXT_ENTS["$key"]="$REPLY"
    case "$src" in -|log.sh) ;; *) [ -n "${TEXT_SRC["$key"]:-}" ] || TEXT_SRC["$key"]="$src" ;; esac
    case "$sup" in mem_*) TEXT_SUP["$key"]="$sup" ;; esac
    if [[ $dec =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] && { [ -z "${TEXT_DEC["$key"]:-}" ] || [[ $dec < ${TEXT_DEC["$key"]} ]]; }; then
      TEXT_DEC["$key"]="$dec"
    fi
  done <<< "$DAILY_TSV"
fi

for key in "${!TEXT_COUNT[@]}"; do
  count=${TEXT_COUNT["$key"]}
  [ "$count" -lt 2 ] && continue

  etype=${TEXT_SAMPLE_TYPE["$key"]}
  l3_target_for_type "$etype"; target="$L3_TARGET"

  # Skip if already in L3 (e.g. promoted by single-shot above, or a prior run).
  if l3_has_key "$target" "$key"; then saw_low "$target" "$key" medium; continue; fi

  if $DRY_RUN; then
    echo "  promote → $target  (×$count)  : ${key:0:80}…"
    continue
  fi

  append_l3 "$target" "$etype" "${TEXT_SAMPLE_PAYLOAD["$key"]}" "$key" "medium" \
    "${TEXT_SAMPLE_FILE["$key"]} (×$count, 2-strike)" \
    "${TEXT_ENTS["$key"]:-}" "${TEXT_SRC["$key"]:-}" "${TEXT_DEC["$key"]:-}" "${TEXT_SUP["$key"]:-}"
  PROMOTED=$((PROMOTED+1))
done
raise_low

# ---------------------------------------------------------------------------
# --adopt: lessons from other projects, after the project's own facts, so those
# win. The entry keeps the id it has there: `supersedes:` between lessons works.
# ---------------------------------------------------------------------------
if [ -n "$ADOPT_FILE" ]; then
  ADOPTED=0
  while IFS=$'\t' read -r f s e payload etype id conf ents src dec sup; do
    [ "$payload" != "-" ] && [[ $id == mem_* ]] || continue
    norm_key "$payload"; key="$NKEY"
    l3_target_for_type "$etype"; target="$L3_TARGET"
    if l3_has_key "$target" "$key" || [ -n "${L3_KEYS["$target|$id"]:-}" ]; then
      echo "adopt: → $id: this project knows it already"; continue
    fi
    # Your lesson may replace another lesson, never what the project learned itself.
    case "${L3_KEYS["$target|$sup"]:-}" in ""|low) ;; *)
      echo "adopt: → $id would replace $sup, which this project learned itself: both stay"; sup="-" ;;
    esac
    if $DRY_RUN; then echo "adopt: would add $id → $target"; continue; fi
    KEY_ID="$id"
    append_l3 "$target" "$etype" "$payload" "$key" low "your lessons" "$ents" "your lessons, from $src" "$dec" "$sup"
    ADOPTED=$((ADOPTED + 1))
    echo "adopt: ✓ $id → $target"
  done < <(list_entries "$ADOPT_FILE")
  echo "adopt: $ADOPTED taken, with confidence low: agents find them by search."
fi

# ---------------------------------------------------------------------------
# Step 3: supersedes resolver, and repair of duplicated entries
#
# One awk per L3 file does both and writes the file only when something changed.
# No python: on Windows `python3` is often the Store stub, and the step used to
# do nothing there while counting every entry as superseded (#133).
#
# Duplicates: older kit versions re-appended an entry once its text carried the
# "[superseded by …]" tag (#134). Two blocks with one id and the same text become
# one; the copy with the tag or a `supersedes:` line stays. If both have one, or
# the texts differ, someone edited them: both are left alone.
# ---------------------------------------------------------------------------
SUPERSEDED=0
DEDUPED=0
for f in "$MEM_DIR"/preferences.md "$MEM_DIR"/system.md "$MEM_DIR"/projects.md "$MEM_DIR"/decisions.md; do
  [ -f "$f" ] || continue
  l3_tmp="$f.tmp.$$"
  # BINMODE: awk on Git Bash may read in text mode and lose the CRs this keeps.
  l3_changes=$(L3_OUT="$($DRY_RUN || printf '%s' "$l3_tmp")" awk -v BINMODE=3 '
    { raw[NR] = $0; line = $0; sub(/\r$/, "", line) }

    line ~ /^- id:[[:space:]]/ {
      b = ++n; first[b] = NR; last[b] = NR; in_text = 0
      id[b] = line; sub(/^- id:[[:space:]]*/, "", id[b]); sub(/[[:space:]].*$/, "", id[b])
      next
    }
    b && line ~ /^[^[:space:]]/ { b = 0 }   # a heading or a list ends the entry
    !b { next }
    { last[b] = NR }
    line ~ /^[[:space:]]*$/ { next }
    line ~ /^[[:space:]]+supersedes:[[:space:]]*mem_[0-9a-f]+/ {
      v = line; sub(/^[[:space:]]+supersedes:[[:space:]]*/, "", v); sub(/[[:space:]].*$/, "", v)
      sup[b] = v
    }
    line ~ /\[superseded by/ { tagged[b] = 1 }
    line ~ /^[[:space:]]+text:[[:space:]]*\|[[:space:]]*$/ { in_text = 1; text_end[b] = NR; next }
    in_text {
      text_end[b] = NR
      v = line; gsub(/\[superseded by [^]]*\]/, "", v); gsub(/[[:space:]]+/, " ", v)
      sub(/^ /, "", v); sub(/ $/, "", v)
      if (v != "") text[b] = text[b] " " tolower(v)
    }

    END {
      for (b = 1; b <= n; b++) {
        if (id[b] !~ /^mem_/) continue
        k = id[b] SUBSEP text[b]
        if (!(k in kept)) { kept[k] = b; continue }
        o = kept[k]
        if (!tagged[b] && sup[b] == "") gone = b
        else if (!tagged[o] && sup[o] == "") { gone = o; kept[k] = b }
        else continue
        drop[gone] = 1; changed = 1
        print "dup\t" id[gone] "\t-"
        for (i = first[gone]; i <= last[gone]; i++) skip[i] = 1
      }
      for (b = 1; b <= n; b++)
        if (!drop[b] && sup[b] != "" && sup[b] != id[b] && !(sup[b] in newer)) newer[sup[b]] = id[b]
      for (b = 1; b <= n; b++)
        if (!drop[b] && !tagged[b] && text_end[b] && (id[b] in newer)) {
          tag[text_end[b]] = newer[id[b]]; changed = 1
          print "tag\t" id[b] "\t" newer[id[b]]
        }
      if (!changed) exit
      out = ENVIRON["L3_OUT"]
      if (out == "") exit
      for (i = 1; i <= NR; i++) {
        if (i in skip) continue
        print raw[i] > out
        if (i in tag) print "    [superseded by " tag[i] "]" (raw[i] ~ /\r$/ ? "\r" : "") > out
      }
      close(out)
    }
  ' "$f") || { echo "promote.sh: could not resolve supersedes in $f" >&2; rm -f "$l3_tmp"; continue; }
  [ -n "$l3_changes" ] || continue
  if $DRY_RUN; then
    rm -f "$l3_tmp"
  elif ! mv "$l3_tmp" "$f"; then
    echo "promote.sh: could not rewrite $f — nothing in it was superseded" >&2
    rm -f "$l3_tmp"; continue
  fi
  while IFS=$'\t' read -r what older new_id; do
    if [ "$what" = tag ]; then
      if $DRY_RUN; then echo "  supersede $older  ←  $new_id  in $f"; else SUPERSEDED=$((SUPERSEDED+1)); fi
    else
      if $DRY_RUN; then echo "  drop duplicate $older  in $f"; else DEDUPED=$((DEDUPED+1)); fi
    fi
  done <<< "$l3_changes"
done

# ---------------------------------------------------------------------------
# Step 4: regenerate L4 root summary
# ---------------------------------------------------------------------------
regen_root() {
  $DRY_RUN && { echo "  (dry-run) would regenerate $ROOT"; return; }

  # One awk per file for both counts, instead of a grep each.
  CNT_HIGH=0; CNT_TOTAL=0
  count_pair() {
    CNT_HIGH=0; CNT_TOTAL=0
    [ -f "$1" ] || return 0
    local pair
    pair=$(awk '
      /^- id: / { t++ }
      /^[[:space:]]*confidence:[[:space:]]*high/ { h++ }
      END { printf "%d %d", h+0, t+0 }
    ' "$1")
    CNT_HIGH="${pair% *}"
    CNT_TOTAL="${pair#* }"
  }

  count_pair "$MEM_DIR/preferences.md"; pref_h=$CNT_HIGH; pref_t=$CNT_TOTAL
  count_pair "$MEM_DIR/system.md";      syst_h=$CNT_HIGH; syst_t=$CNT_TOTAL
  count_pair "$MEM_DIR/projects.md";                      proj_t=$CNT_TOTAL
  count_pair "$MEM_DIR/decisions.md";                     dec_t=$CNT_TOTAL

  # l4_list FILE ORDER → up to 10 live entries; a superseded one is not a current
  # fact. ORDER: high (high confidence only, file order) or newest (last first).
  l4_list() {
    [ -f "$1" ] || { echo "_(none yet)_"; return 0; }
    awk -v order="$2" '
      function flush() {
        if (id != "" && txt != "" && !dead && (order == "newest" || conf == "high"))
          out[n++] = "- " id (order == "newest" ? " (" d ")" : "") " — " txt
        id = ""
      }
      { sub(/\r$/, "") }
      /^- id:/ { flush(); id = $3; d = conf = txt = ""; dead = in_text = 0; next }
      /^[^[:space:]]/ { flush(); next }
      /\[superseded by/ { dead = 1 }
      !in_text && /^[[:space:]]+decided:/ { d = $2 }
      !in_text && /^[[:space:]]+confidence:/ { conf = $2 }
      /^[[:space:]]+text:/ { in_text = 1; next }
      in_text && txt == "" && /[^[:space:]]/ { txt = $0; sub(/^[[:space:]]+/, "", txt) }
      END {
        flush()
        if (!n) print "_(none yet)_"
        for (i = 0; i < n && i < 10; i++) print out[order == "newest" ? n - 1 - i : i]
      }' "$1"
  }

  {
    echo "# Memory Index (L4)"
    echo
    echo "_Generated by \`memory/tools/promote.sh\` on $(date -u +%Y-%m-%dT%H:%M:%SZ). Do not hand-edit._"
    echo
    echo "## High-confidence preferences ($pref_h high / $pref_t total)"
    l4_list "$MEM_DIR/preferences.md" high
    echo
    echo "## High-confidence system facts ($syst_h high / $syst_t total)"
    l4_list "$MEM_DIR/system.md" high
    echo
    echo "## Recent decisions ($dec_t total — newest first)"
    l4_list "$MEM_DIR/decisions.md" newest
    echo
    echo "## Recent supersessions"
    grep -RnE '\[superseded by mem_' "$MEM_DIR/" 2>/dev/null | head -n 10 \
      | awk -F: '{ printf "- %s:%s\n", $1, $2 }' || echo "_(none yet)_"
    echo
    echo "## Drilldowns"
    echo "- preferences → \`$MEM_DIR/preferences.md\`"
    echo "- system → \`$MEM_DIR/system.md\`"
    echo "- projects → \`$MEM_DIR/projects.md\`"
    echo "- decisions → \`$MEM_DIR/decisions.md\`"
  } > "$ROOT"
}

regen_root

# ---------------------------------------------------------------------------
# Step 5 (opt-in): propose hardening for high-confidence L3 entries
# ---------------------------------------------------------------------------
if $PROPOSE_HARDENING; then
  mkdir -p "$PATCHES_DIR"
  while IFS= read -r line; do
    id=$(printf '%s' "$line" | awk '{print $3}')
    text_block=$(grep -A12 "^- id: $id" "$MEM_DIR"/*.md 2>/dev/null \
                 | sed -nE 's/^[[:space:]]+text:.*$//; /text: \|/,/^- /p' | head -n 4 \
                 | grep -v '^- id:' | sed -E 's/^[[:space:]]+//')
    case "$line" in
      *preferences.md*) agent="cmok" ;;
      *system.md*)      agent="architecture-planning" ;;
      *projects.md*)    agent="requirements-eliciting" ;;
      *decisions.md*)   agent="architecture-planning" ;;
      *)                agent="cmok" ;;
    esac
    out="$PATCHES_DIR/${agent}.md"
    {
      echo ""
      echo "### Hardening proposal — $id ($TODAY)"
      echo "_Promoted from L3; high confidence. Source: ${line}_"
      echo ""
      echo "$text_block"
    } >> "$out"
  done < <(grep -RnE '^[[:space:]]*confidence:[[:space:]]*high' "$MEM_DIR/preferences.md" "$MEM_DIR/system.md" 2>/dev/null \
           | head -n 20 \
           | awk -F: '{print $1":"$2" id "}')
  echo "  Hardening proposals written to $PATCHES_DIR/  (review with apply-patches.sh)"
fi

# Stamp the run so log.sh can skip a redundant one (see log.sh, issue #8).
if ! $DRY_RUN; then
  printf '%(%s)T\n' -1 > "$MEM_DIR/.last-promote" 2>/dev/null || true
fi

echo
echo "Done. Promoted: $PROMOTED (2-strike) + $SINGLE (high-confidence). Raised: $RAISED. Superseded: $SUPERSEDED. Duplicates removed: $DEDUPED. Index: $ROOT"
