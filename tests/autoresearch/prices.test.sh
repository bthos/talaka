#!/usr/bin/env bash
# prices.sh edits the user's own price table, prices.json (#118). The kit's
# table stays the kit's; prices.json wins over it and is never written by the
# kit itself.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib.sh"

TOOL="$KIT_ROOT/templates/autoresearch/tools/prices.sh"

_need_jq() {
  command -v jq >/dev/null 2>&1 && return 0
  skip_test "jq absent — prices.sh needs it"
  return 1
}
_p() { ( cd "$1" && shift && bash "$TOOL" "$@" ); }

test_set_writes_only_the_users_table() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  _p "$proj" set gpt-9 --input 1.25 --output 10 --cache-read 0.125 >/dev/null || fail "set failed"
  local u="$proj/.tlk/autoresearch/prices.json"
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
}

test_alias_and_which() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  _p "$proj" alias my-gw/sonnet claude-sonnet-5-5 >/dev/null
  assert_contains "$(_p "$proj" which my-gw/sonnet)" "from first-party" "an alias reaches the kit's price"
  _p "$proj" set claude-sonnet-5-5 --input 1 --output 2 >/dev/null
  assert_contains "$(_p "$proj" which my-gw/sonnet)" "from user" "the user's price wins"
  assert_contains "$(_p "$proj" which nobody-prices-me)" "no price"
  _p "$proj" unalias my-gw/sonnet >/dev/null
  assert_eq "null" "$(jq '.aliases["my-gw/sonnet"]' "$proj/.tlk/autoresearch/prices.json")"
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
  assert_contains "$(_p "$proj" missing)" "prices.sh set llama-local --input N --output N" "each one comes with the command that prices it"

  # used: every model, priced or not, unpriced first, with today's price and its table.
  out=$(_p "$proj" used --json)
  assert_eq "llama-local,gpt-9,claude-opus-5" "$(jq -r 'map(.model) | join(",")' <<<"$out")" "unpriced first, then most tokens"
  assert_eq "user 1" "$(jq -r '.[] | select(.model == "gpt-9") | "\(.from) \(.price.input)"' <<<"$out")" "your price, and where it came from"
  assert_eq "null" "$(jq -r '.[] | select(.model == "llama-local") | .price' <<<"$out")"
  assert_contains "$(_p "$proj" used)" "x/llama-local"
  assert_contains "$(_p "$proj" used)" "NO PRICE"
}

test_a_broken_table_is_not_overwritten() {
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  mkdir -p "$proj/.tlk/autoresearch"
  printf 'not json' > "$proj/.tlk/autoresearch/prices.json"
  assert_fail _p "$proj" set gpt-9 --input 1 --output 1
  assert_eq "not json" "$(cat "$proj/.tlk/autoresearch/prices.json")" "left for the user to fix"
}

test_missing_all_is_used() {
  # `tlk prices --all` runs prices.sh missing --all.
  _need_jq || return
  local proj; proj=$(make_tmp_project)
  mkdir -p "$proj/.tlk/autoresearch/runs"
  echo '{"source":"measured","models":[{"provider":"anthropic","model":"claude-opus-5","tokens":9,"price_source":"first-party"}]}' \
    > "$proj/.tlk/autoresearch/runs/cost.jsonl"
  assert_eq "$(_p "$proj" used --json)" "$(_p "$proj" missing --all --json)"
  local rc=0; _p "$proj" missing --bogus >/dev/null 2>&1 || rc=$?
  assert_eq "2" "$rc" "an unknown arg is a usage error"
}

run_tests "$@"
