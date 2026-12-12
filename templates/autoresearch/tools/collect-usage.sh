#!/usr/bin/env bash
# Read MEASURED token usage out of the agent harness's session transcript.
#
# Why this exists: every agent prompt in the kit used to pass
# `--tokens <approx_tokens_used>` to record-metrics.sh — a number the model
# guessed about itself. Guessed tokens make a guessed cost, and Veles then
# ratchets on a composite metric whose cost term is fiction. The harness
# already writes the real numbers; this reads them.
#
# Harnesses read (issue #70):
#   claude  Claude Code. ~/.claude/projects/<slug>/<session>.jsonl; every
#           assistant entry carries `message.usage` (input, output, cache-write
#           per TTL, cache-read) and `message.model`. Subagents write
#           <session>/subagents/agent-<id>.jsonl.
#   omp     oh-my-pi. ~/.omp/agent/sessions/<project>/<ts>_<id>.jsonl, first
#           line a `{"type":"session","cwd":…}` header; assistant entries are
#           `{"type":"message","message":{"role":"assistant","usage":{input,
#           output,cacheRead,cacheWrite,cttl,cost},"model":…}}`. Subagents
#           write <session>/<AgentId>.jsonl, nesting the same way. omp gives
#           every bash command PI_SESSION_FILE, the transcript's exact path.
#
# Usage:
#   collect-usage.sh [--since <epoch-seconds>] [--session <id>] [--cwd <path>]
#                    [--run-start <epoch>] [--harness auto|claude|omp] [--transcript <file>]
#                    [--agent <name>] [--pricing <file>] [--prices <file>] [--sidechain-only]
#                    [--json|--tokens|--cost]
#
#   --since            Only count messages at or after this epoch second.
#                      record-metrics.sh passes the start mark agents write
#                      with --mark-start. Default: the whole transcript.
#   --run-start        When the run being measured began, if before --since
#                      (record-metrics.sh: a second row of one run). Only used
#                      to pick the agent's subagent transcript. Default: --since.
#   --session          Session id. Default: newest transcript for --cwd.
#   --cwd              Project root the session ran in. Default: $PWD.
#   --harness          Whose transcripts to read. Default: $TLK_HARNESS, else
#                      auto — omp's PI_SESSION_FILE when set, then the newest
#                      transcript for --cwd across both harnesses.
#   --transcript       Read this transcript file; the harness is read off its
#                      first line. For a harness or a location the search
#                      above does not know. Default: $TLK_TRANSCRIPT — set it
#                      in the agent's environment and record-metrics.sh, which
#                      agents call without arguments, reads it too (#70).
#   --agent            Agent whose run this is. When one of the session's
#                      subagent transcripts holds that agent's
#                      `record-metrics.sh --mark-start --agent <name>` call,
#                      only that subagent's usage is counted (with omp, plus
#                      the subagents it spawned). record-metrics.sh passes it.
#   --sidechain-only   Count only subagent turns. Use when a subagent wants
#                      its own usage rather than the session's.
#   --pricing          The kit's price table (Anthropic's list prices). Default:
#                      <artefacts>/autoresearch/tools/pricing.json, falling back
#                      to the kit template next to this script.
#   --prices           The user's price table: any model, negotiated rates,
#                      provider globs, aliases. Default:
#                      <artefacts>/autoresearch/prices.json (see price.sh).
#   --json             Full breakdown (default). `by_pair` lists usage per
#                      provider/model pair: tokens, cost, and which price was
#                      used. TLK_PROVIDER names the provider for turns whose
#                      transcript does not (see PROVIDER below).
#   --tokens           Total tokens only, one integer — for `--tokens "$(...)"`.
#   --cost             Cost in USD only, one number.
#
# Exit codes:
#   0  measured something
#   3  no transcript / no usage rows in range — caller must NOT invent a number
#   2  bad arguments
#
# Requires: jq. Without jq it exits 3 (unknown), never a fabricated 0.

set -euo pipefail

SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(pwd)"
ARTEFACTS="${ARTEFACTS_DIR:-$PROJECT_ROOT/.tlk}"

SINCE=""
RUN_START=""
SESSION=""
TARGET_CWD="$PROJECT_ROOT"
CWD_GIVEN=false
HARNESS="${TLK_HARNESS:-auto}"
TRANSCRIPT_ARG="${TLK_TRANSCRIPT:-}"
PRICING=""
USER_PRICES=""
SIDECHAIN_ONLY=false
AGENT=""
MODE="json"

