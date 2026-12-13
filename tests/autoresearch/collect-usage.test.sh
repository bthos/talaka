#!/usr/bin/env bash
# collect-usage.sh reads real token counts out of a Claude Code or omp transcript.
# The whole point is that it refuses to produce a number it did not measure, so
# most of these tests are about the refusal paths.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

TOOL="$KIT_ROOT/templates/autoresearch/tools/collect-usage.sh"
PRICING="$KIT_ROOT/templates/autoresearch/tools/pricing.json"

# A developer running the suite from inside omp has PI_SESSION_FILE set, which
# would steer every Claude Code test below to that real transcript.
unset PI_SESSION_FILE PI_CODING_AGENT_DIR PI_CONFIG_DIR OMP_PROFILE PI_PROFILE TLK_HARNESS CLAUDECODE

# jq is a real dependency of the tool; the no-python CI image has none, so skip
# there the way statusline.test.sh does rather than report a failure.
_need_jq() {
  command -v jq >/dev/null 2>&1 && return 0
  skip_test "jq absent — collect-usage cannot be exercised"
  return 1
}

# Build a fake ~/.claude/projects tree holding one transcript for $cwd.
# Returns the CLAUDE_CONFIG_DIR to export.
_fake_transcript() {
  local root="$1" cwd="$2" ts="$3" model="${4:-claude-opus-5}"
  local dir="$root/projects/fake-project"
  mkdir -p "$dir"
  # Two assistant messages with usage, one user message without.
  {
    printf '{"type":"user","cwd":"%s","timestamp":"%s"}\n' "$cwd" "$ts"
    printf '{"type":"assistant","cwd":"%s","isSidechain":false,"timestamp":"%s","message":{"model":"%s","usage":{"input_tokens":100,"cache_read_input_tokens":1000,"output_tokens":200,"cache_creation_input_tokens":500,"cache_creation":{"ephemeral_5m_input_tokens":0,"ephemeral_1h_input_tokens":500}}}}\n' \
      "$cwd" "$ts" "$model"
    printf '{"type":"assistant","cwd":"%s","isSidechain":true,"timestamp":"%s","message":{"model":"%s","usage":{"input_tokens":10,"cache_read_input_tokens":20,"output_tokens":30,"cache_creation_input_tokens":0,"cache_creation":{"ephemeral_5m_input_tokens":0,"ephemeral_1h_input_tokens":0}}}}\n' \
      "$cwd" "$ts" "$model"
  } > "$dir/session-abc.jsonl"
  printf '%s' "$root"
}

test_sums_measured_tokens_from_the_transcript() {
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local cfg; cfg=$(_fake_transcript "$tmp/fakehome" "$(pwd)" "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)")

  local out
  out=$(CLAUDE_CONFIG_DIR="$cfg" "$TOOL" --pricing "$PRICING" --json 2>/dev/null)
  assert_eq "0" "$?" "exits 0 when it measured something"

  # 100+1000+200+500 (main) + 10+20+30 (sidechain) = 1860
  assert_eq "1860" "$(printf '%s' "$out" | jq -r '.tokens_total')" "sums every billed token kind"
  assert_eq "2"    "$(printf '%s' "$out" | jq -r '.messages')"     "counts only messages carrying usage"
}

test_sidechain_only_counts_subagent_turns() {
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local cfg; cfg=$(_fake_transcript "$tmp/fakehome" "$(pwd)" "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)")

  local out
  out=$(CLAUDE_CONFIG_DIR="$cfg" "$TOOL" --pricing "$PRICING" --sidechain-only --json 2>/dev/null)
  assert_eq "60" "$(printf '%s' "$out" | jq -r '.tokens_total')" "only the isSidechain row"
}

test_prices_one_hour_cache_writes_at_the_one_hour_rate() {
  # 1h writes cost 2x input, 5m writes 1.25x. Folding them together understates
  # a Claude Code session, which writes almost entirely 1h entries.
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local cfg; cfg=$(_fake_transcript "$tmp/fakehome" "$(pwd)" "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)")

  local out cost
  out=$(CLAUDE_CONFIG_DIR="$cfg" "$TOOL" --pricing "$PRICING" --json 2>/dev/null)
  cost=$(printf '%s' "$out" | jq -r '.cost_usd')

  # Opus 5: input $5, output $25, 1h write $10, cache read $0.50 per MTok.
  #   main:      100*5 + 200*25 + 500*10 + 1000*0.50  = 500+5000+5000+500  = 11000
  #   sidechain: 10*5  + 30*25  + 0       + 20*0.50   = 50+750+10          = 810
  #   total 11810 / 1e6 = 0.01181
  local want="0.01181"
  local same; same=$(awk -v a="$cost" -v b="$want" 'BEGIN{print (a-b < 0.0000001 && b-a < 0.0000001) ? "yes":"no"}')
  assert_eq "yes" "$same" "cost is $want (got $cost) — 1h writes priced at 2x input"
}

