#!/usr/bin/env bash
# prices.sh — your own price table, <artefacts>/autoresearch/prices.json (#118).
#
# Two tables price a turn:
#   tools/pricing.json  the kit's: Anthropic's list prices. update.sh and
#                       fetch-pricing.sh refresh it; do not edit it by hand.
#   prices.json         yours: any model the kit does not price (GPT, Gemini, a
#                       local model under omp), your negotiated rates, provider
#                       globs (`elitea-*`), aliases. The kit never writes it —
#                       only this script does, when you run it.
#
# Lookup per (provider, model), first hit wins (prices.jq):
#   your provider + model → your model → kit provider → kit model
#   → the harness's own cost figure (when > 0) → the default rate, with a warning
# Every cost row's `price_source` names which one priced it.
#
# Usage:
#   prices.sh set <model> --input N --output N [--cache-read N]
#                 [--cache-write-5m N] [--cache-write-1h N] [--provider P]
#       USD per million tokens. A cache kind you leave out is derived from the
#       input price by the published multipliers. --provider takes a name or a
#       glob (`elitea-*`) and prices the model only when that provider serves it.
#   prices.sh alias <id> <model>
#       Price the raw model id <id> (a gateway's name for a model, say
#       `my-gw/sonnet`) as <model>.
#   prices.sh unset <model> [--provider P]   |   prices.sh unalias <id>
#   prices.sh missing [--json]
#       Models in runs/cost.jsonl that no table prices today, with their token
#       totals and the command that prices each — the list to fill in first.
#       Exit 0 either way.
#   prices.sh used [--json]   (also: prices.sh missing --all)
#       Every model in runs/cost.jsonl, priced or not: tokens, the price it
#       gets today and from which table. Unpriced ones first.
#   prices.sh which <model> [--provider P]
#       Which price a model gets now, and from where.
#   prices.sh show
#       Print your table.
#
# Needs jq. Writes only prices.json, and only through a temp file.
set -euo pipefail

SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
ARTEFACTS="${ARTEFACTS_DIR:-$(pwd)/.tlk}"
USER_FILE="$ARTEFACTS/autoresearch/prices.json"
KIT_FILE="$ARTEFACTS/autoresearch/tools/pricing.json"
[ -f "$KIT_FILE" ] || KIT_FILE="$SELF_DIR/pricing.json"
COST_LOG="$ARTEFACTS/autoresearch/runs/cost.jsonl"
PRICES_JQ="$SELF_DIR/prices.jq"

