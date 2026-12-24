#!/usr/bin/env bash
# Structural guards over the shipped product (agents, skills, docs). These read
# the real kit files — they assert invariants about what we ship, not runtime
# behaviour.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

# --- Frontmatter helpers --------------------------------------------------
# Echo the value of `key:` from the YAML frontmatter (between the first two ---).
_frontmatter_value() {
  local file="$1" key="$2"
  awk -v k="$key" '
    NR==1 && $0!="---" { exit }
    NR==1 { infm=1; next }
    infm && $0=="---" { exit }
    infm && $0 ~ "^"k":" { sub("^"k":[[:space:]]*",""); print; exit }
  ' "$file"
}

test_every_agent_has_valid_frontmatter() {
  local f name
  for f in "$KIT_ROOT"/agents/*.md; do
    [ -f "$f" ] || continue
    assert_eq "---" "$(head -n1 "$f")" "$(basename "$f"): starts with frontmatter"
    name=$(_frontmatter_value "$f" name)
    assert_ne "" "$name" "$(basename "$f"): has name:"
    assert_ne "" "$(_frontmatter_value "$f" description)" "$(basename "$f"): has description:"
    # name must match the filename stem.
    assert_eq "$(basename "$f" .md)" "$name" "$(basename "$f"): name matches filename"
  done
}

test_every_skill_has_valid_frontmatter() {
  local d f name
  for d in "$KIT_ROOT"/skills/*/; do
    f="${d}SKILL.md"
    assert_file_exists "$f" "$(basename "$d"): has SKILL.md"
    [ -f "$f" ] || continue
    assert_eq "---" "$(head -n1 "$f")" "$(basename "$d")/SKILL.md: starts with frontmatter"
    name=$(_frontmatter_value "$f" name)
    assert_ne "" "$name" "$(basename "$d"): skill has name:"
    assert_ne "" "$(_frontmatter_value "$f" description)" "$(basename "$d"): skill has description:"
    assert_eq "$(basename "${d%/}")" "$name" "$(basename "$d"): skill name matches directory"
  done
}

test_no_plugin_dependency_in_shipped_artifacts() {
  # Kit must be self-contained: never reference `superpowers` or other plugin
  # skills from shipped agents/skills/templates/docs. (See memory:
  # no-plugin-dependency.) Tests/ and this guard itself are excluded.
  local hits
  hits=$(grep -rIil --exclude-dir=tests --exclude-dir=.git \
           -e 'superpowers' \
           "$KIT_ROOT/agents" "$KIT_ROOT/skills" "$KIT_ROOT/templates" \
           "$KIT_ROOT/autoresearch" "$KIT_ROOT/README.md" "$KIT_ROOT/docs" 2>/dev/null || true)
  if [ -n "$hits" ]; then
    fail "plugin reference found in shipped artifacts:"
    printf '        %s\n' $hits >&2
  fi
}

test_no_agent_to_agent_invocation_in_shipped_prompts() {
  # Coordinator-driven routing: a worker (agent or skill) does its task, appends
  # a return entry to handoff-log.md, and returns. Only the coordinator invokes
  # agents. Shipped prompts must therefore never instruct an agent to launch
  # another one. Naming an agent as a *recommendation* is fine — calling one is
  # not, so these patterns match imperatives, not mentions.
  local pat hits
  local -a patterns=(
    'auto-invoke'
    '[Aa]uto invoke'
    '[Uu]se the \*\*Agent tool\*\*'
    '[Uu]se the Agent tool'
    '[Ll]aunch (both )?(agent|agents) `'
    '[Ll]aunch the Agent tool'
    '[Vv]ia the Task tool'
    '[Rr]e-invoke `?@'
    '[Ii]mmediately invoke'
  )
  # Prohibitions are themselves phrased with these words ("Never auto-invoke…"),
  # so drop any hit whose line carries a negation marker. What survives is an
  # imperative — the thing we actually ban.
  local negated='[Nn]ever|[Dd]o not|[Dd]oes not|[Dd]on.t|must not|[Nn]o agent|without'
  for pat in "${patterns[@]}"; do
    hits=$(grep -rInE --exclude-dir=tests --exclude-dir=.git "$pat" \
             "$KIT_ROOT/agents" "$KIT_ROOT/skills" "$KIT_ROOT/templates" 2>/dev/null \
           | grep -vE "$negated" || true)
    if [ -n "$hits" ]; then
      fail "agent-to-agent invocation instruction found (pattern: $pat):"
      printf '        %s\n' "$hits" >&2
    fi
  done
}