while [ $# -gt 0 ]; do
  case "$1" in
    --since)          SINCE="$2"; shift 2 ;;
    --run-start)      RUN_START="$2"; shift 2 ;;
    --session)        SESSION="$2"; shift 2 ;;
    --cwd)            TARGET_CWD="$2"; CWD_GIVEN=true; shift 2 ;;
    --harness)        HARNESS="$2"; shift 2 ;;
    --transcript)     TRANSCRIPT_ARG="$2"; shift 2 ;;
    --agent)          AGENT="$2"; shift 2 ;;
    --pricing)        PRICING="$2"; shift 2 ;;
    --prices)         USER_PRICES="$2"; shift 2 ;;
    --sidechain-only) SIDECHAIN_ONLY=true; shift ;;
    --json)           MODE="json"; shift ;;
    --tokens)         MODE="tokens"; shift ;;
    --cost)           MODE="cost"; shift ;;
    -h|--help)        sed -n '2,69p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "collect-usage: unknown arg: $1" >&2; exit 2 ;;
  esac
done
case "$HARNESS" in
  auto|claude|omp) ;;
  *) echo "collect-usage: unknown harness: $HARNESS (auto, claude or omp)" >&2; exit 2 ;;
esac

if ! command -v jq >/dev/null 2>&1; then
  echo "collect-usage: jq not found — cannot measure usage. Record tokens as null." >&2
  exit 3
fi

# ---------------------------------------------------------------------------
# Locate the transcript.
#
# Neither harness's directory naming is trusted. Claude Code's slug is computed
# as a fast first guess; omp's has four schemes across releases (home-, tmp-
# and absolute-relative, plus hashed). Either way a file is confirmed by the
# `cwd` recorded inside it, newest file first.
# ---------------------------------------------------------------------------
CLAUDE_PROJECTS="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects"

# Normalise a path for comparison: forward slashes, no trailing slash, and one
# spelling for a Windows drive. Git Bash's `pwd` says /c/Users/me/proj while
# Claude Code records C:\Users\me\proj; compared raw, no transcript ever
# matched on Windows and every row came out "source":"none" (issues #27, #31).
_norm_path() {
  local p
  p=$(printf '%s' "$1" | tr '\\' '/' | sed 's:/*$::')
  case "$p" in
    /cygdrive/[A-Za-z]/*|/cygdrive/[A-Za-z]) p="${p#/cygdrive}" ;;
  esac
  case "$p" in
    /[A-Za-z]/*|/[A-Za-z]) p="${p:1:1}:${p:2}" ;;
  esac
  # Windows paths are case-insensitive: fold a drive path to lower case.
  case "$p" in
    [A-Za-z]:*) p=$(printf '%s' "$p" | tr '[:upper:]' '[:lower:]') ;;
  esac
  [ -n "$p" ] || p="/"
  printf '%s' "$p"
}
WANT_CWD="$(_norm_path "$TARGET_CWD")"

_file_cwd() {
  # The recorded cwd, from the first entry that has one. Only the head of the
  # file is read: transcripts run to tens of MB and the identifying `cwd`
  # appears within the first few entries (omp: the header, line 1). Scanning
  # whole files here turned a lookup into a minutes-long sweep.
  head -n 200 "$1" 2>/dev/null | jq -R -r 'fromjson? | select(.cwd != null) | .cwd' 2>/dev/null | head -n1 || true
}

# omp starts every transcript with a {"type":"session"} header; Claude Code
# never writes that type.
_is_omp_file() {
  head -n1 "$1" 2>/dev/null | jq -R -e 'fromjson? | .type == "session"' >/dev/null 2>&1
}

_claude_locate() {
  [ -d "$CLAUDE_PROJECTS" ] || return 1
  local f slug slug_src
  if [ -n "$SESSION" ]; then
    f=$(find "$CLAUDE_PROJECTS" -name "$SESSION.jsonl" -type f 2>/dev/null | head -n1)
    [ -n "$f" ] || return 1
    printf '%s' "$f"; return 0
  fi
  # Claude Code's directory name: every non-alphanumeric character becomes
  # "-", from the native path (C:\Users\me -> C--Users-me). Only a first guess.
  slug_src="$TARGET_CWD"
  case "$TARGET_CWD" in
    /[A-Za-z]/*) slug_src="$(printf '%s' "${TARGET_CWD:1:1}" | tr '[:lower:]' '[:upper:]'):${TARGET_CWD:2}" ;;
  esac
  slug=$(printf '%s' "$slug_src" | sed 's/[^A-Za-z0-9]/-/g')
  while IFS= read -r f; do
    [ -f "$f" ] || continue
    if [ "$(_norm_path "$(_file_cwd "$f")")" = "$WANT_CWD" ]; then printf '%s' "$f"; return 0; fi
  done < <(
    { ls -1t "$CLAUDE_PROJECTS/$slug"/*.jsonl 2>/dev/null || true
      ls -1t "$CLAUDE_PROJECTS"/*/*.jsonl 2>/dev/null | head -n 50 || true; }
  )
  return 1
}