die() { echo "prices: $*" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || { echo "prices: jq required" >&2; exit 3; }
[ -f "$PRICES_JQ" ] || { echo "prices: prices.jq missing next to this script — re-run update.sh" >&2; exit 3; }

TMP_FILES=()
cleanup() { [ ${#TMP_FILES[@]} -eq 0 ] || rm -f "${TMP_FILES[@]}"; return 0; }
trap cleanup EXIT
NULL_JSON=$(mktemp); TMP_FILES+=( "$NULL_JSON" ); printf 'null\n' > "$NULL_JSON"

user_or_null() {
  if [ -f "$USER_FILE" ]; then
    jq empty "$USER_FILE" >/dev/null 2>&1 || { echo "prices: $USER_FILE is not valid JSON — fix it first" >&2; exit 4; }
    printf '%s' "$USER_FILE"
  else printf '%s' "$NULL_JSON"; fi
}
kit_or_null() { if [ -f "$KIT_FILE" ]; then printf '%s' "$KIT_FILE"; else printf '%s' "$NULL_JSON"; fi; }

# write_user <jq filter> [jq args…] — apply to the user table (or a new one).
write_user() {
  local filter="$1"; shift
  local src tmp
  src=$(user_or_null)
  mkdir -p "$(dirname "$USER_FILE")"
  tmp="$USER_FILE.tmp.$$"; TMP_FILES+=( "$tmp" )
  jq "$@" '(. // {"_what": "Your own token prices, USD per million tokens. The kit never writes this file; prices.sh does when you run it. Wins over tools/pricing.json."})
           | '"$filter" "$src" > "$tmp"
  mv "$tmp" "$USER_FILE"
}

is_num() { case "$1" in ''|*[!0-9.]*|*.*.*|.) return 1 ;; esac; }

cmd="${1:-}"; [ $# -gt 0 ] && shift
case "$cmd" in
  set)
    model="${1:-}"; [ -n "$model" ] && [ "${model#-}" = "$model" ] || die "set: name a model"; shift
    provider="" price='{}'
    while [ $# -gt 0 ]; do
      case "$1" in
        --provider) provider="${2:-}"; [ -n "$provider" ] || die "--provider needs a name"; shift 2 ;;
        --input|--output|--cache-read|--cache-write-5m|--cache-write-1h)
          k="${1#--}"; k="${k//-/_}"; v="${2:-}"
          is_num "$v" || die "$1 takes a number (USD per million tokens), got '$v'"
          price=$(jq -c --arg k "$k" --argjson v "$v" '.[$k] = $v' <<<"$price"); shift 2 ;;
        *) die "set: unknown arg: $1" ;;
      esac
    done
    jq -e 'has("input") and has("output")' <<<"$price" >/dev/null || die "set: --input and --output are both required"
    if [ -n "$provider" ]; then
      write_user '.providers[$p].models[$m] = $price' --arg p "$provider" --arg m "$model" --argjson price "$price"
      echo "prices: $provider/$model → $(jq -c . <<<"$price")"
    else
      write_user '.models[$m] = $price' --arg m "$model" --argjson price "$price"
      echo "prices: $model → $(jq -c . <<<"$price")"
    fi ;;
  unset)
    model="${1:-}"; [ -n "$model" ] || die "unset: name a model"; shift
    provider=""
    [ "${1:-}" = --provider ] && { provider="${2:-}"; [ -n "$provider" ] || die "--provider needs a name"; }
    [ -f "$USER_FILE" ] || die "no $USER_FILE"
    if [ -n "$provider" ]; then
      write_user 'del(.providers[$p].models[$m]) | if (.providers[$p].models // {}) == {} then del(.providers[$p]) else . end
                  | if (.providers // {}) == {} then del(.providers) else . end' --arg p "$provider" --arg m "$model"
    else
      write_user 'del(.models[$m])' --arg m "$model"
    fi
    echo "prices: removed ${provider:+$provider/}$model" ;;
  alias)
    id="${1:-}" target="${2:-}"
    [ -n "$id" ] && [ -n "$target" ] || die "alias: <id> <model>"
    write_user '.aliases[$id] = $t' --arg id "$id" --arg t "$target"
    echo "prices: $id is priced as $target" ;;
  unalias)
    id="${1:-}"; [ -n "$id" ] || die "unalias: <id>"
    [ -f "$USER_FILE" ] || die "no $USER_FILE"
    write_user 'del(.aliases[$id])' --arg id "$id"
    echo "prices: alias $id removed" ;;
  which)
    model="${1:-}"; [ -n "$model" ] || die "which: name a model"; shift
    provider=anthropic
    [ "${1:-}" = --provider ] && provider="${2:-anthropic}"
    jq -nr --slurpfile kit_arr "$(kit_or_null)" --slurpfile user_arr "$(user_or_null)" \
      --arg p "$provider" --arg m "$model" "$(cat "$PRICES_JQ")"'
      price_lookup($p; $m) as $h
      | if $h.price != null then "\($p)/\($m): \($h.price | tojson) — from \($h.source)"
        else "\($p)/\($m): no price — a harness figure if the transcript has one, else the default rate (\(default_model))" end' ;;
  show)
    if [ -f "$USER_FILE" ]; then jq . "$USER_FILE"; else echo "prices: no $USER_FILE yet — prices.sh set … creates it"; fi ;;
  missing|used)
    json=false
    for a in "$@"; do
      case "$a" in
        --json) json=true ;;
        --all)  cmd=used ;;   # `tlk prices --all`: tlk runs `missing` by default
        *) die "$cmd: unknown arg: $a" ;;
      esac
    done
    if [ ! -s "$COST_LOG" ]; then
      $json && echo '[]' || echo "prices: no measured rows yet ($COST_LOG)"
      exit 0
    fi
    # One row per provider/model pair in measured rows, with today's price.
    rows=$(jq -c --slurpfile kit_arr "$(kit_or_null)" --slurpfile user_arr "$(user_or_null)" -s "$(cat "$PRICES_JQ")"'
      [ .[] | select(.source == "measured") | (.models // [])[] | select(type == "object") ]
      | group_by([.provider, .model])
      | map(.[0] as $e
          | price_lookup($e.provider // "unknown"; $e.model // "unknown") as $h
          | { provider: ($e.provider // "unknown"), model: ($e.model // "unknown"),
              tokens: (map(.tokens // 0) | add), rows: length,
              price: $h.price, from: (if $h.price == null then null else $h.source end),
              recorded_as: (map(.price_source // "unknown") | unique) })
      | sort_by([(.price != null), -.tokens])' "$COST_LOG")
    [ "$cmd" = used ] || rows=$(jq -c 'map(select(.price == null) | del(.price, .from))' <<<"$rows")
    if $json; then echo "$rows"; exit 0; fi
    if [ "$cmd" = used ]; then
      echo "Models in measured rows — unpriced first, then most tokens:"
      jq -r '.[] | "  \(.provider)/\(.model)\t\(.tokens) tokens in \(.rows) row(s)\t"
        + (if .price == null then "NO PRICE — charged at \(.recorded_as | join(","))"
           else "in \(.price.input) / out \(.price.output) $/M — \(.from)" end)' <<<"$rows"
      jq -e 'any(.[]; .price == null)' <<<"$rows" >/dev/null \
        && echo "Price one: prices.sh set <model> --input N --output N (prices.sh missing prints each command)"
    elif [ "$(jq length <<<"$rows")" -eq 0 ]; then
      echo "prices: every measured model has a price."
    else
      echo "Models no table prices (most tokens first) — each was charged at the harness's own figure or the default rate:"
      jq -r '.[] | "  \(.model)\t\(.provider)\t\(.tokens) tokens in \(.rows) row(s)\t(recorded: \(.recorded_as | join(",")))\n    prices.sh set \(.model) --input N --output N"' <<<"$rows"
      echo "N is USD per million tokens; add --provider P when only that provider's rate differs."
    fi ;;
  ''|-h|--help) sed -n '2,43p' "$0" | sed 's/^# \{0,1\}//' ;;
  *) die "unknown command: $cmd (set, unset, alias, unalias, which, missing, used, show)" ;;
esac