test_refuses_rather_than_inventing_when_nothing_matches() {
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local cfg; cfg=$(_fake_transcript "$tmp/fakehome" "$(pwd)" "2020-01-01T00:00:00.000Z")

  local out rc
  out=$(CLAUDE_CONFIG_DIR="$cfg" "$TOOL" --pricing "$PRICING" --since "$(date +%s)" --tokens 2>/dev/null)
  rc=$?
  assert_eq "3" "$rc" "exit 3 when no usage row falls in the window"
  assert_eq ""  "$out" "prints nothing rather than a zero"
}

test_refuses_when_there_is_no_transcript_at_all() {
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  mkdir -p "$tmp/emptyhome/projects"

  local rc
  CLAUDE_CONFIG_DIR="$tmp/emptyhome" "$TOOL" --pricing "$PRICING" --tokens >/dev/null 2>&1
  rc=$?
  assert_eq "3" "$rc" "exit 3 when no transcript matches this project"
}

test_parses_timestamps_that_carry_milliseconds() {
  # Claude Code writes "...T08:34:33.488Z"; jq's fromdateiso8601 rejects the
  # fraction, which silently filtered out every row before it was stripped.
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local cfg; cfg=$(_fake_transcript "$tmp/fakehome" "$(pwd)" "$(date -u +%Y-%m-%dT%H:%M:%S.488Z)")

  local out
  out=$(CLAUDE_CONFIG_DIR="$cfg" "$TOOL" --pricing "$PRICING" --since "$(( $(date +%s) - 600 ))" --tokens 2>/dev/null)
  assert_eq "1860" "$out" "a millisecond timestamp still falls inside the window"
}

# One assistant usage row: input $2, output $3, stamped now.
_usage_row() {
  printf '{"type":"assistant","cwd":"%s","isSidechain":%s,"timestamp":"%s","message":{"model":"claude-opus-5","usage":{"input_tokens":%s,"output_tokens":%s}}}\n' \
    "$1" "$4" "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)" "$2" "$3"
}

test_matches_a_windows_transcript_from_a_git_bash_cwd() {
  # Git Bash's pwd is /c/Users/me/proj; Claude Code records C:\Users\me\proj.
  # Compared raw, nothing ever matched on Windows (issues #27, #31).
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local dir="$tmp/fakehome/projects/C--Users-me-proj"
  mkdir -p "$dir"
  _usage_row 'C:\\Users\\me\\proj' 7 3 false > "$dir/s1.jsonl"

  local out
  out=$(CLAUDE_CONFIG_DIR="$tmp/fakehome" "$TOOL" --pricing "$PRICING" --cwd /c/Users/me/proj --tokens 2>/dev/null)
  assert_eq "10" "$out" "the Windows-recorded cwd matches the Git Bash path"
}

test_session_usage_includes_subagent_transcripts() {
  # Claude Code writes a subagent's turns to <session>/subagents/agent-*.jsonl.
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local dir="$tmp/fakehome/projects/p"
  mkdir -p "$dir/s1/subagents"
  _usage_row "$(pwd)" 100 0 false > "$dir/s1.jsonl"
  _usage_row "$(pwd)" 20 5 true  > "$dir/s1/subagents/agent-a.jsonl"

  local out
  out=$(CLAUDE_CONFIG_DIR="$tmp/fakehome" "$TOOL" --pricing "$PRICING" --tokens 2>/dev/null)
  assert_eq "125" "$out" "main transcript plus its subagent file"
}

test_agent_counts_only_its_own_subagent_transcript() {
  # A subagent's row must be that subagent's usage — not the whole session's,
  # and not nothing (issue #27: 5/5 subagent rows were source=none).
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local dir="$tmp/fakehome/projects/p"
  mkdir -p "$dir/s1/subagents"
  _usage_row "$(pwd)" 100 0 false > "$dir/s1.jsonl"
  {
    printf '{"type":"assistant","cwd":"%s","isSidechain":true,"message":{"content":[{"type":"tool_use","input":{"command":".tlk/autoresearch/tools/record-metrics.sh --mark-start --agent cmok 2>/dev/null || true"}}]}}\n' "$(pwd)"
    _usage_row "$(pwd)" 20 5 true
  } > "$dir/s1/subagents/agent-cmok.jsonl"
  {
    printf '{"type":"assistant","cwd":"%s","isSidechain":true,"message":{"content":[{"type":"tool_use","input":{"command":".tlk/autoresearch/tools/record-metrics.sh --mark-start --agent cmokash 2>/dev/null || true"}}]}}\n' "$(pwd)"
    _usage_row "$(pwd)" 1 1 true
  } > "$dir/s1/subagents/agent-other.jsonl"

  local out
  out=$(CLAUDE_CONFIG_DIR="$tmp/fakehome" "$TOOL" --pricing "$PRICING" --agent cmok --tokens 2>/dev/null)
  assert_eq "25" "$out" "only the file holding cmok's --mark-start (not cmokash's)"

  out=$(CLAUDE_CONFIG_DIR="$tmp/fakehome" "$TOOL" --pricing "$PRICING" --agent yaga --tokens 2>/dev/null)
  assert_eq "127" "$out" "no subagent file for the agent: the whole session"
}

