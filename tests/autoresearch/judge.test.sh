#!/usr/bin/env bash
# Tests for autoresearch/tools/judge.sh — placeholder substitution, judge-command
# resolution from PROJECT.md, and verdict sanitization. The LLM is replaced by a
# scripted fake judge command so the result is deterministic.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

JUDGE="$KIT_ROOT/autoresearch/tools/judge.sh"

# Set up an artefacts dir whose PROJECT.md points the judge at $cmd.
_art_with_judge() {
  local cmd="$1"
  local art; art="$(make_tmp_project)/.tlk"
  mkdir -p "$art"
  printf -- '- **Judge command:** `%s`\n' "$cmd" > "$art/PROJECT.md"
  printf '%s' "$art"
}

test_verdict_one_when_judge_emits_one() {
  local art; art=$(_art_with_judge "printf 1")
  local v; v=$(ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement "must greet" --output "Hello there" 2>/dev/null)
  assert_eq "1" "$v" "judge passes through a 1 verdict"
}

test_verdict_zero_when_judge_emits_zero() {
  local art; art=$(_art_with_judge "printf 0")
  local v; v=$(ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement "must greet" --output "irrelevant" 2>/dev/null)
  assert_eq "0" "$v" "judge passes through a 0 verdict"
}

test_unparseable_output_reports_broken_not_zero() {
  # A judge that cannot produce a verdict is a broken pipeline, not a failing
  # score. program.md rule 5 (uncertainty = failure) applies to the *model's*
  # answer; it must not be used to launder tool failures into a clean-looking 0.
  local art; art=$(_art_with_judge "printf maybe")
  local proj; proj=$(make_tmp_project)
  local rc=0
  # stdout and stderr separately: stdout is the score channel and must stay
  # empty, which is the whole point — a caller reading it gets nothing to record.
  ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement "x" --output "y" \
    >"$proj/out.txt" 2>"$proj/err.txt" || rc=$?
  assert_eq "3" "$rc" "unparseable judge output exits 3"
  assert_eq "" "$(cat "$proj/out.txt")" "nothing written to the score channel"
  assert_file_contains "$proj/err.txt" "no usable verdict" "diagnostic names the failure"
  assert_file_contains "$proj/err.txt" "maybe" "raw judge output echoed for debugging"
}

test_failing_judge_command_reports_broken() {
  # Missing auth / crashed CLI: non-zero exit means the bytes are an error
  # message, never a verdict — even if a 0 or 1 appears in them.
  local art; art=$(_art_with_judge 'bash -c "echo 1 error: not logged in >&2; exit 1"')
  local out rc=0
  out=$(ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement "x" --output "y" 2>&1) || rc=$?
  assert_eq "3" "$rc" "failing judge command exits 3"
  assert_contains "$out" "not logged in" "judge stderr surfaced in the diagnostic"
}

test_short_stdout_error_is_shown_with_login_hint() {
  # What claude -p does without credentials: a short message on STDOUT, exit 1.
  # It must reach the diagnostic (a ${s: -200} tail drops strings under 200
  # chars), along with the fix.
  local art; art=$(_art_with_judge 'bash -c "echo Not logged in · Please run /login; exit 1"')
  local out rc=0
  out=$(ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement "x" --output "y" 2>&1) || rc=$?
  assert_eq "3" "$rc" "unauthenticated judge exits 3"
  assert_contains "$out" "Not logged in · Please run /login" "short stdout error shown"
  assert_contains "$out" "not logged in for this shell" "login hint given"
}

test_error_text_starting_with_a_digit_is_not_a_verdict() {
  # The dangerous near-miss: output that opens with a digit but is prose.
  local art; art=$(_art_with_judge 'printf "1 error occurred: rate limited"')
  local rc=0
  ( ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement "x" --output "y" >/dev/null 2>&1 ) || rc=$?
  assert_eq "3" "$rc" "a digit followed by a word is not parsed as a verdict"
}

test_verdict_extracted_through_markdown_wrapper() {
  local art; art=$(_art_with_judge 'printf "**0** — the output does not satisfy it"')
  local v; v=$(ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement "x" --output "y" 2>/dev/null)
  assert_eq "0" "$v" "markdown-wrapped verdict still parses"
}

test_verdict_extracted_through_label() {
  local art; art=$(_art_with_judge 'printf "Verdict: 1"')
  local v; v=$(ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement "x" --output "y" 2>/dev/null)
  assert_eq "1" "$v" "labelled verdict still parses"
}

