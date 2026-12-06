#!/usr/bin/env bash
# replay.sh — the coordinator's conformance report (#90): a handoff-log replayed
# against the Routing Table it was supposed to follow, with no model calls.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

RP="$KIT_ROOT/shared/project/tools/replay.sh"
TPL="$KIT_ROOT/templates/PIPELINE.md.template"
_rp() { local art="$1"; shift; ( cd "${art%/.tlk}" && ARTEFACTS_DIR="$art" bash "$RP" "$@" ); }
_log() {  # _log ART DIR — reads the log body from stdin
  mkdir -p "$1/$2"; cat > "$1/$2/handoff-log.md"
}
# _verdicts ART FEATURE — the verdict column, one per step, space-separated.
_verdicts() { _rp "$1" "$2" --tsv | cut -f5 | tr '\n' ' ' | sed 's/ $//'; }

test_a_feature_that_follows_the_table() {
  local art; art="$(make_tmp_project)/.tlk"
  _log "$art" features/2026-11-01-billing <<'LOG'
## 2026-11-01 09:00 requirements-eliciting [spec] progress
Result: started — spec
## 2026-11-01 09:30 requirements-eliciting → Coordinator [spec] done
Recommend: /ux-designing
## 2026-11-01 09:40 Mokash [docs] progress
Result: started
## 2026-11-01 10:00 ux-designing → Coordinator [UX] done
Recommend: /mockups-creating
## 2026-11-01 10:10 Mokash → Coordinator [docs] done
Recommend: END
## 2026-11-01 11:00 mockups-creating → Coordinator [mockups] done
Recommend: STOP — user UAT required
## 2026-11-01 12:00 [User] → Coordinator [UAT] pass
Recommend: /architecture-planning
## 2026-11-01 13:00 architecture-planning → Coordinator [arch + tests] done
Recommend: @bagnik
## 2026-11-01 14:00 [Bagnik] → Coordinator [test gate] [done]
Result: PASS — 12 tests red, as expected
Recommend: @cmok
## 2026-11-01 15:00 Cmok → Coordinator [build] done
Recommend: @bagnik
## 2026-11-01 16:00 Bagnik → Coordinator [code QA] pass
Recommend: @zlydni
## 2026-11-01 17:00 Zlydni → Coordinator [commit] done
Recommend: END
LOG
  assert_eq "ok ok stop ok ok ok ok ok ok" "$(_verdicts "$art" 2026-11-01-billing)" \
    "Mokash's parallel entries are not steps; a PASS in Result: makes a done header a pass"
  local out; out=$(_rp "$art" 2026-11-01-billing)
  assert_contains "$out" "Conformance: 9 steps · 8 ok · 1 stop"
  assert_contains "$out" "zlydni [commit] done → (end of log)"
}

test_deviations_are_told_apart() {
  local art; art="$(make_tmp_project)/.tlk"
  _log "$art" features/2026-11-02-export <<'LOG'
## 2026-11-02 09:00 Bagnik → Coordinator [code QA] fail
Result: FAIL — 2 tests
Recommend: @cmok
## 2026-11-02 09:30 [Coordinator] STOP — same check failed twice; authorise @yaga?
## 2026-11-02 10:00 Yaga → Coordinator [investigation] done
Recommend: @cmok
## 2026-11-02 11:00 Cmok → Coordinator [build] done
Recommend: @zlydni
## 2026-11-02 12:00 Zlydni → Coordinator [commit] done
Recommend: END
LOG
  assert_eq "explained ok recommended ok" "$(_verdicts "$art" 2026-11-02-export)" \
    "a coordinator note explains; a followed Recommend: is named; the rest conform"
  assert_contains "$(_rp "$art" 2026-11-02-export)" "table: bagnik or mokash"

  _log "$art" features/2026-11-03-search <<'LOG'
## 2026-11-03 09:00 Bagnik → Coordinator [test gate] fail
Recommend: /architecture-planning
## 2026-11-03 09:30 Cmok → Coordinator [build] done
Recommend: @bagnik
LOG
  assert_eq "deviation open" "$(_verdicts "$art" 2026-11-03-search)" \
    "nothing in the log says why; and a log that ends while a step is due is open"
}

test_a_stop_the_coordinator_ran_through() {
  local art; art="$(make_tmp_project)/.tlk"
  _log "$art" features/2026-11-04-login <<'LOG'
## 2026-11-04 09:00 mockups-creating → Coordinator [mockups] done
Recommend: STOP — user UAT required
## 2026-11-04 10:00 architecture-planning → Coordinator [arch + tests] done
Recommend: @bagnik
LOG
  assert_eq "no-stop open" "$(_verdicts "$art" 2026-11-04-login)"
  assert_contains "$(_rp "$art" 2026-11-04-login)" "architecture-planning ran without a stop"
}

