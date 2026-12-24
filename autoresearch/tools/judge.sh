#!/usr/bin/env bash
# LLM-as-judge: scores one (requirement, output) pair as 0 or 1.
# Usage:
#   judge.sh --requirement-file <path> --output-file <path>
#   judge.sh --requirement "..." --output "..."
#   judge.sh --self-test        # check the judge pipeline works at all
# Options:
#   --samples N   ask the judge N times (default 3, or .tlk/PROJECT.md → Judge samples)
#   --no-cache    ignore and do not write the verdict cache
#   --second      ask the second judge instead (.tlk/PROJECT.md → Second judge command)
#   --json        print {"verdict":…,"votes":[…],"samples":N,"cached":…} instead of the digit
#
# Defaults to `claude -p` (Haiku-class model). Override via .tlk/PROJECT.md:
#   - **Judge command:** `<your CLI>` (must accept stdin and emit one char on stdout)
#   - **Judge samples:** `3`
#   - **Second judge command:** `<another CLI>` — used only with --second (ratchet.sh)
#
# ONE QUESTION PER CRITERION. The requirement is split into its acceptance
# criteria — the top-level list items of its *Acceptance…* section, or of the
# whole text when it has none — and the judge is asked about each one on its
# own (judge.md). A judge asked about a whole spec at once weighs it loosely; a
# decision model (omp's `judge` role, TypeSafe Jev) needs one explicit question
# about one observable fact. A requirement with no list is one criterion. The
# verdict is 1 only when every criterion gets 1; the first 0 ends the run and
# stderr names the criterion.
#
# A model's answer is sampled, so one call can flip on identical inputs. Each
# criterion's verdict is therefore strict: 1 only if every sample says 1
# (judge.md rule 5 — disagreement between samples is uncertainty, and
# uncertainty is failure). Verdicts are cached per criterion in
# .tlk/autoresearch/judge-cache/, keyed on the full prompt (judge.md +
# requirement + criterion + output), the judge command and N, so identical
# inputs return an identical verdict.
#
# --json prints {"verdict":…,"votes":[…],"samples":N,"cached":…,
#   "criteria":[{"verdict":…,"votes":[…],"cached":…},…],"failed":<1-based index|null>}
# where "votes" lists every vote in order, across criteria.
#
# Exit codes:
#   0  a verdict was produced — "0" or "1" on stdout
#   2  usage error (bad args, missing judge.md, no judge command)
#   3  the judge ran but produced nothing usable — a broken pipeline, NOT a
#      failing score. Callers must not record this as accuracy 0.
#  75  agent driver only (TLK_AGENT_DRIVER): some calls are queued for a
#      subagent and no 0 is known yet. Every call the verdict could need is
#      queued in one pass — all samples of all criteria — so one round of
#      subagents answers them; a 0 already known decides without the rest.
#
# Run from project root.

set -euo pipefail

# Enable verbose tracing if VERBOSE=1 or DEBUG=1
if [ "${VERBOSE:-}" = "1" ] || [ "${DEBUG:-}" = "1" ]; then
  export PS4='+ $(date -u "+%Y-%m-%dT%H:%M:%SZ")\040 '
  set -x
fi

# If LOG_FILE set, redirect stdout+stderr to the file (append)
if [ -n "${LOG_FILE:-}" ]; then
  mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null || true
  touch "$LOG_FILE" 2>/dev/null || true
  exec 1> >(tee -a "$LOG_FILE") 2> >(tee -a "$LOG_FILE" >&2)
fi

req=""
out=""
req_file=""
out_file=""
self_test=false
samples=""
use_cache=true
as_json=false
second=false