test_verdict_extracted_from_standalone_line_after_prose() {
  local art; art=$(_art_with_judge 'printf "Let me check the criteria.\n\n1\n"')
  local v; v=$(ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement "x" --output "y" 2>/dev/null)
  assert_eq "1" "$v" "digit on its own line after a preamble still parses"
}

test_self_test_passes_with_a_working_judge() {
  local art; art=$(_art_with_judge "printf 1")
  local out rc=0
  out=$(ARTEFACTS_DIR="$art" bash "$JUDGE" --self-test 2>&1) || rc=$?
  assert_eq "0" "$rc" "--self-test succeeds when the judge returns 1"
  assert_contains "$out" "self-test OK" "self-test reports success"
}

test_self_test_fails_when_judge_always_says_zero() {
  # The exact rot the issue describes: every score comes back 0. --self-test
  # turns that into an immediate, loud setup error.
  local art; art=$(_art_with_judge "printf 0")
  local out rc=0
  out=$(ARTEFACTS_DIR="$art" bash "$JUDGE" --self-test 2>&1) || rc=$?
  assert_eq "3" "$rc" "--self-test fails a judge that cannot return 1"
  assert_contains "$out" "self-test FAILED" "self-test reports the failure"
}

test_self_test_fails_when_judge_is_broken() {
  local art; art=$(_art_with_judge 'bash -c "exit 1"')
  local rc=0
  ( ARTEFACTS_DIR="$art" bash "$JUDGE" --self-test >/dev/null 2>&1 ) || rc=$?
  assert_eq "3" "$rc" "--self-test fails a judge that does not run"
}

test_prompt_substitution_reaches_judge() {
  # A fake judge that emits 1 only if the substituted prompt actually contains
  # both the requirement and output text — proving {{requirement}}/{{output}}
  # were filled in.
  local proj; proj=$(make_tmp_project)
  local art="$proj/.tlk"; mkdir -p "$art"
  local fake="$proj/fakejudge.sh"
  cat > "$fake" <<'EOF'
#!/usr/bin/env bash
p=$(cat)
case "$p" in
  *REQ_TOKEN*OUT_TOKEN*|*OUT_TOKEN*REQ_TOKEN*) printf 1 ;;
  *) printf 0 ;;
esac
EOF
  chmod +x "$fake"
  printf -- '- **Judge command:** `bash %s`\n' "$fake" > "$art/PROJECT.md"
  local v; v=$(ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement "REQ_TOKEN" --output "OUT_TOKEN" 2>/dev/null)
  assert_eq "1" "$v" "both placeholders substituted into the prompt"
}

test_prompt_substitution_keeps_multiline_text_verbatim() {
  # Eval-set requirements span lines, and BSD awk refused those as -v values —
  # every ratchet round on macOS scored on a broken judge. "&" and "\" must also
  # survive: gsub used to rewrite "&" into the placeholder it replaced.
  local proj; proj=$(make_tmp_project)
  local art="$proj/.tlk"; mkdir -p "$art"
  local fake="$proj/fakejudge.sh"
  cat > "$fake" <<'EOF'
#!/usr/bin/env bash
p=$(cat)
want_req=$'line one\nA & B \\ C'
want_out=$'first\nsecond & third'
case "$p" in
  *"$want_req"*"$want_out"*) printf 1 ;;
  *) printf 0 ;;
esac
EOF
  chmod +x "$fake"
  printf -- '- **Judge command:** `bash %s`\n' "$fake" > "$art/PROJECT.md"
  local v rc=0
  v=$(ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement $'line one\nA & B \\ C' \
        --output $'first\nsecond & third' 2>/dev/null) || rc=$?
  assert_eq "0" "$rc" "multi-line requirement does not break the judge pipeline"
  assert_eq "1" "$v" "multi-line text with & and \\ reaches the judge verbatim"
}

test_missing_output_errors() {
  local art; art=$(_art_with_judge "printf 1")
  ( ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement "only req" >/dev/null 2>&1 ) \
    && fail "missing --output should exit non-zero" || true
}

test_file_inputs_supported() {
  local proj; proj=$(make_tmp_project)
  local art="$proj/.tlk"; mkdir -p "$art"
  printf -- '- **Judge command:** `printf 1`\n' > "$art/PROJECT.md"
  printf 'requirement from file' > "$proj/req.txt"
  printf 'output from file' > "$proj/out.txt"
  local v; v=$(ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement-file "$proj/req.txt" --output-file "$proj/out.txt" 2>/dev/null)
  assert_eq "1" "$v" "--requirement-file / --output-file accepted"
}

# --- Sampling, strict verdict, cache (#11) ------------------------------------

