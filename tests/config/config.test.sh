#!/usr/bin/env bash
# config.sh — `tlk config` (#120): every setting from the registry, its value
# and source, and `set` / `unset` writing each where it is read without moving
# anything else in the file.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

# A project with the kit at <proj>/talaka (lib.sh derives the project root
# from it), a PROJECT.md from the template and a program.md.
_proj() {
  local p d; p=$(make_tmp_project)
  mkdir -p "$p/talaka" "$p/.tlk/autoresearch"
  for d in shared templates; do
    ln -s "$KIT_ROOT/$d" "$p/talaka/$d" 2>/dev/null || cp -R "$KIT_ROOT/$d" "$p/talaka/$d"
  done
  cp "$KIT_ROOT/templates/PROJECT.md.template" "$p/.tlk/PROJECT.md"
  printf '# Program\n\nλ = 0.3   # cost weight\n\nMore text.\n' > "$p/.tlk/autoresearch/program.md"
  printf '%s' "$p"
}
# _cfg PROJ ARGS… — run it from the project root with no TALAKA_* of the
# test runner's own leaking in.
_cfg() {
  local p="$1"; shift
  ( cd "$p" && env -u TALAKA_WATCH_INTERVAL -u TALAKA_NOTIFY -u ARTEFACTS_DIR \
      bash talaka/shared/config/tools/config.sh "$@" ) 2>&1
}
_need_jq() {
  command -v jq >/dev/null 2>&1 && return 0
  skip_test "jq absent — config set cannot write settings.local.json"
  return 1
}

test_list_names_each_value_and_its_source() {
  local p out; p=$(_proj)
  sed -i.bak 's/^- \*\*Test command:\*\* .*/- **Test command:** `npm test`/' "$p/.tlk/PROJECT.md"
  write_file "$p/.claude/settings.local.json" <<'EOF'
{ "env": { "TALAKA_WATCH_INTERVAL": "7" } }
EOF
  out=$(_cfg "$p")
  assert_contains "$out" "Test command" "a PROJECT.md row"
  assert_contains "$(grep 'Test command ' <<<"$out")" ".tlk/PROJECT.md" "its source is PROJECT.md"
  assert_contains "$(grep 'TALAKA_WATCH_INTERVAL' <<<"$out")" ".claude/settings.local.json" "env from the file"
  assert_contains "$(grep 'TALAKA_WATCH_INTERVAL' <<<"$out")" "7" "with the file's value"
  assert_contains "$(grep 'Build command' <<<"$out")" "placeholder" "a placeholder reads as the default"
  assert_contains "$(grep 'λ' <<<"$out")" "program.md" "λ from program.md"
  assert_not_contains "$out" "Feature STUCK alert" "constants only with --all"
  assert_contains "$(_cfg "$p" --all)" "Feature STUCK alert" "--all lists them"
  out=$(_cfg "$p" --changed)
  assert_contains "$out" "TALAKA_WATCH_INTERVAL" "--changed keeps what differs"
  assert_not_contains "$out" "TALAKA_MEMORY_PROMOTE_INTERVAL" "--changed drops defaults"
}

test_an_export_wins_in_the_shell_and_says_so() {
  local p out; p=$(_proj)
  write_file "$p/.claude/settings.local.json" <<'EOF'
{ "env": { "TALAKA_WATCH_INTERVAL": "7" } }
EOF
  out=$( cd "$p" && TALAKA_WATCH_INTERVAL=2 bash talaka/shared/config/tools/config.sh show watch-interval 2>&1 )
  assert_contains "$out" "export in this shell" "the export is the source here"
  assert_contains "$out" "agents and hooks get 7" "and it names what agents get"
  assert_eq "2" "$( cd "$p" && TALAKA_WATCH_INTERVAL=2 bash talaka/shared/config/tools/config.sh get TALAKA_WATCH_INTERVAL )" "get gives the value in effect"
}

test_set_env_writes_one_key_and_keeps_the_rest() {
  _need_jq || return
  local p out; p=$(_proj)
  write_file "$p/.claude/settings.local.json" <<'EOF'
{ "statusLine": { "type": "command" }, "env": { "TALAKA_MEMORY_PROMOTE_INTERVAL": "900", "MY_TOKEN": "x" } }
EOF
  out=$(_cfg "$p" set watch-interval 5) || fail "set failed: $out"
  local f="$p/.claude/settings.local.json"
  assert_eq "5" "$(jq -r '.env.TALAKA_WATCH_INTERVAL' "$f")" "written as a string in env"
  assert_eq "900|x|command" "$(jq -r '[.env.TALAKA_MEMORY_PROMOTE_INTERVAL, .env.MY_TOKEN, .statusLine.type] | join("|")' "$f")" "the rest untouched"
  assert_eq "5" "$(_cfg "$p" get TALAKA_WATCH_INTERVAL)" "get reads it back"
  _cfg "$p" unset TALAKA_WATCH_INTERVAL >/dev/null
  assert_eq "null" "$(jq -r '.env.TALAKA_WATCH_INTERVAL' "$f")" "unset removes the key"
  assert_eq "x" "$(jq -r '.env.MY_TOKEN' "$f")" "and only that key"
}