while [ $# -gt 0 ]; do
  case "$1" in
    --verbose) export VERBOSE=1; shift ;;
    --self-test)          self_test=true; shift ;;
    --requirement)        req="$2"; shift 2 ;;
    --requirement-file)   req_file="$2"; shift 2 ;;
    --output)             out="$2"; shift 2 ;;
    --log-file=*) LOG_FILE="${1#--log-file=}"; shift ;;
    --log-file) LOG_FILE="${2:-}"; shift 2 ;;
    --output-file)        out_file="$2"; shift 2 ;;
    --samples)            samples="${2:-}"; shift 2 ;;
    --samples=*)          samples="${1#--samples=}"; shift ;;
    --no-cache)           use_cache=false; shift ;;
    --second)             second=true; shift ;;
    --json)               as_json=true; shift ;;
    -h|--help)
      sed -n '2,49p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *) echo "Unknown arg: $1" >&2; exit 2 ;;
  esac
done

if $self_test; then
  # A pair no working judge can get wrong. If this does not come back as 1 the
  # pipeline is broken (auth, model, prompt wiring) and every score it produces
  # afterwards is noise.
  req="The output must contain the exact word BANANA."
  out="BANANA"
else
  [ -n "$req_file" ] && req=$(cat "$req_file")
  [ -n "$out_file" ] && out=$(cat "$out_file")

  if [ -z "$req" ] || [ -z "$out" ]; then
    echo "Provide both requirement and output (--requirement[-file] / --output[-file])." >&2
    exit 2
  fi
fi

PKG_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../../shared/project/tools/project-md.sh
source "$PKG_DIR/../shared/project/tools/project-md.sh"
JUDGE_TEMPLATE="$PKG_DIR/judge.md"

if [ ! -f "$JUDGE_TEMPLATE" ]; then
  echo "judge.md not found at $JUDGE_TEMPLATE — autoresearch loop is not initialised." >&2
  exit 2
fi

# Substitute placeholders. Not awk: BSD awk (macOS) rejects a -v value that
# spans lines — and eval-set requirements always do — while gsub turns any "&"
# in the text into the matched placeholder. Quoted bash replacement is literal.
template=$(<"$JUDGE_TEMPLATE")

