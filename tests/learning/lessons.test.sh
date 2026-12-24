#!/usr/bin/env bash
# lessons.sh (tlk lessons) and promote.sh --adopt: lessons carried between your
# own projects (#98). TALAKA_USER_DIR is the test's own (tests/lib.sh).
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

LESSONS="$KIT_ROOT/shared/learning/tools/lessons.sh"
PROMOTE="$KIT_ROOT/memory/tools/promote.sh"

_l() { local p="$1"; shift; ( cd "$p" && TALAKA_USER_DIR="$U" ARTEFACTS_DIR=.tlk bash "$LESSONS" "$@" ) 2>&1; }

# A project with empty curated memory; $U is this test's user folder.
_proj() {
  local p; p=$(make_tmp_project)
  mkdir -p "$p/.tlk/memory"
  for f in preferences system projects decisions; do printf '# %s\n' "$f" > "$p/.tlk/memory/$f.md"; done
  printf '%s' "$p"
}
_entry() {   # _entry FILE ID TYPE ENTITIES CONFIDENCE TEXT [SUPERSEDES]
  { printf -- '\n- id: %s\n  decided: 2026-10-01\n  entity_type: %s\n  entities: [%s]\n  confidence: %s\n' "$2" "$3" "$4" "$5"
    [ -z "${7:-}" ] || printf '  supersedes: %s\n' "$7"
    printf '  source: features/x\n  text: |\n    %s\n' "$6"; } >> "$1"
}
_from() {    # the project lessons come from
  local p; p=$(_proj)
  _entry "$p/.tlk/memory/system.md" mem_aaaa0001 library "react, vite" high "React 19 needs the new JSX transform."
  _entry "$p/.tlk/memory/preferences.md" mem_aaaa0002 pattern "" medium "Freeze the clock in date tests."
  _entry "$p/.tlk/memory/decisions.md" mem_aaaa0003 decision "auth" high "Sessions live in Redis."
  printf '%s' "$p"
}

test_only_what_you_name_is_shared_and_only_portable_types() {
  local a out rc=0; U=$(make_tmp_project)/u; a=$(_from)
  assert_contains "$(_l "$a")" "You have no lessons yet"
  out=$(_l "$a" candidates)
  assert_contains "$out" "mem_aaaa0001"
  assert_contains "$out" "mem_aaaa0002"
  assert_not_contains "$out" "mem_aaaa0003" "a decision stays in its project"
  assert_file_absent "$U/lessons.md" "looking shares nothing"
  out=$(_l "$a" share mem_aaaa0001 mem_aaaa0003) || rc=$?
  assert_eq "1" "$rc" "one of them could not go"
  assert_file_contains "$U/lessons.md" "React 19 needs"
  assert_file_contains "$U/lessons.md" "source: ${a##*/}" "with the project it came from"
  assert_file_not_contains "$U/lessons.md" "Redis"
  assert_not_contains "$(_l "$a" candidates)" "mem_aaaa0001" "shared already"
}

test_take_arrives_as_low_and_never_twice() {
  local a b out; U=$(make_tmp_project)/u; a=$(_from); b=$(_proj)
  _l "$a" share mem_aaaa0001 mem_aaaa0002 >/dev/null
  printf -- '- **Tech stack:** `TypeScript, React`\n' > "$b/.tlk/PROJECT.md"
  assert_contains "$(_l "$b")" "fits: react"
  out=$(_l "$b" take --stack)
  assert_contains "$out" "1 taken"
  assert_file_contains "$b/.tlk/memory/system.md" "- id: mem_aaaa0001"
  assert_file_contains "$b/.tlk/memory/system.md" "confidence: low"
  assert_file_contains "$b/.tlk/memory/system.md" "source: your lessons, from ${a##*/}"
  assert_file_not_contains "$b/.tlk/memory/preferences.md" "Freeze" "no match with the stack"
  assert_file_not_contains "$b/.tlk/MEMORY.md" "React 19" "the index lists no unproven fact"
  _l "$b" take --all >/dev/null
  assert_file_contains "$b/.tlk/memory/preferences.md" "Freeze the clock"
  assert_contains "$(_l "$b" take --all)" "Nothing new to take"
  assert_eq "1" "$(grep -c mem_aaaa0001 "$b/.tlk/memory/system.md")"
  assert_contains "$(_l "$b")" "0 not in this project"
}