test_every_agent_states_the_no_invocation_rule() {
  # Every shipped agent prompt must carry the rule explicitly — a worker that
  # only inherits it from PIPELINE.md loses it the moment it runs with a
  # trimmed context.
  local f
  for f in "$KIT_ROOT"/agents/*.md; do
    [ -f "$f" ] || continue
    grep -qiE 'do not invoke|does not invoke|never .*(launch|invoke).*(agent|skill)' "$f" \
      || fail "$(basename "$f"): missing an explicit 'do not invoke another agent' rule"
  done
}

test_every_agent_documents_progress_entries() {
  # A worker's context dies when it returns, so partial results ("built but
  # untested", "suite ran, 3 failures") only survive if it logged them while
  # still running. Every shipped agent prompt must carry the progress-entry
  # instruction — inheriting it from PIPELINE.md is lost on a trimmed context.
  local f
  for f in "$KIT_ROOT"/agents/*.md; do
    [ -f "$f" ] || continue
    grep -qE '\[context\] progress|\] progress$|progress entry|Progress entries' "$f" \
      || fail "$(basename "$f"): missing the progress-entry instruction"
  done
}

test_every_phase_worker_writes_a_start_entry() {
  # Issue #60: without an entry at the start of a run the dashboard shows the
  # previous phase until the first checkpoint. Agents and the pipeline-phase
  # skills say so in their own prompt; the invocation template restates it.
  local f
  for f in "$KIT_ROOT"/agents/*.md "$KIT_ROOT"/skills/{requirements-eliciting,ux-designing,mockups-creating,architecture-planning,e2e-testing}/SKILL.md; do
    grep -q 'start entry' "$f" || fail "$(basename "$(dirname "$f")")/$(basename "$f"): no start-entry instruction"
  done
  grep -q 'Append a start entry to `handoff-log.md` first' "$KIT_ROOT/templates/PIPELINE.md.template" \
    || fail "PIPELINE.md.template: the invocation template's On completion line lost the start entry"
}

test_progress_entry_format_has_no_arrow_or_recommend() {
  # The arrow means "I have returned" and Recommend: is routing data; a mid-run
  # entry has neither. Catch a template block that starts a progress header and
  # then carries either.
  local f hits
  for f in "$KIT_ROOT"/agents/*.md "$KIT_ROOT"/skills/*/SKILL.md \
           "$KIT_ROOT"/skills/*/templates/handoff-log.md \
           "$KIT_ROOT"/templates/PIPELINE.md.template; do
    [ -f "$f" ] || continue
    hits=$(awk '
      /^## .*progress[[:space:]]*$/ { inblock=1; hdr=$0; hdrline=NR
        if ($0 ~ /→ Coordinator/) print FILENAME": "NR": progress header carries the arrow"
        next }
      inblock && /^(Recommend|Why):/ { print FILENAME": "NR": progress entry carries "$1; inblock=0; next }
      inblock && /^(##|```|$)/ { inblock=0 }
    ' "$f")
    [ -z "$hits" ] || fail "$hits"
  done
}

test_shipped_prompts_have_no_pipe_into_an_http_client() {
  # Issue #67: LLM gateway content filters refuse a whole session whose system
  # prompt pipes text into curl/wget. Describe the case in words instead.
  local hits
  hits=$(grep -rnE '\|[[:space:]]*(curl|wget)\b' "$KIT_ROOT"/agents "$KIT_ROOT"/templates \
           --include='*.md' --include='*.template' 2>/dev/null; \
         grep -nE '\|[[:space:]]*(curl|wget)\b' "$KIT_ROOT"/skills/*/SKILL.md 2>/dev/null || true)
  [ -z "$hits" ] || fail "a pipe into curl/wget in a shipped prompt: $hits"
}