# ---------------------------------------------------------------------------
# split_criteria TEXT → CRITERIA (array). Plain bash, no model: the same text
# always splits the same way.
#   1. An *Acceptance…* heading (any level) narrows the text to its section,
#      up to the next heading of the same or a higher level.
#   2. Each top-level list item (-, *, + or 1. / 1)) is a criterion, with its
#      continuation lines and nested items; a "[ ]"/"[x]" checkbox is dropped,
#      and so is a bare template placeholder ("AC1").
#   3. No item: the (narrowed) text is the one criterion. Nothing narrowed and
#      no item: the whole requirement.
# ---------------------------------------------------------------------------
split_criteria() {
  local text="$1" line section="" in_sec=false sec_level=0 hashes
  local -a lines=()
  CRITERIA=()
  while IFS= read -r line || [ -n "$line" ]; do lines+=( "${line%$'\r'}" ); done <<< "$text"

  for line in "${lines[@]}"; do
    if [[ $line =~ ^(#{1,6})[[:space:]] ]]; then
      hashes=${BASH_REMATCH[1]}
      if $in_sec && [ "${#hashes}" -le "$sec_level" ]; then break; fi
      if ! $in_sec && [[ $line =~ [Aa]cceptance ]]; then
        in_sec=true; sec_level=${#hashes}; continue
      fi
    fi
    $in_sec && section+="$line"$'\n'
  done
  $in_sec && [ -n "${section//[[:space:]]/}" ] || section="$text"

  local item_re='^([[:space:]]*)([-*+]|[0-9]+[.)])[[:space:]]+(.*)$'
  local top=-1 cur="" ind
  lines=()
  while IFS= read -r line || [ -n "$line" ]; do lines+=( "$line" ); done <<< "$section"
  for line in "${lines[@]}"; do
    if [[ $line =~ $item_re ]]; then
      ind=${#BASH_REMATCH[1]}
      [ "$top" -ge 0 ] || top=$ind
    fi
  done
  if [ "$top" -lt 0 ]; then
    CRITERIA=( "$section" ); return 0
  fi

  _flush() {
    local c="${cur%$'\n'}"
    [[ $c =~ ^\[[[:space:]xX]\][[:space:]]+(.*)$ ]] && c=${BASH_REMATCH[1]}
    [[ $c =~ ^AC[0-9]+[[:space:]]*$ ]] && c=""
    [ -z "${c//[[:space:]]/}" ] || CRITERIA+=( "$c" )
    cur=""
  }
  local started=false
  for line in "${lines[@]}"; do
    if [[ $line =~ $item_re ]] && [ "${#BASH_REMATCH[1]}" -le "$top" ]; then
      local body="${BASH_REMATCH[3]}"   # _flush's own matches reset BASH_REMATCH
      $started && _flush
      started=true; cur="$body"$'\n'
    elif [[ $line =~ ^#{1,6}[[:space:]] ]]; then
      $started && _flush; started=false
    elif $started; then
      cur+="$line"$'\n'
    fi
  done
  $started && _flush
  [ ${#CRITERIA[@]} -gt 0 ] || CRITERIA=( "$section" )
  return 0
}
split_criteria "$req"
n_crit=${#CRITERIA[@]}

# build_prompt CRITERION → PROMPT. Quoted bash replacement is literal (see above).
build_prompt() {
  local ctx="$req"
  # One criterion that is the whole requirement: no need to send it twice.
  [ "$n_crit" -gt 1 ] || [ "$1" != "$req" ] || ctx="(the criterion below is the whole requirement)"
  PROMPT=${template//"{{requirement}}"/"$ctx"}
  PROMPT=${PROMPT//"{{criterion}}"/"$1"}
  PROMPT=${PROMPT//"{{output}}"/"$out"}
}

# Resolve judge command:
#   1) .tlk/PROJECT.md  →  - **Judge command:** `<cmd>`
#   2) `claude -p --tools ""`
PROJECT_ROOT="$(pwd)"
ARTEFACTS="${ARTEFACTS_DIR:-$PROJECT_ROOT/.tlk}"
JUDGE_CMD=""
PROJECT_MD="$ARTEFACTS/PROJECT.md"
if $second; then
  # Always a CLI of its own, also under the agent driver: a subagent of the
  # session would be the same model family judging twice.
  unset TLK_AGENT_DRIVER
  pm_value "Second judge command" "$PROJECT_MD" \
    || { echo "--second needs Second judge command in $PROJECT_MD" >&2; exit 2; }
  JUDGE_CMD=$REPLY
elif pm_value "Judge command" "$PROJECT_MD"; then JUDGE_CMD=$REPLY; fi

# Samples: --samples, else PROJECT.md → Judge samples, else 3. Kept next to the
# judge command rather than in settings.json "env": that env reaches only
# Claude's tool calls, so a ratchet run from a terminal would score with a
# different N than the same run from an agent.
if [ -z "$samples" ] && pm_value "Judge samples" "$PROJECT_MD" && [[ $REPLY =~ ^[0-9]+$ ]]; then
  samples=$REPLY
fi
samples="${samples:-3}"
if ! [[ $samples =~ ^[0-9]+$ ]] || [ "$samples" -lt 1 ] || [ "$samples" -gt 15 ]; then
  echo "--samples takes an integer 1..15 (got: $samples)" >&2
  exit 2
fi

if [ -n "${TLK_AGENT_DRIVER:-}" ]; then
  JUDGE_CMD="bash $(printf '%q' "$PKG_DIR/tools/agent-call.sh") judge"
fi
if [ -z "$JUDGE_CMD" ]; then
  if command -v claude &>/dev/null; then
    JUDGE_CMD='claude -p --tools ""'   # "" = no tools: the judge only reads its prompt
  else
    echo "No judge command available (no .tlk/PROJECT.md override and no claude CLI)." >&2
    exit 2
  fi
fi

# ---------------------------------------------------------------------------
# extract_verdict RAW → sets VERDICT to "0"/"1", or returns 1 if RAW carries no
# verdict at all.
#
# judge.md demands a bare digit and nothing else, so the first rule is the only
# one a compliant judge ever needs. The rest tolerate the wrappers real models
# add — markdown emphasis, a "Verdict:" label, a digit followed by prose — since
# the previous `head -c 1` turned every one of those into a silent 0.
#
# Deliberately NOT tolerated: a digit buried mid-sentence ("requirement 1 is
# unmet"). Guessing there would reintroduce exactly the wrong-score problem this
# is fixing; an unparseable answer is reported as a broken judge instead.
# ---------------------------------------------------------------------------
extract_verdict() {
  local raw="$1" squashed line stripped
  VERDICT=""

  # 1) the whole output is a bare 0/1 once whitespace is removed
  squashed="${raw//[[:space:]]/}"
  if [ "$squashed" = "0" ] || [ "$squashed" = "1" ]; then
    VERDICT="$squashed"; return 0
  fi

  # 2) a line that is just the digit, allowing markdown decoration: `1`, **0**
  while IFS= read -r line; do
    stripped="${line//[[:space:]]/}"
    stripped="${stripped//\`/}"
    stripped="${stripped//\*/}"
    stripped="${stripped//_/}"
    if [ "$stripped" = "0" ] || [ "$stripped" = "1" ]; then
      VERDICT="$stripped"; return 0
    fi
  done <<< "$raw"

  # 3) a labelled verdict: "Verdict: 1", "**Answer:** 0", "Score = 1"
  if [[ $squashed =~ ^[^A-Za-z0-9]*([Vv]erdict|[Aa]nswer|[Ss]core|[Rr]esult)[^01]{0,3}([01])([^0-9]|$) ]]; then
    VERDICT="${BASH_REMATCH[2]}"; return 0
  fi

  # 4) the digit leads and punctuation/prose follows: "**0** — the output does …"
  # The separator must be non-alphanumeric so an error page opening with
  # "1 error occurred" is rejected rather than scored as a pass.
  if [[ $squashed =~ ^[^A-Za-z0-9]*([01])([^A-Za-z0-9]|$) ]]; then
    VERDICT="${BASH_REMATCH[1]}"; return 0
  fi

  return 1
}

# ---------------------------------------------------------------------------
# judge_once → sets VERDICT, or prints the broken-pipeline diagnostic and
# returns 3. stderr is kept out of the parsed text but retained for the
# diagnostic.
# ---------------------------------------------------------------------------
#
# stdin is a file, not a pipe. Under pipefail, `printf … | judge` reported the
# *printf's* status: a judge that answers without reading all of stdin made the
# writer die of SIGPIPE, the pipeline exited 141, and a real verdict was thrown
# away as "broken judge" — timing-dependent, always on a large prompt.
judge_err=$(mktemp "${TMPDIR:-/tmp}/tlk-judge-err.XXXXXX")
judge_in=$(mktemp "${TMPDIR:-/tmp}/tlk-judge-in.XXXXXX")
trap 'rm -f "$judge_err" "$judge_in"' EXIT

_login_hint() {  # _login_hint <stdout> <stderr file>
  case "$1$(cat "$2" 2>/dev/null)" in *"Not logged in"*|*"/login"*|*"authentication method"*|*"API key"*)
    echo "  claude is not logged in for this shell: run \`claude\` and /login, or set ANTHROPIC_API_KEY." ;;
  esac
}

judge_once() {
  local raw_verdict judge_rc err_tail
  # CLAUDECODE is unset for the judge (#66). Bagnik runs this from inside a
  # Claude Code session, whose shell carries CLAUDECODE=1, and Claude Code
  # builds refuse to start a `claude` under it (the nested-session guard): exit
  # 1, nothing useful on stdout, on every sample and in --self-test. The judge
  # is a separate one-shot process with no tools, so the guard does not apply.
  set +e
  raw_verdict=$(unset CLAUDECODE; export TLK_CALL_SALT="${1:-}"; TALAKA_SYNC_HOOKS=off eval "$JUDGE_CMD" <"$judge_in" 2>"$judge_err")
  judge_rc=$?
  set -e
  # Agent driver: queued for a subagent, not an answer and not a failure.
  if [ "$judge_rc" -eq 75 ] && [ -n "${TLK_AGENT_DRIVER:-}" ]; then return 75; fi

  if [ "${VERBOSE:-}" = "1" ] || [ "${DEBUG:-}" = "1" ]; then
    echo "judge.sh: command exited $judge_rc; raw stdout: ${raw_verdict:0:400}" >&2
  fi

  # A non-zero exit means the judge itself failed — the bytes it managed to
  # print are an error message, not an answer. Never parse a verdict out of those.
  if [ "$judge_rc" -ne 0 ] || ! extract_verdict "$raw_verdict"; then
    {
      echo "judge.sh: no usable verdict from the judge command (exit $judge_rc)."
      echo "  command: $JUDGE_CMD"
      echo "  This is a broken judge pipeline, not a failing score — do not record it as accuracy 0."
      echo "  --- last 200 chars of judge stdout ---"
      # ${s: -200} is empty when s is shorter than 200 chars — tail instead.
      echo "  $(printf '%s' "$raw_verdict" | tail -c 200)"
      if [ -s "$judge_err" ]; then
        echo "  --- last 200 chars of judge stderr ---"
        err_tail=$(tail -c 200 "$judge_err")
        echo "  $err_tail"
      fi
      _login_hint "$raw_verdict" "$judge_err"
      if [ "$judge_rc" -ne 0 ] && [ -z "${raw_verdict//[[:space:]]/}" ] && [ ! -s "$judge_err" ]; then
        # Nothing at all to go on: say what to run by hand.
        echo "  The command printed nothing on stdout or stderr. Run it by hand, from this shell:"
        echo "    printf 'Reply with the digit 1 and nothing else.\\n' | $JUDGE_CMD; echo \"exit \$?\""
        case "$JUDGE_CMD" in claude\ *) echo "  and \`claude --version\`; \`claude -p --debug …\` prints why it stops." ;; esac
        echo "  Another CLI can judge instead: .tlk/PROJECT.md → - **Judge command:** \`<cmd>\`"
      fi
      echo "  Check the judge with: $0 --self-test"
    } >&2
    return 3
  fi
  return 0
}

# ---------------------------------------------------------------------------
# Cache. One small file per criterion: "verdict=…" and "votes=…". Only produced
# verdicts are cached — never a broken run, never the self-test. Written only
# when the artefacts dir exists; the kit does not create .tlk behind your back.
# ---------------------------------------------------------------------------
cache_on=false
if $use_cache && ! $self_test && [ -d "$ARTEFACTS" ]; then
  # shellcheck source=../../shared/lifecycle/tools/lib.sh
  source "$PKG_DIR/../shared/lifecycle/tools/lib.sh"
  cache_on=true
fi
cache_path() {  # cache_path PROMPT → CACHE_FILE ("" when off)
  CACHE_FILE=""
  $cache_on || return 0
  local key
  if key=$(kit_sha256_string "$JUDGE_CMD"$'\n'"samples=$samples"$'\n'"$1" 2>/dev/null) && [ -n "$key" ]; then
    CACHE_FILE="$ARTEFACTS/autoresearch/judge-cache/$key"
  fi
}

# ---------------------------------------------------------------------------
# Judge each criterion in turn. Strict twice over: every sample must say 1 for
# a criterion to pass, and every criterion must pass. The first 0 decides.
# ---------------------------------------------------------------------------
final=1
all_votes=""
crit_json=""
all_cached=true
failed=null
pending=false
for (( ci = 0; ci < n_crit; ci++ )); do
  build_prompt "${CRITERIA[$ci]}"
  cache_path "$PROMPT"
  c_verdict=""; c_votes=""; c_cached=false
  if [ -n "$CACHE_FILE" ] && [ -f "$CACHE_FILE" ]; then
    while IFS='=' read -r k v || [ -n "$k" ]; do
      case "$k" in verdict) c_verdict=$v ;; votes) c_votes=$v ;; esac
    done < "$CACHE_FILE"
    if { [ "$c_verdict" = 0 ] || [ "$c_verdict" = 1 ]; } && [[ $c_votes =~ ^[01](,[01])*$ ]]; then
      c_cached=true
      [ "${VERBOSE:-}" = "1" ] && echo "judge.sh: criterion $(( ci + 1 )): cached verdict $c_verdict (votes $c_votes)" >&2
    else
      c_verdict=""; c_votes=""
    fi
  fi
  if ! $c_cached; then
    all_cached=false
    printf '%s\n' "$PROMPT" > "$judge_in"
    c_verdict=1
    c_pending=false
    for (( i = 1; i <= samples; i++ )); do
      jrc=0; judge_once "sample=$i" || jrc=$?
      if [ "$jrc" -eq 75 ]; then c_pending=true; continue; fi
      [ "$jrc" -eq 0 ] || exit 3
      c_votes="${c_votes:+$c_votes,}$VERDICT"
      if [ "$VERDICT" = "0" ]; then c_verdict=0; break; fi
    done
    # Queued samples and no 0 among the answered ones: undecided. Not cached;
    # go on to queue the other criteria too.
    if $c_pending && [ "$c_verdict" = 1 ]; then pending=true; continue; fi
    if [ -n "$CACHE_FILE" ]; then
      mkdir -p "${CACHE_FILE%/*}" 2>/dev/null || true
      tmp="$CACHE_FILE.tmp.$$"
      if printf 'verdict=%s\nvotes=%s\n' "$c_verdict" "$c_votes" > "$tmp" 2>/dev/null; then
        mv -f "$tmp" "$CACHE_FILE" 2>/dev/null || rm -f "$tmp"
      fi
    fi
  fi
  all_votes="${all_votes:+$all_votes,}$c_votes"
  crit_json="${crit_json:+$crit_json,}{\"verdict\":$c_verdict,\"votes\":[$c_votes],\"cached\":$c_cached}"
  if [ "$c_verdict" = 0 ]; then
    final=0; failed=$(( ci + 1 ))
    if ! $self_test && [ "$n_crit" -gt 1 ]; then
      first_line=${CRITERIA[$ci]%%$'\n'*}
      echo "judge.sh: criterion $failed of $n_crit not met: ${first_line:0:160}" >&2
    fi
    break
  fi
done

# Agent driver: no 0 known, some calls still queued — no verdict yet.
if $pending && [ "$final" = 1 ]; then
  echo "judge.sh: queued for the agent driver — run its tasks, then score again." >&2
  exit 75
fi

if $self_test; then
  if [ "$final" = "1" ]; then
    echo "judge self-test OK — '$JUDGE_CMD' returned 1 on all $samples samples for a trivially satisfied pair."
    exit 0
  fi
  {
    echo "judge.sh: self-test FAILED — the judge returned 0 (votes: $all_votes) for a pair it cannot"
    echo "  legitimately fail (requirement: contain the word BANANA; output: BANANA)."
    echo "  command: $JUDGE_CMD"
    echo "  Scores from this pipeline are not trustworthy. Fix the judge before scoring."
  } >&2
  exit 3
fi

# Per program.md rule 5 the *model* answers 0 when it is uncertain; that arrives
# here as a real verdict, and so does disagreement between samples. Tool-level
# failures no longer masquerade as one.
if $as_json; then
  printf '{"verdict":%s,"votes":[%s],"samples":%s,"cached":%s,"criteria":[%s],"failed":%s}\n' \
    "$final" "$all_votes" "$samples" "$all_cached" "$crit_json" "$failed"
else
  echo "$final"
fi