test_set_project_md_changes_one_line_only() {
  local p before after; p=$(_proj)
  local f="$p/.tlk/PROJECT.md"
  sed -i.bak 's/^- \*\*Judge samples:\*\* .*/- **Judge samples:** `3`  (three is plenty)/' "$f"
  before=$(cat "$f")
  _cfg "$p" set "judge samples" 5 >/dev/null || fail "set failed"
  after=$(cat "$f")
  assert_file_contains "$f" '- **Judge samples:** `5`  (three is plenty)'
  assert_eq "1" "$(diff <(echo "$before") <(echo "$after") | grep -c '^>')" "exactly one line changed"
  assert_eq "5" "$(_cfg "$p" get judge-samples)" "get reads it back"
}

test_set_keeps_crlf_line_endings() {
  local p f l; p=$(_proj); f="$p/.tlk/PROJECT.md"
  # bash, not sed: BSD sed writes a literal "r" for \r in the replacement.
  cp "$f" "$f.bak"
  while IFS= read -r l || [ -n "$l" ]; do printf '%s\r\n' "$l"; done < "$f.bak" > "$f"
  _cfg "$p" set prose-audit on >/dev/null || fail "set failed"
  assert_eq "$(( $(wc -l < "$f.bak") ))" "$(grep -c $'\r$' "$f")" "every line still ends in CRLF"
  assert_eq "on" "$(_cfg "$p" get "Prose audit")" "the value is read through the CR"
}

test_unset_project_md_restores_the_template_line() {
  local p f; p=$(_proj); f="$p/.tlk/PROJECT.md"
  _cfg "$p" set "Build command" "make" >/dev/null
  assert_file_contains "$f" '- **Build command:** `make`'
  _cfg "$p" unset "Build command" >/dev/null
  assert_eq "$(grep -F -- '- **Build command:**' "$KIT_ROOT/templates/PROJECT.md.template")" \
            "$(grep -F -- '- **Build command:**' "$f")" "the template's placeholder is back"
}

test_set_adds_a_missing_line_to_the_settings_list() {
  local p f; p=$(_proj); f="$p/.tlk/PROJECT.md"
  grep -v 'Model trials' "$f" > "$f.new" && mv "$f.new" "$f"
  _cfg "$p" set "Model trials" "cmok=sonnet rate=10" >/dev/null || fail "set failed"
  assert_file_contains "$f" '- **Model trials:** `cmok=sonnet rate=10`'
  # Inside the Project-Specific Configuration list, not at the end of the file.
  local n_line n_ctx
  n_line=$(grep -n 'Model trials' "$f" | cut -d: -f1)
  n_ctx=$(grep -n '^## Project Context' "$f" | cut -d: -f1)
  [ "$n_line" -lt "$n_ctx" ] || fail "the line landed outside its section ($n_line ≥ $n_ctx)"
}

test_set_lambda_in_program_md() {
  local p f; p=$(_proj); f="$p/.tlk/autoresearch/program.md"
  _cfg "$p" set lambda 0.5 >/dev/null || fail "set failed"
  assert_file_contains "$f" 'λ = 0.5   # cost weight'
  assert_file_contains "$f" 'More text.'
  _cfg "$p" unset λ >/dev/null
  assert_file_contains "$f" 'λ = 0.3   # cost weight'
}