# ---------------------------------------------------------------------------
# omp (issue #70)
# ---------------------------------------------------------------------------

# omp header line for a transcript recorded in $1.
_omp_header() {
  printf '{"type":"session","version":3,"id":"%s","timestamp":"%s","cwd":"%s"}\n' \
    "${2:-s1}" "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)" "$1"
}

# One omp assistant entry: input $1, output $2, cacheRead $3, cacheWrite $4,
# 1h share of the write $5, model $6, omp's own cost $7.
_omp_row() {
  local ttl=""
  [ -n "${5:-}" ] && ttl=$(printf ',"cttl":{"ephemeral5m":%s,"ephemeral1h":%s}' "$(( $4 - $5 ))" "$5")
  printf '{"type":"message","id":"m%s","parentId":null,"timestamp":"%s","message":{"role":"assistant","content":[],"api":"anthropic-messages","provider":"anthropic","model":"%s","usage":{"input":%s,"output":%s,"cacheRead":%s,"cacheWrite":%s,"totalTokens":0%s,"cost":{"input":0,"output":0,"cacheRead":0,"cacheWrite":0,"total":%s}},"stopReason":"stop"}}\n' \
    "$RANDOM" "$(date -u +%Y-%m-%dT%H:%M:%S.123Z)" "${6:-claude-opus-5}" "$1" "$2" "$3" "$4" "$ttl" "${7:-0}"
}

# Fake $HOME/.omp/agent/sessions/<dir>/; prints the sessions dir.
_omp_sessions() {
  local d="$1/.omp/agent/sessions/-proj"
  mkdir -p "$d"
  printf '%s' "$d"
}

test_omp_sums_assistant_usage_and_subagents() {
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local d; d=$(_omp_sessions "$tmp/home")
  local s="$d/2026-11-28T10-00-00-000Z_s1.jsonl"
  {
    _omp_header "$(pwd)"
    printf '{"type":"message","id":"u1","parentId":null,"timestamp":"%s","message":{"role":"user","content":"hi"}}\n' "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)"
    _omp_row 100 200 1000 500
    printf '{"type":"message","id":"t1","parentId":null,"timestamp":"%s","message":{"role":"toolResult","content":[]}}\n' "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)"
  } > "$s"
  mkdir -p "${s%.jsonl}/Helper"
  { _omp_header "$(pwd)" Helper; _omp_row 10 20 30 0; } > "${s%.jsonl}/Helper.jsonl"
  { _omp_header "$(pwd)" Nested; _omp_row 1 2 0 0; } > "${s%.jsonl}/Helper/Nested.jsonl"

  local out
  out=$(HOME="$tmp/home" "$TOOL" --pricing "$PRICING" --json 2>/dev/null)
  assert_eq "0"    "$?" "exits 0 on an omp transcript"
  assert_eq "omp"  "$(printf '%s' "$out" | jq -r '.harness')" "reports the harness"
  # 100+200+1000+500 + 10+20+30 + 1+2 = 1863
  assert_eq "1863" "$(printf '%s' "$out" | jq -r '.tokens_total')" "session plus nested subagents"
  assert_eq "3"    "$(printf '%s' "$out" | jq -r '.messages')" "only assistant entries count"

  out=$(HOME="$tmp/home" "$TOOL" --pricing "$PRICING" --sidechain-only --tokens 2>/dev/null)
  assert_eq "63" "$out" "--sidechain-only: the subagent files only"
}

test_omp_prices_cache_writes_by_ttl() {
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local d; d=$(_omp_sessions "$tmp/home")
  { _omp_header "$(pwd)"; _omp_row 100 200 1000 500 500; } > "$d/a_s1.jsonl"

  local cost
  cost=$(HOME="$tmp/home" "$TOOL" --pricing "$PRICING" --cost 2>/dev/null)
  # Opus 5: 100*5 + 200*25 + 500*10 (1h) + 1000*0.50 = 11000 / 1e6
  local same; same=$(awk -v a="$cost" 'BEGIN{print (a-0.011 < 1e-9 && 0.011-a < 1e-9) ? "yes":"no"}')
  assert_eq "yes" "$same" "1h writes from cttl priced at the 1h rate (got $cost)"
}