# omp's sessions roots, as its own resolver picks them (pi-utils dirs.ts):
# PI_CODING_AGENT_DIR overrides the agent dir; an existing $XDG_DATA_HOME/omp
# replaces it on Linux and macOS; a named profile lives under profiles/<name>.
_omp_roots() {
  local cfg="$HOME/${PI_CONFIG_DIR:-.omp}" prof="${OMP_PROFILE-${PI_PROFILE:-}}" r
  for r in \
    ${PI_CODING_AGENT_DIR:+"$PI_CODING_AGENT_DIR/sessions"} \
    ${prof:+"$cfg/profiles/$prof/agent/sessions"} \
    ${prof:+${XDG_DATA_HOME:+"$XDG_DATA_HOME/omp/profiles/$prof/sessions"}} \
    ${XDG_DATA_HOME:+"$XDG_DATA_HOME/omp/sessions"} \
    "$cfg/agent/sessions"; do
    [ -d "$r" ] && printf '%s\n' "$r"
  done
  return 0
}

OMP_FROM_ENV=false
_omp_locate() {
  local f r
  local -a roots=()
  while IFS= read -r r; do roots+=( "$r" ); done < <(_omp_roots)
  if [ -n "$SESSION" ]; then
    [ ${#roots[@]} -gt 0 ] || return 1
    f=$(find "${roots[@]}" \( -name "*_$SESSION.jsonl" -o -name "$SESSION.jsonl" \) -type f 2>/dev/null | head -n1)
    [ -n "$f" ] || return 1
    printf '%s' "$f"; return 0
  fi
  # Running inside omp: the command was handed its own transcript. A subagent
  # gets its own file here, which is exactly the run being measured. An
  # explicit --cwd asks about another project, so the search decides then.
  if [ "$CWD_GIVEN" = false ] && [ -n "${PI_SESSION_FILE:-}" ] && [ -f "$PI_SESSION_FILE" ]; then
    printf '%s' "$PI_SESSION_FILE"; return 0
  fi
  [ ${#roots[@]} -gt 0 ] || return 1
  while IFS= read -r f; do
    [ -f "$f" ] || continue
    if [ "$(_norm_path "$(_file_cwd "$f")")" = "$WANT_CWD" ]; then printf '%s' "$f"; return 0; fi
  done < <(for r in "${roots[@]}"; do ls -1t "$r"/*/*.jsonl 2>/dev/null | head -n 50 || true; done)
  return 1
}

TRANSCRIPT=""
if [ -n "$TRANSCRIPT_ARG" ]; then
  [ -f "$TRANSCRIPT_ARG" ] || { echo "collect-usage: no such transcript: $TRANSCRIPT_ARG" >&2; exit 3; }
  TRANSCRIPT="$TRANSCRIPT_ARG"
  if [ "$HARNESS" = auto ]; then
    if _is_omp_file "$TRANSCRIPT"; then HARNESS=omp; else HARNESS=claude; fi
  fi
else
  c_t=""; o_t=""
  if [ "$HARNESS" != omp ]; then c_t=$(_claude_locate || true); fi
  if [ "$HARNESS" != claude ]; then
    o_t=$(_omp_locate || true)
    # _omp_locate ran in a subshell; re-derive whether it took the env path.
    [ -n "$o_t" ] && [ "$o_t" = "${PI_SESSION_FILE:-}" ] && [ "$CWD_GIVEN" = false ] && OMP_FROM_ENV=true
  fi
  if [ -n "$c_t" ] && [ -n "$o_t" ]; then
    # Both harnesses have run in this project. The one this command runs
    # under says so (PI_SESSION_FILE, CLAUDECODE); otherwise the transcript
    # written last is the run in progress.
    if [ "$OMP_FROM_ENV" = true ]; then c_t=""
    elif [ "${CLAUDECODE:-}" = 1 ]; then o_t=""
    elif [ "$o_t" -nt "$c_t" ]; then c_t=""
    else o_t=""; fi
  fi
  if [ -n "$o_t" ]; then TRANSCRIPT="$o_t"; HARNESS=omp
  elif [ -n "$c_t" ]; then TRANSCRIPT="$c_t"; HARNESS=claude
  fi
  if [ -z "$TRANSCRIPT" ]; then
    if [ -n "$SESSION" ]; then
      echo "collect-usage: no transcript for session $SESSION (harness: $HARNESS)" >&2
    else
      echo "collect-usage: no transcript found for $WANT_CWD (harness: $HARNESS; looked in $CLAUDE_PROJECTS$(_omp_roots | sed 's/^/, /' | tr -d '\n'))" >&2
      echo "collect-usage: another harness? Pass --transcript <file>, or set TLK_TRANSCRIPT=<file> in its environment." >&2
    fi
    exit 3
  fi
fi

# ---------------------------------------------------------------------------
# Which files to read.
#
# A subagent's turns go to their own file, not into the session transcript:
#   claude  <session>/subagents/agent-<id>.jsonl
#   omp     <session>/<AgentId>.jsonl, its own subagents under
#           <session>/<AgentId>/ (advisor transcripts sit there too; billed,
#           so counted)
# An agent dispatched as a subagent (the normal case for cmok, bagnik, zlydni…)
# therefore had no usage in the session file, and every row it recorded came
# out "source":"none" (issue #27).
#
#   --agent <name>  the subagent file holding that agent's --mark-start call,
#                   newest first. That file is the run (omp: with what it
#                   spawned); nothing else is counted. Not found → the agent
#                   ran in the main thread: fall through to the session.
#   otherwise       the session transcript plus its subagent files.
# ---------------------------------------------------------------------------
_mark_re=""
# Does FILE hold the agent's --mark-start call made in this run? A subagent
# file from an earlier run of the same agent holds the same call; taking it
# counted only that old run's turns, none of them in range, and the row came
# out "no usage rows in range" (#85). With --since (--run-start when given),
# the call must be no older than it (a minute's slack); a file whose entries carry no timestamp passes.
_holds_mark() {
  grep -E -- "$_mark_re" "$1" 2>/dev/null > "$_MARK_TMP" || return 1
  local s=${RUN_START:-$SINCE}
  [ -n "$s" ] || return 0
  jq -R -n -e --argjson s "$s" '
    [ inputs | fromjson? | .timestamp
      | if type == "number" then (if . > 100000000000 then . / 1000 else . end)
        elif type == "string" then (sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601? // null)
        else null end ]
    | length == 0 or any(. == null or . >= $s - 60)' "$_MARK_TMP" >/dev/null 2>&1
}
_MARK_TMP=""
if [ -n "$AGENT" ]; then
  _MARK_TMP="$(mktemp)"
  _agent_re=$(printf '%s' "$AGENT" | sed 's/[.]/\\./g')
  _mark_re="\"command\":\"[^\"]*record-metrics\\.sh --mark-start --agent ${_agent_re}([^A-Za-z0-9_.-]|\$)"
fi

# omp: a transcript and every transcript nested under it.
_omp_tree() {
  printf '%s\n' "$1"
  [ -d "${1%.jsonl}" ] && find "${1%.jsonl}" -name '*.jsonl' -type f 2>/dev/null
  return 0
}

FILES=()
OMP_TOP=""
if [ "$HARNESS" = omp ]; then
  # The top-level session: walk up while <dir>.jsonl exists next to the dir.
  OMP_TOP="$TRANSCRIPT"
  while [ -f "$(dirname "$OMP_TOP").jsonl" ]; do OMP_TOP="$(dirname "$OMP_TOP").jsonl"; done
  if [ -n "$_mark_re" ]; then
    _cands=()
    while IFS= read -r f; do [ "$f" != "$OMP_TOP" ] && _cands+=( "$f" ); done < <(_omp_tree "$OMP_TOP")
    if [ ${#_cands[@]} -gt 0 ]; then
      while IFS= read -r f; do
        [ -f "$f" ] || continue
        if _holds_mark "$f"; then
          while IFS= read -r g; do FILES+=( "$g" ); done < <(_omp_tree "$f")
          break
        fi
      done < <(ls -1t -- "${_cands[@]}" 2>/dev/null | head -n 30 || true)
    fi
  fi
  if [ ${#FILES[@]} -eq 0 ]; then
    while IFS= read -r g; do FILES+=( "$g" ); done < <(_omp_tree "$TRANSCRIPT")
  fi
else
  if [ -n "$_mark_re" ]; then
    _proj_dir=$(dirname "$TRANSCRIPT")
    while IFS= read -r f; do
      [ -f "$f" ] || continue
      if _holds_mark "$f"; then FILES=( "$f" ); break; fi
    done < <(ls -1t "$_proj_dir"/*/subagents/*.jsonl 2>/dev/null | head -n 30 || true)
  fi
  if [ ${#FILES[@]} -eq 0 ]; then
    FILES=( "$TRANSCRIPT" )
    _sub_dir="${TRANSCRIPT%.jsonl}/subagents"
    if [ -d "$_sub_dir" ]; then
      for f in "$_sub_dir"/*.jsonl; do [ -f "$f" ] && FILES+=( "$f" ); done
    fi
  fi
fi

[ -z "$_MARK_TMP" ] || rm -f "$_MARK_TMP"
_MARK_TMP=""

# ---------------------------------------------------------------------------
# Price tables. Never inlined in this script: the numbers go stale, and a stale
# number baked into code is indistinguishable from an invented one. Two files,
# two owners (issue #118):
#   tools/pricing.json  the kit's: Anthropic's list prices, with where they came
#                       from and when they were checked
#   prices.json         the user's: anything else. The kit never writes it.
#                       This project's in <artefacts>/autoresearch/, yours for
#                       every project in ~/.config/talaka/ (#121); the
#                       project's wins.
# The lookup itself lives in price.jq, shared with estimate.sh.
# ---------------------------------------------------------------------------
if [ -z "$PRICING" ]; then
  if [ -f "$ARTEFACTS/autoresearch/tools/pricing.json" ]; then
    PRICING="$ARTEFACTS/autoresearch/tools/pricing.json"
  elif [ -f "$SELF_DIR/pricing.json" ]; then
    PRICING="$SELF_DIR/pricing.json"
  fi
fi
if [ -n "$PRICING" ] && [ ! -f "$PRICING" ]; then PRICING=""; fi
[ -n "$USER_PRICES" ] || USER_PRICES="$ARTEFACTS/autoresearch/prices.json"
if [ ! -f "$USER_PRICES" ]; then
  USER_PRICES=""
elif ! jq empty "$USER_PRICES" >/dev/null 2>&1; then
  echo "collect-usage: $USER_PRICES is not valid JSON — ignored." >&2
  USER_PRICES=""
fi
GLOBAL_PRICES="${TALAKA_USER_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/talaka}/prices.json"
if [ ! -f "$GLOBAL_PRICES" ]; then
  GLOBAL_PRICES=""
elif ! jq empty "$GLOBAL_PRICES" >/dev/null 2>&1; then
  echo "collect-usage: $GLOBAL_PRICES is not valid JSON — ignored." >&2
  GLOBAL_PRICES=""
fi
if [ -z "$PRICING" ] && [ -z "$USER_PRICES" ] && [ -z "$GLOBAL_PRICES" ]; then
  echo "collect-usage: no pricing.json — reporting tokens, cost null." >&2
fi
PRICES_JQ="$SELF_DIR/price.jq"
if [ ! -f "$PRICES_JQ" ]; then
  echo "collect-usage: price.jq missing next to this script — re-run update.sh." >&2
  exit 1
fi

SINCE_ARG="${SINCE:-0}"

# jq --slurpfile needs a real path: process substitution does not survive on
# Git Bash (/dev/fd is not there). Materialise the price table.
_PRICE_TMP="$(mktemp)"; printf 'null\n' > "$_PRICE_TMP"
_PRICE_FILE="${PRICING:-$_PRICE_TMP}"
_USER_FILE="${USER_PRICES:-$_PRICE_TMP}"
_GLOBAL_FILE="${GLOBAL_PRICES:-$_PRICE_TMP}"
# Must end in a true command: bash takes the EXIT trap's last status as the
# script's exit status, so a bare `[ -n "" ]` here would report failure on every
# successful run — and callers gate on that status.
_ROWS_TMP=""
cleanup() {
  [ -n "$_PRICE_TMP" ] && rm -f "$_PRICE_TMP"
  [ -n "$_ROWS_TMP" ] && rm -f "$_ROWS_TMP"
  [ -n "$_MARK_TMP" ] && rm -f "$_MARK_TMP"
  return 0
}
trap cleanup EXIT

# ---------------------------------------------------------------------------
# omp rows, rewritten in Claude Code's shape so one pass prices both.
#
#   usage.input / output / cacheRead      input_tokens / output_tokens /
#                                         cache_read_input_tokens
#   usage.cacheWrite, usage.cttl          cache_creation_input_tokens and, when
#                                         omp has the TTL split, cache_creation
#   usage.orchestration.*                 provider-side tokens, billed: folded
#                                         into the matching kind
#   usage.cost.total                      omp's own price for the turn, kept as
#                                         harness_cost
#   a file below the top-level session    isSidechain
#
# Only assistant `message` entries count: a subagent's result reaches the
# parent as a toolResult, so nothing is summed twice. A line that does not
# parse (the live file's last line, mid-write) is skipped, not fatal.
# ---------------------------------------------------------------------------
SUM_FILES=( "${FILES[@]}" )
if [ "$HARNESS" = omp ]; then
  _ROWS_TMP="$(mktemp)"
  for f in "${FILES[@]}"; do
    jq -R -c --argjson side "$([ "$f" = "$OMP_TOP" ] && echo false || echo true)" '
      fromjson?
      | select(.type == "message" and .message.role == "assistant"
               and (.message.usage | type) == "object")
      | .message.usage as $u
      | {
          type: "assistant", timestamp: .timestamp, isSidechain: $side,
          message: {
            model: (.message.model // "unknown"),
            provider: (.message.provider // null),
            harness_cost: ($u.cost.total // null),
            usage: {
              input_tokens: (($u.input // 0) + ($u.orchestration.input // 0)),
              output_tokens: (($u.output // 0) + ($u.orchestration.output // 0)),
              cache_read_input_tokens: (($u.cacheRead // 0) + ($u.orchestration.cacheRead // 0)),
              cache_creation_input_tokens: ($u.cacheWrite // 0),
              cache_creation: (if ($u.cttl | type) == "object"
                then { ephemeral_5m_input_tokens: ($u.cttl.ephemeral5m // 0),
                       ephemeral_1h_input_tokens: ($u.cttl.ephemeral1h // 0) }
                else null end)
            }
          }
        }' "$f" >> "$_ROWS_TMP" 2>/dev/null || true
  done
  SUM_FILES=( "$_ROWS_TMP" )
fi

# ---------------------------------------------------------------------------
# Sum usage. One pass, grouped by provider/model pair.
#
# Counted token kinds, all of them billed and all of them real:
#   input_tokens                            uncached input
#   cache_creation.ephemeral_5m_input_tokens  5-minute cache writes  (1.25x input)
#   cache_creation.ephemeral_1h_input_tokens  1-hour cache writes    (2x input)
#   cache_read_input_tokens                 cache reads            (0.1x input)
#   output_tokens                           everything generated, thinking included
#
# The two cache-write TTLs are priced differently and are NOT interchangeable:
# a Claude Code session writes mostly 1h entries, so folding them into one
# "cache write" bucket at the 5m rate understates real cost by ~60% of that
# line. When the per-TTL breakdown is absent (older transcripts), the total in
# cache_creation_input_tokens falls back to the 5m rate and the row says so.
#
# PROVIDER. The same model costs different money, and spends different limits,
# depending on who serves it, so every row is keyed by (provider, model):
#   - omp writes `message.provider` on every turn; that wins.
#   - a Bedrock model id (`[us.]anthropic.claude-…-v1:0`) means bedrock, a
#     Vertex one (`claude-…@2025…`) means vertex.
#   - otherwise $PROVIDER_DEFAULT, worked out below from the harness's own
#     settings (CLAUDE_CODE_USE_BEDROCK/VERTEX/FOUNDRY, a non-Anthropic
#     ANTHROPIC_BASE_URL), and overridable with TLK_PROVIDER.
# The raw model id is kept; prices are looked up by the bare id (no provider
# prefix, version suffix, @date or -YYYYMMDD date), so a dated Claude Code id
# such as claude-haiku-4-5-20251001 finds claude-haiku-4-5.
#
# Price lookup per pair, first hit wins, and `price_source` says which:
#   provider    pricing.json `providers.<provider>.models.<bare id>`
#   first-party pricing.json `models.<bare id>` — for a partner provider this
#               is the Anthropic list price, and a warning says so
#   harness     the transcript's own cost figure (omp) — unless it is 0 for
#               nonzero tokens: a gateway with no configured rate, not a price
#   default     the default model's rate — a guess, and the output names it
# ---------------------------------------------------------------------------
if [ -n "${TLK_PROVIDER:-}" ]; then PROVIDER_DEFAULT=$TLK_PROVIDER
elif [ "$HARNESS" = omp ]; then PROVIDER_DEFAULT=unknown
elif [ -n "${CLAUDE_CODE_USE_BEDROCK:-}" ] && [ "${CLAUDE_CODE_USE_BEDROCK}" != 0 ]; then PROVIDER_DEFAULT=bedrock
elif [ -n "${CLAUDE_CODE_USE_VERTEX:-}" ] && [ "${CLAUDE_CODE_USE_VERTEX}" != 0 ]; then PROVIDER_DEFAULT=vertex
elif [ -n "${CLAUDE_CODE_USE_FOUNDRY:-}" ] && [ "${CLAUDE_CODE_USE_FOUNDRY}" != 0 ]; then PROVIDER_DEFAULT=foundry
else
  case "${ANTHROPIC_BASE_URL:-}" in
    ''|*://api.anthropic.com|*://api.anthropic.com/*) PROVIDER_DEFAULT=anthropic ;;
    *) PROVIDER_DEFAULT=gateway ;;
  esac
fi

# Only lines with a `"usage"` key reach jq (#76). A transcript runs to tens of
# MB, nearly all of it tool output, and parsing every line of it was most of a
# 30-second record-metrics.sh on Git Bash. Inside a JSON string the key's quotes
# are escaped (\"usage\"), so the match is a real key. Lines are parsed one by
# one (fromjson?): the live file's last line, mid-write, is skipped instead of
# failing the whole slurp.
result=$({ grep -h -F '"usage"' -- "${SUM_FILES[@]}" 2>/dev/null || true; } | jq -n -R \
  --argjson since "$SINCE_ARG" \
  --argjson sidechain_only "$([ "$SIDECHAIN_ONLY" = true ] && echo true || echo false)" \
  --arg provider_default "$PROVIDER_DEFAULT" \
  --slurpfile kit_arr "$_PRICE_FILE" --slurpfile user_arr "$_USER_FILE" --slurpfile global_arr "$_GLOBAL_FILE" "$(cat "$PRICES_JQ")"'
  def tok: .input + .cache_write_5m + .cache_write_1h + .cache_write_untyped + .cache_read + .output;
  [ inputs | fromjson? | objects ] as $all
  | any_table as $priced
  | kit_table as $pricing
  | [ $all[]
      | select(.message.usage != null)
      | select(($sidechain_only | not) or (.isSidechain == true))
      | select(
          ($since == 0)
          or ((.timestamp // ""
               | sub("\\.[0-9]+Z$"; "Z")
               | fromdateiso8601? // 0) >= $since)
        )
      | (.message.model // "unknown") as $model
      | { model: $model,
          provider: (.message.provider // ($model | shape_provider) // $provider_default),
          u: .message.usage,
          hc: (.message.harness_cost // null) }
    ] as $rows
  | ($rows | length) as $n
  | ($rows
     | group_by([.provider, .model])
     | map({
         provider:       .[0].provider,
         model:          .[0].model,
         input:          (map(.u.input_tokens // 0)            | add // 0),
         cache_write_5m: (map(.u.cache_creation.ephemeral_5m_input_tokens // 0) | add // 0),
         cache_write_1h: (map(.u.cache_creation.ephemeral_1h_input_tokens // 0) | add // 0),
         # Only used when the per-TTL split is missing entirely.
         cache_write_untyped: (map(
             if (.u.cache_creation | type) == "object"
             then 0 else (.u.cache_creation_input_tokens // 0) end) | add // 0),
         cache_read:     (map(.u.cache_read_input_tokens // 0) | add // 0),
         output:         (map(.u.output_tokens // 0)           | add // 0),
         harness_cost:   (map(.hc) | if all(. == null) then null else (map(. // 0) | add) end),
         messages:       length
       })
     | map(. as $m
         | price_lookup($m.provider; $m.model) as $hit
         | $hit.price as $own
         | (if ($priced | not) then null
            elif $hit.source != null then $hit.source
            # A harness that knows no rate for the model reports 0. That is not
            # a price: with tokens spent, fall through to the default rate
            # (named in the warning) rather than record a measured $0 (#88).
            elif $m.harness_cost != null and ($m.harness_cost > 0 or ($m | tok) == 0) then "harness"
            else "default" end) as $src
         | ($own // default_price) as $p
         | $m + {
             tokens: ($m | tok),
             price_source: $src,
             cost_usd: (
               if $src == null then null
               elif $src == "harness" then $m.harness_cost
               elif $p == null then 0
               else $m | cost_at($p) end) })
    ) as $pairs
  | ($pairs | group_by(.model) | map({
       key: .[0].model,
       value: {
         input:               (map(.input) | add),
         cache_write_5m:      (map(.cache_write_5m) | add),
         cache_write_1h:      (map(.cache_write_1h) | add),
         cache_write_untyped: (map(.cache_write_untyped) | add),
         cache_read:          (map(.cache_read) | add),
         output:              (map(.output) | add),
         harness_cost:        (map(.harness_cost) | if all(. == null) then null else (map(. // 0) | add) end),
         messages:            (map(.messages) | add)
       } }) | from_entries) as $by_model
  | { source: "transcript", messages: $n, by_model: $by_model,
      by_pair: ($pairs | map({provider, model, tokens, cost_usd, price_source, messages,
                              input, output, cache_read, cache_write_5m, cache_write_1h, cache_write_untyped})),
      tokens_total: ($pairs | map(.tokens) | add // 0),
      cost_usd: (if ($priced | not) then null else ($pairs | map(.cost_usd) | add // 0) end),
      priced: $priced,
      prices: ($pricing | if . == null then null else
          { verified: (._verified // false), fetched: (._fetched // null),
            source_url: (._source_url // null) } end),
      user_prices: (user_table != null),
      user_priced_models: ($pairs | map(select(.price_source == "user") | .model) | unique),
      untyped_cache_writes: ($pairs | map(.cache_write_untyped) | add // 0),
      harness_cost_usd: ($pairs | map(.harness_cost) | if all(. == null) then null else (map(. // 0) | add) end),
      harness_priced_models: ($pairs | map(select(.price_source == "harness") | .model) | unique),
      unpriced_models: ($pairs | map(select(.price_source == "default") | .model) | unique),
      first_party_priced: ($pairs | map(select(.price_source == "first-party"
                              and (.provider | IN("anthropic", "unknown") | not))
                              | .provider + "/" + .model) | unique) }
')

n=$(printf '%s' "$result" | jq -r '.messages')
if [ "$n" -eq 0 ]; then
  echo "collect-usage: no usage rows in range (since=$SINCE_ARG) in ${FILES[*]}" >&2
  exit 3
fi

unpriced=$(printf '%s' "$result" | jq -r '.unpriced_models | join(",")')
[ -z "$unpriced" ] || echo "collect-usage: no price for model(s): $unpriced — priced at the default model's rate. Price them: price.sh set <model> --input N --output N" >&2
harness_priced=$(printf '%s' "$result" | jq -r '.harness_priced_models | join(",")')
[ -z "$harness_priced" ] || echo "collect-usage: no price for model(s): $harness_priced — priced from the $HARNESS transcript's own cost figure." >&2
first_party=$(printf '%s' "$result" | jq -r '.first_party_priced | join(",")')
[ -z "$first_party" ] || echo "collect-usage: no provider price for $first_party — priced at Anthropic's list price. For the real rate: price.sh set <model> --provider <name> …" >&2

# Say it out loud when the price table has never been fetched. A cost computed
# from seed values is a real number from a possibly stale table, and the
# difference matters to whoever reads the row later.
verified=$(printf '%s' "$result" | jq -r 'if .prices == null then "n/a" else (.prices.verified // false) end')
if [ "$verified" = "false" ]; then
  echo "collect-usage: price table not verified — run fetch-pricing.sh. Cost uses shipped seed values." >&2
fi

case "$MODE" in
  tokens) printf '%s' "$result" | jq -r '.tokens_total' ;;
  cost)   printf '%s' "$result" | jq -r 'if .cost_usd == null then "null" else (.cost_usd | tostring) end' ;;
  json)   printf '%s' "$result" | jq --arg f "${FILES[0]}" --argjson nfiles "${#FILES[@]}" --argjson since "$SINCE_ARG" \
            --arg harness "$HARNESS" \
            '. + {harness: $harness, transcript: $f, transcript_files: $nfiles, since: $since}' ;;
esac