test_cmok_does_not_run_full_regression() {
  # Full regression is Bagnik's gate. Cmok running it on every build and every
  # fix-loop iteration is the pipeline's largest avoidable cost.
  local f="$KIT_ROOT/agents/cmok.md"
  grep -qiE 'do not run the full regression' "$f" \
    || fail "cmok.md: missing the explicit 'do not run the full regression suite' rule"
  grep -qiE 'focused test|focused tests|Focused test command' "$f" \
    || fail "cmok.md: missing the focused-test instruction"
}

test_bagnik_owns_full_regression() {
  local f="$KIT_ROOT/agents/bagnik.md"
  grep -qiE 'full.{0,15}(test suite|suite|regression)' "$f" \
    || fail "bagnik.md: no longer states that it runs the full suite"
}

test_build_command_has_an_owner() {
  # Issue #6: the test-scope table named only test commands, so an app-layer
  # build reached code QA never compiled. Cmok builds and says so; Bagnik
  # re-builds at code QA; the table says both.
  grep -q '^Build: ' "$KIT_ROOT/agents/cmok.md" \
    || fail "cmok.md: return entry has no 'Build:' line"
  grep -q 'Build (code QA only)' "$KIT_ROOT/agents/bagnik.md" \
    || fail "bagnik.md: code QA no longer runs the Build command"
  grep -qE '^\| Worker \| Build command \|' "$KIT_ROOT/templates/PIPELINE.md.template" \
    || fail "PIPELINE.md.template: test-scope table has no Build command column"
}

test_yaga_has_an_offline_capture_mode() {
  # Issue #7: a target with no route to 127.0.0.1 can never feed the log
  # server. Yaga must name the alternative, and say an empty runtime.jsonl is
  # expected there rather than a missing artifact.
  local f="$KIT_ROOT/agents/yaga.md"
  grep -q 'Offline mode' "$f" || fail "yaga.md: step 4 has no offline capture mode"
  grep -qi 'empty or absent `runtime.jsonl` is then the \*\*expected outcome' "$f" \
    || fail "yaga.md: does not say an empty runtime.jsonl is expected offline"
  grep -q 'Mode: server | offline' "$KIT_ROOT/skills/bugs-diagnosing/templates/instrumentation-log.md" \
    || fail "instrumentation-log.md template: no Mode line"
}

test_no_legacy_ide_sweep() {
  # Issue #16: the Cursor/Copilot sweep was removed; update.sh may only warn.
  local f hits
  for f in "$KIT_ROOT"/shared/lifecycle/tools/update.sh "$KIT_ROOT"/shared/lifecycle/tools/teardown.sh; do
    hits=$(grep -nE '(remove|rm|rmdir)[^#]*\.(cursor|github)/' "$f" | grep -v '^[0-9]*:[[:space:]]*#' || true)
    [ -z "$hits" ] || fail "${f#"$KIT_ROOT"/}: deletes .cursor/ or .github/ paths again: $hits"
  done
}

test_every_worker_carries_the_output_discipline_block() {
  # The kit runs a coordinator plus six agents and twenty skills, all of them
  # narrating. Concise output is a shipped rule, not a preference: a worker that
  # inherits it only from PIPELINE.md loses it on a trimmed context.
  local f
  for f in "$KIT_ROOT"/agents/*.md "$KIT_ROOT"/skills/*/SKILL.md; do
    [ -f "$f" ] || continue
    # Skills without frontmatter are not kit-shipped prompts; skip them.
    [ "$(head -n1 "$f")" = "---" ] || continue
    grep -q 'output discipline' "$f" \
      || fail "${f#"$KIT_ROOT"/}: missing the output-discipline block"
  done
}

test_every_worker_carries_the_kit_issues_block() {
  # Workers are the ones who hit a slow script or a tool that cannot measure.
  # A worker that inherits the reporting rule only from PIPELINE.md loses it on
  # a trimmed context — and then works around the problem in silence.
  local f
  for f in "$KIT_ROOT"/agents/*.md "$KIT_ROOT"/skills/*/SKILL.md; do
    [ -f "$f" ] || continue
    [ "$(head -n1 "$f")" = "---" ] || continue
    grep -q 'shared/feedback/tools/kit-issue.sh add' "$f" \
      || fail "${f#"$KIT_ROOT"/}: missing the kit-issues block"
  done
  assert_file_contains "$KIT_ROOT/templates/PIPELINE.md.template" '## Kit issues' \
    "PIPELINE.md carries the full kit-issues rule"
  assert_file_exists "$KIT_ROOT/shared/feedback/tools/kit-issue.sh" \
    "the tool the prompts point at ships"
}