test_omp_unpriced_model_uses_the_transcripts_own_cost() {
  # omp runs any provider; pricing a GPT turn at a Claude rate would be fiction.
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local d; d=$(_omp_sessions "$tmp/home")
  { _omp_header "$(pwd)"; _omp_row 1000 1000 0 0 "" gpt-9 0.25; } > "$d/a_s1.jsonl"

  local out err
  err="$tmp/err"
  out=$(HOME="$tmp/home" "$TOOL" --pricing "$PRICING" --json 2>"$err")
  assert_eq "0.25" "$(printf '%s' "$out" | jq -r '.cost_usd')" "cost is omp's figure"
  assert_eq "gpt-9" "$(printf '%s' "$out" | jq -r '.harness_priced_models | join(",")')" "and the output says so"
  assert_contains "$(cat "$err")" "priced from the omp transcript" "warned on stderr"
}

test_omp_gateway_ids_find_their_price_and_a_zero_harness_cost_is_not_one() {
  # Issue #88: gateway-served ids kept their prefix, missed the table, and omp's
  # cost of 0 (no rate configured) was recorded as a measured $0.
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local d; d=$(_omp_sessions "$tmp/home")
  {
    _omp_header "$(pwd)"
    _omp_row 1000000 0 0 0 "" global.anthropic.claude-sonnet-5-5 0 | sed 's/"provider":"anthropic"/"provider":"onehub"/'
    _omp_row 1000000 0 0 0 "" anthropic-claude-opus-5-5 0 | sed 's/"provider":"anthropic"/"provider":"onehub"/'
  } > "$d/a_s1.jsonl"
  local out; out=$(HOME="$tmp/home" "$TOOL" --pricing "$PRICING" --json 2>/dev/null)
  assert_eq "first-party" "$(_pair "$out" onehub global.anthropic.claude-sonnet-5-5 price_source)" "global.anthropic. prefix stripped"
  assert_eq "first-party" "$(_pair "$out" onehub anthropic-claude-opus-5-5 price_source)" "anthropic- prefix stripped"
  assert_eq "6" "$(printf '%s' "$out" | jq -r '.cost_usd')" "1M input at sonnet 5.5 (\$2) + opus 5.5 (\$4)"

  { _omp_header "$(pwd)"; _omp_row 1000000 0 0 0 "" gpt-9 0; } > "$d/a_s1.jsonl"
  local err="$tmp/err"
  out=$(HOME="$tmp/home" "$TOOL" --pricing "$PRICING" --json 2>"$err")
  assert_eq "default" "$(_pair "$out" anthropic gpt-9 price_source)" "a harness cost of 0 for 1M tokens is no price"
  assert_eq "gpt-9" "$(printf '%s' "$out" | jq -r '.unpriced_models | join(",")')" "named as unpriced"
  assert_contains "$(cat "$err")" "priced at the default model's rate" "warned on stderr"
}

test_omp_prefers_pi_session_file() {
  # omp hands every bash command its own transcript; a subagent gets its file.
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local d; d=$(_omp_sessions "$tmp/home")
  { _omp_header "$(pwd)"; _omp_row 100 0 0 0; } > "$d/a_s1.jsonl"
  mkdir -p "$d/a_s1"
  { _omp_header "$(pwd)" Sub; _omp_row 7 3 0 0; } > "$d/a_s1/Sub.jsonl"

  local out
  out=$(HOME="$tmp/home" PI_SESSION_FILE="$d/a_s1/Sub.jsonl" "$TOOL" --pricing "$PRICING" --tokens 2>/dev/null)
  assert_eq "10" "$out" "counts the file omp named, not the whole session"
}

test_omp_agent_counts_its_subagent_and_what_it_spawned() {
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local d; d=$(_omp_sessions "$tmp/home")
  local mark='{"type":"message","id":"c","parentId":null,"timestamp":"2026-01-01T00:00:00.000Z","message":{"role":"assistant","content":[{"type":"toolCall","id":"t","name":"bash","arguments":{"command":".tlk/autoresearch/tools/record-metrics.sh --mark-start --agent %s 2>/dev/null || true"}}]}}\n'
  { _omp_header "$(pwd)"; _omp_row 100 0 0 0; } > "$d/a_s1.jsonl"
  mkdir -p "$d/a_s1/Cmok"
  { _omp_header "$(pwd)" Cmok; printf "$mark" cmok; _omp_row 20 5 0 0; } > "$d/a_s1/Cmok.jsonl"
  { _omp_header "$(pwd)" Kid; _omp_row 1 1 0 0; } > "$d/a_s1/Cmok/Kid.jsonl"
  { _omp_header "$(pwd)" Other; printf "$mark" cmokash; _omp_row 4 4 0 0; } > "$d/a_s1/Other.jsonl"

  local out
  out=$(HOME="$tmp/home" "$TOOL" --pricing "$PRICING" --agent cmok --tokens 2>/dev/null)
  assert_eq "27" "$out" "cmok's file and its child (not cmokash's)"

  out=$(HOME="$tmp/home" "$TOOL" --pricing "$PRICING" --agent yaga --tokens 2>/dev/null)
  assert_eq "135" "$out" "no subagent file for the agent: the whole session"
}

