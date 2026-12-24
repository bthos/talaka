#!/usr/bin/env bash
# spec-candidates.sh (#95): the specs a new one may contradict.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

TOOL="$KIT_ROOT/shared/project/tools/spec-candidates.sh"

# _spec PROJ FOLDER CRITERION… — a spec in the skeleton new-feature.sh writes.
_spec() {
  local d="$1/.tlk/$2"; shift 2; mkdir -p "$d"
  { printf '# %s — Spec\n\n## Summary\n\n[One paragraph: what and why]\n\n## Acceptance Criteria\n\n' "${d##*/}"
    printf -- '- [ ] %s\n' "$@"
    printf '\n## Open Questions\n\n- [ ] Question 1\n\n## Documentation Implications\n\n- [What should appear in docs]\n'; } > "$d/spec.md"
}
_run() { local p="$1"; shift; ( cd "$p" && ARTEFACTS_DIR=.tlk bash "$TOOL" "$@" ) 2>&1; }

test_same_entity_is_found_open_and_archived() {
  local p out; p=$(make_tmp_project)
  _spec "$p" features/2026-12-20-invoice-export 'AC1: An invoice older than 30 days cannot be edited; see `invoice.status`.'
  _spec "$p" features/2026-12-10-billing 'AC1: Invoices stay editable for 90 days, tracked in `invoice.status`.'
  _spec "$p" archive/features/2026-11-01-refunds 'AC1: A refund reopens the invoice for editing within 30 days.' 'AC2: `invoice.status` becomes draft.'
  _spec "$p" features/2026-12-11-theme 'AC1: Dark mode follows the system colour scheme.'
  out=$(_run "$p" invoice-export)
  assert_contains "$out" ".tlk/features/2026-12-10-billing/spec.md (open) — shares: invoice.status" "open spec"
  assert_contains "$out" ".tlk/archive/features/2026-11-01-refunds/spec.md (archived)" "archived spec"
  assert_not_contains "$out" "theme" "an unrelated spec is not a candidate"
  assert_not_contains "$out" "invoice-export/spec.md" "a spec is not its own candidate"
}

test_the_skeleton_alone_is_no_overlap() {
  local p out rc=0; p=$(make_tmp_project)
  _spec "$p" features/2026-12-20-one 'AC1'
  _spec "$p" features/2026-12-21-two 'AC1'
  out=$(_run "$p" .tlk/features/2026-12-20-one) || rc=$?
  assert_eq "0" "$rc" "exit"
  assert_eq "" "$out" "two empty specs share nothing"
}

test_last_limits_the_archive_newest_first() {
  local p out; p=$(make_tmp_project)
  _spec "$p" features/2026-12-20-new 'AC1: `session.ttl` is one hour.'
  _spec "$p" archive/features/2026-10-01-old 'AC1: `session.ttl` is one day.'
  _spec "$p" archive/features/2026-11-01-newer 'AC1: `session.ttl` is one week.'
  out=$(_run "$p" new --last 1 --tsv)
  assert_eq $'.tlk/archive/features/2026-11-01-newer/spec.md\tarchived\t3\tsession.ttl' "$out" "only the newest archived spec"
}

test_crlf_and_cyrillic_specs_compare() {
  local p out; p=$(make_tmp_project)
  _spec "$p" features/2026-12-20-a 'AC1: корзина хранит товары семь дней'
  _spec "$p" features/2026-12-21-b 'AC1: корзина хранит товары тридцать дней'
  local f="$p/.tlk/features/2026-12-21-b/spec.md"
  awk '{ printf "%s\r\n", $0 }' "$f" > "$f.crlf" && mv "$f.crlf" "$f"
  out=$(_run "$p" 2026-12-20-a)
  assert_contains "$out" "2026-12-21-b/spec.md (open)" "found across line endings and alphabets"
}

test_a_missing_spec_is_a_usage_error() {
  local p rc=0; p=$(make_tmp_project)
  _run "$p" nothing >/dev/null || rc=$?
  assert_eq "2" "$rc" "exit 2"
}

test_a_utf8_locale_works() {
  # gawk there refuses byte ranges; most terminals and CI run in one.
  local p out; p=$(make_tmp_project)
  _spec "$p" features/2026-12-20-a 'AC1: `session.ttl` is one hour.'
  _spec "$p" features/2026-12-21-b 'AC1: `session.ttl` is one day.'
  out=$( export LC_ALL=C.UTF-8; _run "$p" 2026-12-20-a 2>/dev/null )
  assert_contains "$out" "2026-12-21-b/spec.md (open) — shares: session.ttl"
}

run_tests "$@"
