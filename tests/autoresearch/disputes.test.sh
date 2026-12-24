#!/usr/bin/env bash
# The second judge (#93): ratchet.sh accepts only when both judges agree, and a
# disagreement waits in autoresearch/disputes/ for disputes.sh.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

AGENT=.claude/agents/cmok.md

# _setup SECOND — a round whose proposal the first judge likes (1 on every
# output). The generator says which variant it ran, so SECOND can tell them apart:
# likes | dislikes | broken | same | none
_setup() {
  local p art v; p=$(make_tmp_project); art="$p/.tlk"
  install_kit_into "$p"
  mkdir -p "$art/autoresearch/eval-set" "$p/.claude/agents"
  printf 'λ = 0.3\n' > "$art/autoresearch/program.md"
  printf '#!/usr/bin/env bash\ncase "$(cat)" in *"NEW RULE"*) echo "output NEW" ;; *) echo "output OLD" ;; esac\n' > "$p/gen.sh"
  printf '#!/usr/bin/env bash\ncat >/dev/null\nprintf 1\n' > "$p/one.sh"
  printf '#!/usr/bin/env bash\necho x >> "%s/second.calls"\ncase "$(cat)" in *"output NEW"*) printf 0 ;; *) printf 1 ;; esac\n' "$p" > "$p/dislikes.sh"
  printf '#!/usr/bin/env bash\necho x >> "%s/second.calls"\ncat >/dev/null; printf 1\n' "$p" > "$p/likes.sh"
  printf '#!/usr/bin/env bash\ncat >/dev/null; echo "no key" >&2; exit 1\n' > "$p/broken.sh"
  {
    printf -- '- **Judge command:** `bash %s/one.sh`\n- **Judge samples:** `1`\n- **Generator command:** `bash %s/gen.sh`\n' "$p" "$p"
    case "$1" in
      none) ;;
      same) printf -- '- **Second judge command:** `bash %s/one.sh`\n' "$p" ;;
      *)    printf -- '- **Second judge command:** `bash %s/%s.sh`\n' "$p" "$1" ;;
    esac
  } > "$art/PROJECT.md"
  printf '# e1\n\n## Requirements\n\nMust do the thing.\n' > "$art/autoresearch/eval-set/e1.md"
  for v in baseline proposal; do mkdir -p "$art/autoresearch/variants/r1/$v/.claude/agents"; done
  echo "OLD RULE" | tee "$p/$AGENT" > "$art/autoresearch/variants/r1/baseline/$AGENT"
  echo "NEW RULE" > "$art/autoresearch/variants/r1/proposal/$AGENT"
  printf '%s' "$p"
}
_ratchet()  { ( cd "$1" && bash talaka/autoresearch/tools/ratchet.sh --round-id r1 --target "$AGENT" 2>&1 ); }
_disputes() { local p="$1"; shift; ( cd "$p" && bash talaka/autoresearch/step.sh disputes "$@" 2>&1 ); }

test_two_judges_that_agree_accept() {
  local p; p=$(_setup likes)
  assert_contains "$(_ratchet "$p")" "ACCEPT"
  assert_file_contains "$p/$AGENT" "NEW RULE"
  assert_file_contains "$p/.tlk/autoresearch/runs/ratchet.jsonl" '"second_proposal_composite":1.0000' "both judges' numbers are logged"
}

test_a_disagreement_keeps_the_baseline_and_waits() {
  local p rc=0 out; p=$(_setup dislikes)
  out=$(_ratchet "$p") || rc=$?
  assert_eq 0 "$rc" "a dispute is an outcome, not an error"
  assert_contains "$out" "DISPUTE"
  assert_file_contains "$p/$AGENT" "OLD RULE" "the baseline stays live"
  assert_file_contains "$p/.tlk/autoresearch/runs/rejected.jsonl" 'disputed: the two judges disagree'
  assert_file_absent "$p/.tlk/autoresearch/runs/ratchet.jsonl" "nothing was accepted"
  out=$(_disputes "$p")
  assert_contains "$out" "r1  $AGENT" "listed"
  out=$(_disputes "$p" show r1)
  assert_contains "$out" "| e1 | 1 / 1 | 1 / 0 | disagree |" "who said what"
  assert_contains "$out" "+NEW RULE" "and the change"
}

test_accepting_a_dispute_applies_it() {
  local p; p=$(_setup dislikes); _ratchet "$p" >/dev/null
  assert_contains "$(_disputes "$p" accept r1)" "Accepted"
  assert_file_contains "$p/$AGENT" "NEW RULE"
  assert_file_contains "$p/.tlk/autoresearch/runs/ratchet.jsonl" '"proposal_composite":1.0000,"rationale":"disputed, accepted by the user"'
  assert_file_contains "$p/.tlk/.talaka.files" "$AGENT" "teardown still knows the file"
  assert_contains "$(_disputes "$p")" "No open disputes"
  assert_file_contains "$p/.tlk/autoresearch/disputes/settled/r1.md" "accepted by the user"
}

test_accept_refuses_a_file_that_moved_on() {
  local p rc=0; p=$(_setup dislikes); _ratchet "$p" >/dev/null
  echo "MY EDIT" >> "$p/$AGENT"
  _disputes "$p" accept r1 >/dev/null || rc=$?
  assert_eq 3 "$rc"
  assert_file_contains "$p/$AGENT" "MY EDIT" "the edit is untouched"
  _disputes "$p" reject r1 >/dev/null
  assert_file_contains "$p/$AGENT" "MY EDIT"
  assert_file_contains "$p/.tlk/autoresearch/disputes/settled/r1.md" "rejected by the user"
  rc=0; _disputes "$p" show ../../../PROJECT >/dev/null || rc=$?
  assert_eq 2 "$rc" "a round id is not a path"
}

test_a_broken_second_judge_aborts() {
  local p rc=0 out; p=$(_setup broken)
  out=$(_ratchet "$p") || rc=$?
  assert_eq 3 "$rc"
  assert_contains "$out" "--self-test --second" "says how to check that judge"
  assert_file_contains "$p/$AGENT" "OLD RULE"
}

test_no_second_opinion_where_it_buys_nothing() {
  local p; p=$(_setup same)
  assert_contains "$(_ratchet "$p")" "not a second opinion" "the same command twice"
  p=$(_setup dislikes)
  # The first judge now rejects the proposal itself.
  sed -i.bak "s#$p/one.sh#$p/no-new.sh#" "$p/.tlk/PROJECT.md"
  printf '#!/usr/bin/env bash\ncase "$(cat)" in *"output NEW"*) printf 0 ;; *) printf 1 ;; esac\n' > "$p/no-new.sh"
  assert_contains "$(_ratchet "$p")" "REJECT"
  assert_file_absent "$p/second.calls" "a rejection is not paid for twice"
}

run_tests "$@"