test_an_earlier_runs_subagent_file_is_not_taken() {
  # Issue #85: the newest subagent file holding the agent's --mark-start was
  # taken whatever its age. An earlier run's file held only that run's turns,
  # none in range: "no usage rows in range". The mark must be this run's.
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local dir="$tmp/fakehome/projects/p" old="2026-01-01T00:00:00.000Z" since
  since=$(( $(date +%s) - 30 ))
  # An earlier session s0, whose subagent cmok marked its start long ago …
  mkdir -p "$dir/s0/subagents"
  _usage_row "$(pwd)" 1 1 false > "$dir/s0.jsonl"
  {
    printf '{"type":"assistant","cwd":"%s","isSidechain":true,"timestamp":"%s","message":{"content":[{"type":"tool_use","input":{"command":".tlk/autoresearch/tools/record-metrics.sh --mark-start --agent cmok"}}]}}\n' "$(pwd)" "$old"
    printf '{"type":"assistant","cwd":"%s","isSidechain":true,"timestamp":"%s","message":{"model":"claude-opus-5","usage":{"input_tokens":20,"output_tokens":5}}}\n' "$(pwd)" "$old"
  } > "$dir/s0/subagents/agent-old.jsonl"
  # … and the session in progress, where cmok runs in the main thread.
  sleep 1; _usage_row "$(pwd)" 100 0 false > "$dir/s1.jsonl"

  local out
  out=$(CLAUDE_CONFIG_DIR="$tmp/fakehome" "$TOOL" --pricing "$PRICING" --agent cmok --since "$since" --tokens 2>/dev/null)
  assert_eq "100" "$out" "the old run's file is passed over: the session's turns in range count"

  # A second row of a run that began before --since: the file is chosen by when
  # the run began (here, the old one — its turns are all before --since).
  local rc=0
  out=$(CLAUDE_CONFIG_DIR="$tmp/fakehome" "$TOOL" --pricing "$PRICING" --agent cmok --since "$since" --run-start 1767000000 --tokens 2>/dev/null) || rc=$?
  assert_eq "3" "$rc" "--run-start, not --since, decides whose file it is"
}

test_transcript_from_the_environment() {
  # Issue #70: agents call record-metrics.sh with no transcript argument, so
  # another harness's transcript is named once, in the environment.
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  _usage_row "$(pwd)" 7 3 false > "$tmp/elsewhere.jsonl"
  local out
  out=$(CLAUDE_CONFIG_DIR="$tmp/none" TLK_TRANSCRIPT="$tmp/elsewhere.jsonl" "$TOOL" --pricing "$PRICING" --tokens 2>/dev/null)
  assert_eq "10" "$out" "TLK_TRANSCRIPT is read like --transcript"
}

test_usage_text_inside_tool_output_is_not_a_row() {
  # #76: only lines with a real "usage" key reach jq. Text that merely mentions
  # one, inside a tool result, is escaped and must not count.
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  {
    _usage_row "$(pwd)" 7 3 false
    printf '{"type":"user","cwd":"%s","message":{"content":"{\\"usage\\":{\\"input_tokens\\":999}}"}}\n' "$(pwd)"
    printf '{"type":"assistant","message":{"usage":{"input_tok'
  } > "$tmp/t.jsonl"
  local out
  out=$("$TOOL" --pricing "$PRICING" --transcript "$tmp/t.jsonl" --tokens 2>/dev/null)
  assert_eq "10" "$out" "escaped text and a line cut off mid-write are skipped"
}

test_omp_skips_a_line_cut_off_mid_write() {
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local d; d=$(_omp_sessions "$tmp/home")
  { _omp_header "$(pwd)"; _omp_row 5 5 0 0; printf '{"type":"message","message":{"role":"assist'; } > "$d/a_s1.jsonl"

  local out
  out=$(HOME="$tmp/home" "$TOOL" --pricing "$PRICING" --tokens 2>/dev/null)
  assert_eq "10" "$out" "the complete rows still count"
}

test_auto_picks_the_harness_written_last() {
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local d; d=$(_omp_sessions "$tmp/home")
  { _omp_header "$(pwd)"; _omp_row 1 1 0 0; } > "$d/a_s1.jsonl"
  mkdir -p "$tmp/claude/projects/p"
  _usage_row "$(pwd)" 50 50 false > "$tmp/claude/projects/p/c1.jsonl"

  touch -t 202001010000 "$d/a_s1.jsonl"
  local out
  out=$(HOME="$tmp/home" CLAUDE_CONFIG_DIR="$tmp/claude" "$TOOL" --pricing "$PRICING" --tokens 2>/dev/null)
  assert_eq "100" "$out" "the Claude Code transcript is newer"

  touch -t 202001010000 "$tmp/claude/projects/p/c1.jsonl"
  touch "$d/a_s1.jsonl"
  out=$(HOME="$tmp/home" CLAUDE_CONFIG_DIR="$tmp/claude" "$TOOL" --pricing "$PRICING" --tokens 2>/dev/null)
  assert_eq "2" "$out" "the omp transcript is newer"

  out=$(HOME="$tmp/home" CLAUDE_CONFIG_DIR="$tmp/claude" "$TOOL" --pricing "$PRICING" --harness claude --tokens 2>/dev/null)
  assert_eq "100" "$out" "--harness claude overrides"
}