test_a_value_of_the_wrong_type_is_refused_and_nothing_written() {
  local p f before rc; p=$(_proj); f="$p/.tlk/PROJECT.md"; before=$(cat "$f")
  rc=0; _cfg "$p" set judge-samples many >/dev/null || rc=$?
  assert_eq 2 "$rc" "not a number"
  rc=0; _cfg "$p" set judge-samples 40 >/dev/null || rc=$?
  assert_eq 2 "$rc" "out of 1..15"
  rc=0; _cfg "$p" set prose-audit maybe >/dev/null || rc=$?
  assert_eq 2 "$rc" "not one of on|off"
  rc=0; _cfg "$p" set "Test command" 'npm `x`' >/dev/null || rc=$?
  assert_eq 2 "$rc" "a backtick cannot sit in a backticked value"
  rc=0; _cfg "$p" set notify loud >/dev/null || rc=$?
  assert_eq 2 "$rc" "TALAKA_NOTIFY is off|desktop|bell"
  rc=0; _cfg "$p" set lambda abc >/dev/null || rc=$?
  assert_eq 2 "$rc" "λ is a number"
  assert_eq "$before" "$(cat "$f")" "PROJECT.md untouched"
  assert_file_absent "$p/.claude/settings.local.json"
}

test_what_cannot_be_set_here_says_how() {
  local p out rc; p=$(_proj)
  rc=0; out=$(_cfg "$p" set TALAKA_KIT /x) || rc=$?
  assert_eq 3 "$rc" "an install-time variable"
  assert_contains "$out" "export TALAKA_KIT" "names the export"
  rc=0; out=$(_cfg "$p" set "Feature STUCK alert" 12) || rc=$?
  assert_eq 3 "$rc" "a constant"
  assert_contains "$out" "built into the kit"
  rc=0; out=$(_cfg "$p" set TALAKA_SYNC_SCOPE user) || rc=$?
  assert_eq 3 "$rc" "set by the kit itself"
}

test_names_are_matched_loosely_and_ambiguity_is_named() {
  local p out rc; p=$(_proj)
  assert_contains "$(_cfg "$p" show WATCH_INTERVAL)" "TALAKA_WATCH_INTERVAL" "without the prefix"
  assert_contains "$(_cfg "$p" show "pace-thresholds")" "Pace thresholds" "dashes for spaces"
  rc=0; out=$(_cfg "$p" get TALAKA_ESTIMATE_MIN) || rc=$?
  assert_eq 2 "$rc" "two settings start so"
  assert_contains "$out" "TALAKA_ESTIMATE_MIN_HISTORY"
  assert_contains "$out" "TALAKA_ESTIMATE_MIN_POINTS"
  rc=0; _cfg "$p" get no-such-thing >/dev/null || rc=$?
  assert_eq 2 "$rc" "unknown"
}

test_no_project_md_is_reported_not_created() {
  local p rc; p=$(_proj); rm "$p/.tlk/PROJECT.md"
  rc=0; _cfg "$p" set judge-samples 4 >/dev/null || rc=$?
  assert_eq 4 "$rc" "nothing to edit"
  assert_file_absent "$p/.tlk/PROJECT.md"
}

test_terminal_runs_read_the_settings_env() {
  local p out; p=$(_proj)
  write_file "$p/.claude/settings.local.json" <<'EOF'
{
  "env": {
    "TALAKA_WATCH_INTERVAL": "7",
    "TALAKA_SYNC_USER_LAYER": "off"
  }
}
EOF
  out=$( cd "$p" && env -u TALAKA_WATCH_INTERVAL -u TALAKA_SYNC_USER_LAYER bash -c '
    source talaka/shared/lifecycle/tools/artefacts-dir.sh
    kit_env_from_settings "$PWD" TALAKA_WATCH_INTERVAL TALAKA_SYNC_USER_LAYER TALAKA_NONE
    printf "%s|%s|%s" "$TALAKA_WATCH_INTERVAL" "$TALAKA_SYNC_USER_LAYER" "${TALAKA_NONE-unset}"' )
  assert_eq "7|off|unset" "$out" "unset names come from the file"
  out=$( cd "$p" && TALAKA_WATCH_INTERVAL=2 bash -c '
    source talaka/shared/lifecycle/tools/artefacts-dir.sh
    kit_env_from_settings "$PWD" TALAKA_WATCH_INTERVAL; printf "%s" "$TALAKA_WATCH_INTERVAL"' )
  assert_eq "2" "$out" "an export wins"
}

test_every_registry_unit_with_choices_includes_its_default() {
  # `set` checks a|b|c units; a default outside its own list could never be
  # set back by hand.
  local name def unit
  while IFS='|' read -r name def unit; do
    [ -z "$def" ] || [ "$def" = unset ] || [[ "|$unit|" == *"|$def|"* ]] \
      || fail "$name: default '$def' is not one of $unit"
  done < <(awk -F'\t' 'NR > 1 && index($4, "|") { gsub(/\|/, ",", $4); print $1 "|" $3 "|" $4 }' \
             "$KIT_ROOT/shared/config/parameters.tsv" | sed 's/,/|/g')
}

run_tests "$@"