test_frontmatter_descriptions_stay_short() {
  # A description is loaded into context for every session, whether or not the
  # worker runs. Long ones are a standing tax.
  local f name desc len
  for f in "$KIT_ROOT"/agents/*.md "$KIT_ROOT"/skills/*/SKILL.md; do
    [ -f "$f" ] || continue
    [ "$(head -n1 "$f")" = "---" ] || continue
    desc=$(_frontmatter_value "$f" description)
    len=${#desc}
    [ "$len" -le 420 ] \
      || fail "${f#"$KIT_ROOT"/}: description is $len chars (max 420)"
  done
}

test_no_guessed_token_counts_in_metrics_calls() {
  # record-metrics.sh takes --since "$start" and measures. A prompt that tells a
  # worker to pass its own token estimate feeds the ratchet a number the model
  # invented about itself.
  # Prompt files only — a tool's own docs may quote the banned form to explain
  # why it is banned.
  local hits
  hits=$(grep -rInE --include='*.md' --include='*.template' -- '--tokens[[:space:]]+<' \
           "$KIT_ROOT/agents" "$KIT_ROOT/skills" "$KIT_ROOT/templates" 2>/dev/null \
         | grep -vE ':[[:space:]]*#' || true)
  if [ -n "$hits" ]; then
    fail "prompt tells a worker to estimate its own token use:"
    printf '        %s\n' "$hits" >&2
  fi
}

test_metrics_callers_mark_their_start_in_a_file() {
  # A worker's start time must survive the shell being reset between tool calls
  # (issues #9, #10): a `start=$(date +%s)` captured in one call is empty in the
  # next, and `--wall-ms $(( ($(date +%s) - start) * 1000 ))` then records "now"
  # in epoch ms. Every prompt that records metrics marks its start with
  # `record-metrics.sh --mark-start`, and none relies on the shell variable.
  local f rel
  for f in "$KIT_ROOT"/agents/*.md "$KIT_ROOT"/skills/*/SKILL.md "$KIT_ROOT"/templates/PIPELINE.md.template; do
    [ -f "$f" ] || continue
    rel="${f#"$KIT_ROOT"/}"
    if grep -qE 'start=\$\(date \+%s\)|--since "\$start"|- start\) \* 1000' "$f"; then
      fail "$rel: carries the start time in a shell variable — use record-metrics.sh --mark-start"
    fi
    grep -q 'record-metrics.sh \\$' "$f" || continue
    grep -q -- 'record-metrics.sh --mark-start --agent' "$f" \
      || fail "$rel: records metrics but never calls record-metrics.sh --mark-start on entry"
  done
}

test_skill_scripts_are_not_given_absolute_paths() {
  # Issue #25: SKILL.md said /skills/requirements-eliciting/new-feature.sh — an
  # absolute path that does not exist. Installed skills live under
  # .claude/skills/<name>/, relative to the project root.
  local hits
  hits=$(grep -rnE --include='*.md' --include='*.template' \
           '(^|[`( ])/skills/[A-Za-z0-9_-]+/' \
           "$KIT_ROOT/agents" "$KIT_ROOT/skills" "$KIT_ROOT/templates" 2>/dev/null || true)
  if [ -n "$hits" ]; then
    fail "skill script referenced by an absolute /skills/ path — use .claude/skills/<name>/…:"
    printf '        %s\n' "$hits" >&2
  fi
}

test_prompts_run_kit_scripts_through_bash() {
  # Issues #39, #41: a harness whose shell tool execs the command line as a
  # process (not through bash) cannot run a .sh on Windows — os error 193, exit
  # 126. `bash <script>.sh` works everywhere, so every command a prompt tells a
  # worker to run names bash: command lines in fenced blocks, commands after
  # `||` / `&&` / `;`, inline `<path>.sh <args>` spans, and "run `<path>.sh`".
  local hits
  hits=$(find "$KIT_ROOT/agents" "$KIT_ROOT/skills" "$KIT_ROOT/templates" \
           -type f \( -name '*.md' -o -name '*.template' \) -print0 \
         | xargs -0 awk '
             FNR == 1 { fence = 0 }
             /^[[:space:]]*(```|~~~)/ { fence = !fence; next }
             {
               s = "[^[:space:]`]*/[^[:space:]`]*\\.sh([[:space:]]|$)"
               if (fence) {
                 if ($0 ~ ("^[[:space:]]*" s) || $0 ~ ("(\\|\\||&&|;)[[:space:]]+" s))
                   print FILENAME ":" FNR ": " $0
               } else {
                 line = $0
                 gsub(/`bash /, "", line)
                 if (line ~ "`[^[:space:]`]*/[^[:space:]`]*\\.sh " \
                     || line ~ "[Rr]un `[^[:space:]`]*/[^[:space:]`]*\\.sh`")
                   print FILENAME ":" FNR ": " $0
               }
             }') || { fail "scan failed (awk error above)"; return; }
  if [ -n "$hits" ]; then
    fail "prompt runs a kit script without bash — write: bash <path>.sh …"
    printf '        %s\n' "${hits//"$KIT_ROOT"\//}" >&2
  fi
}