test_transcript_flag_reads_any_file_and_detects_its_harness() {
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  { _omp_header "/elsewhere"; _omp_row 3 4 0 0; } > "$tmp/o.jsonl"
  _usage_row "/elsewhere" 8 1 false > "$tmp/c.jsonl"

  local out
  out=$(HOME="$tmp/nohome" "$TOOL" --pricing "$PRICING" --transcript "$tmp/o.jsonl" --json 2>/dev/null)
  assert_eq "omp 7" "$(printf '%s' "$out" | jq -r '"\(.harness) \(.tokens_total)"')" "an omp file"
  out=$(HOME="$tmp/nohome" "$TOOL" --pricing "$PRICING" --transcript "$tmp/c.jsonl" --json 2>/dev/null)
  assert_eq "claude 9" "$(printf '%s' "$out" | jq -r '"\(.harness) \(.tokens_total)"')" "a Claude Code file"

  local rc
  "$TOOL" --harness codex --tokens >/dev/null 2>&1; rc=$?
  assert_eq "2" "$rc" "an unknown harness is a bad argument"
}

# --- provider/model pairs -------------------------------------------------------

_pair() {  # _pair JSON PROVIDER MODEL FIELD
  printf '%s' "$1" | jq -r --arg p "$2" --arg m "$3" --arg f "$4" \
    '.by_pair[] | select(.provider == $p and .model == $m) | .[$f]'
}

test_claude_code_rows_default_to_the_anthropic_provider() {
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local cfg; cfg=$(_fake_transcript "$tmp/fakehome" "$(pwd)" "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)")
  local out
  out=$(env -u CLAUDE_CODE_USE_BEDROCK -u CLAUDE_CODE_USE_VERTEX -u CLAUDE_CODE_USE_FOUNDRY -u ANTHROPIC_BASE_URL \
    CLAUDE_CONFIG_DIR="$cfg" "$TOOL" --pricing "$PRICING" --json 2>/dev/null)
  assert_eq "1" "$(printf '%s' "$out" | jq '.by_pair | length')" "one pair"
  assert_eq "1860" "$(_pair "$out" anthropic claude-opus-5 tokens)" "anthropic/claude-opus-5 holds every token"
  assert_eq "first-party" "$(_pair "$out" anthropic claude-opus-5 price_source)" "priced from the list"
}