# _seq_judge DIR "1 0 1" — a judge that answers from the list in call order
# (repeating the last answer) and counts its calls in DIR/calls.
_seq_judge() {
  local dir="$1" answers="$2"
  printf '0' > "$dir/calls"
  cat > "$dir/seq-judge.sh" <<SH
#!/usr/bin/env bash
cat >/dev/null
n=\$(cat "$dir/calls"); n=\$((n+1)); printf '%s' "\$n" > "$dir/calls"
set -- $answers
[ "\$n" -le \$# ] && eval "printf '%s' \\\${\$n}" || eval "printf '%s' \\\${\$#}"
SH
  chmod +x "$dir/seq-judge.sh"
  printf 'bash %s' "$dir/seq-judge.sh"
}

_judge_in() {  # _judge_in ART ARGS... — run the judge against ART, stdout only
  ARTEFACTS_DIR="$1" bash "$JUDGE" --requirement "must greet" --output "Hello there" "${@:2}" 2>/dev/null
}

test_one_needs_every_sample_to_say_one() {
  local proj art v; proj=$(make_tmp_project); art="$proj/.tlk"; mkdir -p "$art"
  printf -- '- **Judge command:** `%s`\n' "$(_seq_judge "$proj" "1 1 0")" > "$art/PROJECT.md"
  v=$(_judge_in "$art" --no-cache)
  assert_eq "0" "$v" "a single dissenting sample makes it 0"
  assert_eq "3" "$(cat "$proj/calls")" "all three samples asked"
}

test_first_zero_ends_the_run() {
  local proj art v; proj=$(make_tmp_project); art="$proj/.tlk"; mkdir -p "$art"
  printf -- '- **Judge command:** `%s`\n' "$(_seq_judge "$proj" "0 1 1")" > "$art/PROJECT.md"
  v=$(_judge_in "$art" --no-cache)
  assert_eq "0" "$v" "0 verdict"
  assert_eq "1" "$(cat "$proj/calls")" "no further samples after a 0"
}

test_flipping_judge_is_stable_across_runs() {
  # The field report: identical inputs, verdict 0 then 1. With strict sampling
  # plus the cache, the second run repeats the first.
  local proj art v1 v2; proj=$(make_tmp_project); art="$proj/.tlk"; mkdir -p "$art"
  printf -- '- **Judge command:** `%s`\n' "$(_seq_judge "$proj" "1 0 1 1 1 1")" > "$art/PROJECT.md"
  v1=$(_judge_in "$art"); v2=$(_judge_in "$art")
  assert_eq "$v1" "$v2" "same inputs, same verdict"
  assert_eq "2" "$(cat "$proj/calls")" "second run served from cache"
}

test_samples_from_project_md_and_flag() {
  local proj art; proj=$(make_tmp_project); art="$proj/.tlk"; mkdir -p "$art"
  printf -- '- **Judge command:** `%s`\n- **Judge samples:** `5`\n' "$(_seq_judge "$proj" "1")" > "$art/PROJECT.md"
  _judge_in "$art" --no-cache >/dev/null
  assert_eq "5" "$(cat "$proj/calls")" "Judge samples from PROJECT.md"
  printf '0' > "$proj/calls"
  _judge_in "$art" --no-cache --samples 1 >/dev/null
  assert_eq "1" "$(cat "$proj/calls")" "--samples overrides PROJECT.md"
}

test_rejects_bad_samples() {
  local art rc=0; art=$(_art_with_judge "printf 1")
  _judge_in "$art" --samples 0 >/dev/null || rc=$?
  assert_eq "2" "$rc" "--samples 0 is a usage error"
}

test_cache_key_covers_the_output() {
  local proj art; proj=$(make_tmp_project); art="$proj/.tlk"; mkdir -p "$art"
  printf -- '- **Judge command:** `%s`\n' "$(_seq_judge "$proj" "1")" > "$art/PROJECT.md"
  _judge_in "$art" --samples 1 >/dev/null
  ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement "must greet" --output "Hi" --samples 1 >/dev/null 2>&1
  assert_eq "2" "$(cat "$proj/calls")" "a different output is judged afresh"
}

test_no_cache_flag_bypasses_the_cache() {
  local proj art; proj=$(make_tmp_project); art="$proj/.tlk"; mkdir -p "$art"
  printf -- '- **Judge command:** `%s`\n' "$(_seq_judge "$proj" "1")" > "$art/PROJECT.md"
  _judge_in "$art" --samples 1 >/dev/null
  _judge_in "$art" --samples 1 --no-cache >/dev/null
  assert_eq "2" "$(cat "$proj/calls")" "--no-cache asks the judge again"
}

test_broken_run_is_not_cached() {
  local proj art rc=0; proj=$(make_tmp_project); art="$proj/.tlk"; mkdir -p "$art"
  printf -- '- **Judge command:** `%s`\n' "$(_seq_judge "$proj" "maybe 1")" > "$art/PROJECT.md"
  _judge_in "$art" --samples 1 >/dev/null || rc=$?
  assert_eq "3" "$rc" "unparseable answer is a broken pipeline"
  assert_eq "1" "$(_judge_in "$art" --samples 1)" "next run judges again, not a cached failure"
}

test_json_reports_votes() {
  local proj art out; proj=$(make_tmp_project); art="$proj/.tlk"; mkdir -p "$art"
  printf -- '- **Judge command:** `%s`\n' "$(_seq_judge "$proj" "1 1 0")" > "$art/PROJECT.md"
  out=$(_judge_in "$art" --json)
  assert_eq '{"verdict":0,"votes":[1,1,0],"samples":3,"cached":false,"criteria":[{"verdict":0,"votes":[1,1,0],"cached":false}],"failed":1}' "$out" "fresh verdict with votes"
  out=$(_judge_in "$art" --json)
  assert_contains "$out" '"cached":true' "second run reports the cache"
}

test_self_test_fails_on_a_flaky_sample() {
  local proj art rc=0; proj=$(make_tmp_project); art="$proj/.tlk"; mkdir -p "$art"
  printf -- '- **Judge command:** `%s`\n' "$(_seq_judge "$proj" "1 0")" > "$art/PROJECT.md"
  ARTEFACTS_DIR="$art" bash "$JUDGE" --self-test >/dev/null 2>&1 || rc=$?
  assert_eq "3" "$rc" "a judge that cannot agree with itself on BANANA is broken"
}

test_judge_that_ignores_stdin_still_gives_a_verdict() {
  # A judge may answer without reading the whole prompt. Fed through a pipe
  # under pipefail, the writer died of SIGPIPE, the run exited 141 and the real
  # verdict was discarded as a broken judge — always on a prompt larger than
  # the pipe buffer, intermittently on small ones.
  local art; art=$(_art_with_judge "printf 0")
  local proj; proj=$(make_tmp_project)
  head -c 300000 /dev/zero | tr '\0' x > "$proj/big.txt"
  local v rc=0
  v=$(ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement "r" --output-file "$proj/big.txt" 2>/dev/null) || rc=$?
  assert_eq "0" "$rc" "exit 0: the judge did produce a verdict"
  assert_eq "0" "$v"  "its verdict is passed through"
}

test_template_placeholder_falls_back_to_default() {
  # The unfilled template line must mean "use the default", not be run as a
  # command (its text up to the first inner backtick is not a CLI).
  local proj; proj=$(make_tmp_project)
  local art="$proj/.tlk" bin="$proj/bin"
  mkdir -p "$art" "$bin"
  grep -F '**Judge command:**' "$KIT_ROOT/templates/PROJECT.md.template" > "$art/PROJECT.md"
  printf '#!/usr/bin/env bash\ncat >/dev/null; printf 1\n' > "$bin/claude"; chmod +x "$bin/claude"
  local v; v=$(PATH="$bin:$PATH" ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement "r" --output "o" --samples 1 --no-cache 2>/dev/null)
  assert_eq "1" "$v" "placeholder ignored; default claude CLI used"
}

test_default_judge_runs_claude_with_no_tools() {
  # Issue #66: the default is `claude -p --tools ""` — an empty --tools means
  # no built-in tools (--allowedTools only pre-approves them).
  local proj; proj=$(make_tmp_project)
  local art="$proj/.tlk" bin="$proj/bin"
  mkdir -p "$art" "$bin"
  printf '#!/usr/bin/env bash\ncat >/dev/null; printf "%%s|" "$@" > "%s/args"; printf 1\n' "$proj" > "$bin/claude"; chmod +x "$bin/claude"
  local v; v=$(PATH="$bin:$PATH" ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement "r" --output "o" --samples 1 --no-cache 2>/dev/null)
  assert_eq "1" "$v"
  assert_eq "-p|--tools||" "$(cat "$proj/args")" "argv: -p, --tools, an empty string"
}

test_judge_runs_outside_the_callers_claude_session() {
  # Issue #66: run from Bagnik, the shell has CLAUDECODE=1, and claude refuses
  # to start nested — exit 1, no output — so every sample failed.
  local proj; proj=$(make_tmp_project)
  local art="$proj/.tlk" bin="$proj/bin"
  mkdir -p "$art" "$bin"
  printf '#!/usr/bin/env bash\ncat >/dev/null; [ -n "${CLAUDECODE:-}" ] && exit 1; printf 1\n' > "$bin/claude"; chmod +x "$bin/claude"
  local v; v=$(CLAUDECODE=1 PATH="$bin:$PATH" ARTEFACTS_DIR="$art" bash "$JUDGE" --self-test 2>&1)
  assert_contains "$v" "self-test OK" "the judge is not refused as a nested session"
}

test_a_silent_failure_says_what_to_run() {
  local art; art=$(_art_with_judge 'bash -c "cat >/dev/null; exit 1"')
  local out rc=0
  out=$(ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement "x" --output "y" 2>&1) || rc=$?
  assert_eq "3" "$rc" "still a broken judge"
  assert_contains "$out" "printed nothing on stdout or stderr" "names the silent failure"
  assert_contains "$out" "Judge command" "points at the override"
}

# _crit_judge DIR ANSWERS — a judge that logs the criterion block of each prompt
# to DIR/asked and answers ANSWERS in turn (the last one repeats).
_crit_judge() {
  local dir="$1"
  _seq_judge "$dir" "$2" >/dev/null
  cat > "$dir/crit-judge.sh" <<SH
#!/usr/bin/env bash
sed -n '/^The criterion to judge:/,/^Output:/p' | sed '1d;\$d' >> "$dir/asked"
echo ---- >> "$dir/asked"
exec bash "$dir/seq-judge.sh" </dev/null
SH
  chmod +x "$dir/crit-judge.sh"
  printf '%s' "$dir/crit-judge.sh"
}

_SPEC='# Feature: export

## Goal
Users export their data.
- not a criterion: a goal bullet

## Acceptance criteria
- [ ] AC1
- [ ] Export writes a CSV file
  - with a header row
- [x] Export finishes in under 5 s
1. Export is logged to audit.log

## Out of scope
- PDF export'

test_each_acceptance_criterion_is_its_own_question() {
  local proj art v; proj=$(make_tmp_project); art="$proj/.tlk"; mkdir -p "$art"
  printf -- '- **Judge command:** `%s`\n' "$(_crit_judge "$proj" "1")" > "$art/PROJECT.md"
  v=$(ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement "$_SPEC" --output "done" --samples 1 --no-cache 2>/dev/null)
  assert_eq "1" "$v" "every criterion met"
  assert_eq "3" "$(cat "$proj/calls")" "one question per criterion of the Acceptance section"
  assert_file_contains "$proj/asked" "Export writes a CSV file" "checkbox dropped, text kept"
  assert_file_contains "$proj/asked" "  - with a header row" "a nested item stays with its parent"
  assert_file_contains "$proj/asked" "Export is logged to audit.log" "numbered items count too"
  assert_file_not_contains "$proj/asked" "PDF export" "out of scope is not a criterion"
  assert_file_not_contains "$proj/asked" "goal bullet" "nor a bullet outside the section"
  assert_file_not_contains "$proj/asked" "AC1" "a bare template placeholder is skipped"
}

test_first_unmet_criterion_decides_and_is_named() {
  local proj art v err; proj=$(make_tmp_project); art="$proj/.tlk"; mkdir -p "$art"
  printf -- '- **Judge command:** `%s`\n' "$(_crit_judge "$proj" "1 0 1")" > "$art/PROJECT.md"
  v=$(ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement "$_SPEC" --output "done" --samples 1 --json 2>"$proj/err")
  assert_contains "$v" '"verdict":0' "one unmet criterion fails the whole"
  assert_contains "$v" '"failed":2' "names which"
  assert_eq "2" "$(cat "$proj/calls")" "the third criterion is not asked"
  assert_file_contains "$proj/err" "criterion 2 of 3 not met: Export finishes in under 5 s"
  # Criterion 1 is cached on its own: a second run asks only from criterion 2 on.
  printf '0' > "$proj/calls"
  ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement "$_SPEC" --output "done" --samples 1 >/dev/null 2>&1
  assert_eq "0" "$(cat "$proj/calls")" "both verdicts served from the per-criterion cache"
}

test_a_requirement_without_a_list_is_one_criterion() {
  local proj art; proj=$(make_tmp_project); art="$proj/.tlk"; mkdir -p "$art"
  printf -- '- **Judge command:** `%s`\n' "$(_crit_judge "$proj" "1")" > "$art/PROJECT.md"
  ARTEFACTS_DIR="$art" bash "$JUDGE" --requirement "The page greets the user by name." --output "Hi Ann" --samples 1 --no-cache >/dev/null 2>&1
  assert_eq "1" "$(cat "$proj/calls")" "one question"
  assert_file_contains "$proj/asked" "The page greets the user by name."
}

run_tests "$@"