test_blocked_and_continue_rows_are_judgement() {
  local art; art="$(make_tmp_project)/.tlk"
  _log "$art" features/2026-11-05-sync <<'LOG'
## 2026-11-05 09:00 Cmok → Coordinator [build] blocked
Recommend: STOP — needs an API key
Blockers: no key for the sandbox
## 2026-11-05 10:00 Cmok → Coordinator [build] done
Recommend: @bagnik
## 2026-11-05 11:00 e2e-testing → Coordinator [e2e] pass
Recommend: @bagnik
## 2026-11-05 12:00 Yaga → Coordinator [investigation] done
LOG
  assert_eq "judgement deviation judgement open" "$(_verdicts "$art" 2026-11-05-sync)" \
    "blocked and \"continue where the pipeline was\" are the coordinator's call; e2e after a build is not in the table"
}

test_unknown_rows_and_archived_features() {
  local art; art="$(make_tmp_project)/.tlk"
  _log "$art" archive/features/2026-10-01-old <<'LOG'
## 2026-10-01 09:00 Someone-new → Coordinator [thing] done
Recommend: @cmok
## 2026-10-01 10:00 Cmok → Coordinator [build] done
LOG
  assert_eq "unknown open" "$(_verdicts "$art" 2026-10-01-old)" "found in the archive by slug"
  assert_eq "2026-10-01-old  2 steps · 1 open · 1 unknown" "$(_rp "$art" --all)"
  assert_eq "2026-10-01-old" "$(_rp "$art" --all --tsv | cut -f1 | sort -u)"
}

test_reads_the_projects_own_table() {
  local art; art="$(make_tmp_project)/.tlk"
  mkdir -p "$art"
  cat > "$art/PIPELINE.md" <<'MD'
### Routing Table
| Last worker | Context | Status | Coordinator invokes next | User stop? |
|---|---|---|---|---|
| Cmok | build | done | `@zlydni` straight to commit | — |
### Next
MD
  _log "$art" features/2026-11-06-x <<'LOG'
## 2026-11-06 09:00 Cmok → Coordinator [build] done
## 2026-11-06 10:00 Zlydni → Coordinator [commit] done
LOG
  assert_eq "ok unknown" "$(_verdicts "$art" 2026-11-06-x)" "the project's table, not the kit's"
}

test_usage_errors() {
  local art; art="$(make_tmp_project)/.tlk"
  local rc=0; _rp "$art" >/dev/null 2>&1 || rc=$?
  assert_eq "2" "$rc" "no feature named"
  rc=0; _rp "$art" no-such-feature >/dev/null 2>&1 || rc=$?
  assert_eq "2" "$rc" "an unknown feature"
}

# --- the formats this parser shares with the dashboard and feature-status.sh ---

test_every_routing_table_row_is_understood() {
  # A row the parser cannot read would make replay call conforming steps
  # unknown. Each row that has a last worker must yield a route or a flag.
  local rows n_tbl n_parsed
  rows=$(bash "$RP" --rows --table "$TPL")
  n_tbl=$(awk '/^### Routing Table/{on=1;next} on&&/^##/{on=0} on&&/^\| /&&!/Last worker/&&!/^\| \*\(/' "$TPL" | grep -vc '^|[-| ]*$')
  n_parsed=$(awk -F'\t' '{print $1 FS $2 FS $3}' <<<"$rows" | sort -u | wc -l | tr -d ' ')
  [ "$n_parsed" -ge "$n_tbl" ] || fail "routing table has $n_tbl rows with a last worker; replay understood $n_parsed"
  local bad; bad=$(awk -F'\t' '$4 == "" && $5 == ""' <<<"$rows")
  assert_eq "" "$bad" "every row names a next step or a flag (stop, recommend, judgement, nothing)"
  assert_contains "$rows" $'bagnik\tcode qa\tfail\tcmok'
  assert_contains "$rows" $'mockups-creating\tmockups\tdone\t\tstop'
  assert_contains "$rows" $'user\tuat\tpass\tarchitecture-planning,assumptions-challenging'
}

test_every_documented_return_header_parses() {
  # Pins the header format: every return-entry example the kit's prompts teach
  # must give replay a worker, a context and a status.
  local tmp; tmp=$(make_tmp_project)
  grep -rhoE '^[[:space:]]*## YYYY-MM-DD HH:MM [^→]+→ Coordinator .*' \
    "$KIT_ROOT/skills" "$KIT_ROOT/agents" "$TPL" | sed 's/^[[:space:]]*//' | sort -u > "$tmp/log.md"
  [ -s "$tmp/log.md" ] || fail "no return-header examples found"
  local bad
  bad=$(bash "$RP" --entries "$tmp/log.md" | awk -F'\t' '$1 == "return" && ($3 == "" || $4 == "" || $5 == "")')
  assert_eq "" "$bad" "return headers replay cannot read (worker, context, status)"
}

test_a_named_feature_wins_over_all() {
  # `tlk replay <slug>` runs replay.sh --all <slug>: the slug is what was asked for.
  local art; art="$(make_tmp_project)/.tlk"
  _log "$art" features/2026-11-01-billing <<'LOG'
## 2026-11-01 09:30 requirements-eliciting → Coordinator [spec] done
Recommend: /ux-designing
LOG
  assert_eq "$(_rp "$art" 2026-11-01-billing --tsv)" "$(_rp "$art" --all 2026-11-01-billing --tsv)" "same report as without --all"
}

run_tests "$@"