test_harness_settings_name_the_provider() {
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local cfg; cfg=$(_fake_transcript "$tmp/fakehome" "$(pwd)" "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)")
  local out err="$tmp/err"
  out=$(CLAUDE_CODE_USE_BEDROCK=1 CLAUDE_CONFIG_DIR="$cfg" "$TOOL" --pricing "$PRICING" --json 2>"$err")
  assert_eq "1860" "$(_pair "$out" bedrock claude-opus-5 tokens)" "CLAUDE_CODE_USE_BEDROCK means bedrock"
  assert_contains "$(cat "$err")" "bedrock/claude-opus-5" "warns that a partner was priced at the list price"
  out=$(env -u CLAUDE_CODE_USE_BEDROCK ANTHROPIC_BASE_URL=https://llm.example.test CLAUDE_CONFIG_DIR="$cfg" "$TOOL" --pricing "$PRICING" --json 2>/dev/null)
  assert_eq "1860" "$(_pair "$out" gateway claude-opus-5 tokens)" "a non-Anthropic base URL is a gateway"
  out=$(TLK_PROVIDER=acme CLAUDE_CODE_USE_BEDROCK=1 CLAUDE_CONFIG_DIR="$cfg" "$TOOL" --pricing "$PRICING" --json 2>/dev/null)
  assert_eq "1860" "$(_pair "$out" acme claude-opus-5 tokens)" "TLK_PROVIDER overrides"
}

test_partner_model_ids_name_the_provider_and_find_their_price() {
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local cfg out
  cfg=$(_fake_transcript "$tmp/fakehome" "$(pwd)" "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)" "us.anthropic.claude-opus-5-v1:0")
  out=$(CLAUDE_CONFIG_DIR="$cfg" "$TOOL" --pricing "$PRICING" --json 2>/dev/null)
  assert_eq "first-party" "$(_pair "$out" bedrock us.anthropic.claude-opus-5-v1:0 price_source)" "a Bedrock id is bedrock, priced as claude-opus-5"
  assert_eq "" "$(printf '%s' "$out" | jq -r '.unpriced_models | join(",")')" "not left unpriced"

  rm -rf "$tmp/fakehome"
  cfg=$(_fake_transcript "$tmp/fakehome" "$(pwd)" "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)" "claude-opus-5@20261001")
  out=$(CLAUDE_CONFIG_DIR="$cfg" "$TOOL" --pricing "$PRICING" --json 2>/dev/null)
  assert_eq "first-party" "$(_pair "$out" vertex claude-opus-5@20261001 price_source)" "a Vertex id is vertex"

  rm -rf "$tmp/fakehome"
  cfg=$(_fake_transcript "$tmp/fakehome" "$(pwd)" "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)" "claude-opus-5-20261001")
  out=$(env -u CLAUDE_CODE_USE_BEDROCK -u ANTHROPIC_BASE_URL CLAUDE_CONFIG_DIR="$cfg" "$TOOL" --pricing "$PRICING" --json 2>/dev/null)
  local same; same=$(awk -v a="$(printf '%s' "$out" | jq -r '.cost_usd')" 'BEGIN{print (a-0.01181 < 1e-9 && 0.01181-a < 1e-9) ? "yes":"no"}')
  assert_eq "yes" "$same" "a dated id is priced as its bare model, not the default"
}

test_a_provider_price_table_wins() {
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local cfg; cfg=$(_fake_transcript "$tmp/fakehome" "$(pwd)" "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)")
  jq '.providers = {bedrock: {models: {"claude-opus-5": {input: 10, output: 50, cache_write_5m: 12.5, cache_write_1h: 20, cache_read: 1}}}}' \
    "$PRICING" > "$tmp/pricing.json"
  local out; out=$(CLAUDE_CODE_USE_BEDROCK=1 CLAUDE_CONFIG_DIR="$cfg" "$TOOL" --pricing "$tmp/pricing.json" --json 2>/dev/null)
  assert_eq "provider" "$(_pair "$out" bedrock claude-opus-5 price_source)" "the provider's own rate is used"
  local same; same=$(awk -v a="$(printf '%s' "$out" | jq -r '.cost_usd')" 'BEGIN{print (a-0.02362 < 1e-9 && 0.02362-a < 1e-9) ? "yes":"no"}')
  assert_eq "yes" "$same" "at twice the list price"
}

test_omp_keeps_each_provider_model_pair_apart() {
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local d; d=$(_omp_sessions "$tmp/home")
  { _omp_header "$(pwd)"; _omp_row 100 0 0 0; _omp_row 10 0 0 0 | sed 's/"provider":"anthropic"/"provider":"openrouter"/'; } > "$d/a_s1.jsonl"
  local out; out=$(HOME="$tmp/home" "$TOOL" --pricing "$PRICING" --json 2>/dev/null)
  assert_eq "2"   "$(printf '%s' "$out" | jq '.by_pair | length')" "same model, two providers, two pairs"
  assert_eq "100" "$(_pair "$out" anthropic claude-opus-5 tokens)" "anthropic pair"
  assert_eq "10"  "$(_pair "$out" openrouter claude-opus-5 tokens)" "openrouter pair"
  assert_eq "110" "$(printf '%s' "$out" | jq -r '.by_model["claude-opus-5"] | .input')" "by_model still sums the model across providers"
}

test_fetch_pricing_keeps_hand_entered_provider_rates() {
  _need_jq || return
  command -v curl >/dev/null 2>&1 || { skip_test "curl absent"; return; }
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  {
    echo '| Claude Opus 5 | $5 / MTok | $6.25 / MTok | $10 / MTok | $0.50 / MTok | $25 / MTok |'
    echo '| Claude Sonnet 5 | $2 / MTok | $2.50 / MTok | $4 / MTok | $0.20 / MTok | $10 / MTok |'
    echo '| Claude Haiku 4.5 | $1 / MTok | $1.25 / MTok | $2 / MTok | $0.10 / MTok | $5 / MTok |'
  } > "$tmp/page.md"
  jq '.providers = {bedrock: {models: {"claude-opus-5": {input: 9, output: 45}}}}' "$PRICING" > "$tmp/pricing.json"
  # Git Bash's curl wants a Windows path in a file: URL.
  local url="file://$tmp/page.md"
  command -v cygpath >/dev/null 2>&1 && url="file:///$(cygpath -m "$tmp/page.md")"
  bash "$KIT_ROOT/templates/autoresearch/tools/fetch-pricing.sh" --out "$tmp/pricing.json" --url "$url" >/dev/null 2>&1
  assert_eq "true" "$(jq -r '._verified' "$tmp/pricing.json")" "the refresh ran"
  assert_eq "9" "$(jq -r '.providers.bedrock.models["claude-opus-5"].input' "$tmp/pricing.json")" "partner rates survive a refresh"
}

test_user_prices_win_and_say_so() {
  # #118: a GPT turn under omp, priced from the user's prices.json.
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local d; d=$(_omp_sessions "$tmp/home")
  {
    _omp_header "$(pwd)"
    _omp_row 1000000 1000000 0 0 "" gpt-9 0.25
    _omp_row 1000000 0 0 0 "" my-gw/sonnet 0 | sed 's/"provider":"anthropic"/"provider":"elitea-eu"/'
    _omp_row 1000000 0 0 0 "" claude-opus-5 0 | sed 's/"provider":"anthropic"/"provider":"elitea-eu"/'
  } > "$d/a_s1.jsonl"
  mkdir -p .tlk/autoresearch
  printf '%s\n' '{"models": {"gpt-9": {"input": 1, "output": 3}},
    "aliases": {"my-gw/sonnet": "claude-sonnet-5-5"},
    "providers": {"elitea-*": {"models": {"claude-opus-5": {"input": 0.5, "output": 1}}}}}' > .tlk/autoresearch/prices.json
  local out; out=$(HOME="$tmp/home" "$TOOL" --pricing "$PRICING" --json 2>/dev/null)
  assert_eq "user" "$(_pair "$out" anthropic gpt-9 price_source)" "a model the kit does not sell"
  assert_eq "first-party" "$(_pair "$out" elitea-eu my-gw/sonnet price_source)" "an alias finds the kit's price"
  assert_eq "user" "$(_pair "$out" elitea-eu claude-opus-5 price_source)" "a provider glob"
  # gpt-9: 1 + 3; my-gw/sonnet as sonnet 5.5: 2; opus at the glob rate: 0.5
  assert_eq "6.5" "$(printf '%s' "$out" | jq -r '.cost_usd')" "costed at the user's rates, not omp's figure"

  printf 'not json' > .tlk/autoresearch/prices.json
  local err="$tmp/err"
  out=$(HOME="$tmp/home" "$TOOL" --pricing "$PRICING" --json 2>"$err")
  assert_contains "$(cat "$err")" "not valid JSON" "a broken prices.json is named, not fatal"
  assert_eq "harness" "$(_pair "$out" anthropic gpt-9 price_source)"
}