test_unfilled_project_md_fits_nothing() {
  local a b; U=$(make_tmp_project)/u; a=$(_from); b=$(_proj)
  _l "$a" share mem_aaaa0001 >/dev/null
  cp "$KIT_ROOT/templates/PROJECT.md.template" "$b/.tlk/PROJECT.md"
  assert_contains "$(_l "$b" take --stack)" "Nothing new to take" "the template's e.g. React is no stack"
}

test_own_evidence_raises_a_taken_lesson() {
  local a b d; U=$(make_tmp_project)/u; a=$(_from); b=$(_proj)
  _l "$a" share mem_aaaa0001 mem_aaaa0002 >/dev/null
  _l "$b" take --all >/dev/null
  for d in 2026-11-01 2026-11-02; do _entry "$b/.tlk/memory/$d.md" pending pattern "" medium "Freeze the clock in date tests."; done
  _entry "$b/.tlk/memory/2026-11-03.md" pending library "" high "React 19 needs the new JSX transform."
  ( cd "$b" && ARTEFACTS_DIR=.tlk bash "$PROMOTE" --single-shot .tlk/memory/2026-11-03.md ) >/dev/null
  assert_file_contains "$b/.tlk/memory/system.md" "confidence: high" "logged as high here"
  ( cd "$b" && ARTEFACTS_DIR=.tlk bash "$PROMOTE" ) >/dev/null
  assert_file_contains "$b/.tlk/memory/preferences.md" "confidence: medium" "seen on two days here"
  assert_eq "1" "$(grep -c '^- id:' "$b/.tlk/memory/preferences.md")" "raised, not added again"
}

test_a_lesson_never_replaces_what_the_project_learned() {
  local a b c out; U=$(make_tmp_project)/u; a=$(_from); b=$(_proj); c=$(_proj)
  _entry "$b/.tlk/memory/system.md" mem_aaaa0001 library "react" high "React 19 needs the new JSX transform."
  _l "$a" share mem_aaaa0001 >/dev/null
  _l "$c" take --all >/dev/null
  _entry "$a/.tlk/memory/system.md" mem_bbbb0001 library "react" high "React 20 needs no JSX transform." mem_aaaa0001
  assert_contains "$(_l "$a" share mem_bbbb0001)" "replaces mem_aaaa0001"
  assert_file_not_contains "$U/lessons.md" "- id: mem_aaaa0001"
  out=$(_l "$b" take --all)
  assert_contains "$out" "both stay"
  assert_file_not_contains "$b/.tlk/memory/system.md" "superseded by"
  _l "$c" take --all >/dev/null
  assert_file_contains "$c/.tlk/memory/system.md" "[superseded by mem_bbbb0001]" "but a lesson replaces a lesson"
}

test_drop_and_bad_arguments() {
  local a rc=0; U=$(make_tmp_project)/u; a=$(_from)
  _l "$a" share mem_aaaa0001 mem_aaaa0002 >/dev/null
  assert_ok _l "$a" drop mem_aaaa0001
  assert_file_not_contains "$U/lessons.md" "React"
  assert_file_contains "$U/lessons.md" "Freeze"
  _l "$a" share >/dev/null || rc=$?;            assert_eq "2" "$rc" "share without ids"
  rc=0; _l "$a" take nonsense >/dev/null || rc=$?; assert_eq "2" "$rc" "not an id"
  rc=0; _l "$a" take mem_99999999 >/dev/null || rc=$?; assert_eq "1" "$rc" "not yours"
}

run_tests "$@"
