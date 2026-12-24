#!/usr/bin/env bash
# price.sh edits your own price tables (#118, #121): the one for every project
# (~/.config/talaka/prices.json, the default) and this project's
# (.tlk/autoresearch/prices.json, --project). The project's wins, then yours,
# then the kit's table, which stays the kit's. The kit never writes yours.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

TOOL="$KIT_ROOT/templates/autoresearch/tools/price.sh"

_need_jq() {
  command -v jq >/dev/null 2>&1 && return 0
  skip_test "jq absent — price.sh needs it"
  return 1
}
# Each project gets its own "every project" table, so tests never share one.
_p() { ( cd "$1" && shift && TALAKA_USER_DIR="$PWD/.user-layer" bash "$TOOL" "$@" ); }

test_set_writes_your_table_for_every_project() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  _p "$proj" set gpt-9 --input 1.25 --output 10 --cache-read 0.125 >/dev/null || fail "set failed"
  local u="$proj/.user-layer/prices.json"
  assert_file_absent "$proj/.tlk/autoresearch/prices.json" "not this project's table"
  assert_eq "1.25" "$(jq '.models["gpt-9"].input' "$u")"
  assert_eq "0.125" "$(jq '.models["gpt-9"].cache_read' "$u")" "--cache-read → cache_read"
  _p "$proj" set claude-opus-5 --input 4 --output 20 --provider 'elitea-*' >/dev/null
  assert_eq "4" "$(jq '.providers["elitea-*"].models["claude-opus-5"].input' "$u")" "a provider glob"
  assert_eq "1.25" "$(jq '.models["gpt-9"].input' "$u")" "an earlier entry kept"
  assert_file_absent "$proj/.tlk/autoresearch/tools/pricing.json" "the kit's table is not created"
}

test_set_refuses_half_a_price() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  assert_fail _p "$proj" set gpt-9 --input 1
  assert_fail _p "$proj" set gpt-9 --input abc --output 1
  assert_file_absent "$proj/.tlk/autoresearch/prices.json" "nothing written on a refusal"
  assert_file_absent "$proj/.user-layer/prices.json" "nothing written on a refusal"
}

test_alias_and_which() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  _p "$proj" alias my-gw/sonnet claude-sonnet-5-5 >/dev/null
  assert_contains "$(_p "$proj" which my-gw/sonnet)" "from the kit (list price)" "an alias reaches the kit's price"
  _p "$proj" set claude-sonnet-5-5 --input 1 --output 2 >/dev/null
  assert_contains "$(_p "$proj" which my-gw/sonnet)" "from your table for every project" "your price wins"
  assert_contains "$(_p "$proj" which nobody-prices-me)" "no price"
  _p "$proj" unalias my-gw/sonnet >/dev/null
  assert_eq "null" "$(jq '.aliases["my-gw/sonnet"]' "$proj/.user-layer/prices.json")"
}

test_missing_names_every_model_priced_at_the_default_rate() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  mkdir -p "$proj/.tlk/autoresearch/runs"
  {
    echo '{"source":"measured","models":[{"provider":"anthropic","model":"gpt-9","tokens":500,"price_source":"default"},{"provider":"anthropic","model":"claude-opus-5","tokens":9,"price_source":"first-party"}]}'
    echo '{"source":"measured","models":[{"provider":"anthropic","model":"gpt-9","tokens":100,"price_source":"default"},{"provider":"x","model":"llama-local","tokens":700,"price_source":"harness"}]}'
    echo '{"source":"estimated","models":null}'
  } > "$proj/.tlk/autoresearch/runs/cost.jsonl"
  local out; out=$(_p "$proj" missing --json)
  assert_eq "llama-local,gpt-9" "$(jq -r 'map(.model) | join(",")' <<<"$out")" "unpriced models, most tokens first"
  assert_eq "600" "$(jq -r '.[] | select(.model == "gpt-9") | .tokens' <<<"$out")" "token totals across rows"
  _p "$proj" set gpt-9 --input 1 --output 1 >/dev/null
  assert_eq "llama-local" "$(_p "$proj" missing --json | jq -r 'map(.model) | join(",")')" "priced now, so gone from the list"
  assert_contains "$(_p "$proj" missing)" "llama-local"
  assert_contains "$(_p "$proj" missing)" "price.sh set llama-local --input N --output N" "each one comes with the command that prices it"

  # used: every model, priced or not, unpriced first, with today's price and its table.
  out=$(_p "$proj" used --json)
  assert_eq "llama-local,gpt-9,claude-opus-5" "$(jq -r 'map(.model) | join(",")' <<<"$out")" "unpriced first, then most tokens"
  assert_eq "global 1" "$(jq -r '.[] | select(.model == "gpt-9") | "\(.from) \(.price.input)"' <<<"$out")" "your price, and where it came from"
  assert_eq "null" "$(jq -r '.[] | select(.model == "llama-local") | .price' <<<"$out")"
  assert_contains "$(_p "$proj" used)" "x/llama-local"
  assert_contains "$(_p "$proj" used)" "NO PRICE"
}