test_your_table_for_every_project_prices_and_the_project_overrides_it() {
  # #121: ~/.config/talaka/prices.json prices every project; a project's own
  # prices.json wins for the models it names.
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local d; d=$(_omp_sessions "$tmp/home")
  {
    _omp_header "$(pwd)"
    _omp_row 1000000 0 0 0 "" gpt-9 0.25
    _omp_row 1000000 0 0 0 "" gpt-mini 0.25
  } > "$d/a_s1.jsonl"
  mkdir -p "$tmp/user" .tlk/autoresearch
  printf '%s\n' '{"models": {"gpt-9": {"input": 1, "output": 3}, "gpt-mini": {"input": 2, "output": 3}}}' > "$tmp/user/prices.json"
  local out; out=$(HOME="$tmp/home" TALAKA_USER_DIR="$tmp/user" "$TOOL" --pricing "$PRICING" --json 2>/dev/null)
  assert_eq "global global" "$(_pair "$out" anthropic gpt-9 price_source) $(_pair "$out" anthropic gpt-mini price_source)" \
    "priced from your table for every project"
  assert_eq "3" "$(printf '%s' "$out" | jq -r '.cost_usd')" "1 + 2"
  printf '%s\n' '{"models": {"gpt-9": {"input": 0.5, "output": 3}}}' > .tlk/autoresearch/prices.json
  out=$(HOME="$tmp/home" TALAKA_USER_DIR="$tmp/user" "$TOOL" --pricing "$PRICING" --json 2>/dev/null)
  assert_eq "user global" "$(_pair "$out" anthropic gpt-9 price_source) $(_pair "$out" anthropic gpt-mini price_source)" \
    "the project overrides only the model it names"
  assert_eq "2.5" "$(printf '%s' "$out" | jq -r '.cost_usd')" "0.5 + 2"
}

test_the_stray_artefacts_pricing_path_is_not_read() {
  _need_jq || return
  local tmp; tmp=$(make_tmp_project); cd "$tmp" || return
  local d; d=$(_omp_sessions "$tmp/home")
  { _omp_header "$(pwd)"; _omp_row 1000000 0 0 0 "" claude-opus-5 0; } > "$d/a_s1.jsonl"
  mkdir -p .tlk/autoresearch
  printf '{"models": {"claude-opus-5": {"input": 100, "output": 100}}}\n' > .tlk/autoresearch/pricing.json
  local out; out=$(HOME="$tmp/home" "$TOOL" --pricing "$PRICING" --cost 2>/dev/null)
  assert_eq "5" "$out" "list price, not the stray table"
}

run_tests "$@"