test_pricing_table_is_not_hardcoded_in_scripts() {
  # Prices belong in pricing.json (fetched, dated, replaceable), never inlined
  # in a script where they go stale invisibly.
  local f hits
  for f in "$KIT_ROOT"/templates/autoresearch/tools/*.sh "$KIT_ROOT"/autoresearch/tools/*.sh; do
    [ -f "$f" ] || continue
    case "$(basename "$f")" in fetch-pricing.sh) continue ;; esac
    hits=$(grep -nE 'COST_PER_TOKEN:-0\.0000[0-9]|input.*=.*[0-9]+\.[0-9]+.*MTok' "$f" 2>/dev/null \
           | grep -v '^[[:space:]]*#' || true)
    [ -z "$hits" ] || fail "${f#"$KIT_ROOT"/}: looks like an inlined price — use pricing.json"
  done
}

test_pricing_json_declares_its_provenance() {
  local f="$KIT_ROOT/templates/autoresearch/tools/pricing.json"
  assert_file_exists "$f" "pricing.json ships with the kit"
  [ -f "$f" ] || return
  assert_file_contains "$f" '_source_url' "pricing.json names its source"
  assert_file_contains "$f" '_verified'   "pricing.json says whether it was fetched"
  if command -v jq >/dev/null 2>&1; then
    assert_eq "false" "$(jq -r '._verified' "$f")" \
      "the shipped seed is marked unverified until fetch-pricing.sh runs"
  fi
}

test_goal_loop_ships_without_shadowing_builtin_goal() {
  # /goal and /loop are built into Claude Code, and a bare /loop runs
  # .claude/loop.md. The kit ships the protocol only; a kit-defined /goal
  # command would shadow the built-in.
  assert_file_exists "$KIT_ROOT/templates/loop.md.template" "goal loop template ships"
  assert_file_absent "$KIT_ROOT/templates/commands/goal.md" "no kit /goal command shadows the built-in"
  # A scheduled /loop fire delivers built-in commands as plain text, so
  # `/loop 8h /goal` never runs anything — and loop.md is ignored whenever
  # /loop is given a prompt. The goal loop is started with a bare /loop.
  local hits
  hits=$(grep -rnE '/loop( [0-9]+[smhd])? /goal' "$KIT_ROOT/templates" "$KIT_ROOT/agents" \
           "$KIT_ROOT/skills" "$KIT_ROOT/README.md" "$KIT_ROOT/docs" 2>/dev/null || true)
  [ -z "$hits" ] || fail "shipped docs schedule /goal through /loop (it runs as plain text): $hits"
}

test_managed_block_markers_are_balanced() {
  # lib.sh defines paired begin/end markers; render output must contain both.
  source "$KIT_ROOT/shared/lifecycle/tools/lib.sh"
  local out; out=$(talaka_block_render ".tlk/PIPELINE.md")
  assert_contains "$out" "$TALAKA_BLOCK_BEGIN"
  assert_contains "$out" "$TALAKA_BLOCK_END"
  out=$(talaka_gitignore_render claude)
  assert_contains "$out" "$TALAKA_GITIGNORE_BEGIN"
  assert_contains "$out" "$TALAKA_GITIGNORE_END"
}

test_shell_scripts_are_syntactically_valid() {
  # bash -n every tracked *.sh under the kit (cheap parse check).
  local f bad=0
  while IFS= read -r f; do
    bash -n "$f" 2>/dev/null || { fail "syntax error: ${f#"$KIT_ROOT"/}"; bad=1; }
  done < <(find "$KIT_ROOT" -name '*.sh' -not -path '*/.git/*' -type f)
  [ "$bad" -eq 0 ] || true
}

test_no_shell_function_named_resolve() {
  # Some harness shells ship a `resolve` builtin that wins over a script's own
  # function of that name (issue #82): estimate.sh then failed on every call.
  local hits
  hits=$(grep -rnE '^[[:space:]]*(function[[:space:]]+)?resolve[[:space:]]*\(\)' \
           --include='*.sh' "$KIT_ROOT" 2>/dev/null | grep -v '/\.git/' || true)
  [ -z "$hits" ] || fail "shell function named resolve (shadowed in some harnesses): $hits"
}

test_installed_copies_match_the_shared_reader() {
  # check-coverage.sh is copied into .claude/skills/ and cannot source the kit,
  # so it carries md_field itself. Change one, change both.
  local want have
  want=$(sed -n '/^md_field() {/,/^}/p' "$KIT_ROOT/shared/project/tools/project-md.sh")
  have=$(sed -n '/^md_field() {/,/^}/p' "$KIT_ROOT/skills/architecture-planning/check-coverage.sh")
  assert_contains "$want" "md_field() {"
  assert_eq "$want" "$have" "md_field differs from shared/project/tools/project-md.sh"
}

test_tests_count_cr_bytes_instead_of_grepping() {
  local hits
  hits=$(cd "$KIT_ROOT" && git ls-files -- 'tests/*.sh' | xargs grep -nE "grep [^|]*[$]'[^']*\\\\r" | grep -v 'structure.test.sh\|tests/lib.sh' || true)
  assert_eq "" "$hits" "use count_cr (tests/lib.sh): grep cannot see a CR on Git Bash"
}

test_no_gnu_only_text_tools_in_scripts() {
  # BSD sed (macOS) takes the word after a bare -i as the backup suffix and
  # does not know \s, \w or \b; BSD grep has no -P. Each one passes on Linux
  # and Git Bash and then fails, or silently does nothing, on a Mac.
  local f hits=""
  while IFS= read -r f; do
    case "$f" in tests/*) continue ;; esac
    hits+=$(awk -v f="$f" '
      /^[[:space:]]*#/ { next }
      /sed -i[[:space:]]/ || /grep -[a-zA-Z]*P/ || /sed [^|]*\\[swbSWB]/ { print f ":" FNR ": " $0 }
    ' "$KIT_ROOT/$f")
  done < <(git -C "$KIT_ROOT" ls-files -- '*.sh')
  assert_eq "" "$hits" "use sed -i.bak + rm, [[:space:]], grep -E"
}

test_tracked_shell_scripts_are_executable() {
  # The mode git records is what every clone gets. On Windows (core.fileMode=false)
  # a new script is added as 100644 no matter what, and CI then fails far from
  # the cause — exit 126 inside some unrelated test. Name the file here instead.
  command -v git >/dev/null 2>&1 && git -C "$KIT_ROOT" rev-parse --git-dir >/dev/null 2>&1 \
    || { skip_test "not a git checkout"; return; }
  local mode _obj _stage path
  while read -r mode _obj _stage path; do
    [ "$mode" = "100755" ] && continue
    fail "not executable in git: $path — run: git update-index --chmod=+x $path"
  done < <(git -C "$KIT_ROOT" ls-files -s -- '*.sh')
}

test_tlk_action_texts_have_no_field_separator() {
  # kit.sh splits each registry row on "|": one inside a label or description
  # cuts it short in the menu and in --help (it once ate half of `why`).
  local bad
  bad=$(grep -nE '^[[:space:]]*c?add [a-z-]+ .*"[^"]*\|[^"]*"' "$KIT_ROOT/kit.sh" || true)
  [ -z "$bad" ] || fail "kit.sh registry text contains '|': $bad"
}

test_work_folder_lists_agree() {
  # KIT_WORK_ROOTS (artefacts-dir.sh) is the list; the standalone copies, the
  # PIPELINE.md table and the dashboard must name the same folders.
  local want f got r
  want=$(sed -n 's/^KIT_WORK_ROOTS="\(.*\)"$/\1/p' "$KIT_ROOT/shared/lifecycle/tools/artefacts-dir.sh")
  [ -n "$want" ] || { fail "KIT_WORK_ROOTS not found"; return; }
  for f in record-metrics.sh estimate.sh; do
    got=$(sed -n 's/^WORK_ROOTS="\(.*\)"$/\1/p' "$KIT_ROOT/templates/autoresearch/tools/$f")
    assert_eq "$want" "$got" "WORK_ROOTS in $f"
  done
  got=$(awk '/^### Artefact folders/ { on = 1; next } on && /^###? / { exit }
             on && /^\| `/ { split($0, c, "`"); sub("/", "", c[2]); printf "%s%s", sep, c[2]; sep = " " }' \
        "$KIT_ROOT/templates/PIPELINE.md.template")
  assert_eq "$want" "$got" "PIPELINE.md → Artefact folders"
  for r in $want; do
    grep -E '^for d in ' "$KIT_ROOT/dashboard/tools/snapshot.sh" | grep -qw -- "$r" || fail "snapshot.sh does not collect $r/"
  done
}

test_loop_archives_closed_goals_and_lists_open_ones() {
  # The snippet a bare /loop runs, straight out of loop.md.
  local proj out; proj=$(make_tmp_project)
  mkdir -p "$proj/talaka/shared/project/tools"
  cp "$KIT_ROOT/shared/project/tools/archive-move.sh" "$proj/talaka/shared/project/tools/"
  local g="$proj/.tlk/goals" n
  for n in "done" paused running; do mkdir -p "$g/2026-01-01-$n"; echo "# Goal: $n" > "$g/2026-01-01-$n/goal.md"; done
  echo "Status: done" > "$g/2026-01-01-done/summary.md"
  printf 'Status: paused\nReason: budget spent\n' > "$g/2026-01-01-paused/summary.md"
  awk '/^for d in \.tlk\/goals/ { on = 1 } on && /^```/ { exit } on' "$KIT_ROOT/templates/loop.md.template" > "$proj/snippet.sh"
  out=$(cd "$proj" && bash snippet.sh 2>&1)
  assert_file_exists "$proj/.tlk/archive/goals/2026-01-01-done/summary.md" "a closed goal is archived"
  if [ -e "$g/2026-01-01-done" ]; then fail "a closed goal is still in goals/"; fi
  assert_contains "$out" "goals/2026-01-01-paused/" "a paused goal stays open"
  assert_contains "$out" "budget spent" "with its reason"
  assert_contains "$out" "goals/2026-01-01-running/" "a goal with no summary stays open"
  assert_not_contains "$out" "2026-01-01-done" "a closed goal is not offered"
}

test_every_worker_with_a_checklist_checks_its_input() {
  # Each "**→ Name" line in PIPELINE.md is a contract; its worker's prompt must
  # carry the step that checks it, with a grep that finds the line (#94).
  local pipe="$KIT_ROOT/templates/PIPELINE.md.template" name lower f n=0 line
  while IFS= read -r name; do
    lower=$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')
    f="$KIT_ROOT/agents/$lower.md"; [ -f "$f" ] || f="$KIT_ROOT/skills/$lower/SKILL.md"
    [ -f "$f" ] || { fail "checklist for '$name', but no such agent or skill"; continue; }
    n=$((n + 1))
    line=$(grep -F '**Check your input first.**' "$f" || true)
    [ -n "$line" ] || { fail "${f#"$KIT_ROOT"/} has no input check"; continue; }
    assert_contains "$line" "grep -E '^\*\*→ [^:]*$name'" "${f#"$KIT_ROOT"/} greps its own line"
  done < <(grep -oE '^\*\*→ [A-Za-z/ -]+' "$pipe" | sed 's/^\*\*→ //; s/ *$//' | tr '/' '\n' | sed 's/^ *//; s/ *$//' | sort -u)
  [ "$n" -ge 8 ] || fail "only $n checklists found — update this test with the format"
}

run_tests "$@"