test_a_broken_table_is_not_overwritten() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  mkdir -p "$proj/.tlk/autoresearch"
  printf 'not json' > "$proj/.tlk/autoresearch/prices.json"
  assert_fail _p "$proj" set gpt-9 --input 1 --output 1 --project
  assert_eq "not json" "$(cat "$proj/.tlk/autoresearch/prices.json")" "left for the user to fix"
}

test_missing_all_is_used() {
  # `tlk price --all` runs price.sh missing --all.
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  mkdir -p "$proj/.tlk/autoresearch/runs"
  echo '{"source":"measured","models":[{"provider":"anthropic","model":"claude-opus-5","tokens":9,"price_source":"first-party"}]}' \
    > "$proj/.tlk/autoresearch/runs/cost.jsonl"
  assert_eq "$(_p "$proj" used --json)" "$(_p "$proj" missing --all --json)"
  local rc=0; _p "$proj" missing --bogus >/dev/null 2>&1 || rc=$?
  assert_eq "2" "$rc" "an unknown arg is a usage error"
}

test_the_project_overrides_your_table_model_by_model() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  _p "$proj" set gpt-9 --input 1 --output 2 >/dev/null
  _p "$proj" set gpt-mini --input 0.1 --output 0.2 >/dev/null
  _p "$proj" set gpt-9 --input 0.5 --output 1 --project >/dev/null
  assert_eq "0.5" "$(jq '.models["gpt-9"].input' "$proj/.tlk/autoresearch/prices.json")" "--project writes this project's table"
  assert_contains "$(_p "$proj" which gpt-9)" "from this project" "the project's rate wins"
  assert_contains "$(_p "$proj" which gpt-mini)" "from your table for every project" "the rest still comes from yours"
  _p "$proj" unset gpt-9 --project >/dev/null
  assert_contains "$(_p "$proj" which gpt-9)" '"input":1' "back to yours once the override is gone"
}

test_promote_moves_entries_and_never_overwrites() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  _p "$proj" set gpt-9 --input 1 --output 2 --project >/dev/null
  _p "$proj" set gpt-same --input 3 --output 4 --project >/dev/null
  _p "$proj" set gpt-same --input 3 --output 4 >/dev/null
  _p "$proj" set gpt-clash --input 5 --output 6 --project >/dev/null
  _p "$proj" set gpt-clash --input 7 --output 8 >/dev/null
  _p "$proj" alias my-gw/nine gpt-9 --project >/dev/null
  local out rc=0; out=$(_p "$proj" promote 2>&1) || rc=$?
  assert_eq "1" "$rc" "a clash is reported as one"
  assert_contains "$out" "gpt-clash — your table for every project prices it differently; kept here"
  local g="$proj/.user-layer/prices.json" u="$proj/.tlk/autoresearch/prices.json"
  assert_eq "1 7 gpt-9" "$(jq -r '"\(.models["gpt-9"].input) \(.models["gpt-clash"].input) \(.aliases["my-gw/nine"])"' "$g")" \
    "moved, the clash untouched in yours, the alias moved too"
  assert_eq "gpt-clash" "$(jq -r '.models | keys | join(",")' "$u")" "only the clash stays in the project"
  assert_eq "null" "$(jq '.aliases' "$u")" "an emptied section is removed"
}

test_promote_named_models_only() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  _p "$proj" set gpt-9 --input 1 --output 2 --project >/dev/null
  _p "$proj" set gpt-mini --input 1 --output 2 --project >/dev/null
  _p "$proj" promote gpt-mini >/dev/null || fail "promote failed"
  assert_eq "gpt-9" "$(jq -r '.models | keys | join(",")' "$proj/.tlk/autoresearch/prices.json")"
  assert_eq "gpt-mini" "$(jq -r '.models | keys | join(",")' "$proj/.user-layer/prices.json")"
}

test_fetch_check_reads_the_age_without_gnu_date() {
  # macOS date has no -d: every table looked 20000 days old and --check failed.
  command -v jq >/dev/null 2>&1 || skip_test "jq not available"
  local dir out rc=0; dir=$(make_tmp_project); mkdir -p "$dir/bin"
  printf '#!/bin/sh\nfor a; do [ "$a" = -d ] && exit 1; done\nPATH=%s exec date "$@"\n' "'$PATH'" > "$dir/bin/date"
  chmod +x "$dir/bin/date"
  jq --arg now "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '._fetched = $now' \
    "$KIT_ROOT/templates/autoresearch/tools/pricing.json" > "$dir/pricing.json"
  out=$(PATH="$dir/bin:$PATH" bash "$KIT_ROOT/templates/autoresearch/tools/fetch-pricing.sh" --check --out "$dir/pricing.json" 2>&1) || rc=$?
  assert_eq 0 "$rc" "a table fetched now is fresh"
  assert_contains "$out" "is 0d old — fresh"
}

run_tests "$@"
